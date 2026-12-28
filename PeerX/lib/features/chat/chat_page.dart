import '../../core/watch/watch.dart';
import '../watch/watch_page.dart';
import '../../core/polls/poll.dart';
import '../../core/polls/polls.dart';
import 'parts/poll_views.dart';
import '../../core/wallet/pay_protocol.dart';
import '../../core/wallet/pay_uri.dart';
import '../../core/wallet/rates.dart';
import '../../core/wallet/wallet_service.dart';
import '../money/pay_sheets.dart';
import '../money/receive_sheet.dart';
import '../money/send_page.dart';
import '../money/wallet_widgets.dart';
import 'parts/pay_card.dart';
import 'parts/pp_card.dart';
import 'parts/pz_nudge_card.dart';
import '../../peerz/pz_store.dart';
import '../../core/lock/app_lock.dart';
import '../../core/badge/badge_service.dart';
import '../library/media_panel.dart';
import '../../core/messages/disappearing.dart';
import '../../core/library/media_library.dart';
import '../../core/pay/pay_protocol.dart';
import '../split/split_page.dart';
import '../share/share_page.dart';
import '../../core/share/incoming_share.dart';
import '../../design/widgets/px_mark.dart';
import 'photo_batch_page.dart';
import 'scheduled_ui.dart';
import 'notes_ui.dart';
import '../location/location_pages.dart';
import '../../core/location/live_location.dart';
import '../../core/location/location_card.dart';
import '../../core/notes/notes.dart';
import '../../core/cloud/cloud_invite.dart';
import '../../core/cloud/cloud_store.dart';
import '../cloud/cloud_invite_card.dart';
import 'video_send_sheet.dart';
import '../chats/offline_dot.dart';
import '../../core/chats/open_chat.dart';
import 'dart:async';
import 'dart:io';
import '../../core/contacts_share/vcard.dart';
import '../../games/app.dart';
import '../../games/store.dart' show GameCard, GameResult;
import '../../games/ui.dart';
import '../../games/quiz_ui.dart' show QuizCardView;
import '../../games/quizbook.dart' show FriendQuiz;
import 'package:drift/drift.dart' show Value;
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import '../../core/attachments/attachment.dart';
import '../../core/attachments/prepare_attachment.dart';
import '../../core/audio/voice_recorder.dart';
import '../../core/calls/call_service.dart';
import '../../core/chats/formatting.dart';
import '../../core/chats/chat_actions.dart';
import '../../core/crypto/crypto_service.dart';
import '../../core/crypto/local_crypt.dart';
import '../../core/identity/identity_service.dart';
import '../../core/messages/call_log.dart';
import '../../core/messages/erase.dart';
import '../../core/messages/group_events.dart';
import '../../core/messages/marks.dart';
import '../../core/messages/reply.dart';
import '../../core/people/people.dart';
import '../../core/people/presence.dart';
import '../../core/presence/last_seen.dart';
import '../../core/relay/relay_service.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/calls/call_availability.dart';
import '../../core/settings/settings_service.dart';
import '../../data/db/database.dart';
import '../../design/glass.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/wallpapers/wallpaper.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../info/contact_info_page.dart';
import '../info/group_info_page.dart';
import '../info/safety_number.dart';
import '../info/self_info_page.dart';
import 'parts/composer.dart';
import 'parts/context_menu.dart';
import 'parts/message_bubble.dart';
import 'parts/system_lines.dart';
import 'parts/typing_bubble.dart';
import '../../core/cloud/cloud_shares.dart' show FolderInvite;
import '../cloud/shared_folder_page.dart';
import '../../core/news/peerx_news.dart';

/// A conversation with one person or a group.
class ChatPage extends StatefulWidget {
  final String conversationId;
  final bool isGroup;
  final String? focusMessageId;
  const ChatPage({super.key, required this.conversationId, this.isGroup = false, this.focusMessageId});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with WidgetsBindingObserver {
  final _relay = RelayService();
  final _crypto = CryptoService();
  final _me = IdentityService().deviceId;
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _subs = <StreamSubscription>[];
  final _keys = <String, GlobalKey>{};

  String get _id => widget.conversationId;
  bool get _isGroup => widget.isGroup;
  bool get _isSelf => _id == _me;

  static const _page = 60;
  int _limit = _page;
  late Stream<List<Message>> _messages = database.messagesDao.watchRecent(_id, _limit);
  List<Message> _shown = const [];
  bool _onceShown = false;

  Map<String, List<Reaction>> _reactions = const {};
  ChatPref? _prefs;
  Group? _group;
  int _members = 0;
  bool _verified = false;
  bool _keyChanged = false;
  int _unreadAtOpen = 0;
  String? _unreadAnchor;

  Message? _replyTo;
  Message? _editing;
  bool _sending = false;
  String? _progressLabel;
  double? _progressValue;

  final _voice = VoiceRecorder();
  bool _recording = false;
  Duration _recElapsed = Duration.zero;
  Timer? _recTimer;

  double _topInset = 0;
  double _bottomInset = 0;
  final _showJump = ValueNotifier<bool>(false);
  final _newWhileAway = ValueNotifier<int>(0);
  String? _highlight;
  Timer? _highlightTimer;
  Timer? _draftTimer;

  bool _searching = false;
  final _searchCtrl = TextEditingController();
  List<Message> _hits = const [];
  int _hitPos = -1;

  String get _name {
    if (_isSelf) {
      final n = SettingsService().displayName.trim();
      return '${n.isEmpty ? 'Me' : n} (You)';
    }
    return _isGroup ? (_group?.name ?? 'Group') : People.instance.nameOf(_id);
  }

  /// Whether this person is typing; changes only when that does.
  final _typingHere = ValueNotifier<bool>(false);
  void _presenceChanged() {
    final t = !_isGroup && Presence.instance.isTyping(_id);
    if (t != _typingHere.value) _typingHere.value = t;
  }

  @override
  void initState() {
    super.initState();
    OpenChats.opened(_id);
    Presence.instance.addListener(_presenceChanged);
    CallAvailability.instance.addListener(_callsChanged);
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_onScroll);
    _text.addListener(_onTextChanged);
    AppPrefs.instance.addListener(_onPrefs);
    _subs.add(database.reactionsDao.watchForConversation(_id).listen((m) {
      if (mounted) setState(() => _reactions = m);
    }));
    _subs.add(database.chatPrefsDao.watch(_id).listen((p) {
      if (mounted) setState(() => _prefs = p);
    }));
    if (_isGroup) {
      _subs.add(database.groupsDao.watchGroup(_id).listen((g) {
        if (mounted) setState(() => _group = g);
      }));
      _subs.add(database.groupsDao.watchMembers(_id).listen((l) {
        if (mounted) setState(() => _members = l.length);
      }));
    } else {
      _loadSecurity();
      _subs.add(_relay.onKeyChanged.listen((e) {
        if (e.peerId == _id) _loadSecurity();
      }));
      _subs.add(_relay.onKeySync.listen((e) {
        if (e.peerId == _id) _loadSecurity();
      }));
    }
    _subs.add(_relay.onMessage.listen((m) {
      if (m.conversationId != _id) return;
      if (_scroll.hasClients && _scroll.position.pixels > 300) _newWhileAway.value++;
      _markRead();
    }));
    _subs.add(_relay.onReRequest.listen((e) {
      if (e.peerId == _id && mounted) showToast(context, 'They removed you, so a new request was sent');
    }));
    _openUp();
  }

  /// Takes a game or quiz card out of this chat at once. A game still open
  /// ends for everyone in it too.
  Future<void> _clearGameCard(Message m) async {
    Haptics.tick();
    final card = GameCard.parse(m.plaintext);
    if (card != null) {
      await Games.ready();
      final match = Games.store.matches[card.match] ?? Games.store.invite(card, _id, m.fromId);
      if (match != null && match.status != 'done') await Games.store.quit(match);
    }
    await database.messagesDao.deleteMessage(m.messageId);
  }

