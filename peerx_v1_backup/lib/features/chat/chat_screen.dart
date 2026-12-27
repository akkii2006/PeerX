import '../../shared/widgets/app_sheet.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' show FontFeature;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:flutter/services.dart';
import '../../core/attachments/attachment.dart';
import '../../core/messages/reply.dart';
import '../../core/settings/settings_service.dart';
import '../../core/presence/last_seen.dart';
import 'widgets/safety_number_dialog.dart';
import '../groups/group_info_screen.dart';
import '../../core/audio/voice_recorder.dart';
import '../../core/profile/avatar_store.dart';
import '../../shared/widgets/contact_avatar.dart';
import '../../core/attachments/prepare_attachment.dart';
import '../../data/db/database.dart';
import '../../core/relay/relay_service.dart';
import '../../core/crypto/crypto_service.dart';
import '../../core/identity/identity_service.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/mute_button.dart';
import '../../core/messages/marks.dart';
import '../../core/calls/call_service.dart';
import 'widgets/message_bubble.dart';
import 'package:drift/drift.dart' show Value;

class ChatScreen extends StatefulWidget {
  final Contact contact;

  /// Set when this is a group chat.
  final Group? group;

  /// Scroll to and highlight this message once the chat has opened.
  final String? focusMessageId;

  const ChatScreen({super.key, required this.contact, this.group, this.focusMessageId});

  /// A group chat. The group's id and name stand in for a contact's, so all
  /// the per-conversation code (messages, unread counts, scrolling) is shared.
  factory ChatScreen.forGroup(Group g) => ChatScreen(
        contact: Contact(
          deviceId: g.id,
          nickname: g.name,
          publicKey: '',
          status: 'active',
          createdAt: g.createdAt,
        ),
        group: g,
      );

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _relay = RelayService();
  final _crypto = CryptoService();
  final _identity = IdentityService();
  final _focusNode = FocusNode();

  bool _sending = false;

  bool _peerTyping = false;
  Timer? _typingTimer;
  final _subs = <StreamSubscription>[];

  bool get _isGroup => widget.group != null;
  String get _convId => widget.contact.deviceId;

  // Group details that can change while the chat is open.
  String? _groupName;
  int _memberCount = 0;
  bool _groupLeft = false;

  // Reactions on this chat's messages, and (in a group) who wrote what.
  Map<String, List<Reaction>> _reactions = const {};
  final _names = <String, String>{};
  bool _resolvingNames = false;

  String get _displayName {
    if (_isGroup && _groupName != null) return _groupName!;
    if (widget.contact.nickname != null &&
        widget.contact.nickname!.isNotEmpty) {
      return widget.contact.nickname!;
    }
    return widget.contact.deviceId.substring(0, 8).toUpperCase();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollCtrl.addListener(_onScroll);
    _markRead();
    _listenForMessages();
    _subs.add(
      database.reactionsDao.watchForConversation(_convId).listen((m) {
        if (mounted) setState(() => _reactions = m);
      }),
    );
    if (_isGroup) {
      _groupName = widget.group!.name;
      _groupLeft = widget.group!.status != 'active';
      _subs.add(database.groupsDao.watchGroup(_convId).listen((g) {
        if (g != null && mounted) {
          setState(() {
            _groupName = g.name;
            _groupLeft = g.status != 'active';
          });
        }
      }));
      _subs.add(database.groupsDao.watchMembers(_convId).listen((l) {
        if (mounted) setState(() => _memberCount = l.length);
      }));
    } else {
      _loadSecurity();
      _subs.add(_relay.onKeyChanged.listen((e) {
        if (e.peerId == widget.contact.deviceId) _loadSecurity();
      }));
      _subs.add(_relay.onKeySync.listen((e) {
        if (e.peerId == widget.contact.deviceId) _loadSecurity();
      }));
    }
    _controller.addListener(_onTextChanged);
    // Tapping the message box should show the newest message, not hide it.
    _focusNode.addListener(() {
      if (_focusNode.hasFocus) {
        Future.delayed(const Duration(milliseconds: 320), _scrollToBottom);
      }
    });
  }

  double _lastKeyboardInset = 0;

  // ── Replies ───────────────────────────────────────────────────────────────
  Message? _replyTo; // the message being replied to, if any

  void _startReply(Message m) {
    setState(() => _replyTo = m);
    _focusNode.requestFocus();
  }

  // ── Jumping to a quoted message ──────────────────────────────────────────
  // The list only builds what's on screen, so an old message may not exist yet
  // when you tap its quote. We walk toward it using whichever neighbours are
  // built, then bring it into view and flash it.
  final _itemKeys = <String, GlobalKey>{};
  List<Message> _shown = const [];
  int _pinIdx = 0;
  String? _highlightId;
  Timer? _highlightTimer;

  GlobalKey _keyFor(String messageId) =>
      _itemKeys.putIfAbsent(messageId, () => GlobalKey());

  BuildContext? _contextOf(String messageId) => _itemKeys[messageId]?.currentContext;

