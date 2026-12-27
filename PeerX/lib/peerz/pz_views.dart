import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../core/lock/app_lock.dart';
import 'pz_avatar.dart';
import 'pz_camera.dart';
import 'pz_chat.dart';
import 'pz_home.dart' show PzCount;
import 'pz_posts.dart';
import 'pz_store.dart';
import 'pz_theme.dart';
import 'pz_widgets.dart';

export 'pz_chat.dart' show PzChatPage;

// ── Viewing a Pzzz ───────────────────────────────────────────────────────────

/// Full screen. A once or timed Pzzz is gone when this closes.
class PzViewer extends StatefulWidget {
  final PzItem item;
  const PzViewer({super.key, required this.item});
  @override
  State<PzViewer> createState() => _PzViewerState();
}

class _PzViewerState extends State<PzViewer> {
  VideoPlayerController? _v;
  Timer? _tick;
  late int _left = widget.item.secs;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    pzOpenSnap = widget.item;
    // No screenshots where the phone allows it, unless the sender lets them.
    if (!widget.item.shots) AppLock.instance.secureScreen(true, key: 'pz-snap');
    if (widget.item.isVideo) {
      final v = VideoPlayerController.file(File(widget.item.path));
      _v = v;
      v.initialize().then((_) {
        if (!mounted) return;
        v.setLooping(widget.item.mode == snapKeep);
        v.play();
        setState(() {});
        v.addListener(_videoDone);
      }).catchError((_) {});
    } else if (widget.item.mode == snapTimer) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (_left <= 1) {
          _close();
        } else {
          setState(() => _left--);
        }
      });
    }
  }

  void _videoDone() {
    final v = _v;
    if (v == null || v.value.isLooping) return;
    if (v.value.duration > Duration.zero && v.value.position >= v.value.duration) _close();
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.pop(context);
  }

  @override
  void dispose() {
    pzOpenSnap = null;
    if (!widget.item.shots) AppLock.instance.secureScreen(false, key: 'pz-snap');
    _tick?.cancel();
    _v?.removeListener(_videoDone);
    _v?.dispose();
    PeerZ.instance.finishedViewing(widget.item);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final file = File(it.path);
    // Swipe down to close, with the page following the finger.
    return PzSwipeDown(
      onDismiss: _close,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          onTap: _close,
          child: Stack(fit: StackFit.expand, children: [
          if (!file.existsSync())
            const Center(child: Text('This Pzzz is gone', style: TextStyle(color: Colors.white70)))
          else if (it.isVideo)
            (_v?.value.isInitialized ?? false)
                ? FittedBox(fit: BoxFit.cover, child: SizedBox(width: _v!.value.size.width, height: _v!.value.size.height, child: VideoPlayer(_v!)))
                : const Center(child: CupertinoActivityIndicator(color: Colors.white))
          else
            Image.file(file, fit: BoxFit.cover),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                PzAvatar(cfg: PeerZ.instance.friends[it.peer]?.avatar ?? AvatarCfg.fromName(it.peer), size: 34),
                const SizedBox(width: 8),
                Text(PeerZ.instance.nameOf(it.peer), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, shadows: [Shadow(blurRadius: 6, color: Colors.black54)])),
                const Spacer(),
                if (it.mode == snapTimer && !it.isVideo)
                  Container(width: 36, height: 36, alignment: Alignment.center, decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle), child: Text('$_left', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16))),
                if (it.canSave) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () async {
                      final ok = await PeerZ.instance.saveSnap(it);
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? 'Saved to Photos' : 'Could not save'), duration: const Duration(seconds: 1)));
                    },
                    child: Container(width: 40, height: 40, decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle), child: const Icon(CupertinoIcons.arrow_down_to_line, color: Colors.white, size: 19)),
                  ),
                ],
              ]),
            ),
          ),
          if (it.shots)
            const Positioned(
              left: 0,
              right: 0,
              bottom: 30,
              child: SafeArea(child: Center(child: Text('Screenshots allowed', style: TextStyle(color: Colors.white60, fontSize: 12, shadows: [Shadow(blurRadius: 6, color: Colors.black54)])))),
            ),
          ]),
        ),
      ),
    );
  }
}