  Future<void> _openUp() async {
    unawaited(Games.sweep(_id));
    _unreadAtOpen = await database.messagesDao.getUnreadCount(_id);
    final draft = (await database.chatPrefsDao.get(_id))?.draft;
    if (draft != null && draft.isNotEmpty && _text.text.isEmpty) {
      _text.text = await LocalCrypt().decrypt(draft) ?? '';
    }
    _markRead();
    if (widget.focusMessageId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        // The messages first (from Starred, a reminder): then straight to it.
        for (var i = 0; i < 40 && mounted && _shown.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        if (mounted) await _goTo(widget.focusMessageId!);
      });
    }
    if (mounted) setState(() {});
  }

  Future<void> _loadSecurity() async {
    final contact = await database.contactsDao.getContact(_id);
    if (contact == null || !mounted) return;
    final s = SettingsService();
    setState(() {
      _verified = s.verifiedKey(contact.deviceId) == contact.publicKey && contact.publicKey != contact.deviceId;
      _keyChanged = s.pendingKey(contact.deviceId) != null;
    });
  }

  void _markRead() {
    database.messagesDao.markRead(_id).then((_) => BadgeService.read(_id));
    if (!_isGroup && !_isSelf && !(_prefs?.noReadReceipts ?? false)) _relay.markSeen(_id);
  }

  void _onPrefs() {
    if (mounted) setState(() {});
  }

  void _onTextChanged() {
    if (AppPrefs.instance.typingHaptics) Haptics.key();
    if (!_isGroup && !_isSelf && _text.text.trim().isNotEmpty) _relay.sendTyping(_id);
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 600), _saveDraft);
  }

  Future<void> _saveDraft() async {
    if (_editing != null) return;
    final t = _text.text.trim();
    final current = _prefs?.draft;
    if (t.isEmpty && current == null) return;
    await database.chatPrefsDao.change(
      _id,
      ChatPrefsCompanion(draft: Value(t.isEmpty ? null : await LocalCrypt().encrypt(t))),
    );
  }

  void _callsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    OpenChats.closed(_id);
    Presence.instance.removeListener(_presenceChanged);
    if (_onceShown) AppLock.instance.secureScreen(false, key: 'once-chat');
    CallAvailability.instance.removeListener(_callsChanged);
    _draftTimer?.cancel();
    _saveDraft();
    AppPrefs.instance.removeListener(_onPrefs);
    WidgetsBinding.instance.removeObserver(this);
    for (final s in _subs) {
      s.cancel();
    }
    _recTimer?.cancel();
    _voice.dispose();
    _highlightTimer?.cancel();
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    _searchCtrl.dispose();
    _showJump.dispose();
    _newWhileAway.dispose();
    super.dispose();
  }

  // ── Scrolling and paging ────────────────────────────────────────────────

  bool _refreshArmed = true;
  bool _refreshing = false;

  Future<void> _pullRefresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    Haptics.tick();
    _relay.resume();
    _markRead();
    setState(() => _messages = database.messagesDao.watchRecent(_id, _limit));
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (mounted) setState(() => _refreshing = false);
    Haptics.tap();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    // Dragging up past the newest message refreshes the chat.
    if (p.pixels < -70 && _refreshArmed) {
      _refreshArmed = false;
      _pullRefresh();
    } else if (p.pixels >= -5) {
      _refreshArmed = true;
    }
    final away = p.pixels > 300;
    if (_showJump.value != away) _showJump.value = away;
    if (!away && _newWhileAway.value != 0) _newWhileAway.value = 0;
    // Near the oldest loaded message: load more.
    if (p.maxScrollExtent - p.pixels < 800 && _shown.length >= _limit) _loadMore();
  }

  void _loadMore([int by = _page]) {
    setState(() {
      _limit += by;
      _messages = database.messagesDao.watchRecent(_id, _limit);
    });
  }

  void _jumpToLatest() {
    _newWhileAway.value = 0;
    if (_scroll.hasClients) _scroll.animateTo(0, duration: Motion.slow, curve: Curves.easeOutCubic);
  }

  GlobalKey _keyFor(String id) => _keys.putIfAbsent(id, () => GlobalKey());

  /// Brings a message into view and flashes it, loading older messages if it
  /// isn't loaded yet.
  Future<void> _goTo(String messageId) async {
    var index = _shown.indexWhere((m) => m.messageId == messageId);
    if (index < 0) {
      final all = await database.messagesDao.recentForBrowsing(_id, limit: 100000);
      final pos = all.reversed.toList().indexWhere((m) => m.messageId == messageId);
      if (pos < 0) {
        if (mounted) showToast(context, 'That message is no longer here');
        return;
      }
      if (pos >= _limit) _loadMore(pos - _limit + _page);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      index = pos;
    }
    for (var attempt = 0; attempt < 20 && mounted; attempt++) {
      final ctx = _keys[messageId]?.currentContext;
      if (ctx != null) {
        await Scrollable.ensureVisible(ctx, alignment: 0.5, duration: Motion.normal, curve: Curves.easeOutCubic);
        // Photos, link cards and the like above it can still be settling and
        // push it away: centre it again once they have.
        for (var settle = 0; settle < 3 && mounted; settle++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          final again = _keys[messageId]?.currentContext;
          if (again == null || !again.mounted) break;
          await Scrollable.ensureVisible(again, alignment: 0.5, duration: const Duration(milliseconds: 120), curve: Curves.easeOut);
        }
        if (mounted) _flash(messageId);
        return;
      }
      if (_scroll.hasClients) {
        final p = _scroll.position;
        final fraction = _shown.length <= 1 ? 0.0 : index / (_shown.length - 1);
        _scroll.jumpTo((p.maxScrollExtent * fraction).clamp(0.0, p.maxScrollExtent));
      }
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  void _flash(String id) {
    _highlightTimer?.cancel();
    setState(() => _highlight = id);
    _highlightTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _highlight = null);
    });
  }

  // ── Sending ──────────────────────────────────────────────────────────────

  Future<void> _send() async {
    final typed = _text.text.trim();
    if (_editing != null) {
      final m = _editing!;
      setState(() => _editing = null);
      _text.clear();
      if (typed.isEmpty || typed == messageBody(m.plaintext)) return;
      final ok = await _relay.editMessage(conversationId: _id, messageId: m.messageId, text: typed);
      if (!ok && mounted) showToast(context, 'Could not edit that');
      return;
    }
    if (typed.isEmpty || _sending) return;
    final replyTo = _replyTo;
    final text = replyTo == null
        ? typed
        : encodeReply(
            quotedId: replyTo.messageId,
            quote: quoteSnippet(replyTo.plaintext),
            quotedMine: replyTo.fromId == _me,
            text: typed,
          );
    setState(() {
      _sending = true;
      _replyTo = null;
    });
    _text.clear();
    database.chatPrefsDao.change(_id, const ChatPrefsCompanion(draft: Value(null)));
    try {
      if (_isSelf) {
        // Notes to myself stay on this phone and are never sent anywhere.
        await database.messagesDao.insertMessage(MessagesCompanion(
          conversationId: Value(_id),
          fromId: Value(_me),
          ciphertext: const Value(''),
          plaintext: Value(text),
          sentAt: Value(DateTime.now().millisecondsSinceEpoch),
          delivered: const Value(true),
          read: const Value(true),
          messageId: Value(const Uuid().v4()),
          isQueued: const Value(false),
        ));
        _jumpToLatest();
        return;
      }
      if (_isGroup) {
        final messageId = const Uuid().v4();
        final reached = await _relay.sendGroupText(groupId: _id, messageId: messageId, text: text);
        if (!reached) throw 'No one in the group could be reached';
        await database.messagesDao.insertMessage(MessagesCompanion(
          conversationId: Value(_id),
          fromId: Value(_me),
          ciphertext: const Value(''),
          plaintext: Value(text),
          sentAt: Value(DateTime.now().millisecondsSinceEpoch),
          delivered: const Value(false),
          read: const Value(true),
          messageId: Value(messageId),
          isQueued: const Value(false),
        ));
      } else {
        final peerKey = await _relay.getPublicKey(_id);
        final shared = await _crypto.deriveSharedSecret(IdentityService().keyPair, peerKey);
        final ciphertext = await _crypto.encrypt(text, shared);
        final messageId = await _relay.sendMessage(to: _id, ciphertext: ciphertext);
        await database.messagesDao.insertMessage(MessagesCompanion(
          conversationId: Value(_id),
          fromId: Value(_me),
          ciphertext: Value(ciphertext),
          plaintext: Value(text),
          sentAt: Value(DateTime.now().millisecondsSinceEpoch),
          delivered: const Value(false),
          read: const Value(true),
          messageId: Value(messageId),
          isQueued: const Value(false),
        ));
      }
      _jumpToLatest();
    } catch (e) {
      if (mounted) showToast(context, 'Could not send. ${e is String ? e : 'Try again.'}');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _setProgress(String label, double? v) {
    if (!mounted) return;
    setState(() {
      _progressLabel = label;
      _progressValue = v;
    });
  }

  void _clearProgress() {
    if (!mounted) return;
    setState(() {
      _sending = false;
      _progressLabel = null;
      _progressValue = null;
    });
  }

  Future<bool> _confirmLarge(String message) =>
      showConfirm(context, title: 'Large file', message: message, confirm: 'Send anyway');

  /// Press and hold on a payment that still says "confirming".
  Future<void> _checkPayment(Message m) async {
    Haptics.tap();
    showToast(context, 'Checking...');
    final result = await WalletService.instance.checkCard(m.messageId);
    if (!mounted) return;
    showToast(context, result, icon: result == 'Confirmed' ? CupertinoIcons.checkmark_alt : null);
  }

  Future<void> _payRequest(Message m, PayCard card) async {
    final svc = WalletService.instance;
    if (!svc.hasWallet) {
      showToast(context, 'Create a wallet in You > Money first');
      return;
    }
    if (card.real != svc.real) {
      showToast(context, 'This request is not for real money');
      return;
    }
    await pushPage(
      context,
      SendPage(
        coin: card.coin,
        address: card.address,
        amount: card.amount,
        lockAddress: true,
        lockAmount: true,
        peerId: _id,
        peerName: _name,
        requestId: m.messageId,
        note: card.note,
      ),
    );
  }

  void _showRequestQr(PayCard card) {
    final uri = card.coin == Coin.btc ? bitcoinUri(card.address, sats: card.amount) : ethereumUri(card.address, wei: card.amount, chainId: 1);
    showPayQr(
      context,
      title: 'Scan to pay',
      subtitle: '${coinNumber(card.coin, card.amount)} ${coinSymbol(card.coin)}',
      uri: uri,
      address: card.address,
    );
  }

  void _attach() {
    final money = !_isGroup && !_isSelf && WalletService.instance.chatShowsMoney(_id);
    FocusScope.of(context).unfocus();
    showPxSheet<void>(context, builder: (ctx) {
      final c = ctx.px;
      Widget tile(Object icon, String label, Color color, VoidCallback onTap) => SizedBox(
            width: 76,
            child: Pressable(
              onTap: () {
                Navigator.pop(ctx);
                onTap();
              },
              child: Column(children: [
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: icon is IconData ? Icon(icon, color: Colors.white, size: 28) : icon as Widget,
                ),
                const SizedBox(height: Space.s),
                Text(label, style: PxType.footnote.copyWith(color: c.label)),
              ]),
            ),
          );
      // Many options: they scroll sideways.
      final tiles = <Widget>[
        tile(CupertinoIcons.camera_fill, 'Camera', const Color(0xFF8E8E93), () => _pickPhoto(ImageSource.camera)),
        tile(CupertinoIcons.photo_fill_on_rectangle_fill, 'Photos', const Color(0xFF3D7BFF), () => _pickPhotos()),
        tile(CupertinoIcons.doc_fill, 'Document', const Color(0xFF5E5CE6), () => _pickFile()),
        tile(CupertinoIcons.videocam_fill, 'Video', const Color(0xFFAF52DE), () => _pickVideo()),
        // In my own notes, the games one person can play.
        tile(CupertinoIcons.game_controller_solid, 'Games', const Color(0xFF30D158), () => showGamePicker(context, _id, isGroup: _isGroup, solo: _isSelf)),
        if (!_groupLeft)
          tile(CupertinoIcons.chart_bar_alt_fill, 'Poll', const Color(0xFFFF9F0A), () async {
            if (await showPollComposer(context, _id) && mounted) _jumpToLatest();
          }),
        tile(CupertinoIcons.person_crop_square_fill, 'Contact', const Color(0xFFFF6482), () => _pickContact()),
        if (AppPrefs.instance.b('liveLocation') && !_groupLeft)
          tile(CupertinoIcons.location_fill, 'Location', const Color(0xFF34C759), () async {
            if (await openLocationPicker(context, _id, allowLive: !_isSelf) && mounted) _jumpToLatest();
          }),
        if (_isSelf && Notes.available) ...[
          tile(CupertinoIcons.bell_fill, 'Reminder', const Color(0xFFFF9500), _newReminder),
          tile(CupertinoIcons.checkmark_square_fill, 'Checklist', const Color(0xFF30B0C7), _newChecklist),
          tile(CupertinoIcons.phone_fill, 'Call me', const Color(0xFF34C759), () async {
            if (await showCallMeSheet(context) && mounted) _jumpToLatest();
          }),
        ],
        tile(CupertinoIcons.smiley_fill, 'Stickers', const Color(0xFFFF9500), () => showMediaPanel(context, onSend: _sendLibrary)),
        if (!_isGroup && !_isSelf)
          tile(CupertinoIcons.clock_fill, 'Schedule', const Color(0xFF32ADE6), () async {
            final had = _text.text;
            if (await showScheduleSheet(context, _id, _name, initialText: had) && mounted && _text.text == had) _text.clear();
          }),
        if (money) ...[
          tile(CupertinoIcons.arrow_up_circle_fill, 'Pay', const Color(0xFF30B455), () => startPay(context, _id, _name)),
          tile(CupertinoIcons.arrow_down_circle_fill, 'Request', const Color(0xFFF7931A), () => startRequest(context, _id, _name)),
        ],
        if (!_isSelf)
          tile(const PxMark(size: 24, text: 'PS'), 'PeerX Split', const Color(0xFF30B0C7), () => pushPage(context, SplitPage(conv: _id, isGroup: _isGroup, title: _name))),
        if (!_isSelf && !_groupLeft)
          tile(CupertinoIcons.play_rectangle_fill, 'Watch', const Color(0xFFFF3B30), () async {
            if (await startWatchTogether(context, _id) && mounted) _jumpToLatest();
          }),
      ];
      return SizedBox(
        height: 62 + Space.s + 20 + Space.l + Space.xxl,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xxl),
          itemCount: tiles.length,
          separatorBuilder: (_, __) => const SizedBox(width: Space.s),
          itemBuilder: (_, i) => tiles[i],
        ),
      );
    });
  }

  static const _maxBatch = 100;

  /// Several photos at once (up to 20): look through them, then send them all.
  /// They are shrunk side by side, and sent a few at a time, as one album.
  Future<void> _pickPhotos() async {
    try {
      List<XFile> picked;
      try {
        picked = await ImagePicker().pickMultiImage(limit: _maxBatch);
      } catch (_) {
        picked = await ImagePicker().pickMultiImage();
      }
      if (picked.length > _maxBatch) picked = picked.sublist(0, _maxBatch);
      if (picked.isEmpty || !mounted) return;
      final look = await Navigator.of(context).push<PhotoBatchResult>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => PhotoBatchPage(photos: picked, allowOnce: !_isSelf)));
      if (look == null || look.photos.isEmpty || !mounted) return;
      final (photos: chosen, :hd, :once) = look;
      if (once) {
        await _sendViewOnce(chosen);
        return;
      }
      if (chosen.length == 1) {
        await _prepareAndSend(chosen.first.path, chosen.first.name, original: hd);
        return;
      }
      await _sendAlbum(chosen, original: hd);
    } catch (_) {
      if (mounted) showToast(context, 'Could not use those photos');
    }
  }

  Future<void> _sendAlbum(List<XFile> files, {bool original = false}) async {
    final album = const Uuid().v4().substring(0, 18);
    final n = files.length;
    setState(() => _sending = true);
    try {
      // In batches (Settings > Photos and files): each batch is shrunk, then
      // sent, before the next one starts. Full-size originals are big, so
      // fewer of those go at once.
      final ap = AppPrefs.instance;
      final batch = original || ap.photoQuality == 3 ? ap.sendBatchHd : ap.sendBatch;
      var shrunk = 0, sent = 0;
      for (var i = 0; i < n; i += batch) {
        final end = (i + batch < n) ? i + batch : n;
        final prepared = await Future.wait([
          for (var k = i; k < end; k++)
            prepareAttachment(path: files[k].path, name: files[k].name, onProgress: (_, __) {}, confirmLarge: _confirmLarge, original: original).then((p) {
              shrunk++;
              _setProgress('Preparing $shrunk of $n', shrunk / n);
              return p;
            }),
        ]);
        await Future.wait([
          for (final p in prepared)
            _sendPrepared(p, album: album).then((_) {
              sent++;
              _setProgress('Sending $sent of $n', sent / n);
            }),
        ]);
      }
    } on AttachmentRefused catch (e) {
      if (e.message != 'Cancelled' && mounted) showToast(context, e.message);
    } catch (_) {
      if (mounted) showToast(context, 'Could not send all the photos');
    } finally {
      _clearProgress();
    }
  }

  /// Photos sent as view once: each its own, never an album.
  Future<void> _sendViewOnce(List<XFile> files) async {
    setState(() => _sending = true);
    try {
      for (var i = 0; i < files.length; i++) {
        _setProgress(files.length == 1 ? 'Preparing' : 'Preparing ${i + 1} of ${files.length}', i / files.length);
        final p = await prepareAttachment(path: files[i].path, name: files[i].name, onProgress: _setProgress, confirmLarge: _confirmLarge);
        await _sendPrepared(toViewOnce(p));
      }
    } on AttachmentRefused catch (e) {
      if (e.message != 'Cancelled' && mounted) showToast(context, e.message);
    } catch (_) {
      if (mounted) showToast(context, 'Could not send that');
    } finally {
      _clearProgress();
    }
  }

  /// A GIF, sticker or clip from the library, sent as it is.
  Future<void> _sendLibrary(File f, LibKind kind) async {
    try {
      final ext = MediaLibrary.extOf(f.path);
      final id = const Uuid().v4().substring(0, 8);
      final data = await f.readAsBytes();
      final a = switch (kind) {
        LibKind.gif => PreparedAttachment(kind: 'image', name: 'gif_$id.$ext', mime: mimeForExt(ext), data: data, wireData: data, compressed: false),
        LibKind.sticker => PreparedAttachment(kind: 'image', name: '$stickerPrefix$id.$ext', mime: mimeForExt(ext), data: data, wireData: data, compressed: false),
        LibKind.clip => PreparedAttachment(kind: 'video', name: '$clipPrefix$id.mp4', mime: 'video/mp4', data: data, wireData: data, compressed: false),
      };
      setState(() => _sending = true);
      await _sendPrepared(a);
    } on AttachmentRefused catch (e) {
      if (mounted) showToast(context, e.message);
    } catch (_) {
      if (mounted) showToast(context, 'Could not send that');
    } finally {
      _clearProgress();
    }
  }

  /// A video from the gallery, shrunk on the phone before sending.
  Future<void> _pickVideo() async {
    try {
      final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final once = await showVideoSendSheet(context, picked.path, allowOnce: !_isSelf);
      if (once == null || !mounted) return;
      setState(() => _sending = true);
      _setProgress('Compressing video', 0);
      final prepared = await prepareVideo(path: picked.path, name: picked.name, onProgress: _setProgress);
      await _sendPrepared(once ? toViewOnce(prepared) : prepared);
    } on AttachmentRefused catch (e) {
      if (e.message != 'Cancelled' && mounted) showToast(context, e.message);
    } catch (_) {
      if (mounted) showToast(context, 'Could not send that video');
    } finally {
      _clearProgress();
    }
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(source: source);
      if (picked == null || !mounted) return;
      final look = await Navigator.of(context).push<PhotoBatchResult>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => PhotoBatchPage(photos: [picked], allowOnce: !_isSelf)));
      if (look == null || look.photos.isEmpty || !mounted) return;
      if (look.once) {
        await _sendViewOnce([picked]);
        return;
      }
      await _prepareAndSend(picked.path, picked.name, original: look.hd);
    } catch (_) {
      if (mounted) showToast(context, 'Could not use that photo');
    }
  }

  Future<void> _pickFile() async {
    try {
      final r = await FilePicker.pickFiles(type: FileType.any);
      final f = r?.files.single;
      if (f == null || f.path == null) return;
      await _prepareAndSend(f.path!, f.name);
    } catch (_) {
      if (mounted) showToast(context, 'Could not use that file');
    }
  }

  /// One contact from the phone, sent as a .vcf file.
  Future<void> _pickContact() async {
    try {
      final f = await pickContactFile();
      if (f == null || !mounted) return;
      await _prepareAndSend(f.path, f.uri.pathSegments.last);
    } catch (_) {
      if (mounted) showToast(context, 'Could not read that contact');
    }
  }

  Future<void> _prepareAndSend(String path, String name, {bool original = false}) async {
    setState(() => _sending = true);
    _setProgress(compressingLabel, 0);
    try {
      final prepared = await prepareAttachment(path: path, name: name, onProgress: _setProgress, confirmLarge: _confirmLarge, original: original);
      await _sendPrepared(prepared);
    } on AttachmentRefused catch (e) {
      if (e.message != 'Cancelled' && mounted) showToast(context, e.message);
    } catch (_) {
      if (mounted) showToast(context, 'Could not send that');
    } finally {
      _clearProgress();
    }
  }

  Future<void> _sendPrepared(PreparedAttachment a, {String? album}) async {
    final transferId = const Uuid().v4();
    _setProgress('Sending', 0);
    final localPath = await saveAttachmentBytes(a.name, a.data);
    final audience = await _relay.audienceOf(_id);
    if (_isSelf) {
      await database.messagesDao.insertMessage(MessagesCompanion(
        conversationId: Value(_id),
        fromId: Value(_me),
        ciphertext: const Value(''),
        plaintext: Value(AttachmentInfo(kind: a.kind, name: a.name, mime: a.mime, size: a.data.length, path: localPath, durationMs: a.durationMs, album: album ?? '').toRef()),
        sentAt: Value(DateTime.now().millisecondsSinceEpoch),
        delivered: const Value(true),
        read: const Value(true),
        messageId: Value(transferId),
        isQueued: const Value(false),
      ));
      _jumpToLatest();
      return;
    }
    var sentToAny = false;
    var everyoneOnline = true;
    for (var i = 0; i < audience.peers.length; i++) {
      final r = await _relay.sendAttachment(
        peerId: audience.peers[i],
        transferId: transferId,
        kind: a.kind,
        name: a.name,
        mime: a.mime,
        wireData: a.wireData,
        compressed: a.compressed,
        originalSize: a.data.length,
        groupId: audience.isGroup ? _id : null,
        durationMs: a.durationMs,
        album: album,
        onProgress: (v) => _setProgress('Sending', (i + v) / audience.peers.length),
      );
      if (r.ok) sentToAny = true;
      if (!r.delivered) everyoneOnline = false;
    }
    if (!sentToAny) {
      try {
        await File(localPath).delete();
      } catch (_) {}
      throw const AttachmentRefused('Connection lost. Try sending again.');
    }
    final delivered = everyoneOnline;
    await database.messagesDao.insertMessage(MessagesCompanion(
      conversationId: Value(_id),
      fromId: Value(_me),
      ciphertext: const Value(''),
      plaintext: Value(AttachmentInfo(
        kind: a.kind,
        name: a.name,
        mime: a.mime,
        size: a.data.length,
        path: localPath,
        durationMs: a.durationMs,
        album: album ?? '',
      ).toRef()),
      sentAt: Value(DateTime.now().millisecondsSinceEpoch),
      delivered: Value(delivered),
      read: const Value(true),
      messageId: Value(transferId),
      // The relay took every piece, so it is sent. Only 'delivered' depends on
      // whether they were online.
      isQueued: const Value(false),
    ));
    _jumpToLatest();
  }

  // ── Locations ────────────────────────────────────────────────────────────

  void _pollMenu(Message m, Poll poll) {
    final mine = m.fromId == _me;
    final ended = Polls.store.stateOf(m.messageId).ended;
    showActions(context, title: poll.question, actions: [
      if (mine && !ended)
        PxAction('End poll', () async {
          final ok = await showConfirm(context, title: 'End this poll?', message: 'Nobody can vote after this.', confirm: 'End');
          if (ok) await Polls.end(_id, m);
        }, icon: CupertinoIcons.stop_circle),
      PxAction(_isSelf ? 'Delete' : 'Delete for me', () async {
        final ok = await showConfirm(context, title: _isSelf ? 'Delete poll?' : 'Delete for you?', message: 'It is removed from this phone only.', confirm: 'Delete', destructive: true);
        if (ok) await database.messagesDao.deleteMessage(m.messageId);
      }, icon: CupertinoIcons.trash, destructive: true),
      if (mine && !_isSelf)
        PxAction('Delete for everyone', () async {
          final ok = await showConfirm(context, title: 'Delete for everyone?', message: 'It is removed for everyone in this chat.', confirm: 'Delete', destructive: true);
          if (ok) await _relay.deleteForEveryone(conversationId: _id, messageId: m.messageId);
        }, icon: CupertinoIcons.trash_circle, destructive: true),
    ]);
  }

  void _locationMenu(Message m, LocationCard loc) {
    final mine = m.fromId == _me;
    final live = LiveLocation.instance;
    final sharing = loc.live && mine && live.isMine(m.messageId) && live.isActive(m.messageId, loc);
    final pos = live.positionOf(m.messageId, loc);
    showActions(context, actions: [
      if (sharing) PxAction('Stop sharing', () => live.stop(m.messageId), icon: CupertinoIcons.stop_circle, destructive: true),
      PxAction('Open in Maps', () => openInMaps(pos.lat, pos.lon, loc.name), icon: CupertinoIcons.map),
      if (!_groupLeft) PxAction('Reply', () => _startReply(m), icon: CupertinoIcons.arrowshape_turn_up_left),
      PxAction('Copy address', () {
        Clipboard.setData(ClipboardData(text: [if (loc.name.isNotEmpty) loc.name, if (loc.address.isNotEmpty) loc.address, '${pos.lat.toStringAsFixed(6)}, ${pos.lon.toStringAsFixed(6)}'].join('\n')));
        showToast(context, 'Copied', icon: CupertinoIcons.checkmark_alt);
      }, icon: CupertinoIcons.doc_on_doc),
      PxAction(_isSelf ? 'Delete' : 'Delete for me', () async {
        final ok = await showConfirm(context, title: _isSelf ? 'Delete message?' : 'Delete for you?', message: 'It is removed from this phone only.', confirm: 'Delete', destructive: true);
        if (!ok) return;
        if (sharing) await live.stop(m.messageId);
        await database.messagesDao.deleteMessage(m.messageId);
      }, icon: CupertinoIcons.trash, destructive: true),
      if (mine && !_isSelf)
        PxAction('Delete for everyone', () async {
          final ok = await showConfirm(context, title: 'Delete for everyone?', message: 'It is removed for everyone in this chat.', confirm: 'Delete', destructive: true);
          if (!ok) return;
          if (sharing) await live.stop(m.messageId);
          await _relay.deleteForEveryone(conversationId: _id, messageId: m.messageId);
        }, icon: CupertinoIcons.trash_circle, destructive: true),
    ]);
  }

  // ── Reminders and checklists (my own chat) ──────────────────────────────

  /// What's typed becomes the reminder's words.
  Future<void> _newReminder() async {
    FocusScope.of(context).unfocus();
    final had = _text.text;
    final saved = await showReminderSheet(context, initialText: had.trim());
    if (saved && mounted) {
      if (_text.text == had) _text.clear();
      _jumpToLatest();
    }
  }

  /// What's typed becomes the checklist's title.
  Future<void> _newChecklist() async {
    FocusScope.of(context).unfocus();
    final had = _text.text;
    final saved = await openChecklist(context, initialTitle: had.trim());
    if (saved && mounted) {
      if (_text.text == had) _text.clear();
      _jumpToLatest();
    }
  }

  // ── Voice ────────────────────────────────────────────────────────────────

  Future<bool> _startRecording() async {
    if (_sending) return false;
    FocusScope.of(context).unfocus();
    if (!await _voice.start()) {
      if (mounted) showToast(context, 'Allow the microphone to record');
      return false;
    }
    setState(() {
      _recording = true;
      _recElapsed = Duration.zero;
    });
    _recTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      setState(() => _recElapsed = _voice.elapsed);
      if (_voice.elapsed >= VoiceRecorder.maxDuration) _finishRecording();
    });
    return true;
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
      showToast(context, 'Hold a little longer to record');
      try {
        await File(r.path).delete();
      } catch (_) {}
      return;
    }
    setState(() => _sending = true);
    try {
      final bytes = await File(r.path).readAsBytes();
      await _sendPrepared(PreparedAttachment(
        kind: 'audio',
        name: 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a',
        mime: 'audio/mp4',
        data: bytes,
        wireData: bytes,
        compressed: false,
        durationMs: r.durationMs,
      ));
    } on AttachmentRefused catch (e) {
      if (mounted) showToast(context, e.message);
    } catch (_) {
      if (mounted) showToast(context, 'Could not send that');
    } finally {
      try {
        await File(r.path).delete();
      } catch (_) {}
      _clearProgress();
    }
  }

  // ── Message actions ──────────────────────────────────────────────────────

  String? _myReaction(String messageId) {
    for (final r in _reactions[messageId] ?? const <Reaction>[]) {
      if (r.reactorId == _me) return r.emoji;
    }
    return null;
  }

  void _react(Message m, String emoji) {
    Haptics.send();
    _relay.reactTo(conversationId: _id, messageId: m.messageId, emoji: emoji);
  }

  void _quickReact(Message m) => _react(m, _prefs?.quickEmoji ?? '❤️');

  void _moreReactions(Message m) {
    final c = context.px;
    showPxSheet<void>(context, builder: (ctx) => SizedBox(
      height: 380,
      child: EmojiPicker(
        onEmojiSelected: (_, e) {
          Navigator.pop(ctx);
          _react(m, e.emoji);
        },
        config: Config(
          height: 380,
          emojiViewConfig: EmojiViewConfig(backgroundColor: c.isDark ? c.cell : c.groupedBackground, columns: 8, emojiSizeMax: 30),
          categoryViewConfig: CategoryViewConfig(
            backgroundColor: c.isDark ? c.cell : c.groupedBackground,
            indicatorColor: c.accent,
            iconColor: c.tertiaryLabel,
            iconColorSelected: c.accent,
          ),
          bottomActionBarConfig: const BottomActionBarConfig(enabled: false),
          searchViewConfig: SearchViewConfig(backgroundColor: c.isDark ? c.cell : c.groupedBackground),
        ),
      ),
    ));
  }

  void _showReactors(Message m) {
    final list = _reactions[m.messageId] ?? const <Reaction>[];
    if (list.isEmpty) return;
    showPxSheet<void>(context, builder: (ctx) {
      final c = ctx.px;
      return Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.xxl),
        child: Column(children: [
          Text('Reactions', style: PxType.headline.copyWith(color: c.label)),
          const SizedBox(height: Space.m),
          for (final r in list)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.s),
              child: Row(children: [
                PxAvatar(id: r.reactorId, name: People.instance.nameOf(r.reactorId), size: 36),
                const SizedBox(width: Space.m),
                Expanded(child: Text(People.instance.nameOf(r.reactorId), style: PxType.body.copyWith(color: c.label))),
                Text(r.emoji, style: const TextStyle(fontSize: 24)),
              ]),
            ),
        ]),
      );
    });
  }

  /// Words and finished files can be forwarded; cards, calls and notes cannot.
  bool _canForward(Message m, AttachmentInfo? att) {
    final t = m.plaintext;
    if (t == null || isDeleted(t)) return false;
    if (att != null) return !att.pending && att.path.isNotEmpty && !isStickerName(att.name) && !att.name.startsWith('once_');
    if (t.isEmpty || t.startsWith('[')) return false;
    // A marker character first means a card or a note, not words.
    return t.codeUnitAt(0) >= 32 || t.startsWith('\u0005');
  }

  /// Picks the chats and sends a copy to each: the same "Send to" screen as
  /// sharing from another app.
  void _forward(Message m, AttachmentInfo? att) {
    final share = att != null
        ? IncomingShare('fwd-${m.messageId}', '', [SharedItem(att.path, att.name, att.mime, att.size, false)])
        : IncomingShare('fwd-${m.messageId}', messageBody(m.plaintext), const []);
    Navigator.of(context).push(ShareSheetRoute(share));
  }

  void _openMenu(Message m, GlobalKey key, {List<AttachmentInfo>? album}) {
    final att = AttachmentInfo.fromRef(m.plaintext);
    final deleted = isDeleted(m.plaintext);
    final mine = m.fromId == _me;
    final marks = MessageMarks();
    final pinned = marks.isPinned(_id, m.messageId);
    final starred = marks.isStarred(m.messageId);
    final isText = att == null && !deleted && m.plaintext != null;
    final actions = <MenuAction>[
      if (!deleted && !_groupLeft)
        MenuAction('Reply', CupertinoIcons.arrowshape_turn_up_left, () => _startReply(m)),
      if (isText)
        MenuAction('Copy', CupertinoIcons.doc_on_doc, () {
          Clipboard.setData(ClipboardData(text: messageBody(m.plaintext)));
          showToast(context, 'Copied', icon: CupertinoIcons.checkmark_alt);
        }),
      if (_canForward(m, att))
        MenuAction('Forward', CupertinoIcons.arrowshape_turn_up_right, () => _forward(m, att)),
      if (isText && mine && !m.plaintext!.startsWith('['))
        MenuAction('Edit', CupertinoIcons.pencil, () => _startEdit(m)),
      if (!deleted)
        MenuAction(pinned ? 'Unpin' : 'Pin', pinned ? CupertinoIcons.pin_slash : CupertinoIcons.pin, () => marks.togglePin(_id, m.messageId)),
      if (!deleted)
        MenuAction(starred ? 'Unstar' : 'Star', starred ? CupertinoIcons.star_slash : CupertinoIcons.star, () => marks.toggleStar(_id, m.messageId)),
      if (att != null && !att.pending && !deleted && !isOnceName(att.name))
        MenuAction(att.kind == 'image' ? 'Save to Photos' : 'Save', CupertinoIcons.square_arrow_down, () async {
          try {
            showToast(context, await saveAttachmentToDevice(att), icon: CupertinoIcons.checkmark_alt);
          } catch (_) {
            showToast(context, 'Could not save');
          }
        }),
      if (album != null && album.length > 1 && !deleted)
        MenuAction('Save all ${album.length} to Photos', CupertinoIcons.square_arrow_down_on_square, () async {
          var saved = 0;
          for (final a in album) {
            try {
              await saveAttachmentToDevice(a);
              saved++;
            } catch (_) {}
          }
          if (mounted) showToast(context, saved == album.length ? 'Saved all ${album.length} to Photos' : 'Saved $saved of ${album.length}', icon: CupertinoIcons.checkmark_alt);
        }),
      if (att != null && !att.pending && !deleted && !isOnceName(att.name) && AppPrefs.instance.b('cloudBeta') && CloudStore.instance.loggedIn)
        MenuAction('Save to Cloud', CupertinoIcons.cloud_upload, () async {
          final err = await CloudStore.instance.upload(att.path, name: att.name, mime: att.mime);
          if (mounted) showToast(context, err ?? 'Saving to PeerX Cloud', icon: err == null ? CupertinoIcons.cloud_upload : CupertinoIcons.exclamationmark_circle);
        }),
      if (att != null && !att.pending && !deleted && !isOnceName(att.name) && (att.kind == 'image' || (att.kind == 'video' && isClipName(att.name))))
        MenuAction(isStickerName(att.name) ? 'Save sticker' : (att.kind == 'video' ? 'Save clip' : (att.mime == 'image/gif' ? 'Save GIF' : 'Save as sticker')), CupertinoIcons.smiley, () async {
          try {
            final kind = att.kind == 'video' ? LibKind.clip : (isStickerName(att.name) || att.mime != 'image/gif' ? LibKind.sticker : LibKind.gif);
            await MediaLibrary.instance.add(kind, await File(att.path).readAsBytes(), MediaLibrary.extOf(att.path));
            if (mounted) showToast(context, 'Saved to ${kind.label}', icon: CupertinoIcons.checkmark_alt);
          } catch (_) {
            if (mounted) showToast(context, 'Could not save');
          }
        }),
      MenuAction(_isSelf ? 'Delete' : 'Delete for me', CupertinoIcons.trash, () async {
        final ok = await showConfirm(context, title: _isSelf ? 'Delete message?' : 'Delete for you?', message: 'It is removed from this phone only.', confirm: 'Delete', destructive: true);
        if (ok) database.messagesDao.deleteMessage(m.messageId);
      }, destructive: true),
      // Never in the chat with myself: there is nobody else to delete it for.
      if (mine && !deleted && !_isSelf)
        MenuAction('Delete for everyone', CupertinoIcons.trash_circle, () async {
          final ok = await showConfirm(context, title: 'Delete for everyone?', message: 'It is removed for everyone in this chat.', confirm: 'Delete', destructive: true);
          if (ok) _relay.deleteForEveryone(conversationId: _id, messageId: m.messageId);
        }, destructive: true),
    ];
    showMessageMenu(
      context,
      anchor: key,
      messageId: m.messageId,
      mine: mine,
      myReaction: _myReaction(m.messageId),
      onReact: deleted ? null : (e) => _react(m, e),
      onMoreReactions: deleted ? null : () => _moreReactions(m),
      actions: actions,
    );
  }

  void _startReply(Message m) {
    Haptics.tick();
    setState(() {
      _replyTo = m;
      _editing = null;
    });
    _focus.requestFocus();
  }

  void _startEdit(Message m) {
    setState(() {
      _editing = m;
      _replyTo = null;
      _text.text = messageBody(m.plaintext);
      _text.selection = TextSelection.collapsed(offset: _text.text.length);
    });
    _focus.requestFocus();
  }

  bool get _groupLeft => _isGroup && _group != null && _group!.status != 'active';

  // ── Search ───────────────────────────────────────────────────────────────

  Future<void> _runSearch(String q) async {
    final needle = q.trim().toLowerCase();
    if (needle.isEmpty) {
      setState(() {
        _hits = const [];
        _hitPos = -1;
      });
      return;
    }
    final all = await database.messagesDao.recentForBrowsing(_id, limit: 100000);
    final found = all.where((m) {
      final att = AttachmentInfo.fromRef(m.plaintext);
      final t = att != null ? att.name : (isDeleted(m.plaintext) ? '' : messageBody(m.plaintext));
      return t.toLowerCase().contains(needle);
    }).toList();
    if (!mounted) return;
    setState(() {
      _hits = found;
      _hitPos = found.isEmpty ? -1 : found.length - 1;
    });
    if (found.isNotEmpty) _goTo(found.last.messageId);
  }

  void _stepHit(int d) {
    if (_hits.isEmpty) return;
    Haptics.tick();
    setState(() => _hitPos = (_hitPos + d).clamp(0, _hits.length - 1));
    _goTo(_hits[_hitPos].messageId);
  }

  // ── Calls and info ──────────────────────────────────────────────────────

  Future<void> _call({bool video = false}) async {
    final err = await CallService().startCall(_id, video: video);
    if (err != null && mounted) showToast(context, err);
  }

  void _openInfo() {
    if (_isSelf) {
      pushPage(context, SelfInfoPage(onSearch: () => setState(() => _searching = true)));
      return;
    }
    if (_isGroup) {
      pushPage(context, GroupInfoPage(groupId: _id, onSearch: () => setState(() => _searching = true)));
    } else {
      pushPage(context, ContactInfoPage(contactId: _id, onSearch: () => setState(() => _searching = true)));
    }
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final wallpaper = _prefs?.wallpaper ?? AppPrefs.instance.defaultWallpaper;
    final onWallpaper = wallpaper != null;
    final ap = AppPrefs.instance;
    final mineColor = _prefs?.bubbleColor != null ? Color(_prefs!.bubbleColor!) : (ap.sentColor != null ? Color(ap.sentColor!) : c.sent);
    final theirs = ap.receivedColor != null ? Color(ap.receivedColor!) : c.received;
    final colors = BubbleColors(
      mineColor,
      ap.sentTextColor != null ? Color(ap.sentTextColor!) : PxColors.onColor(mineColor),
      theirs,
      ap.receivedTextColor != null ? Color(ap.receivedTextColor!) : PxColors.onColor(theirs),
    );

    // Space under the newest message. Left as it always was, except on an
    // Android phone with the three navigation buttons while the text box sits
    // at the bottom: there the text box is taller than usual (it clears the
    // buttons) and the newest message would end up behind it, so it gets room
    // measured from the text box itself. "Space above the text box" moves
    // either from where it starts.
    final shift = ap.d('composerGap') - 8;
    final keyboardClosed = MediaQuery.of(context).viewInsets.bottom < 1;
    // Also when the text box is measured to reach above where the newest
    // message would end: that is the 3-button case, found by the numbers
    // instead of by asking the phone which kind of navigation it has.
    final reachesUp = _bottomInset > _topInset + Space.s + shift;
    final threeButtons = Platform.isAndroid && keyboardClosed && (ap.hasNavGap || ap.threeButtonNav(context) || reachesUp);
    final inset = _bottomInset;
    final underNewest = threeButtons ? _bottomInset + ap.composerNavGap + shift : _topInset + Space.s + shift;
    final contentParts = <Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusScope.of(context).unfocus(),
              child: StreamBuilder<List<Message>>(
                stream: _messages,
                builder: (context, snap) {
                  final raw = snap.data ?? _shown;
                  final list = raw;
                  _shown = list;
                  // While a view-once photo or video is still unopened here,
                  // the chat cannot be captured either.
                  final once = list.any((m) {
                    final a = AttachmentInfo.fromRef(m.plaintext);
                    return a != null && isOnceName(a.name);
                  });
                  if (once != _onceShown) {
                    _onceShown = once;
                    WidgetsBinding.instance.addPostFrameCallback((_) => AppLock.instance.secureScreen(once, key: 'once-chat'));
                  }
                  if (_unreadAnchor == null && _unreadAtOpen > 0 && list.length >= _unreadAtOpen) {
                    _unreadAnchor = list[_unreadAtOpen - 1].messageId;
                  }
                  if (snap.hasData && list.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return ListenableBuilder(
                    // Only this chat's typing state, not everyone's presence.
                    listenable: Listenable.merge([MessageMarks(), _typingHere, People.instance, AppPrefs.instance]),
                    builder: (context, _) {
                      final typing = !_isGroup && AppPrefs.instance.typingDots && Presence.instance.isTyping(_id);
                      return ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                      // A reversed list: the first value is the top, the last is the bottom.
                      padding: EdgeInsets.fromLTRB(Space.s, _bottomInset + Space.s, Space.s, underNewest),
                      itemCount: list.length + (typing ? 1 : 0),
                      itemBuilder: (context, i) {
                        if (typing) {
                          if (i == 0) return TypingBubble(color: colors.theirs, dot: colors.onTheirs);
                          i -= 1;
                        }
                        return _item(list, i, colors, onWallpaper);
                      },
                    );
                    },
                  );
                },
              ),
            ),
          ),
          if (_refreshing)
            Positioned(
              left: 0,
              right: 0,
              bottom: inset + Space.s,
              child: const Center(child: CupertinoActivityIndicator()),
            ),
          if (AppPrefs.instance.b('jumpButton')) Positioned(
            right: Space.l,
            bottom: inset + Space.m,
            child: _JumpButton(show: _showJump, count: _newWhileAway, onTap: _jumpToLatest),
          ),
    ];

    return Scaffold(
      backgroundColor: c.background,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          Positioned.fill(child: WallpaperView(spec: wallpaper)),
          ...contentParts,
          Positioned(left: 0, right: 0, bottom: 0, child: _SizeReporter(onSize: (s) => _setInset(bottom: s.height), child: _bottom(c))),
          Positioned(left: 0, right: 0, top: 0, child: _SizeReporter(onSize: (s) => _setInset(top: s.height), child: _topBar(c))),
        ],
      ),
    );
  }

  void _setInset({double? top, double? bottom}) {
    if ((top == null || top == _topInset) && (bottom == null || bottom == _bottomInset)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        if (top != null) _topInset = top;
        if (bottom != null) _bottomInset = bottom;
      });
    });
  }

  Widget _item(List<Message> list, int i, BubbleColors colors, bool onWallpaper) {
    final m = list[i];
    final newer = i > 0 ? list[i - 1] : null;
    final older = i + 1 < list.length ? list[i + 1] : null;
    final newDay = older == null || !_sameDay(older.sentAt, m.sentAt);
    Widget child;

    final erase = parseErase(m.plaintext);
    final event = parseGroupEvent(m.plaintext);
    final call = parseCallLog(m.plaintext);
    final pay = parsePay(m.plaintext);
    final pp = parsePp(m.plaintext);
    final pzn = parsePzNudge(m.plaintext);
    final pzr = parsePzRequest(m.plaintext);
    final game = GameCard.parse(m.plaintext);
    final shared = GameResult.parse(m.plaintext);
    final quiz = FriendQuiz.parse(m.plaintext);
    final note = _isSelf ? Note.parse(m.plaintext) : null;
    final loc = LocationCard.parse(m.plaintext);
    final cloudInvite = CloudInvite.parse(m.plaintext);
    final folderInvite = FolderInvite.parse(m.plaintext);
    final poll = Poll.parse(m.plaintext);
    final watchCard = WatchCard.parse(m.plaintext);
    if (watchCard != null) {
      child = WatchCardView(
        message: m,
        card: watchCard,
        mine: m.fromId == _me,
        senderName: _isGroup && m.fromId != _me ? People.instance.nameOf(m.fromId) : null,
      );
    } else if (poll != null) {
      child = PollCardView(
        message: m,
        poll: poll,
        chat: _id,
        mine: m.fromId == _me,
        senderName: _isGroup && m.fromId != _me ? People.instance.nameOf(m.fromId) : null,
        cardKey: _keyFor(m.messageId),
        onLongPress: (_) => _pollMenu(m, poll),
      );
    } else if (cloudInvite != null) {
      child = CloudInviteCard(invite: cloudInvite, mine: m.fromId == _me, from: m.fromId, messageId: m.messageId);
    } else if (folderInvite != null) {
      child = FolderInviteCard(invite: folderInvite, mine: m.fromId == _me, from: m.fromId, messageId: m.messageId);
    } else if (loc != null) {
      child = LocationCardView(
        message: m,
        card: loc,
        mine: m.fromId == _me,
        senderName: _isGroup && m.fromId != _me ? People.instance.nameOf(m.fromId) : null,
        cardKey: _keyFor(m.messageId),
        onOpen: () => pushPage(context, LocationMapPage(chat: _id, message: m, card: loc)),
        onLongPress: (_) => _locationMenu(m, loc),
      );
    } else if (note != null) {
      child = NoteCard(message: m, note: note, cardKey: _keyFor(m.messageId), onLongPress: (_) => showActions(context, title: note.title.isEmpty ? null : note.title, actions: noteActions(context, m, note)));
    } else if (event != null) {
      child = EventLine(event.text, onWallpaper: onWallpaper);
    } else if (pzn != null) {
      child = PzNudgeCard(name: pzn, mine: m.fromId == _me, from: pzCardId(m.plaintext), peer: m.fromId == _me ? _id : m.fromId);
    } else if (pzr != null) {
      child = PzRequestCard(id: pzr.id, username: pzr.username, peer: m.fromId == _me ? _id : m.fromId, mine: m.fromId == _me);
    } else if (game != null) {
      child = Align(alignment: m.fromId == _me ? Alignment.centerRight : Alignment.centerLeft, child: GameCardView(card: game, chat: _id, from: m.fromId, older: list.take(i).any((x) => GameCard.parse(x.plaintext) != null), onClear: () => _clearGameCard(m)));
    } else if (quiz != null) {
      child = Align(alignment: m.fromId == _me ? Alignment.centerRight : Alignment.centerLeft, child: QuizCardView(quiz: quiz, chat: _id, mine: m.fromId == _me, onClear: () => _clearGameCard(m)));
    } else if (shared != null) {
      child = Align(
        alignment: m.fromId == _me ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(onDoubleTap: () => _clearGameCard(m), child: GameResultView(result: shared)),
      );
    } else if (pp != null) {
      child = PpCardView(
        card: pp,
        mine: m.fromId == _me,
        peerName: _name,
        // PeerX Pay is gone: old cards stay as history, without buttons.
      );
    } else if (pay != null) {
      child = PayCardView(
        card: pay,
        mine: m.fromId == _me,
        peerName: _name,
        onPay: () => _payRequest(m, pay),
        onDecline: () => WalletService.instance.declineRequest(_id, m.messageId),
        onQr: () => _showRequestQr(pay),
        onCheck: () => _checkPayment(m),
      );
    } else if (call != null) {
      child = CallLine(log: call, ms: m.sentAt, onCallBack: _isGroup ? null : () => _call());
    } else if (erase != null) {
      child = EraseCard(
        state: erase,
        mine: m.fromId == _me,
        peerName: _name,
        onAnswer: _isGroup ? null : (accept) => _relay.answerEraseRequest(_id, m.messageId, accept),
      );
    } else {
      bool sys(Message? x) => x == null || x.fromId == 'system' || parseCallLog(x.plaintext) != null || parseErase(x.plaintext) != null || parsePay(x.plaintext) != null || parsePp(x.plaintext) != null || parsePzNudge(x.plaintext) != null || parsePzRequest(x.plaintext) != null || GameCard.parse(x.plaintext) != null || GameResult.parse(x.plaintext) != null || FriendQuiz.parse(x.plaintext) != null || Note.parse(x.plaintext) != null || LocationCard.parse(x.plaintext) != null || CloudInvite.parse(x.plaintext) != null || FolderInvite.parse(x.plaintext) != null || Poll.parse(x.plaintext) != null || WatchCard.parse(x.plaintext) != null;
      bool sameRun(Message? x) => x != null && !sys(x) && x.fromId == m.fromId && (x.sentAt - m.sentAt).abs() < 3 * 60 * 1000 && _sameDay(x.sentAt, m.sentAt);
      final tail = !sameRun(newer);
      final first = !sameRun(older) || newDay;
      final mine = m.fromId == _me;
      final key = _keyFor(m.messageId);
      final reactions = _reactions[m.messageId] ?? const <Reaction>[];
      final senderName = _isGroup && !mine && AppPrefs.instance.showSenderNames ? People.instance.nameOf(m.fromId) : null;

      // Photos sent together form one album: only the first shows, with how
      // many more there are. Tapping opens all of them.
      List<AttachmentInfo>? album;
      var albumIndex = 0;
      var albumMore = 0;
      final att0 = AttachmentInfo.fromRef(m.plaintext);
      if (att0 != null && att0.album.isNotEmpty) {
        bool sameAlbum(Message x) {
          final a = AttachmentInfo.fromRef(x.plaintext);
          return a != null && a.album == att0.album && x.fromId == m.fromId;
        }
        var lo = i, hi = i;
        while (lo + 1 < list.length && sameAlbum(list[lo + 1])) {
          lo++;
        }
        while (hi - 1 >= 0 && sameAlbum(list[hi - 1])) {
          hi--;
        }
        if (lo != hi) {
          if (i != lo) return const SizedBox.shrink(); // the others sit behind the first
          final run = [for (var k = lo; k >= hi; k--) list[k]];
          album = [for (final x in run) AttachmentInfo.fromRef(x.plaintext)!].where((a) => !a.pending && a.kind == 'image' && !isOnceName(a.name)).toList();
          albumMore = run.length - 1;
        }
      }
      final mine0 = AttachmentInfo.fromRef(m.plaintext);
      if (album == null && mine0 != null && mine0.kind == 'image' && !mine0.pending && !isOnceName(mine0.name)) {
        bool sameBatch(Message x, Message y) {
          final a = AttachmentInfo.fromRef(x.plaintext);
          return a != null && a.kind == 'image' && !isOnceName(a.name) && !a.pending && x.fromId == y.fromId && (x.sentAt - y.sentAt).abs() < 2 * 60 * 1000;
        }
        var lo = i, hi = i;
        while (lo + 1 < list.length && sameBatch(list[lo + 1], list[lo])) {
          lo++;
        }
        while (hi - 1 >= 0 && sameBatch(list[hi - 1], list[hi])) {
          hi--;
        }
        if (lo != hi) {
          // The list runs newest first; the album reads oldest first.
          final run = [for (var k = lo; k >= hi; k--) list[k]];
          album = [for (final x in run) AttachmentInfo.fromRef(x.plaintext)!];
          albumIndex = run.indexWhere((x) => x.messageId == m.messageId);
        }
      }

      child = MessageBubble(
        key: ValueKey('b-${m.messageId}'),
        message: m,
        mine: mine,
        tail: tail,
        first: first,
        album: album,
        albumIndex: albumIndex,
        albumMore: albumMore,
        senderName: senderName,
        senderColor: senderName == null || !AppPrefs.instance.b('colourNames') ? null : People.instance.colorOf(m.fromId),
        showAvatar: _isGroup && !mine && tail && AppPrefs.instance.groupAvatars,
        reactions: reactions,
        colors: colors,
        highlighted: _highlight == m.messageId || (_searching && _hitPos >= 0 && _hits[_hitPos].messageId == m.messageId),
        peerName: _name,
        bubbleKey: key,
        onLongPress: (k) => _openMenu(m, k, album: albumMore > 0 ? album : null),
        onDoubleTap: () {
          switch (AppPrefs.instance.i('doubleTap')) {
            case 0:
              _quickReact(m);
            case 1:
              if (!_groupLeft) _startReply(m);
            default:
              break;
          }
        },
        onSwipeReply: _groupLeft || isDeleted(m.plaintext) ? null : () => _startReply(m),
        onQuoteTap: _goTo,
        onReactionsTap: () => _showReactors(m),
      );
      // "Delivered" / "Read" under your newest message, like Messages.
      if (mine && i == _newestMineIndex(list) && !_isGroup && AppPrefs.instance.showStatusLabel) {
        child = Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          child,
          Padding(
            padding: const EdgeInsets.only(right: Space.m, top: 2, bottom: Space.xs),
            child: Text(
              m.isQueued ? 'Waiting to send' : (m.seenAt != null ? 'Read' : (m.delivered ? 'Delivered' : 'Sent')),
              style: PxType.caption2.copyWith(color: onWallpaper ? Colors.white70 : context.px.secondaryLabel, fontWeight: FontWeight.w600),
            ),
          ),
        ]);
      }
    }

    return KeyedSubtree(
      key: ValueKey('i-${m.messageId}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (newDay && AppPrefs.instance.showDayLabels) DayChip(ms: m.sentAt, onWallpaper: onWallpaper),
          if (_unreadAnchor == m.messageId && AppPrefs.instance.b('unreadDivider')) const UnreadDivider(),
          KeyedSubtree(key: _keyFor('row-${m.messageId}'), child: child),
        ],
      ),
    );
  }

  int _newestMineIndex(List<Message> list) {
    for (var i = 0; i < list.length; i++) {
      final m = list[i];
      if (m.fromId == _me && parseCallLog(m.plaintext) == null) return i;
      if (m.fromId != _me && m.fromId != 'system') return -1;
    }
    return -1;
  }

  bool _sameDay(int a, int b) {
    final x = DateTime.fromMillisecondsSinceEpoch(a), y = DateTime.fromMillisecondsSinceEpoch(b);
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  Widget _topBar(PxColors c) {
    final top = MediaQuery.of(context).padding.top;
    if (_searching) {
      return GlassSurface(
        border: false,
        child: Container(
          padding: EdgeInsets.fromLTRB(Space.s, top + Space.xs, Space.s, Space.s),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.separator.withOpacity(0.5), width: 0.5))),
          child: Row(children: [
            Expanded(
              child: CupertinoSearchTextField(
                controller: _searchCtrl,
                autofocus: true,
                onChanged: _runSearch,
                backgroundColor: c.fill,
                style: PxType.body.copyWith(color: c.label),
              ),
            ),
            const SizedBox(width: Space.xs),
            Text(_hits.isEmpty ? '' : '${_hitPos + 1}/${_hits.length}', style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            PxIconButton(CupertinoIcons.chevron_up, size: 20, onPressed: _hits.isEmpty ? null : () => _stepHit(-1)),
            PxIconButton(CupertinoIcons.chevron_down, size: 20, onPressed: _hits.isEmpty ? null : () => _stepHit(1)),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: Space.s),
              onPressed: () => setState(() {
                _searching = false;
                _hits = const [];
                _hitPos = -1;
                _searchCtrl.clear();
              }),
              child: Text('Done', style: PxType.body.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassSurface(
          border: false,
          child: Container(
            padding: EdgeInsets.fromLTRB(0, top, Space.xs, Space.xs),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.separator.withOpacity(0.5), width: 0.5))),
            child: SizedBox(
              height: 52,
              child: Row(
                children: [
                  CupertinoButton(
                    padding: const EdgeInsets.only(left: Space.xs, right: Space.xs),
                    onPressed: () => Navigator.maybePop(context),
                    child: Icon(CupertinoIcons.chevron_back, color: c.accent, size: 28),
                  ),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _openInfo,
                      child: Row(children: [
                        if (AppPrefs.instance.headerAvatar) ListenableBuilder(
                          listenable: Presence.instance,
                          builder: (context, _) => Hero(
                            tag: 'avatar-$_id',
                            child: PxAvatar(id: _id, name: _name, size: 38, group: _isGroup, online: !_isGroup && Presence.instance.isOnline(_id)),
                          ),
                        ),
                        if (AppPrefs.instance.headerAvatar) const SizedBox(width: Space.s + 2),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(children: [
                                Flexible(child: Text(shortName(_name), maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.headline.copyWith(color: c.label, fontSize: AppPrefs.instance.d('headerNameSize')))),
                                if (_verified && AppPrefs.instance.b('showVerifiedBadge')) ...[const SizedBox(width: 4), Icon(CupertinoIcons.checkmark_seal_fill, size: 15, color: c.accent)],
                                if (ChatActions.isMuted(_id) && AppPrefs.instance.b('showMuteHeader')) ...[const SizedBox(width: 4), Icon(CupertinoIcons.bell_slash_fill, size: 13, color: c.tertiaryLabel)],
                              ]),
                              if (AppPrefs.instance.headerStatus && !_isSelf) _Status(id: _id, isGroup: _isGroup, members: _members, hideLastSeen: _prefs?.hideLastSeen ?? false),
                            ],
                          ),
                        ),
                      ]),
                    ),
                  ),
                  if (!_isGroup && !_isSelf && !isPeerXNews(_id) && AppPrefs.instance.b('allowCalls') && CallAvailability.instance.takesCalls(_id)) ...[
                    PxIconButton(CupertinoIcons.video_camera_solid, size: 28, tooltip: 'Video call', onPressed: () => _call(video: true)),
                    PxIconButton(CupertinoIcons.phone_fill, size: 22, tooltip: 'Voice call', onPressed: () => _call()),
                  ] else
                    PxIconButton(CupertinoIcons.search, size: 22, tooltip: 'Search', onPressed: () => setState(() => _searching = true)),
                ],
              ),
            ),
          ),
        ),
        if (_keyChanged)
          _Banner(
            icon: CupertinoIcons.exclamationmark_shield_fill,
            color: c.destructive,
            text: "$_name's security key changed. Tap to check.",
            onTap: () async {
              await showSafetyNumber(context, peerId: _id, name: _name);
              _loadSecurity();
            },
          ),
        if (AppPrefs.instance.b('pinnedBar')) _PinnedBar(conversationId: _id, shown: () => _shown, onTap: _goTo),
      ],
    );
  }

  Widget _bottom(PxColors c) {
    if (_groupLeft) {
      return GlassSurface(
        border: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.l + MediaQuery.of(context).padding.bottom),
          child: Text("You're no longer in this group", textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
        ),
      );
    }
    ComposerBanner? banner;
    if (_editing != null) {
      banner = ComposerBanner(
        title: 'Editing',
        text: messageBody(_editing!.plaintext),
        icon: CupertinoIcons.pencil,
        onCancel: () => setState(() {
          _editing = null;
          _text.clear();
        }),
      );
    } else if (_replyTo != null) {
      banner = ComposerBanner(
        title: 'Replying to ${_replyTo!.fromId == _me ? 'yourself' : People.instance.nameOf(_replyTo!.fromId)}',
        text: quoteSnippet(_replyTo!.plaintext),
        icon: CupertinoIcons.arrowshape_turn_up_left_fill,
        onCancel: () => setState(() => _replyTo = null),
      );
    }
    final composer = Composer(
      onContent: (data, mime) async {
        final ext = mime == 'image/png' ? 'png' : (mime == 'image/webp' ? 'webp' : 'gif');
        final f = await MediaLibrary.instance.add(mime == 'image/gif' ? LibKind.gif : LibKind.sticker, data, ext);
        await _sendLibrary(f, mime == 'image/gif' ? LibKind.gif : LibKind.sticker);
      },
      controller: _text,
      focusNode: _focus,
      onSend: _send,
      onAttach: _attach,
      onStartRecording: _startRecording,
      onFinishRecording: _finishRecording,
      onCancelRecording: _cancelRecording,
      recording: _recording,
      recordingElapsed: _recElapsed,
      banner: banner,
      progressLabel: _progressLabel,
      progressValue: _progressValue,
      editing: _editing != null,
    );
    if (_isGroup || _isSelf) return composer;
    // PeerX itself: read only.
    if (isPeerXNews(_id)) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Text('Only PeerX can send messages here', textAlign: TextAlign.center, style: PxType.footnote.copyWith(color: context.px.secondaryLabel)),
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [ScheduledBar(peerId: _id, name: _name), composer]);
  }
}

