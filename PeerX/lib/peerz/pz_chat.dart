import 'dart:async';
import '../core/chats/open_chat.dart';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:open_filex/open_filex.dart';
import 'package:video_player/video_player.dart';
import '../core/audio/voice_recorder.dart';
import 'pz_avatar.dart';
import 'pz_posts.dart' show openPzProfile, PzThumb;
import 'pz_store.dart';
import 'pz_theme.dart';
import 'pz_views.dart' show PzViewer, PzStoryViewer, confirmDeletePzChat, openPzCameraFor;
import 'pz_widgets.dart';

const _reacts = ['❤️', '😂', '😮', '😢', '🔥', '👍'];

String _clock(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

String _dur(int ms) {
  final s = (ms / 1000).round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

class PzChatPage extends StatefulWidget {
  final String peer;
  const PzChatPage({super.key, required this.peer});
  @override
  State<PzChatPage> createState() => _PzChatPageState();
}

class _PzChatPageState extends State<PzChatPage> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _voice = VoiceRecorder();
  PzItem? _replyTo;
  PzItem? _editing;
  Timer? _recTick;
  double? _sending; // a file on its way, 0..1

  PeerZ get pz => PeerZ.instance;

  @override
  void initState() {
    super.initState();
    OpenChats.openedPz(widget.peer);
    WidgetsBinding.instance.addPostFrameCallback((_) => pz.markChatRead(widget.peer));
  }

  @override
  void dispose() {
    OpenChats.closedPz(widget.peer);
    _recTick?.cancel();
    _voice.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toast(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 2), behavior: SnackBarBehavior.floating));

  void _send() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    HapticFeedback.selectionClick();
    final edit = _editing;
    if (edit != null) {
      pz.editMessage(edit, t);
    } else {
      pz.sendMessage(widget.peer, t, replyTo: _replyTo?.id ?? '');
    }
    _text.clear();
    setState(() {
      _editing = null;
      _replyTo = null;
    });
  }

  Future<void> _sendFile(File file, String kind, {String name = '', int dur = 0}) async {
    final reply = _replyTo?.id ?? '';
    setState(() {
      _replyTo = null;
      _sending = 0;
    });
    final err = await pz.sendMedia(widget.peer, file, kind, name: name, dur: dur, replyTo: reply, onProgress: (v) => mounted ? setState(() => _sending = v) : null);
    if (!mounted) return;
    setState(() => _sending = null);
    if (err != null) _toast(err);
  }

  Future<void> _attach() async {
    final what = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: kCard,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (id, icon, label) in [('media', CupertinoIcons.photo_on_rectangle, 'Photo or video'), ('file', CupertinoIcons.doc_fill, 'File')])
            ListTile(leading: Icon(icon, color: kGold), title: Text(label, style: TextStyle(color: kFg, fontWeight: FontWeight.w700)), onTap: () => Navigator.pop(ctx, id)),
        ]),
      ),
    );
    if (what == null) return;
    try {
      if (what == 'media') {
        final x = await ImagePicker().pickMedia();
        if (x == null) return;
        final video = pzIsVideoPath(x.path.toLowerCase());
        await _sendFile(File(x.path), video ? 'video' : 'photo');
      } else {
        final r = await FilePicker.pickFiles(type: FileType.any);
        final f = r?.files.firstOrNull;
        if (f?.path == null) return;
        await _sendFile(File(f!.path!), 'file', name: f.name);
      }
    } catch (_) {
      if (mounted) _toast('Could not add that');
    }
  }

  Future<void> _startVoice() async {
    HapticFeedback.mediumImpact();
    if (!await _voice.start()) {
      _toast('Allow the microphone to record');
      return;
    }
    _recTick = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (!mounted) return;
      if (_voice.elapsed >= VoiceRecorder.maxDuration) {
        _stopVoice(send: true);
      } else {
        setState(() {});
      }
    });
    setState(() {});
  }

  Future<void> _stopVoice({required bool send}) async {
    _recTick?.cancel();
    if (!send) {
      await _voice.cancel();
      if (mounted) setState(() {});
      return;
    }
    final r = await _voice.stop();
    if (!mounted) return;
    setState(() {});
    if (r == null || r.durationMs < 700) return;
    await _sendFile(File(r.path), 'voice', dur: r.durationMs);
  }

  Future<void> _menu(PzItem it) async {
    HapticFeedback.mediumImpact();
    final me = pz.me;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: kCard,
      builder: (ctx) {
        ListTile row(IconData icon, String label, VoidCallback tap, {bool hot = false}) => ListTile(
              leading: Icon(icon, color: hot ? kHot : kFg70),
              title: Text(label, style: TextStyle(color: hot ? kHot : kFg, fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(ctx);
                tap();
              },
            );
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                for (final e in _reacts)
                  GestureDetector(
                    onTap: () {
                      Navigator.pop(ctx);
                      pz.react(it, e);
                    },
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: it.reacts[me] == e ? kGold.withValues(alpha: 0.25) : null),
                      child: Text(e, style: const TextStyle(fontSize: 28)),
                    ),
                  ),
              ]),
            ),
            row(CupertinoIcons.reply, 'Reply', () => setState(() {
                  _replyTo = it;
                  _editing = null;
                })),
            if (it.kind == 'msg')
              row(CupertinoIcons.doc_on_doc, 'Copy', () {
                Clipboard.setData(ClipboardData(text: it.text));
                _toast('Copied');
              }),
            if (it.mine && it.kind == 'msg')
              row(CupertinoIcons.pencil, 'Edit', () => setState(() {
                    _editing = it;
                    _replyTo = null;
                    _text.text = it.text;
                  })),
            if (it.isMedia && it.path.isNotEmpty && it.kind != 'voice') row(CupertinoIcons.square_arrow_up, it.kind == 'file' ? 'Open' : 'Save', () => _keep(it)),
            row(CupertinoIcons.trash, 'Delete for me', () => pz.deleteMessage(it), hot: true),
            if (it.mine) row(CupertinoIcons.trash_fill, 'Delete for everyone', () => pz.deleteMessage(it, forEveryone: true), hot: true),
          ]),
        );
      },
    );
  }

  Future<void> _keep(PzItem it) async {
    if (it.kind == 'file') {
      await OpenFilex.open(it.path);
      return;
    }
    final ok = await pz.host.saveToGallery(it.path, it.kind == 'video');
    if (mounted) _toast(ok ? 'Saved to Photos' : 'Could not save');
  }

  Future<void> _open(PzItem it) async {
    if (it.kind == 'snap') {
      if (!it.openable) return;
      HapticFeedback.mediumImpact();
      await Navigator.of(context).push(pzFullRoute<void>((_) => PzViewer(item: it)));
    } else if (it.path.isEmpty) {
      pz.refresh(); // try the download again
    } else if (it.kind == 'file') {
      await OpenFilex.open(it.path);
    } else if (it.kind == 'photo' || it.kind == 'video') {
      await Navigator.of(context).push(pzFullRoute<void>((_) => _MediaPage(item: it, onSave: () => _keep(it))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: pz,
      builder: (context, _) {
        final f = pz.friends[widget.peer];
        final items = pz.thread(widget.peer).reversed.toList();
        final mutual = f?.friends ?? false;
        // Anything new while the chat is open counts as read.
        if (items.any((i) => !i.mine && i.kind != 'snap' && i.at > (f?.seenTold ?? 0))) {
          WidgetsBinding.instance.addPostFrameCallback((_) => pz.markChatRead(widget.peer));
        }
        final lastSeenMine = items.where((i) => i.mine && i.kind != 'snap' && i.at <= (f?.theirRead ?? 0)).firstOrNull?.id;
        return Scaffold(
          backgroundColor: kBg,
          appBar: AppBar(
            backgroundColor: kBg,
            foregroundColor: kFg,
            elevation: 0,
            titleSpacing: 0,
            title: GestureDetector(
              onTap: () => openPzProfile(context, widget.peer),
              child: Row(children: [
                PzAvatar(cfg: f?.avatar ?? AvatarCfg.fromName(widget.peer), size: 36),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(pz.nameOf(widget.peer), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                    if (pz.isTyping(widget.peer)) Text('typing...', style: TextStyle(color: kGold, fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
                if ((f?.streak ?? 0) > 0) ...[const SizedBox(width: 8), Text('${f!.atRisk ? '⏳' : '🔥'} ${f.streak}', style: TextStyle(color: kGold, fontWeight: FontWeight.w900, fontSize: 15))],
              ]),
            ),
            actions: [
              PopupMenuButton<String>(
                color: kCard,
                iconColor: kFg,
                onSelected: (v) async {
                  if (v == 'profile') openPzProfile(context, widget.peer);
                  if (v == 'mute' && f != null) await pz.setFriendMuted(widget.peer, !f.muted);
                  if (v == 'clear') await confirmDeletePzChat(context, widget.peer);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'profile', child: Text('View profile', style: TextStyle(color: kFg))),
                  PopupMenuItem(value: 'mute', child: Text((f?.muted ?? false) ? 'Turn on notifications' : 'Mute notifications', style: TextStyle(color: kFg))),
                  PopupMenuItem(value: 'clear', child: Text('Delete chat', style: TextStyle(color: kFg))),
                ],
              ),
            ],
          ),
          body: Column(children: [
            Expanded(
              child: items.isEmpty
                  ? Center(child: Text('Send a Pzzz to start a streak 🔥', style: TextStyle(color: kMuted, fontWeight: FontWeight.w600)))
                  : ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.all(14),
                      itemCount: items.length,
                      itemBuilder: (_, i) => _line(items[i], seen: items[i].id == lastSeenMine),
                    ),
            ),
            if (_sending != null) LinearProgressIndicator(value: _sending, minHeight: 3, backgroundColor: kFg12, color: kGold),
            SafeArea(
              top: false,
              child: mutual ? _composer() : Padding(padding: const EdgeInsets.all(18), child: Text('You are not friends yet', style: TextStyle(color: kMuted, fontWeight: FontWeight.w600))),
            ),
          ]),
        );
      },
    );
  }

  Widget _circle(IconData icon, VoidCallback onTap, {required Color bg, required Color fg, VoidCallback? onLongPress}) => GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(width: 44, height: 44, decoration: BoxDecoration(color: bg, shape: BoxShape.circle), child: Icon(icon, color: fg, size: 20)),
      );

  Widget _composer() {
    if (_voice.recording) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
        child: Row(children: [
          _circle(CupertinoIcons.trash, () => _stopVoice(send: false), bg: kCard, fg: kHot),
          const SizedBox(width: 14),
          const Icon(CupertinoIcons.circle_fill, color: kHot, size: 12),
          const SizedBox(width: 8),
          Expanded(child: Text(_dur(_voice.elapsed.inMilliseconds), style: TextStyle(color: kFg, fontWeight: FontWeight.w800, fontSize: 16))),
          _circle(CupertinoIcons.arrow_up, () => _stopVoice(send: true), bg: kGold, fg: Colors.black),
        ]),
      );
    }
    final quote = _editing ?? _replyTo;
    final typing = _text.text.trim().isNotEmpty;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (quote != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 12, 0),
          child: Row(children: [
            Icon(_editing != null ? CupertinoIcons.pencil : CupertinoIcons.reply, color: kGold, size: 16),
            const SizedBox(width: 8),
            Expanded(child: Text(quote.preview, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted))),
            GestureDetector(
              onTap: () => setState(() {
                if (_editing != null) _text.clear();
                _editing = _replyTo = null;
              }),
              child: Icon(CupertinoIcons.xmark_circle_fill, color: kFg38, size: 20),
            ),
          ]),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          _circle(CupertinoIcons.camera_fill, () => openPzCameraFor(context, widget.peer), bg: kGold, fg: Colors.black, onLongPress: () {
            HapticFeedback.mediumImpact();
            _attach();
          }),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: _text,
              minLines: 1,
              maxLines: 5,
              style: TextStyle(color: kFg),
              textCapitalization: TextCapitalization.sentences,
              onChanged: (v) {
                if (v.isNotEmpty) pz.typing(widget.peer);
                setState(() {});
              },
              decoration: InputDecoration(hintText: 'Chat', hintStyle: TextStyle(color: kFg38), filled: true, fillColor: kCard, contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12), border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none)),
            ),
          ),
          const SizedBox(width: 6),
          typing || _editing != null ? _circle(CupertinoIcons.arrow_up, _send, bg: kFg, fg: kBg) : _circle(CupertinoIcons.mic_fill, _startVoice, bg: kCard, fg: kFg),
        ]),
      ),
    ]);
  }

  Widget _line(PzItem it, {required bool seen}) {
    final mine = it.mine;
    final side = mine ? Alignment.centerRight : Alignment.centerLeft;
    final cross = mine ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final quoted = it.reply.isEmpty ? null : pz.item(it.reply);
    return Align(
      alignment: side,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Column(crossAxisAlignment: cross, children: [
          if (it.ref.isNotEmpty) ...[
            Text(it.kind == 'react' ? (mine ? 'You reacted to their story' : 'Reacted to your story') : (mine ? 'You replied to their story' : 'Replied to your story'), style: TextStyle(color: kMuted, fontSize: 12.5)),
            const SizedBox(height: 4),
            _StoryRef(storyId: it.ref),
          ],
          if (it.reply.isNotEmpty)
            Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.6),
              margin: const EdgeInsets.only(bottom: 2),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: kLine)),
              child: Text(quoted?.preview ?? 'Deleted message', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted, fontSize: 13)),
            ),
          GestureDetector(
            onTap: () => _open(it),
            onLongPress: it.kind == 'react' ? null : () => _menu(it),
            onHorizontalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0).abs() > 250 && it.kind != 'react' && pz.isFriend(widget.peer)) {
                HapticFeedback.selectionClick();
                setState(() => _replyTo = it);
              }
            },
            child: _bubble(it),
          ),
          if (it.reacts.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(100), border: Border.all(color: kLine)),
              child: Text(it.reacts.values.join(' '), style: const TextStyle(fontSize: 14)),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 2, left: 4, right: 4),
            child: Text(
              '${_clock(it.at)}${it.edited ? ' · edited' : ''}${it.state == 'wait' ? ' · sending' : (it.state == 'fail' ? ' · not sent' : (seen ? ' · seen' : ''))}',
              style: TextStyle(color: it.state == 'fail' ? kHot : kFg38, fontSize: 11),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _bubble(PzItem it) {
    final mine = it.mine;
    final wide = MediaQuery.of(context).size.width * 0.74;
    Widget box(Widget child, {EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 15, vertical: 10)}) => Container(
          constraints: BoxConstraints(maxWidth: wide),
          padding: padding,
          decoration: BoxDecoration(color: mine ? kGold : kCard, borderRadius: BorderRadius.circular(20)),
          child: child,
        );
    final ink = mine ? Colors.black : kFg;
    switch (it.kind) {
      case 'react':
        return Text(it.text, style: const TextStyle(fontSize: 34));
      case 'msg':
        return box(Text(it.text, style: TextStyle(color: ink, fontSize: 16, fontWeight: mine ? FontWeight.w600 : FontWeight.w400)));
      case 'photo':
      case 'video':
        return ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            width: wide * 0.8,
            height: wide,
            child: it.path.isEmpty
                ? PzComing(blob: it.blob)
                : Stack(fit: StackFit.expand, children: [
                    PzThumb(path: it.path, cache: 700),
                    if (it.kind == 'video') const Center(child: Icon(CupertinoIcons.play_circle_fill, color: Colors.white, size: 52)),
                  ]),
          ),
        );
      case 'voice':
        return box(_Voice(key: ValueKey('${it.id}:${it.path.isNotEmpty}'), path: it.path, dur: it.dur, color: ink), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8));
      case 'file':
        return box(Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(CupertinoIcons.doc_fill, color: ink, size: 22),
          const SizedBox(width: 10),
          Flexible(child: Text(it.fileName.isEmpty ? 'File' : it.fileName, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontWeight: FontWeight.w700))),
          if (it.path.isEmpty) ...[const SizedBox(width: 10), const CupertinoActivityIndicator()],
        ]));
      default:
        final label = mine
            ? (it.openedAt > 0 ? (it.shot ? 'Opened. Screenshot taken' : (it.saved ? 'Opened and saved' : 'Opened')) : 'Sent')
            : (it.openable ? (it.openedAt > 0 ? 'Tap to see again' : 'Tap to view') : (it.path.isEmpty && it.openedAt == 0 ? 'Loading...' : 'Opened'));
        final hot = !mine && it.openable;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(color: hot ? kHot : kCard, borderRadius: BorderRadius.circular(18), border: hot ? null : Border.all(color: kLine)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(it.isVideo ? CupertinoIcons.play_fill : (hot ? CupertinoIcons.square_fill : CupertinoIcons.square), color: hot ? Colors.white : kFg70, size: 18),
            const SizedBox(width: 9),
            Text(label, style: TextStyle(color: hot ? Colors.white : kFg70, fontWeight: FontWeight.w800)),
          ]),
        );
    }
  }
}