// ── Stories ──────────────────────────────────────────────────────────────────

const _quickReacts = ['❤️', '😂', '😮', '😍', '🔥', '👏'];

class PzStoryViewer extends StatefulWidget {
  final String owner; // a friend, or me
  final String? start; // open on this story
  const PzStoryViewer({super.key, required this.owner, this.start});
  @override
  State<PzStoryViewer> createState() => _PzStoryViewerState();
}

class _PzStoryViewerState extends State<PzStoryViewer> with SingleTickerProviderStateMixin {
  late final List<PzStory> _list = PeerZ.instance.storiesOf(widget.owner);
  int _i = 0;
  AnimationController? _bar;
  VideoPlayerController? _v;
  final _reply = TextEditingController();
  final _replyFocus = FocusNode();
  bool _picking = false; // choosing a reaction again

  bool get _mine => widget.owner == PeerZ.instance.me;

  @override
  void initState() {
    super.initState();
    _replyFocus.addListener(() => _replyFocus.hasFocus ? _pause() : _resume());
    if (_list.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? Navigator.pop(context) : null);
      return;
    }
    // Where to begin: the story asked for, else the first one not watched.
    var at = widget.start == null ? -1 : _list.indexWhere((s) => s.id == widget.start);
    if (at < 0) at = _list.indexWhere((s) => !s.seen);
    _i = at < 0 ? 0 : at;
    _show();
  }

  Future<void> _show() async {
    final s = _list[_i];
    PeerZ.instance.viewedStory(s);
    _picking = false;
    _bar?.dispose();
    _bar = null;
    final old = _v;
    _v = null;
    await old?.dispose();
    var secs = 5;
    if (s.isVideo) {
      try {
        final v = VideoPlayerController.file(File(s.path));
        await v.initialize();
        await v.play();
        _v = v;
        secs = v.value.duration.inSeconds.clamp(2, 30);
      } catch (_) {}
    }
    if (!mounted) return;
    _bar = AnimationController(vsync: this, duration: Duration(seconds: secs))
      ..addStatusListener((st) {
        if (st == AnimationStatus.completed) _next();
      })
      ..forward();
    setState(() {});
  }

  void _pause() {
    _bar?.stop();
    _v?.pause();
  }

  bool _away = false; // another page is open over the story: it stays paused

  void _resume() {
    if (_away) return;
    _bar?.forward();
    _v?.play();
  }

  void _next() {
    if (_i + 1 >= _list.length) {
      if (mounted) Navigator.pop(context);
    } else {
      _i++;
      _show();
    }
  }

  void _prev() {
    if (_i > 0) {
      _i--;
      _show();
    }
  }

  @override
  void dispose() {
    _bar?.dispose();
    _v?.dispose();
    _reply.dispose();
    _replyFocus.dispose();
    super.dispose();
  }

  Future<void> _delete(PzStory s) async {
    _pause();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: Text('Delete this story?', style: TextStyle(color: kFg)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: TextStyle(color: kFg70))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: kHot, fontWeight: FontWeight.w800))),
        ],
      ),
    );
    if (ok != true) return _resume();
    await PeerZ.instance.deleteStory(s);
    if (!mounted) return;
    _list.removeAt(_i);
    if (_list.isEmpty) {
      Navigator.pop(context);
    } else {
      _i = _i.clamp(0, _list.length - 1);
      _show();
    }
  }

  Future<void> _openProfile([String? id]) async {
    _pause();
    _away = true;
    await Navigator.of(context).push(CupertinoPageRoute(builder: (_) => PzProfilePage(id: id ?? widget.owner)));
    _away = false;
    if (mounted) _resume();
  }

  void _viewers(PzStory s) {
    _pause();
    final pz = PeerZ.instance;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kCard,
      builder: (_) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text('Seen by ${s.views.length}', style: TextStyle(color: kFg, fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          if (s.views.isEmpty) Padding(padding: EdgeInsets.all(12), child: Text('No one yet', style: TextStyle(color: kMuted))),
          for (final id in s.views)
            ListTile(
              leading: PzAvatar(cfg: pz.friends[id]?.avatar ?? AvatarCfg.fromName(id), size: 38),
              title: Text(pz.nameOf(id), style: TextStyle(color: kFg)),
              trailing: s.reacts[id] == null ? null : Text(s.reacts[id]!, style: const TextStyle(fontSize: 24)),
              onTap: () {
                Navigator.pop(context);
                _openProfile(id);
              },
            ),
        ]),
      ),
    ).then((_) => _resume());
  }

  void _react(PzStory s, String e) {
    HapticFeedback.mediumImpact();
    // Tapping my reaction again takes it back.
    final next = s.myReact == e ? '' : e;
    setState(() => _picking = false);
    PeerZ.instance.reactToStory(s, next);
    _resume();
  }

  void _sendReply(PzStory s) {
    final t = _reply.text.trim();
    if (t.isEmpty) return;
    PeerZ.instance.replyToStory(s, t);
    _reply.clear();
    _replyFocus.unfocus();
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Reply sent to ${PeerZ.instance.nameOf(s.from)}'), duration: const Duration(seconds: 1)));
  }

  @override
  Widget build(BuildContext context) {
    if (_list.isEmpty) return const Scaffold(backgroundColor: Colors.black);
    final s = _list[_i];
    final pz = PeerZ.instance;
    final mq = MediaQuery.of(context);
    return PzSwipeDown(
      enabled: !_replyFocus.hasFocus,
      onStart: _pause,
      onCancel: _resume,
      onDismiss: () => mounted ? Navigator.pop(context) : null,
      child: Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      body: Stack(fit: StackFit.expand, children: [
        GestureDetector(
          onTapUp: (d) => d.localPosition.dx < mq.size.width / 3 ? _prev() : _next(),
          onLongPressStart: (_) => _pause(),
          onLongPressEnd: (_) => _resume(),
          child: s.isVideo
              ? ((_v?.value.isInitialized ?? false) ? FittedBox(fit: BoxFit.cover, child: SizedBox(width: _v!.value.size.width, height: _v!.value.size.height, child: VideoPlayer(_v!))) : const SizedBox())
              : Image.file(File(s.path), fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
            child: Column(children: [
              Row(children: [
                for (var k = 0; k < _list.length; k++)
                  Expanded(
                    child: Container(
                      height: 3,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(2)),
                      child: k < _i
                          ? Container(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2)))
                          : (k == _i && _bar != null ? AnimatedBuilder(animation: _bar!, builder: (_, __) => FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: _bar!.value, child: Container(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2))))) : null),
                    ),
                  ),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                // Their picture and name open their profile.
                GestureDetector(
                  onTap: () => _openProfile(),
                  behavior: HitTestBehavior.opaque,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    PzAvatar(cfg: _mine ? pz.myAvatar : (pz.friends[widget.owner]?.avatar ?? AvatarCfg.fromName(widget.owner)), size: 34),
                    const SizedBox(width: 10),
                    Text(_mine ? 'Your story' : pz.nameOf(widget.owner), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15, shadows: [Shadow(blurRadius: 6, color: Colors.black54)])),
                  ]),
                ),
                const SizedBox(width: 8),
                Text(_ago(s.at), style: const TextStyle(color: Colors.white70, fontSize: 13)),
                const Spacer(),
                if (_mine) IconButton(icon: const Icon(CupertinoIcons.trash, color: Colors.white), onPressed: () => _delete(s)),
                IconButton(icon: const Icon(CupertinoIcons.xmark, color: Colors.white), onPressed: () => Navigator.pop(context)),
              ]),
            ]),
          ),
        ),
        // Bottom: viewers for mine; reactions and a reply for theirs.
        Positioned(
          left: 0,
          right: 0,
          bottom: (mq.viewInsets.bottom > 0 ? mq.viewInsets.bottom : mq.padding.bottom) + 10,
          child: _mine
              ? Center(
                  child: GestureDetector(
                    onTap: () => _viewers(s),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(100)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(CupertinoIcons.eye_fill, color: Colors.white, size: 17),
                        const SizedBox(width: 6),
                        Text('${s.views.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                        if (s.reacts.isNotEmpty) ...[const SizedBox(width: 8), Text(s.reacts.values.toSet().take(3).join(), style: const TextStyle(fontSize: 16))],
                      ]),
                    ),
                  ),
                )
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  if (!_replyFocus.hasFocus && s.myReact.isNotEmpty && !_picking)
                    // Reacted: say so, instead of the row of choices.
                    GestureDetector(
                      onTap: () {
                        _pause();
                        setState(() => _picking = true);
                      },
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(100), border: Border.all(color: kGold.withValues(alpha: 0.6))),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          TweenAnimationBuilder<double>(
                            key: ValueKey(s.myReact),
                            tween: Tween(begin: 1.8, end: 1),
                            duration: const Duration(milliseconds: 380),
                            curve: Curves.easeOutBack,
                            builder: (_, v, c) => Transform.scale(scale: v, child: c),
                            child: Text(s.myReact, style: const TextStyle(fontSize: 26)),
                          ),
                          const SizedBox(width: 8),
                          const Text('You reacted', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                          const SizedBox(width: 6),
                          Text('Change', style: TextStyle(color: kGold, fontWeight: FontWeight.w700)),
                        ]),
                      ),
                    )
                  else if (!_replyFocus.hasFocus)
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (final e in _quickReacts)
                        GestureDetector(
                          onTap: () => _react(s, e),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(color: s.myReact == e ? kGold.withValues(alpha: 0.35) : Colors.transparent, borderRadius: BorderRadius.circular(100)),
                            child: Text(e, style: const TextStyle(fontSize: 30)),
                          ),
                        ),
                    ]),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _reply,
                          focusNode: _replyFocus,
                          style: const TextStyle(color: Colors.white),
                          onSubmitted: (_) => _sendReply(s),
                          decoration: InputDecoration(hintText: 'Reply', hintStyle: const TextStyle(color: Colors.white60), filled: true, fillColor: Colors.black45, contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12), border: OutlineInputBorder(borderRadius: BorderRadius.circular(100), borderSide: const BorderSide(color: Colors.white38))),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(onTap: () => _sendReply(s), child: Container(width: 44, height: 44, decoration: BoxDecoration(color: kGold, shape: BoxShape.circle), child: const Icon(CupertinoIcons.arrow_up, color: Colors.black, size: 21))),
                    ]),
                  ),
                ]),
        ),
      ]),
      ),
    );
  }
}