/// "typing...", "online", "last seen ...", or the group's members.
class _Status extends StatelessWidget {
  final String id;
  final bool isGroup;
  final int members;
  final bool hideLastSeen;
  const _Status({required this.id, required this.isGroup, required this.members, required this.hideLastSeen});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    if (isGroup) {
      return Text('$members members', style: PxType.caption.copyWith(color: c.secondaryLabel));
    }
    return ListenableBuilder(
      listenable: Presence.instance,
      builder: (context, _) {
        final p = Presence.instance;
        String label;
        Color color = c.secondaryLabel;
        if (p.connected && p.isTyping(id)) {
          label = 'typing...';
          color = c.accent;
        } else if (p.isOnline(id)) {
          label = 'online';
          color = c.success;
        } else {
          final ms = SettingsService().showLastSeen && !hideLastSeen ? SettingsService().lastSeenOf(id) : null;
          label = ms == null ? '' : formatLastSeen(DateTime.fromMillisecondsSinceEpoch(ms));
        }
        final text = AnimatedSwitcher(
          duration: Motion.fast,
          child: Text(label, key: ValueKey(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.caption.copyWith(color: color)),
        );
        // Not reached PeerX for a few seconds: a small orange dot before it.
        if (!p.struggling) return text;
        return Row(mainAxisSize: MainAxisSize.min, children: [const OfflineDot(size: 7), Flexible(child: text)]);
      },
    );
  }
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  final VoidCallback onTap;
  const _Banner({required this.icon, required this.color, required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        color: color.withOpacity(c.isDark ? 0.22 : 0.12),
        padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s + 2),
        child: Row(children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: Space.s + 2),
          Expanded(child: Text(text, style: PxType.footnote.copyWith(color: c.label))),
          Icon(CupertinoIcons.chevron_forward, size: 14, color: c.tertiaryLabel),
        ]),
      ),
    );
  }
}