/// A voice note: play, pause, and how far along it is.
class _Voice extends StatefulWidget {
  final String path;
  final int dur;
  final Color color;
  const _Voice({super.key, required this.path, required this.dur, required this.color});
  @override
  State<_Voice> createState() => _VoiceState();
}

class _VoiceState extends State<_Voice> {
  AudioPlayer? _p;
  double _at = 0;
  bool _playing = false;

  Future<void> _toggle() async {
    if (widget.path.isEmpty) return;
    try {
      var p = _p;
      if (p == null) {
        p = _p = AudioPlayer();
        final len = await p.setFilePath(widget.path);
        p.positionStream.listen((v) {
          final total = len?.inMilliseconds ?? widget.dur;
          if (mounted && total > 0) setState(() => _at = (v.inMilliseconds / total).clamp(0.0, 1.0));
        });
        p.playerStateStream.listen((s) {
          if (s.processingState == ProcessingState.completed) {
            _p?.pause();
            _p?.seek(Duration.zero);
          }
          if (mounted) setState(() => _playing = s.playing && s.processingState != ProcessingState.completed);
        });
      }
      p.playing ? await p.pause() : unawaited(p.play());
    } catch (_) {}
  }

  @override
  void dispose() {
    _p?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(
          onTap: _toggle,
          child: widget.path.isEmpty ? const CupertinoActivityIndicator() : Icon(_playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill, color: widget.color, size: 26),
        ),
        const SizedBox(width: 10),
        SizedBox(width: 110, child: LinearProgressIndicator(value: _at, minHeight: 4, color: widget.color, backgroundColor: widget.color.withValues(alpha: 0.25))),
        const SizedBox(width: 10),
        Text(_dur(widget.dur), style: TextStyle(color: widget.color, fontWeight: FontWeight.w700, fontSize: 13)),
      ]);
}