String _ago(int ms) {
  final m = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms)).inMinutes;
  if (m < 1) return 'now';
  if (m < 60) return '${m}m';
  return '${m ~/ 60}h';
}

// ── Chats ────────────────────────────────────────────────────────────────────

class PzChatsPage extends StatelessWidget {
  final VoidCallback onAdd;
  final double bottomInset;
  const PzChatsPage({super.key, required this.onAdd, this.bottomInset = 0});

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return ListenableBuilder(
      listenable: PeerZ.instance,
      builder: (context, _) {
        final pz = PeerZ.instance;
        final friends = pz.friendList;
        return Container(
          color: kBg,
          child: ListView(padding: EdgeInsets.fromLTRB(0, mq.padding.top + 62, 0, bottomInset + 60), children: [
            const PzPageTitle('Chats'),
            if (friends.isEmpty)
              Padding(
                padding: const EdgeInsets.all(40),
                child: Column(children: [
                  const Text('🫶', style: TextStyle(fontSize: 54)),
                  const SizedBox(height: 12),
                  Text('No chats yet', style: TextStyle(color: kFg, fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Text('You are not friends yet', style: TextStyle(color: kMuted)),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: onAdd, style: FilledButton.styleFrom(backgroundColor: kGold, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14)), child: const Text('Find people', style: TextStyle(fontWeight: FontWeight.w800))),
                ]),
              ),
            for (final f in friends) _FriendRow(friend: f),
          ]),
        );
      },
    );
  }
}