class _PinnedBar extends StatefulWidget {
  final String conversationId;
  final List<Message> Function() shown;
  final void Function(String id) onTap;
  const _PinnedBar({required this.conversationId, required this.shown, required this.onTap});

  @override
  State<_PinnedBar> createState() => _PinnedBarState();
}

class _PinnedBarState extends State<_PinnedBar> {
  int _i = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: MessageMarks(),
      builder: (context, _) {
        final ids = MessageMarks().pinned(widget.conversationId);
        if (ids.isEmpty) return const SizedBox.shrink();
        final idx = _i % ids.length;
        final id = ids[ids.length - 1 - idx];
        final m = widget.shown().where((x) => x.messageId == id).firstOrNull;
        return GlassSurface(
          border: false,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              Haptics.tick();
              widget.onTap(id);
              setState(() => _i++);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.separator.withOpacity(0.5), width: 0.5))),
              child: Row(children: [
                Container(width: 3, height: 30, decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: Space.s + 2),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(ids.length > 1 ? 'Pinned ${idx + 1} of ${ids.length}' : 'Pinned message',
                        style: PxType.caption.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
                    Text(m == null ? 'Tap to find it' : quoteSnippet(m.plaintext),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: c.label)),
                  ]),
                ),
                Icon(CupertinoIcons.pin_fill, size: 15, color: c.tertiaryLabel),
              ]),
            ),
          ),
        );
      },
    );
  }
}