  Future<void> _goToMessage(String messageId) async {
    _stickBottom = false;
    final index = _shown.indexWhere((m) => m.messageId == messageId);
    if (index < 0) {
      _toast('That message is no longer here');
      return;
    }

    for (var attempt = 0; attempt < 12 && mounted; attempt++) {
      final target = _contextOf(messageId);
      if (target != null) {
        await Scrollable.ensureVisible(
          target,
          alignment: 0.35,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOut,
        );
        _flash(messageId);
        return;
      }

      // Not built yet: move toward it from the nearest message that is.
      BuildContext? neighbour;
      var neighbourIndex = -1;
      for (var d = 1; d < 80 && neighbour == null; d++) {
        for (final i in [index - d, index + d]) {
          if (i < 0 || i >= _shown.length) continue;
          final c = _contextOf(_shown[i].messageId);
          if (c != null) {
            neighbour = c;
            neighbourIndex = i;
            break;
          }
        }
      }

      if (neighbour != null) {
        await Scrollable.ensureVisible(
          neighbour,
          // Park the neighbour at the edge facing the target.
          alignment: neighbourIndex > index ? 1.0 : 0.0,
        );
      } else if (_scrollCtrl.hasClients) {
        // Nothing nearby is built: jump to a proportional guess first.
        final p = _scrollCtrl.position;
        final fraction = _shown.length <= 1 ? 0.0 : index / (_shown.length - 1);
        _scrollCtrl.jumpTo((p.maxScrollExtent * fraction).clamp(0.0, p.maxScrollExtent));
      }
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  void _flash(String messageId) {
    _highlightTimer?.cancel();
    setState(() => _highlightId = messageId);
    _highlightTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _highlightId = null);
    });
  }

  // ── Opening at the bottom ────────────────────────────────────────────────
  // The list only knows the height of what it has drawn, so one jump to "the
  // bottom" lands short, and photos grow after they load. So on opening we
  // keep going to the bottom until the layout stops changing, hide the list
  // until then, and follow any late growth until you touch the screen.
  bool _positioned = false;
  bool _stickBottom = true;
  Timer? _stickTimer;

  Future<void> _settleAtBottom() async {
    _stickBottom = true;
    _stickTimer?.cancel();
    _stickTimer = Timer(const Duration(milliseconds: 2500), () => _stickBottom = false);

    var last = -1.0;
    for (var i = 0; i < 14 && mounted; i++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!_scrollCtrl.hasClients) continue;
      final max = _scrollCtrl.position.maxScrollExtent;
      _scrollCtrl.jumpTo(max);
      if (max == last && i >= 2) break; // stopped growing
      last = max;
    }
    if (mounted) setState(() => _positioned = true);
    final focus = widget.focusMessageId;
    if (focus != null && mounted && !_focused) {
      _focused = true;
      await WidgetsBinding.instance.endOfFrame;
      await _goToMessage(focus);
    }
  }

  bool _focused = false;

  bool _onListScroll(ScrollNotification n) {
    // You took over: stop following.
    if (n is UserScrollNotification && n.direction != ScrollDirection.idle) {
      _stickBottom = false;
    }
    return false;
  }

  bool _onListMetrics(ScrollMetricsNotification n) {
    // Content grew (a photo finished loading): stay at the bottom.
    if (_stickBottom && _positioned && _scrollCtrl.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_stickBottom && _scrollCtrl.hasClients) {
          _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
        }
      });
    }
    return false;
  }

  // ── Scrolling ─────────────────────────────────────────────────────────────
  // New messages must not drag you down while you read older ones. If you are
  // at the bottom the list follows; if not, a button appears instead.
  bool _atBottom = true;
  int  _lastCount = 0;
  final _showJump = ValueNotifier<bool>(false);
  final _unseen   = ValueNotifier<int>(0);

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final p = _scrollCtrl.position;
    final distance = p.maxScrollExtent - p.pixels;
    _atBottom = distance < 120;
    final show = distance > 240;
    if (_showJump.value != show) _showJump.value = show;
    if (_atBottom && _unseen.value != 0) _unseen.value = 0;
  }

  void _jumpToLatest() {
    if (!_scrollCtrl.hasClients) return;
    _unseen.value = 0;
    _scrollCtrl.animateTo(
      _scrollCtrl.position.maxScrollExtent,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOut,
    );
  }
  // ── Key verification ──────────────────────────────────────────────────────
  bool _verified   = false; // safety number confirmed, and key unchanged
  bool _keyChanged = false; // a different key was offered than the one we trust

  Future<void> _loadSecurity() async {
    final contact = await database.contactsDao.getContact(widget.contact.deviceId);
    if (contact == null || !mounted) return;
    final settings = SettingsService();
    setState(() {
      _verified   = settings.verifiedKey(contact.deviceId) == contact.publicKey &&
          contact.publicKey != contact.deviceId;
      _keyChanged = settings.pendingKey(contact.deviceId) != null;
    });
  }

  Future<void> _showSafetyNumber() async {
    await showSafetyNumberDialog(
      context,
      peerId: widget.contact.deviceId,
      name:   _displayName,
    );
    _loadSecurity(); // the person may have verified, or dealt with a change
  }

  // The keyboard opening shrinks the list from the bottom while its scroll
  // position stays put, which hides the newest messages behind the keyboard.
  // Follow the keyboard as it rises (this fires on every frame of the
  // animation) so the latest message stays in view.
  @override
  void didChangeMetrics() {
    final inset = View.of(context).viewInsets.bottom;
    final opening = inset > _lastKeyboardInset;
    _lastKeyboardInset = inset;
    if (!opening || _searching) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
    });
  }

  // Tell them we're typing (throttled, and only while they're online).
  void _onTextChanged() {
    if (_isGroup || _controller.text.trim().isEmpty) return;
    _relay.sendTyping(widget.contact.deviceId);
  }

  void _markRead() {
    database.messagesDao.markRead(widget.contact.deviceId);
    // Let them know it was read (one-to-one chats only).
    if (!_isGroup) _relay.markSeen(widget.contact.deviceId);
  }

  // Just scroll when a new message arrives from this contact.
  // Saving to DB is handled by RelayService so it works even when
  // the chat screen is closed (e.g. queued messages delivered on reconnect).
  void _listenForMessages() {
    _subs.add(
      _relay.onTyping.listen((e) {
        if (e.peerId != widget.contact.deviceId || !mounted) return;
        setState(() => _peerTyping = true);
        // No further signal for a few seconds means they stopped.
        _typingTimer?.cancel();
        _typingTimer = Timer(const Duration(seconds: 5), () {
          if (mounted) setState(() => _peerTyping = false);
        });
      }),
    );
    _relay.onReRequest.listen((e) {
      if (e.peerId != widget.contact.deviceId || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('They removed you, so a new request was sent'),
          backgroundColor: AppTheme.menuRaised,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    });
    _relay.onMessage.listen((msg) {
      if (msg.conversationId != widget.contact.deviceId) return;
      _typingTimer?.cancel();
      if (mounted && _peerTyping) setState(() => _peerTyping = false);
      _markRead();
      // Scrolling is handled where the list is built, so it can respect
      // where you are reading.
    });
  }

  Future<void> _send() async {
    final typed = _controller.text.trim();
    if (typed.isEmpty || _sending) return;

    // A reply carries a short excerpt of the message it answers.
    final replyTo = _replyTo;
    final text = replyTo == null
        ? typed
        : encodeReply(
            quotedId:   replyTo.messageId,
            quote:      quoteSnippet(replyTo.plaintext),
            quotedMine: replyTo.fromId == _identity.deviceId,
            text:       typed,
          );

    setState(() {
      _sending = true;
      _replyTo = null;
    });
    _controller.clear();

    try {
      if (_isGroup) {
        await _sendToGroup(text);
        _scrollToBottom();
        return;
      }

      // Get peer key, waits if not yet available
      final peerKey = await _relay.getPublicKey(widget.contact.deviceId);

      // Encrypt
      final sharedSecret = await _crypto.deriveSharedSecret(
        _identity.keyPair,
        peerKey,
      );
      final ciphertext = await _crypto.encrypt(text, sharedSecret);

      // Send via relay
      final messageId = await _relay.sendMessage(
        to: widget.contact.deviceId,
        ciphertext: ciphertext,
      );

      // Save locally
      try {
        await database.messagesDao.insertMessage(
          MessagesCompanion(
            conversationId: Value(widget.contact.deviceId),
            fromId: Value(_identity.deviceId),
            ciphertext: Value(ciphertext),
            plaintext: Value(text),
            sentAt: Value(DateTime.now().millisecondsSinceEpoch),
            delivered: Value(false),
            read: Value(true),
            messageId: Value(messageId),
            isQueued: Value(false),
          ),
        );
      } catch (_) {}

      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not send: $e'),
            backgroundColor: AppTheme.menuRaised,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// One copy per member, each encrypted for them; one row here.
  Future<void> _sendToGroup(String text) async {
    final messageId = const Uuid().v4();
    final reached = await _relay.sendGroupText(
      groupId: _convId,
      messageId: messageId,
      text: text,
    );
    if (!reached) throw 'no one in the group could be reached';
    await database.messagesDao.insertMessage(
      MessagesCompanion(
        conversationId: Value(_convId),
        fromId: Value(_identity.deviceId),
        ciphertext: const Value(''),
        plaintext: Value(text),
        sentAt: Value(DateTime.now().millisecondsSinceEpoch),
        delivered: const Value(false),
        read: const Value(true),
        messageId: Value(messageId),
        isQueued: const Value(false),
      ),
    );
  }

  // ── Reactions and deleting ───────────────────────────────────────────────

  void _react(Message m, String emoji) {
    _relay.reactTo(conversationId: _convId, messageId: m.messageId, emoji: emoji);
  }

  Future<void> _delete(Message m, bool forEveryone) async {
    if (forEveryone) {
      await _relay.deleteForEveryone(conversationId: _convId, messageId: m.messageId);
    } else {
      await database.messagesDao.deleteMessage(m.messageId);
    }
  }

  Future<void> _startCall() async {
    final err = await CallService().startCall(widget.contact.deviceId);
    if (err != null && mounted) _toast(err);
  }

  Future<void> _edit(Message m) async {
    final ctrl = TextEditingController(text: messageBody(m.plaintext));
    final text = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: true,
        backgroundColor: AppTheme.menuRaised,
        title: const Text('Edit message'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          minLines: 1,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, ctrl.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (text == null) return;
    final ok = await _relay.editMessage(
      conversationId: _convId,
      messageId: m.messageId,
      text: text,
    );
    if (!ok && mounted) _toast('Could not edit that');
  }

  // ── Who wrote what (groups) ──────────────────────────────────────────────

  Future<void> _resolveNames(Iterable<String> ids) async {
    if (_resolvingNames) return;
    final missing = ids.where((id) => id != _identity.deviceId && !_names.containsKey(id)).toSet();
    if (missing.isEmpty) return;
    _resolvingNames = true;
    for (final id in missing) {
      _names[id] = await _relay.displayNameOf(id);
    }
    _resolvingNames = false;
    if (mounted) setState(() {});
  }

  void _openGroupInfo() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => GroupInfoScreen(groupId: _convId)),
    );
  }

  // ── Voice messages ───────────────────────────────────────────────────────

  final _voice = VoiceRecorder();
  bool _recording = false;
  Duration _recElapsed = Duration.zero;
  Timer? _recTimer;

  Future<void> _startRecording() async {
    if (_sending) return;
    FocusScope.of(context).unfocus();
    if (!await _voice.start()) {
      _toast('Allow the microphone to record');
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _recording = true;
      _recElapsed = Duration.zero;
    });
    _recTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      setState(() => _recElapsed = _voice.elapsed);
      if (_voice.elapsed >= VoiceRecorder.maxDuration) _finishRecording();
    });
  }

  Future<void> _cancelRecording() async {
    _recTimer?.cancel();
    await _voice.cancel();
    if (mounted) setState(() => _recording = false);
  }

  Future<void> _finishRecording() async {
    _recTimer?.cancel();
    final r = await _voice.stop();
    if (!mounted) return;
    setState(() => _recording = false);
    if (r == null) return;
    if (r.durationMs < 800) {
      _toast('Hold on a little longer to record');
      try { await File(r.path).delete(); } catch (_) {}
      return;
    }

    setState(() => _sending = true);
    _setProgress('Sending', 0);
    try {
      final bytes = await File(r.path).readAsBytes();
      await _sendPrepared(PreparedAttachment(
        kind: 'audio',
        name: 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a',
        mime: 'audio/mp4',
        data: bytes,
        wireData: bytes, // already compressed audio
        compressed: false,
        durationMs: r.durationMs,
      ));
    } on AttachmentRefused catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('Could not send that');
    } finally {
      try { await File(r.path).delete(); } catch (_) {}
      if (mounted) {
        setState(() {
          _sending = false;
          _sendLabel = null;
          _sendValue = null;
        });
      }
    }
  }

  // ── Search ───────────────────────────────────────────────────────────────

  bool _searching = false;
  List<Message> _matches = const [];
  int _matchPos = -1;

  String _searchText(Message m) {
    final att = AttachmentInfo.fromRef(m.plaintext);
    if (att != null) return att.name;
    if (isDeleted(m.plaintext)) return '';
    return messageBody(m.plaintext);
  }

  void _startSearch() => setState(() {
        _searching = true;
        _matches = const [];
        _matchPos = -1;
      });

  void _stopSearch() => setState(() {
        _searching = false;
        _matches = const [];
        _matchPos = -1;
      });

  void _onQuery(String q) {
    final needle = q.trim().toLowerCase();
    final found = needle.isEmpty
        ? <Message>[]
        : _shown.where((m) => _searchText(m).toLowerCase().contains(needle)).toList();
    setState(() {
      _matches = found;
      _matchPos = found.isEmpty ? -1 : found.length - 1; // start at the newest
    });
    if (found.isNotEmpty) _goToMessage(found.last.messageId);
  }

  void _stepMatch(int delta) {
    if (_matches.isEmpty) return;
    final next = (_matchPos + delta).clamp(0, _matches.length - 1);
    setState(() => _matchPos = next);
    _goToMessage(_matches[next].messageId);
  }

  // ── Attachments ────────────────────────────────────────────────────────────

  void _showAttachMenu() {
    FocusScope.of(context).unfocus();
    showAppSheet(
      context: context,
      backgroundColor: AppTheme.menu,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              _AttachTile(Icons.photo_library_outlined, 'Photo', () {
                Navigator.pop(sheet);
                _pickPhoto(ImageSource.gallery);
              }),
              _AttachTile(Icons.photo_camera_outlined, 'Camera', () {
                Navigator.pop(sheet);
                _pickPhoto(ImageSource.camera);
              }),
              _AttachTile(Icons.insert_drive_file_outlined, 'File', () {
                Navigator.pop(sheet);
                _pickFile(FileType.any);
              }),
            ],
          ),
        ),
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppTheme.menuRaised,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
  }

  // ── Sending attachments ─────────────────────────────────────────────────────
  // One path for everything: pick, compress to the size target for its type,
  // encrypt, send, and show progress in the message box until the relay has it.

  String? _sendLabel;
  double? _sendValue;

  void _setProgress(String label, double? value) {
    if (!mounted) return;
    setState(() {
      _sendLabel = label;
      _sendValue = value;
    });
  }

  Future<bool> _confirmLarge(String message) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: true,
        backgroundColor: AppTheme.menuRaised,
        title: const Text('Large file'),
        content: Text(message, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send anyway'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(source: source);
      if (picked == null) return;
      await _prepareAndSend(picked.path, picked.name);
    } catch (e) {
      _toast('Could not use that photo');
    }
  }

  Future<void> _pickFile(FileType type) async {
    try {
      final result = await FilePicker.pickFiles(type: type);
      final file = result?.files.single;
      if (file == null || file.path == null) return;
      await _prepareAndSend(file.path!, file.name);
    } catch (e) {
      _toast('Could not use that file');
    }
  }

  Future<void> _prepareAndSend(String path, String name) async {
    // No connection check here. Opening the file picker backgrounds the app,
    // which closes the connection; it reconnects a moment after we return.
    // Sending waits for it (see RelayService.sendAttachment).
    setState(() => _sending = true);
    _setProgress(compressingLabel, 0);
    try {
      final prepared = await prepareAttachment(
        path: path,
        name: name,
        onProgress: _setProgress,
        confirmLarge: _confirmLarge,
      );
      await _sendPrepared(prepared);
    } on AttachmentRefused catch (e) {
      if (e.message != 'Cancelled') _toast(e.message);
    } catch (e) {
      _toast('Could not send that');
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          _sendLabel = null;
          _sendValue = null;
        });
      }
    }
  }

  Future<void> _sendPrepared(PreparedAttachment a) async {
    final peerId     = widget.contact.deviceId;
    final transferId = const Uuid().v4();

    _setProgress(_relay.isConnected ? 'Sending' : 'Connecting', 0);
    final localPath = await saveAttachmentBytes(a.name, a.data);

    // The bar tracks pieces the relay has confirmed, so it only fills as the
    // file really leaves this phone.
    final audience = await _relay.audienceOf(peerId);
    var sentToAny = false;
    var everyoneOnline = true;
    for (var i = 0; i < audience.peers.length; i++) {
      final r = await _relay.sendAttachment(
        peerId:       audience.peers[i],
        transferId:   transferId,
        kind:         a.kind,
        name:         a.name,
        mime:         a.mime,
        wireData:     a.wireData,
        compressed:   a.compressed,
        originalSize: a.data.length,
        groupId:      audience.isGroup ? peerId : null,
        durationMs:   a.durationMs,
        // Progress across all the members in a group.
        onProgress:   (v) => _setProgress('Sending', (i + v) / audience.peers.length),
      );
      if (r.ok) sentToAny = true;
      if (!r.delivered) everyoneOnline = false;
    }
    final result = (ok: sentToAny, delivered: sentToAny && everyoneOnline);
    if (!result.ok) {
      try { await File(localPath).delete(); } catch (_) {}
      throw const AttachmentRefused('Connection lost. Try sending again.');
    }

    await database.messagesDao.insertMessage(
      MessagesCompanion(
        conversationId: Value(peerId),
        fromId: Value(_identity.deviceId),
        // The file is kept on disk; the database only holds a reference.
        ciphertext: const Value(''),
        plaintext: Value(
          AttachmentInfo(
            kind: a.kind,
            name: a.name,
            mime: a.mime,
            size: a.data.length,
            path: localPath,
            durationMs: a.durationMs,
          ).toRef(),
        ),
        sentAt: Value(DateTime.now().millisecondsSinceEpoch),
        delivered: Value(result.delivered),
        read: const Value(true),
        messageId: Value(transferId),
        isQueued: Value(!result.delivered),
      ),
    );
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!_scrollCtrl.hasClients) return;
      await _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
      // A new bubble keeps growing for a moment (its time label slides in, the
      // previous one slides out), so the bottom moves while we scroll. Settle
      // on the real bottom afterwards instead of stopping a little short.
      await Future<void>.delayed(const Duration(milliseconds: 260));
      if (!mounted || !_scrollCtrl.hasClients) return;
      final p = _scrollCtrl.position;
      final gap = p.maxScrollExtent - p.pixels;
      if (gap > 1 && gap < 240) _scrollCtrl.jumpTo(p.maxScrollExtent);
    });
  }

  void _showRenameDialog() {
    final ctrl = TextEditingController(text: widget.contact.nickname ?? '');
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: true,
        backgroundColor: AppTheme.menuRaised,
        title: const Text('Rename contact'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(hintText: 'Enter nickname'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              await database.contactsDao.updateNickname(
                widget.contact.deviceId,
                ctrl.text.trim(),
              );
              if (mounted) Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _askEraseForBoth() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: true,
        backgroundColor: AppTheme.menuRaised,
        title: const Text('Erase for both?'),
        content: Text(
          'This sends $_displayName a request to erase every message between '
          'you. Nothing is erased unless they accept.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.orangeAccent),
            child: const Text('Send request'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _relay.sendEraseRequest(widget.contact.deviceId);
    if (mounted) Navigator.pop(context);
  }

  void _showPeerInfo() {
    showAppSheet(
      context: context,
      backgroundColor: AppTheme.menu,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Peer ID',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.contact.deviceId,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Colors.white,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  color: AppTheme.textSecondary,
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(text: widget.contact.deviceId),
                    );
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text('Copied to clipboard'),
                        backgroundColor: AppTheme.menuRaised,
                        behavior: SnackBarBehavior.floating,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Picture, kept on this phone only
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  await AvatarStore.choose(widget.contact.deviceId);
                  if (context.mounted) Navigator.pop(context);
                },
                icon: const Icon(Icons.photo_camera_back_outlined, size: 18),
                label: Text(AvatarStore.pathFor(widget.contact.deviceId) == null
                    ? 'Set a picture'
                    : 'Change picture'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: AppTheme.border),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            if (AvatarStore.pathFor(widget.contact.deviceId) != null)
              TextButton(
                onPressed: () async {
                  await AvatarStore.remove(widget.contact.deviceId);
                  if (context.mounted) Navigator.pop(context);
                },
                child: const Text('Remove picture'),
              ),
            const SizedBox(height: 10),

            // Safety number
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _showSafetyNumber();
                },
                icon: const Icon(Icons.verified_user_outlined, size: 18),
                label: const Text('Safety number'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: AppTheme.border),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),

            MuteButton(conversationId: widget.contact.deviceId),
            const SizedBox(height: 10),

            // Rename
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _showRenameDialog,
                icon: const Icon(Icons.edit_rounded, size: 18),
                label: const Text('Rename'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: AppTheme.border),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Clear chat
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onLongPress: _isGroup ? null : _askEraseForBoth,
                onPressed: () async {
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (_) => AlertDialog(
        scrollable: true,
                      backgroundColor: AppTheme.menuRaised,
                      title: const Text('Clear chat'),
                      content: const Text(
                        'All messages in this conversation will be deleted '
                        'from this device. This cannot be undone.',
                        style: TextStyle(color: Colors.white70),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.orangeAccent,
                          ),
                          child: const Text('Clear'),
                        ),
                      ],
                    ),
                  );
                  if (confirm == true) {
                    await database.messagesDao.deleteConversation(
                      widget.contact.deviceId,
                    );
                    if (context.mounted) Navigator.pop(context);
                  }
                },
                icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                label: const Text('Clear chat'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.orangeAccent,
                  side: const BorderSide(color: Colors.orangeAccent),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onTextChanged);
    _scrollCtrl.removeListener(_onScroll);
    _highlightTimer?.cancel();
    _stickTimer?.cancel();
    _recTimer?.cancel();
    _voice.dispose();
    _showJump.dispose();
    _unseen.dispose();
    _typingTimer?.cancel();
    for (final sub in _subs) {
      sub.cancel();
    }
    _controller.dispose();
    _scrollCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffold,
      appBar: AppBar(
        backgroundColor: AppTheme.header,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: _searching
            ? TextField(
                autofocus: true,
                onChanged: _onQuery,
                style: const TextStyle(color: Colors.white, fontSize: 16),
                decoration: const InputDecoration(
                  hintText: 'Search this chat',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                ),
              )
            : GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _isGroup ? _openGroupInfo : _showPeerInfo,
          child: Row(
          children: [
            ContactAvatar(
              deviceId: widget.contact.deviceId,
              name: _displayName,
              size: 36,
              radius: 12,
              icon: _isGroup ? Icons.group_rounded : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    _displayName,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (_verified) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.verified_user_rounded, size: 15, color: AppTheme.online),
                ],
              ],
            ),
            // If our own link to the relay is down, presence is unknowable.
            if (_isGroup)
              Text(
                '$_memberCount members',
                style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
              )
            else
            StreamBuilder<bool>(
              stream: _relay.onConnected,
              initialData: _relay.isConnected,
              builder: (context, conn) {
                if (conn.data != true) {
                  return const Text(
                    'Not connected',
                    style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  );
                }
                return StreamBuilder<PresenceEvent>(
                  stream: _relay.onPresence.where(
                    (e) => e.peerId == widget.contact.deviceId,
                  ),
                  initialData: PresenceEvent(
                    peerId: widget.contact.deviceId,
                    online: _relay.isOnline(widget.contact.deviceId),
                  ),
                  builder: (context, snap) {
                    final online = snap.data?.online ?? false;
                    if (online && _peerTyping) {
                      return Text(
                        'typing...',
                        style: TextStyle(fontSize: 12, color: AppTheme.primary),
                      );
                    }
                    String label = online ? 'online' : 'offline';
                    if (!online && SettingsService().showLastSeen) {
                      final ms = SettingsService().lastSeenOf(widget.contact.deviceId);
                      if (ms != null) {
                        label = formatLastSeen(DateTime.fromMillisecondsSinceEpoch(ms));
                      }
                    }
                    return Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        color: online ? AppTheme.online : AppTheme.textMuted,
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
            ),
          ],
        ),
        ),
        actions: _searching
            ? [
                Center(
                  child: Text(
                    _matches.isEmpty ? '0' : '${_matchPos + 1}/${_matches.length}',
                    style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.keyboard_arrow_up_rounded),
                  onPressed: () => _stepMatch(-1), // older
                ),
                IconButton(
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  onPressed: () => _stepMatch(1), // newer
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _stopSearch,
                ),
              ]
            : [
                if (!_isGroup)
                  IconButton(
                    icon: const Icon(Icons.call_rounded),
                    tooltip: 'Voice call',
                    onPressed: _startCall,
                  ),
                IconButton(
                  icon: const Icon(Icons.search_rounded),
                  onPressed: _startSearch,
                ),
              ],
      ),
      body: Column(
        children: [
          if (_keyChanged)
            Material(
              color: Colors.redAccent.withOpacity(0.14),
              child: InkWell(
                onTap: _showSafetyNumber,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded,
                          color: Colors.redAccent, size: 20),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Their security key changed. Tap to check.',
                          style: TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                    ],
                  ),
                ),
              ),
            ),
          ListenableBuilder(
            listenable: MessageMarks(),
            builder: (context, _) {
              final ids = MessageMarks().pinned(_convId)
                  .where((id) => _shown.any((m) => m.messageId == id))
                  .toList();
              if (ids.isEmpty) return const SizedBox.shrink();
              final idx = _pinIdx % ids.length;
              final id = ids[ids.length - 1 - idx]; // newest pin first
              final msg = _shown.firstWhere((m) => m.messageId == id);
              return InkWell(
                onTap: () {
                  _goToMessage(id);
                  setState(() => _pinIdx++);
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: Color(0xFF111111),
                    border: Border(bottom: BorderSide(color: AppTheme.border)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.push_pin, size: 15, color: AppTheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ids.length > 1
                              ? 'Pinned ${idx + 1}/${ids.length}: ${quoteSnippet(msg.plaintext)}'
                              : 'Pinned: ${quoteSnippet(msg.plaintext)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, color: Colors.white70),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          Expanded(
            // Swiping down anywhere on the conversation dismisses the keyboard,
            // including when there are too few messages to scroll.
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragUpdate: (d) {
                if (d.delta.dy > 4)
                  FocusManager.instance.primaryFocus?.unfocus();
              },
              child: Stack(children: [
                Positioned.fill(child: StreamBuilder<List<Message>>(
                stream: database.messagesDao.watchMessages(
                  widget.contact.deviceId,
                ),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final messages = snap.data!;
                  _shown = messages;
                  if (_isGroup) {
                    // Work out who the senders are, once.
                    final ids = messages.map((m) => m.fromId).toSet();
                    if (ids.any((id) => id != _identity.deviceId && !_names.containsKey(id))) {
                      WidgetsBinding.instance.addPostFrameCallback((_) => _resolveNames(ids));
                    }
                  }

                  if (messages.isEmpty) {
                    return const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.lock_rounded,
                            color: AppTheme.textMuted,
                            size: 32,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'End-to-end encrypted',
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  // Follow new messages only if you're already at the bottom,
                  // or the newest one is yours. Otherwise leave the list alone
                  // and count what arrived, for the button.
                  final firstLoad = _lastCount == 0;
                  final added = messages.length - _lastCount;
                  final lastIsMine = messages.last.fromId == _identity.deviceId;
                  _lastCount = messages.length;
                  if (firstLoad) {
                    WidgetsBinding.instance.addPostFrameCallback((_) => _settleAtBottom());
                  } else if (added > 0) {
                    if (lastIsMine || _atBottom) {
                      _scrollToBottom();
                    } else {
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => _unseen.value += added,
                      );
                    }
                  }

                  return NotificationListener<ScrollNotification>(
                    onNotification: _onListScroll,
                    child: NotificationListener<ScrollMetricsNotification>(
                      onNotification: _onListMetrics,
                      child: AnimatedOpacity(
                        opacity: _positioned ? 1 : 0,
                        duration: const Duration(milliseconds: 140),
                        child: ListView.builder(
                    controller: _scrollCtrl,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    // Room under the last message so it never sits against the
                    // message box.
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 56),
                    itemCount: messages.length,
                    itemBuilder: (context, i) {
                      final msg = messages[i];
                      final isMe = msg.fromId == _identity.deviceId;
                      final showTime =
                          i == messages.length - 1 ||
                          messages[i + 1].sentAt - msg.sentAt > 60000;
                      final bubble = KeyedSubtree(
                        key: _keyFor(msg.messageId),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          decoration: BoxDecoration(
                            color: (_highlightId == msg.messageId ||
                                    (_searching &&
                                        _matchPos >= 0 &&
                                        _matches[_matchPos].messageId == msg.messageId))
                                ? AppTheme.primary.withOpacity(0.22)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: MessageBubble(
                            message: msg,
                            isMe: isMe,
                            showTime: showTime,
                            peerName: _displayName,
                            onReply: _startReply,
                            onQuoteTap: _goToMessage,
                            reactions: _reactions[msg.messageId] ?? const [],
                            onReact: _react,
                            onDelete: _delete,
                            onEdit: _edit,
                            onEraseAnswer: _isGroup
                                ? null
                                : (m, accept) => _relay.answerEraseRequest(
                                      widget.contact.deviceId, m.messageId, accept),
                            senderName: _isGroup ? _names[msg.fromId] : null,
                          ),
                        ),
                      );
                      // A date label above the first message of each day.
                      final newDay =
                          i == 0 ||
                          !_sameDay(messages[i - 1].sentAt, msg.sentAt);
                      if (!newDay) return bubble;
                      return Column(
                        children: [
                          _DateLabel(label: _dayLabel(msg.sentAt)),
                          bubble,
                        ],
                      );
                    },
                  ),
                      ),
                    ),
                  );
                },
              )),
                // Appears when you've scrolled up; shows how many are new.
                Positioned(
                  right: 14,
                  bottom: 12,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _showJump,
                    builder: (context, show, _) => IgnorePointer(
                      ignoring: !show,
                      child: AnimatedOpacity(
                        opacity: show ? 1 : 0,
                        duration: const Duration(milliseconds: 160),
                        child: ValueListenableBuilder<int>(
                          valueListenable: _unseen,
                          builder: (context, unseen, _) => _JumpButton(
                            unseen: unseen,
                            onTap: _jumpToLatest,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          if (_groupLeft)
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(
                16, 14, 16, MediaQuery.of(context).padding.bottom + 14,
              ),
              decoration: BoxDecoration(
                color: AppTheme.bar,
                border: Border(top: BorderSide(color: AppTheme.border, width: 0.5)),
              ),
              child: const Text(
                "You're no longer in this group",
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 14),
              ),
            )
          else
          _InputBar(
            controller: _controller,
            focusNode: _focusNode,
            sending: _sending,
            onSend: _send,
            onAttach: _showAttachMenu,
            progressLabel: _sendLabel,
            progressValue: _sendValue,
            recording: _recording,
            recordingElapsed: _recElapsed,
            onMic: _startRecording,
            onStopRecording: _finishRecording,
            onCancelRecording: _cancelRecording,
            replyingTo: _replyTo == null
                ? null
                : _ReplyDraft(
                    author: _replyTo!.fromId == _identity.deviceId ? 'You' : _displayName,
                    snippet: quoteSnippet(_replyTo!.plaintext),
                  ),
            onCancelReply: () => setState(() => _replyTo = null),
          ),
        ],
      ),
    );
  }
}

class _AttachTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  const _AttachTile(this.icon, this.title, this.onTap);

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: AppTheme.primary),
    title: Text(
      title,
      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
    ),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    onTap: onTap,
  );
}