class _FriendRow extends StatelessWidget {
  final PzFriend friend;
  const _FriendRow({required this.friend});

  void _actions(BuildContext context) {
    HapticFeedback.mediumImpact();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kCard,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(CupertinoIcons.trash, color: kHot),
            title: const Text('Delete chat', style: TextStyle(color: kHot, fontWeight: FontWeight.w700)),
            onTap: () {
              Navigator.pop(ctx);
              confirmDeletePzChat(context, friend.id);
            },
          ),
          ListTile(
            leading: Icon(friend.muted ? CupertinoIcons.bell : CupertinoIcons.bell_slash, color: kFg70),
            title: Text(friend.muted ? 'Turn on notifications' : 'Mute notifications', style: TextStyle(color: kFg)),
            onTap: () {
              Navigator.pop(ctx);
              PeerZ.instance.setFriendMuted(friend.id, !friend.muted);
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pz = PeerZ.instance;
    final thread = pz.thread(friend.id);
    final last = thread.isEmpty ? null : thread.last;
    final newPzzz = thread.any((i) => i.unopened);
    final unread = pz.unreadFrom(friend.id);
    final fresh = unread > 0;
    String sub;
    if (pz.isTyping(friend.id)) {
      sub = 'typing...';
    } else if (newPzzz) {
      sub = 'New Pzzz';
    } else if (last == null) {
      sub = 'Say hi';
    } else if (last.kind == 'react') {
      sub = last.mine ? 'You reacted ${last.text} to their story' : 'Reacted ${last.text} to your story';
    } else if (last.kind == 'snap') {
      sub = last.mine ? (last.openedAt > 0 ? 'Opened' : 'Sent') : 'Opened';
    } else if (last.kind == 'msg' && last.ref.isNotEmpty) {
      sub = last.mine ? 'You replied to their story' : 'Replied to your story: ${last.text}';
    } else {
      sub = last.preview;
    }
    return InkWell(
      onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => PzChatPage(peer: friend.id))),
      onLongPress: () => _actions(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(children: [
          GestureDetector(onTap: () => openPzProfile(context, friend.id), child: PzAvatar(cfg: friend.avatar, size: 54)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pz.nameOf(friend.id), style: TextStyle(color: kFg, fontSize: 17, fontWeight: fresh ? FontWeight.w900 : FontWeight.w700)),
              const SizedBox(height: 2),
              Row(children: [
                if (newPzzz) ...[Container(width: 10, height: 10, decoration: BoxDecoration(color: kHot, borderRadius: BorderRadius.circular(3))), const SizedBox(width: 6)],
                Flexible(child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fresh ? kHot : kMuted, fontWeight: fresh ? FontWeight.w800 : FontWeight.w500))),
              ]),
            ]),
          ),
          if (friend.muted) Padding(padding: EdgeInsets.only(right: 6), child: Icon(CupertinoIcons.bell_slash_fill, color: kFg30, size: 15)),
          if (friend.streak > 0)
            Row(children: [
              Text(friend.atRisk ? '⏳' : '🔥', style: const TextStyle(fontSize: 18)),
              const SizedBox(width: 3),
              Text('${friend.streak}', style: TextStyle(color: friend.atRisk ? kFg70 : kGold, fontWeight: FontWeight.w900, fontSize: 17)),
            ]),
          if (unread > 0) ...[const SizedBox(width: 8), PzCount(unread)],
        ]),
      ),
    );
  }
}