class _JumpButton extends StatelessWidget {
  final ValueNotifier<bool> show;
  final ValueNotifier<int> count;
  final VoidCallback onTap;
  const _JumpButton({required this.show, required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ValueListenableBuilder<bool>(
      valueListenable: show,
      builder: (context, visible, _) => AnimatedScale(
        scale: visible ? 1 : 0,
        duration: Motion.normal,
        curve: visible ? Curves.easeOutBack : Curves.easeIn,
        child: Pressable(
          onTap: onTap,
          child: Stack(clipBehavior: Clip.none, children: [
            GlassSurface(
              borderRadius: BorderRadius.circular(100),
              child: SizedBox(width: 42, height: 42, child: Icon(CupertinoIcons.chevron_down, size: 20, color: c.label)),
            ),
            ValueListenableBuilder<int>(
              valueListenable: count,
              builder: (context, n, _) => n == 0 ? const SizedBox.shrink() : Positioned(top: -6, right: -6, child: PxBadge(n)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Reports its child's size after layout, so the list can leave room for the
/// glass bars that float over it.
class _SizeReporter extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onSize;
  const _SizeReporter({required this.onSize, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSizeReporter(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderSizeReporter renderObject) => renderObject.onSize = onSize;
}

class _RenderSizeReporter extends RenderProxyBox {
  ValueChanged<Size> onSize;
  Size? _last;
  _RenderSizeReporter(this.onSize);

  @override
  void performLayout() {
    super.performLayout();
    if (size != _last) {
      _last = size;
      onSize(size);
    }
  }
}