// ── Date labels ───────────────────────────────────────────────────────────────

bool _sameDay(int a, int b) {
  final x = DateTime.fromMillisecondsSinceEpoch(a);
  final y = DateTime.fromMillisecondsSinceEpoch(b);
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

String _dayLabel(int ms) {
  final now = DateTime.now();
  if (_sameDay(ms, now.millisecondsSinceEpoch)) return 'Today';
  final yesterday = now.subtract(const Duration(days: 1));
  if (_sameDay(ms, yesterday.millisecondsSinceEpoch)) return 'Yesterday';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateFormat(d.year == now.year ? 'd MMMM' : 'd MMMM yyyy').format(d);
}

class _DateLabel extends StatelessWidget {
  final String label;
  const _DateLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: AppTheme.menuRaised,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppTheme.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Input Bar ─────────────────────────────────────────────────────────────────

class _ReplyDraft {
  final String author;
  final String snippet;
  const _ReplyDraft({required this.author, required this.snippet});
}

/// The round "go to latest" button, with a count of messages you haven't seen.
class _JumpButton extends StatelessWidget {
  final int unseen;
  final VoidCallback onTap;
  const _JumpButton({required this.unseen, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFF242424),
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.border),
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(0.4), blurRadius: 10),
              ],
            ),
            child: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 28),
          ),
          if (unseen > 0)
            Positioned(
              top: -6,
              right: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  unseen > 99 ? '99+' : '$unseen',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool sending;
  final VoidCallback onSend;
  final VoidCallback onAttach;
  final String? progressLabel; // set while something is sending
  final double? progressValue; // 0..1, or null when unknown
  final _ReplyDraft? replyingTo;
  final VoidCallback? onCancelReply;
  final bool recording;
  final Duration recordingElapsed;
  final VoidCallback? onMic;
  final VoidCallback? onStopRecording;
  final VoidCallback? onCancelRecording;

  const _InputBar({
    required this.controller,
    required this.focusNode,
    required this.sending,
    required this.onSend,
    required this.onAttach,
    this.progressLabel,
    this.progressValue,
    this.replyingTo,
    this.onCancelReply,
    this.recording = false,
    this.recordingElapsed = Duration.zero,
    this.onMic,
    this.onStopRecording,
    this.onCancelRecording,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        MediaQuery.of(context).padding.bottom + 8,
      ),
      decoration: BoxDecoration(
        color: AppTheme.inputBar,
        border: Border(top: BorderSide(color: AppTheme.border, width: 0.5)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Who and what you're replying to
          if (replyingTo != null)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              decoration: BoxDecoration(
                color: AppTheme.menuRaised,
                borderRadius: BorderRadius.circular(12),
                border: Border(left: BorderSide(color: AppTheme.primary, width: 3)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          replyingTo!.author,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          replyingTo!.snippet,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: onCancelReply,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    color: AppTheme.textSecondary,
                  ),
                ],
              ),
            ),
          // Progress for the attachment being prepared or sent
          if (progressLabel != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
              child: Row(
                children: [
                  Text(
                    progressValue == null
                        ? progressLabel!
                        : '${progressLabel!} ${(progressValue! * 100).round()}%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: progressValue,
                        minHeight: 4,
                        backgroundColor: AppTheme.border,
                        color: AppTheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (recording)
            Row(
              children: [
                IconButton(
                  onPressed: onCancelRecording,
                  icon: const Icon(Icons.delete_outline_rounded, size: 26),
                  color: Colors.redAccent,
                ),
                const SizedBox(width: 4),
                Container(
                  width: 10, height: 10,
                  decoration: const BoxDecoration(color: Colors.redAccent, shape: BoxShape.circle),
                ),
                const SizedBox(width: 10),
                Text(
                  '${recordingElapsed.inMinutes}:${(recordingElapsed.inSeconds % 60).toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: onStopRecording,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.button,
                    minimumSize: const Size(44, 44),
                    padding: EdgeInsets.zero,
                    shape: const CircleBorder(),
                  ),
                  child: const Icon(Icons.arrow_upward_rounded, size: 20),
                ),
              ],
            )
          else
          Row(
            children: [
              // Attach: photos, camera, video, files
              IconButton(
                onPressed: sending ? null : onAttach,
                icon: const Icon(Icons.add_circle_outline_rounded, size: 28),
                color: AppTheme.textSecondary,
                tooltip: '',
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                  maxLines: 5,
                  minLines: 1,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Message',
                    filled: true,
                    fillColor: Color(0xFF1A1A1A),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(20)),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              sending
                  ? const SizedBox(
                      width: 44,
                      height: 44,
                      child: Padding(
                        padding: EdgeInsets.all(10),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  // With nothing typed this is the record button.
                  : ValueListenableBuilder<TextEditingValue>(
                      valueListenable: controller,
                      builder: (context, value, _) {
                        final empty = value.text.trim().isEmpty;
                        return FilledButton(
                          onPressed: empty ? onMic : onSend,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.button,
                            minimumSize: const Size(44, 44),
                            padding: EdgeInsets.zero,
                            shape: const CircleBorder(),
                          ),
                          child: Icon(
                            empty ? Icons.mic_rounded : Icons.arrow_upward_rounded,
                            size: 20,
                          ),
                        );
                      },
                    ),
            ],
          ),
        ],
      ),
    );
  }
}