Future<void> confirmDeletePzChat(BuildContext context, String peer) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: kCard,
      title: Text('Delete chat?', style: TextStyle(color: kFg)),
      content: Text('Messages and Pzzz with this friend are removed from this phone.', style: TextStyle(color: kFg70)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: TextStyle(color: kFg70))),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: kHot))),
      ],
    ),
  );
  if (ok == true) await PeerZ.instance.deleteThread(peer);
}

/// The camera, for sending a Pzzz straight to one friend.
void openPzCameraFor(BuildContext context, String peer) {
  Navigator.of(context).push(CupertinoPageRoute(
    fullscreenDialog: true,
    builder: (ctx) => Scaffold(
      backgroundColor: kBg,
      body: PzCameraPage(active: true, replyTo: peer, bottomInset: MediaQuery.of(ctx).padding.bottom, onClose: () => Navigator.of(ctx).pop()),
    ),
  ));
}

// ── Stories tab ──────────────────────────────────────────────────────────────

class PzStoriesPage extends StatelessWidget {
  final VoidCallback onCamera;
  final double bottomInset;
  const PzStoriesPage({super.key, required this.onCamera, this.bottomInset = 0});

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return ListenableBuilder(
      listenable: PeerZ.instance,
      builder: (context, _) {
        final pz = PeerZ.instance;
        final mine = pz.storiesOf(pz.me);
        final others = pz.followingList.where((f) => pz.storiesOf(f.id).isNotEmpty).toList()
          ..sort((a, b) {
            final ua = pz.storiesOf(a.id).any((s) => !s.seen), ub = pz.storiesOf(b.id).any((s) => !s.seen);
            return ua == ub ? 0 : (ua ? -1 : 1);
          });
        return Container(
          color: kBg,
          child: RefreshIndicator(
            color: kGold,
            backgroundColor: kCard,
            displacement: mq.padding.top + 70,
            onRefresh: () => PeerZ.instance.refresh(),
            child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: EdgeInsets.fromLTRB(0, mq.padding.top + 62, 0, bottomInset + 60), children: [
            const PzPageTitle('Stories'),
            _row(
              context,
              ring: mine.isNotEmpty ? _Ring.seen : _Ring.none,
              avatar: pz.myAvatar,
              name: 'My story',
              sub: mine.isEmpty ? 'Post from the camera' : '${mine.length} up, ${mine.fold<int>(0, (a, s) => a + s.views.length)} views',
              onTap: mine.isEmpty ? onCamera : () => _open(context, pz.me),
              trailing: IconButton(icon: Icon(CupertinoIcons.camera_fill, color: kGold), onPressed: onCamera),
            ),
            const SizedBox(height: 6),
            if (others.isEmpty)
              Padding(padding: EdgeInsets.all(40), child: Center(child: Text("Stories from people you follow show up here", textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 15)))),
            for (final f in others)
              _row(
                context,
                ring: pz.storiesOf(f.id).any((s) => !s.seen) ? _Ring.fresh : _Ring.seen,
                avatar: f.avatar,
                name: pz.nameOf(f.id),
                sub: _ago(pz.storiesOf(f.id).last.at),
                onTap: () => _open(context, f.id),
                trailing: pz.newStoriesFrom(f.id) > 0 ? PzCount(pz.newStoriesFrom(f.id)) : null,
              ),
          ]),
          ),
        );
      },
    );
  }

  void _open(BuildContext context, String owner) => openPzStory(context, owner, (o) => PzStoryViewer(owner: o));

  Widget _row(BuildContext context, {required _Ring ring, required AvatarCfg avatar, required String name, required String sub, required VoidCallback onTap, Widget? trailing}) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ring == _Ring.fresh ? kGold : (ring == _Ring.seen ? kFg24 : Colors.transparent), width: 2.5)),
              child: PzAvatar(cfg: avatar, size: 52),
            ),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, style: TextStyle(color: kFg, fontSize: 17, fontWeight: FontWeight.w800)), const SizedBox(height: 2), Text(sub, style: TextStyle(color: kMuted))])),
            if (trailing != null) trailing,
          ]),
        ),
      );
}

enum _Ring { none, fresh, seen }