/// A chat photo or video, full screen.
class _MediaPage extends StatefulWidget {
  final PzItem item;
  final VoidCallback onSave;
  const _MediaPage({required this.item, required this.onSave});
  @override
  State<_MediaPage> createState() => _MediaPageState();
}

class _MediaPageState extends State<_MediaPage> {
  VideoPlayerController? _v;

  @override
  void initState() {
    super.initState();
    if (widget.item.kind == 'video') {
      final v = VideoPlayerController.file(File(widget.item.path));
      _v = v;
      v.initialize().then((_) {
        if (!mounted) return;
        v.setLooping(true);
        v.play();
        setState(() {});
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _v?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: IconButton(icon: const Icon(CupertinoIcons.xmark), onPressed: () => Navigator.pop(context)),
        actions: [IconButton(icon: const Icon(CupertinoIcons.arrow_down_to_line), onPressed: widget.onSave)],
      ),
      body: Center(
        child: widget.item.kind == 'video'
            ? (v != null && v.value.isInitialized
                ? GestureDetector(onTap: () => setState(() => v.value.isPlaying ? v.pause() : v.play()), child: AspectRatio(aspectRatio: v.value.aspectRatio, child: VideoPlayer(v)))
                : const CupertinoActivityIndicator(color: Colors.white))
            : InteractiveViewer(maxScale: 5, child: Image.file(File(widget.item.path), errorBuilder: (_, __, ___) => const SizedBox())),
      ),
    );
  }
}

/// A small picture of the story a message is about, or a note that it's gone.
class _StoryRef extends StatelessWidget {
  final String storyId;
  const _StoryRef({required this.storyId});

  @override
  Widget build(BuildContext context) {
    final pz = PeerZ.instance;
    final s = pz.story(storyId);
    if (s == null || s.expired || !s.ready || !File(s.path).existsSync()) {
      return Container(
        width: 74,
        height: 110,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(12), border: Border.all(color: kLine)),
        child: Text('Story no longer available', textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 11)),
      );
    }
    return GestureDetector(
      onTap: () => Navigator.of(context).push(pzFullRoute<void>((_) => PzStoryViewer(owner: s.from, start: s.id))),
      child: ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 74, height: 110, child: PzThumb(path: s.path, cache: 220))),
    );
  }
}
