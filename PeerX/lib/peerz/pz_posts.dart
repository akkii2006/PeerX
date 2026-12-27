import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_compress/video_compress.dart';
import 'package:video_player/video_player.dart';
import '../features/chat/chat_page.dart';
import 'pz_blog.dart';
import 'pz_avatar.dart';
import 'pz_home.dart';
import 'pz_store.dart';
import 'pz_theme.dart';
import 'pz_views.dart' show PzChatPage, PzStoryViewer, confirmDeletePzChat, openPzCameraFor;
import 'pz_widgets.dart';

String pzAgo(int ms) {
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inMinutes < 1) return 'now';
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  if (d.inHours < 24) return '${d.inHours}h';
  if (d.inDays < 7) return '${d.inDays}d';
  return '${(d.inDays / 7).floor()}w';
}

AvatarCfg pzAvatarOf(String id) {
  final pz = PeerZ.instance;
  if (id == pz.me) return pz.myAvatar;
  return pz.friends[id]?.avatar ?? AvatarCfg.fromName(id);
}

String pzNameOf(String id, {String fallback = ''}) {
  final pz = PeerZ.instance;
  if (id == pz.me) return pz.myName;
  if (pz.friends.containsKey(id)) return pz.nameOf(id);
  return fallback.isNotEmpty ? fallback : pz.nameOf(id);
}

void openPzProfile(BuildContext context, String id) => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => PzProfilePage(id: id)));

// ── Feed ─────────────────────────────────────────────────────────────────────

class PzPostsPage extends StatefulWidget {
  final double bottomInset;
  final bool active; // the page showing: new posts count as seen
  const PzPostsPage({super.key, this.bottomInset = 0, this.active = false});
  @override
  State<PzPostsPage> createState() => _PzPostsPageState();
}

class _PzPostsPageState extends State<PzPostsPage> {
  @override
  void initState() {
    super.initState();
    if (widget.active) _seen();
  }

  @override
  void didUpdateWidget(PzPostsPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      _seen();
      PeerZ.instance.refresh();
    }
  }

  void _seen() => WidgetsBinding.instance.addPostFrameCallback((_) => PeerZ.instance.markAllPostsSeen());

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return ListenableBuilder(
      listenable: PeerZ.instance,
      builder: (context, _) {
        final feed = PeerZ.instance.feed;
        if (widget.active) _seen();
        return Container(
          color: kBg,
          child: CustomScrollView(physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()), slivers: [
            // Pull down to catch up on posts friends made while I was away.
            CupertinoSliverRefreshControl(
              refreshTriggerPullDistance: 90,
              refreshIndicatorExtent: 50,
              onRefresh: () async {
                await PeerZ.instance.refresh();
              },
            ),
            SliverPadding(
              padding: EdgeInsets.only(top: mq.padding.top + 62),
              sliver: SliverToBoxAdapter(
                child: PzPageTitle(
                  'Posts',
                  trailing: GestureDetector(
                    onTap: () => newPzPost(context),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(color: kGold, borderRadius: BorderRadius.circular(100)),
                      child: const Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(CupertinoIcons.plus, color: Colors.black, size: 17),
                        SizedBox(width: 4),
                        Text('New post', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
            if (feed.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(40, 60, 40, 40),
                  child: Column(children: [
                    Text('📸', style: TextStyle(fontSize: 50)),
                    SizedBox(height: 12),
                    Text('No posts yet', style: TextStyle(color: kFg, fontSize: 19, fontWeight: FontWeight.w800)),
                    SizedBox(height: 6),
                    Text('Posts from you and your friends show up here', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
                  ]),
                ),
              ),
            SliverList.builder(itemCount: feed.length, itemBuilder: (_, i) => PzPostCard(post: feed[i], key: ValueKey(feed[i].id))),
            SliverToBoxAdapter(child: SizedBox(height: widget.bottomInset + 30)),
          ]),
        );
      },
    );
  }
}

Future<void> newPzPost(BuildContext context) async {
  List<XFile> picked;
  try {
    picked = await ImagePicker().pickMultipleMedia(limit: 10, imageQuality: 92);
  } catch (_) {
    return;
  }
  if (picked.isEmpty || !context.mounted) return;
  if (picked.length > 10) picked = picked.sublist(0, 10);
  await Navigator.of(context).push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => PzNewPostPage(files: [for (final x in picked) File(x.path)])));
}

// ── A post ───────────────────────────────────────────────────────────────────

class PzPostCard extends StatefulWidget {
  final PzPost post;
  const PzPostCard({super.key, required this.post});
  @override
  State<PzPostCard> createState() => _PzPostCardState();
}

class _PzPostCardState extends State<PzPostCard> {
  int _page = 0;
  bool _heart = false;

  PzPost get p => widget.post;

  void _like({bool onlyOn = false}) {
    final pz = PeerZ.instance;
    final liked = p.likes.contains(pz.me);
    if (onlyOn) {
      setState(() => _heart = true);
      Timer(const Duration(milliseconds: 700), () => mounted ? setState(() => _heart = false) : null);
      if (liked) return;
    }
    HapticFeedback.lightImpact();
    pz.toggleLike(p);
  }

  void _menu() {
    final pz = PeerZ.instance;
    final mine = p.from == pz.me;
    final muted = pz.mutedPosts.contains(p.id);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kCard,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (mine)
            ListTile(
              leading: Icon(CupertinoIcons.pencil, color: kFg),
              title: Text('Edit caption and location', style: TextStyle(color: kFg)),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => PzEditPostPage(post: p)));
              },
            ),
          if (mine)
            ListTile(
              leading: Icon(muted ? CupertinoIcons.bell : CupertinoIcons.bell_slash, color: kFg),
              title: Text(muted ? 'Turn on notifications for this post' : 'Turn off notifications for this post', style: TextStyle(color: kFg)),
              onTap: () {
                Navigator.pop(ctx);
                pz.setPostMuted(p.id, !muted);
              },
            ),
          if (mine)
            ListTile(
              leading: const Icon(CupertinoIcons.trash, color: kHot),
              title: const Text('Delete post', style: TextStyle(color: kHot, fontWeight: FontWeight.w700)),
              onTap: () async {
                Navigator.pop(ctx);
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (d) => AlertDialog(
                    backgroundColor: kCard,
                    title: Text('Delete this post?', style: TextStyle(color: kFg)),
                    content: Text('It comes off your friends\' phones too.', style: TextStyle(color: kFg70)),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(d, false), child: Text('Cancel', style: TextStyle(color: kFg70))),
                      TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete', style: TextStyle(color: kHot, fontWeight: FontWeight.w800))),
                    ],
                  ),
                );
                if (ok == true) await pz.deletePost(p);
              },
            ),
          ListTile(
            leading: Icon(CupertinoIcons.person_crop_circle, color: kFg),
            title: Text(mine ? 'My profile' : 'View profile', style: TextStyle(color: kFg)),
            onTap: () {
              Navigator.pop(ctx);
              openPzProfile(context, p.from);
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pz = PeerZ.instance;
    final liked = p.likes.contains(pz.me);
    final w = MediaQuery.of(context).size.width;
    final h = (w * 1.2).clamp(200.0, MediaQuery.of(context).size.height * 0.7);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Who, and where.
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 4, 8),
          child: Row(children: [
            GestureDetector(onTap: () => openPzProfile(context, p.from), child: PzAvatar(cfg: pzAvatarOf(p.from), size: 36)),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                onTap: () => openPzProfile(context, p.from),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(pzNameOf(p.from), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kFg, fontWeight: FontWeight.w800, fontSize: 15)),
                  if (p.place.isNotEmpty)
                    Row(children: [
                      Icon(CupertinoIcons.location_solid, color: kGold, size: 12),
                      const SizedBox(width: 3),
                      Flexible(child: Text(p.place, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kFg70, fontSize: 12.5))),
                    ]),
                ]),
              ),
            ),
            IconButton(icon: Icon(Icons.more_horiz, color: kFg), onPressed: _menu),
          ]),
        ),
        // The photos and videos.
        SizedBox(
          height: h,
          width: w,
          child: GestureDetector(
            onDoubleTap: () => _like(onlyOn: true),
            child: Stack(fit: StackFit.expand, children: [
              PageView.builder(
                itemCount: p.media.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => _PzMedia(path: p.media[i], blob: i < p.blobs.length ? p.blobs[i] : null, active: i == _page),
              ),
              if (p.media.length > 1)
                Positioned(
                  top: 10,
                  right: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(100)),
                    child: Text('${_page + 1}/${p.media.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                  ),
                ),
              Center(
                child: AnimatedScale(
                  scale: _heart ? 1 : 0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutBack,
                  child: const Icon(CupertinoIcons.heart_fill, color: Colors.white, size: 96, shadows: [Shadow(blurRadius: 20, color: Colors.black45)]),
                ),
              ),
            ]),
          ),
        ),
        // Like, comment, and the dots.
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 14, 0),
          child: Row(children: [
            IconButton(
              icon: Icon(liked ? CupertinoIcons.heart_fill : CupertinoIcons.heart, color: liked ? kHot : kFg, size: 27),
              onPressed: _like,
            ),
            IconButton(icon: Icon(CupertinoIcons.chat_bubble, color: kFg, size: 25), onPressed: () => showPzComments(context, p)),
            const Spacer(),
            if (p.media.length > 1)
              Row(children: [
                for (var i = 0; i < p.media.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: i == _page ? 8 : 6,
                    height: i == _page ? 8 : 6,
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    decoration: BoxDecoration(color: i == _page ? kGold : kFg30, shape: BoxShape.circle),
                  ),
              ]),
            const Spacer(),
            const SizedBox(width: 96),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (p.likes.isNotEmpty)
              GestureDetector(
                onTap: () => _likers(context, p),
                child: Text('${p.likes.length} ${p.likes.length == 1 ? 'like' : 'likes'}', style: TextStyle(color: kFg, fontWeight: FontWeight.w800)),
              ),
            if (p.caption.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '${pzNameOf(p.from)}  ', style: const TextStyle(fontWeight: FontWeight.w800)),
                  TextSpan(text: p.caption),
                ]), style: TextStyle(color: kFg, fontSize: 14.5, height: 1.3)),
              ),
            if (p.comments.isNotEmpty)
              GestureDetector(
                onTap: () => showPzComments(context, p),
                child: Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(p.comments.length == 1 ? 'View 1 comment' : 'View all ${p.comments.length} comments', style: TextStyle(color: kMuted)),
                ),
              ),
            Padding(padding: const EdgeInsets.only(top: 4), child: Text(p.edited ? '${pzAgo(p.at)} · edited' : pzAgo(p.at), style: TextStyle(color: kFg38, fontSize: 12))),
          ]),
        ),
      ]),
    );
  }
}

void _likers(BuildContext context, PzPost p) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: kCard,
    builder: (_) => SafeArea(
      child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
        Text('Likes', style: TextStyle(color: kFg, fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        for (final id in p.likes)
          ListTile(
            leading: PzAvatar(cfg: pzAvatarOf(id), size: 38),
            title: Text(pzNameOf(id), style: TextStyle(color: kFg)),
            onTap: () {
              Navigator.pop(context);
              openPzProfile(context, id);
            },
          ),
      ]),
    ),
  );
}

/// One photo or video of a post. A video plays (muted, looping) while it is the one showing.
class _PzMedia extends StatefulWidget {
  final String path;
  final bool active;
  final PzBlob? blob;
  const _PzMedia({required this.path, required this.active, this.blob});
  @override
  State<_PzMedia> createState() => _PzMediaState();
}

class _PzMediaState extends State<_PzMedia> {
  VideoPlayerController? _v;
  bool _muted = true;

  bool get _isVideo => PzPost.isVideoPath(widget.path);

  @override
  void initState() {
    super.initState();
    _setup();
  }

  @override
  void didUpdateWidget(_PzMedia old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) {
      _v?.dispose();
      _v = null;
      _setup();
    } else if (old.active != widget.active) {
      widget.active ? _v?.play() : _v?.pause();
    }
  }

  void _setup() {
    if (!_isVideo || widget.path.isEmpty) return;
    final v = VideoPlayerController.file(File(widget.path));
    _v = v;
    v.initialize().then((_) async {
      if (!mounted || _v != v) return;
      await v.setLooping(true);
      await v.setVolume(0);
      if (widget.active) await v.play();
      if (mounted) setState(() {});
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _v?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.path.isEmpty) return PzComing(blob: widget.blob);
    if (!_isVideo) {
      return ColoredBox(
        color: Colors.black,
        child: Image.file(File(widget.path), fit: BoxFit.cover, cacheWidth: 1400, errorBuilder: (_, __, ___) => const Center(child: Icon(CupertinoIcons.photo, color: Colors.white24, size: 40))),
      );
    }
    final v = _v;
    return GestureDetector(
      onTap: () {
        if (v == null) return;
        setState(() => _muted = !_muted);
        v.setVolume(_muted ? 0 : 1);
      },
      child: ColoredBox(
        color: Colors.black,
        child: Stack(fit: StackFit.expand, children: [
          if (v != null && v.value.isInitialized)
            ClipRect(child: FittedBox(fit: BoxFit.cover, child: SizedBox(width: v.value.size.width, height: v.value.size.height, child: VideoPlayer(v))))
          else
            const Center(child: CupertinoActivityIndicator(color: Colors.white)),
          Positioned(
            right: 12,
            bottom: 12,
            child: Container(
              width: 30,
              height: 30,
              decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
              child: Icon(_muted ? CupertinoIcons.speaker_slash_fill : CupertinoIcons.speaker_2_fill, color: Colors.white, size: 15),
            ),
          ),
        ]),
      ),
    );
  }
}

// ── Comments ─────────────────────────────────────────────────────────────────

Future<void> showPzComments(BuildContext context, PzPost p) {
  if (p.from == PeerZ.instance.me) PeerZ.instance.markPostSeen(p);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kCard,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => _Comments(post: p),
  );
}

class _Comments extends StatefulWidget {
  final PzPost post;
  const _Comments({required this.post});
  @override
  State<_Comments> createState() => _CommentsState();
}

class _CommentsState extends State<_Comments> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    HapticFeedback.selectionClick();
    final messenger = ScaffoldMessenger.of(context);
    _text.clear();
    final err = await PeerZ.instance.addComment(widget.post, t);
    if (err == null) return;
    messenger.showSnackBar(SnackBar(content: Text(err)));
    if (mounted && _text.text.isEmpty) _text.text = t; // give the words back
  }

  Future<void> _delete(PzComment c) async {
    final pz = PeerZ.instance;
    if (!pz.canDeleteComment(widget.post, c)) return;
    HapticFeedback.mediumImpact();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: kBg,
        title: Text('Delete comment?', style: TextStyle(color: kFg)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text('Cancel', style: TextStyle(color: kFg70))),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete', style: TextStyle(color: kHot, fontWeight: FontWeight.w800))),
        ],
      ),
    );
    if (ok == true) await pz.deleteComment(widget.post, c);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: SizedBox(
        height: mq.size.height * 0.7,
        child: ListenableBuilder(
          listenable: PeerZ.instance,
          builder: (context, _) {
            final pz = PeerZ.instance;
            final list = widget.post.comments;
            return Column(children: [
              const SizedBox(height: 10),
              Container(width: 40, height: 4, decoration: BoxDecoration(color: kFg24, borderRadius: BorderRadius.circular(2))),
              Padding(padding: EdgeInsets.all(12), child: Text('Comments', style: TextStyle(color: kFg, fontWeight: FontWeight.w900, fontSize: 17))),
              Divider(height: 1, color: kLine),
              Expanded(
                child: list.isEmpty
                    ? Center(child: Text('No comments yet', style: TextStyle(color: kMuted)))
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final c = list[i];
                          return InkWell(
                            onLongPress: pz.canDeleteComment(widget.post, c) ? () => _delete(c) : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                GestureDetector(
                                  onTap: () {
                                    Navigator.pop(context);
                                    openPzProfile(context, c.from);
                                  },
                                  child: PzAvatar(cfg: pzAvatarOf(c.from), size: 34),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Row(children: [
                                      Flexible(child: Text(pzNameOf(c.from, fallback: c.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kFg, fontWeight: FontWeight.w800, fontSize: 13.5))),
                                      const SizedBox(width: 6),
                                      Text(pzAgo(c.at), style: TextStyle(color: kFg38, fontSize: 12)),
                                    ]),
                                    const SizedBox(height: 2),
                                    Text(c.text, style: TextStyle(color: kFg, fontSize: 14.5)),
                                  ]),
                                ),
                                if (pz.canDeleteComment(widget.post, c))
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(CupertinoIcons.trash, color: kFg38, size: 17),
                                    onPressed: () => _delete(c),
                                  ),
                              ]),
                            ),
                          );
                        },
                      ),
              ),
              Divider(height: 1, color: kLine),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(children: [
                    PzAvatar(cfg: pz.myAvatar, size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _text,
                        maxLength: 500,
                        style: TextStyle(color: kFg),
                        textCapitalization: TextCapitalization.sentences,
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(counterText: '', hintText: 'Add a comment', hintStyle: TextStyle(color: kFg38), filled: true, fillColor: kBg, isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), border: OutlineInputBorder(borderRadius: BorderRadius.circular(100), borderSide: BorderSide.none)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(onTap: _send, child: Container(width: 40, height: 40, decoration: BoxDecoration(color: kGold, shape: BoxShape.circle), child: const Icon(CupertinoIcons.arrow_up, color: Colors.black, size: 19))),
                  ]),
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

// ── New post ─────────────────────────────────────────────────────────────────

class PzNewPostPage extends StatefulWidget {
  final List<File> files;
  const PzNewPostPage({super.key, required this.files});
  @override
  State<PzNewPostPage> createState() => _PzNewPostPageState();
}

class _PzNewPostPageState extends State<PzNewPostPage> {
  final _caption = TextEditingController();
  final _place = TextEditingController();
  late final List<File> _files = List.of(widget.files);
  double? _progress;
  int _page = 0;

  @override
  void dispose() {
    _caption.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _addMore() async {
    if (_files.length >= 10) return;
    try {
      final more = await ImagePicker().pickMultipleMedia(limit: 10 - _files.length, imageQuality: 92);
      if (!mounted || more.isEmpty) return;
      setState(() => _files.addAll(more.take(10 - _files.length).map((x) => File(x.path))));
    } catch (_) {}
  }

  Future<void> _share() async {
    if (_progress != null || _files.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _progress = 0);
    final err = await PeerZ.instance.createPost(_files, caption: _caption.text, place: _place.text, onProgress: (v) => mounted ? setState(() => _progress = v) : null);
    if (!mounted) return;
    if (err != null) {
      setState(() => _progress = null);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    HapticFeedback.mediumImpact();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kBg,
        foregroundColor: kFg,
        elevation: 0,
        title: const Text('New post', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: TextButton(
              onPressed: _progress == null ? _share : null,
              child: _progress == null
                  ? Text('Share', style: TextStyle(color: kGold, fontWeight: FontWeight.w900, fontSize: 17))
                  : SizedBox(width: 22, height: 22, child: CircularProgressIndicator(value: _progress == 0 ? null : _progress, strokeWidth: 2.5, color: kGold)),
            ),
          ),
        ],
      ),
      body: ListView(children: [
        SizedBox(
          height: (w * 1.0).clamp(200.0, 520.0),
          child: Stack(children: [
            PageView.builder(
              itemCount: _files.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, i) => Stack(fit: StackFit.expand, children: [
                PzThumb(path: _files[i].path),
                if (_files.length > 1 && _progress == null)
                  Positioned(
                    top: 10,
                    left: 10,
                    child: GestureDetector(
                      onTap: () => setState(() {
                        _files.removeAt(i);
                        _page = _page.clamp(0, (_files.length - 1).clamp(0, 9));
                      }),
                      child: Container(width: 32, height: 32, decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle), child: const Icon(CupertinoIcons.xmark, color: Colors.white, size: 16)),
                    ),
                  ),
              ]),
            ),
            if (_files.length > 1)
              Positioned(
                top: 10,
                right: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(100)),
                  child: Text('${_page + 1}/${_files.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                ),
              ),
          ]),
        ),
        if (_files.length < 10 && _progress == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: OutlinedButton.icon(
              onPressed: _addMore,
              icon: const Icon(CupertinoIcons.plus, size: 18),
              label: Text('Add more (${_files.length}/10)', style: const TextStyle(fontWeight: FontWeight.w800)),
              style: OutlinedButton.styleFrom(foregroundColor: kGold, side: BorderSide(color: kLine), padding: const EdgeInsets.symmetric(vertical: 12)),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const PzFieldLabel('Caption'),
            TextField(controller: _caption, maxLength: 2200, minLines: 2, maxLines: 6, style: TextStyle(color: kFg, fontSize: 16), textCapitalization: TextCapitalization.sentences, decoration: pzFieldDecoration('Write a caption')),
            const PzFieldLabel('Location'),
            TextField(controller: _place, maxLength: 80, style: TextStyle(color: kFg, fontSize: 16), textCapitalization: TextCapitalization.words, decoration: pzFieldDecoration('Add a place').copyWith(prefixIcon: Icon(CupertinoIcons.location_solid, color: kGold, size: 18))),
          ]),
        ),
      ]),
    );
  }
}

/// A still of a photo or video (a video shows its first frame and a play mark).
class PzThumb extends StatefulWidget {
  final String path;
  final double? cache;
  const PzThumb({super.key, required this.path, this.cache});
  @override
  State<PzThumb> createState() => _PzThumbState();
}

final _thumbs = <String, Future<File?>>{};

class _PzThumbState extends State<PzThumb> {
  @override
  Widget build(BuildContext context) {
    final p = widget.path;
    if (p.isEmpty) return ColoredBox(color: kCard, child: Center(child: CupertinoActivityIndicator(color: kFg)));
    final cw = widget.cache?.round();
    if (!PzPost.isVideoPath(p)) {
      return ColoredBox(color: Colors.black, child: Image.file(File(p), fit: BoxFit.cover, cacheWidth: cw ?? 1200, errorBuilder: (_, __, ___) => const SizedBox()));
    }
    final f = _thumbs[p] ??= VideoCompress.getFileThumbnail(p, quality: 60).then<File?>((x) => x).catchError((_) => null);
    return ColoredBox(
      color: Colors.black,
      child: Stack(fit: StackFit.expand, children: [
        FutureBuilder<File?>(
          future: f,
          builder: (_, s) => s.data == null ? const SizedBox() : Image.file(s.data!, fit: BoxFit.cover, cacheWidth: cw ?? 800, errorBuilder: (_, __, ___) => const SizedBox()),
        ),
        const Center(child: Icon(CupertinoIcons.play_fill, color: Colors.white, size: 30, shadows: [Shadow(blurRadius: 10, color: Colors.black54)])),
      ]),
    );
  }
}

// ── Profiles ─────────────────────────────────────────────────────────────────

class PzProfilePage extends StatefulWidget {
  final String id;
  const PzProfilePage({super.key, required this.id});
  @override
  State<PzProfilePage> createState() => _PzProfilePageState();
}

class _PzProfilePageState extends State<PzProfilePage> {
  String get id => widget.id;
  List<String>? _following; // their friends, when I may see them

  @override
  void initState() {
    super.initState();
    PeerZ.instance.noteProfile(id);
    _load();
  }

  Future<void> _load() async {
    final r = await PeerZ.instance.userPage(id);
    if (mounted && r != null) setState(() {
      _following = r.following;
    });
  }

  Future<bool> _confirm(BuildContext context, String title, String body, String yes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: Text(title, style: TextStyle(color: kFg)),
        content: body.isEmpty ? null : Text(body, style: TextStyle(color: kFg70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: TextStyle(color: kFg70))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes, style: const TextStyle(color: kHot, fontWeight: FontWeight.w800))),
        ],
      ),
    );
    return ok == true;
  }

  void _list(String title, List<String>? ids) {
    if (ids == null) return;
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => PzPeoplePage(title: title, ids: () => ids)));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PeerZ.instance,
      builder: (context, _) {
        final pz = PeerZ.instance;
        final me = id == pz.me;
        final f = pz.friends[id];
        final mutual = f?.friends ?? false;
        final see = me || mutual;
        final posts = see ? pz.postsOf(id) : const <PzPost>[];
        final blogs = see ? (pz.posts.where((p) => p.blog && p.from == id && (p.ready || p.from == pz.me)).toList()..sort((a, b) => b.at.compareTo(a.at))) : const <PzPost>[];
        final bio = me ? pz.myBio : (f?.bio ?? '');
        final username = me ? pz.username : (f?.username ?? '');
        final hasStory = pz.storiesOf(id).isNotEmpty;
        final peerx = pz.contacts[id];
        final theirs = me ? [for (final x in pz.friendList) x.id] : _following;
        void openStory() => openPzStory(context, id, (o) => PzStoryViewer(owner: o));

        Widget button(String t, VoidCallback tap, {bool gold = false, IconData? icon}) => SizedBox(
              height: 46,
              width: double.infinity,
              child: FilledButton(
                onPressed: tap,
                style: FilledButton.styleFrom(backgroundColor: gold ? kGold : kCard, foregroundColor: gold ? Colors.black : kFg, padding: const EdgeInsets.symmetric(horizontal: 10), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 7)],
                  Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                ]),
              ),
            );
        Widget row2(Widget a, Widget b) => Row(children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: b)]);

        Widget followButton() {
          if (pz.blocked.contains(id)) return button('Unblock', () => pzDo(context, () => pz.unblock(id)));
          if (mutual) {
            return button('Friends', () async {
              if (await _confirm(context, 'Remove ${pzNameOf(id)}?', 'You stop being friends.', 'Remove') && context.mounted) await pzDo(context, () => pz.removeFriend(id));
            }, icon: CupertinoIcons.checkmark_alt);
          }
          if (f?.mine == 'req') return button('Requested. Tap to cancel', () => pzDo(context, () => pz.unfollow(id)), icon: CupertinoIcons.clock);
          return button('Add friend', () => pzDo(context, () => pz.follow(id)), gold: true, icon: CupertinoIcons.person_add_solid);
        }

        return Scaffold(
          backgroundColor: kBg,
          appBar: AppBar(
            backgroundColor: kBg,
            foregroundColor: kFg,
            elevation: 0,
            title: Text(username.isEmpty ? pzNameOf(id) : '@$username', style: const TextStyle(fontWeight: FontWeight.w900)),
            actions: [
              if (me) IconButton(icon: const Icon(CupertinoIcons.gear_solid), onPressed: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const PzSettingsPage()))),
              if (!me)
                PopupMenuButton<String>(
                  color: kCard,
                  iconColor: kFg,
                  onSelected: (v) async {
                    if (v == 'remove' && await _confirm(context, 'Remove this friend?', 'You stop being friends.', 'Remove') && context.mounted) await pzDo(context, () => pz.removeFriend(id));
                    if (v == 'block' && await _confirm(context, 'Block ${pzNameOf(id)}?', 'You won\'t see each other on PeerZ.', 'Block') && context.mounted) await pzDo(context, () => pz.block(id));
                  },
                  itemBuilder: (_) => [
                    if (mutual) PopupMenuItem(value: 'remove', child: Text('Remove friend', style: TextStyle(color: kFg))),
                    if (!pz.blocked.contains(id)) const PopupMenuItem(value: 'block', child: Text('Block', style: TextStyle(color: kHot))),
                  ],
                ),
            ],
          ),
          body: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    // A ring means a story: tap the picture to watch it.
                    PzRingAvatar(id: id, size: 86, onTap: hasStory ? openStory : null),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Row(children: [
                        for (final (n, label, tap) in [
                          ('${see ? posts.length : (f?.postCount ?? 0)}', 'posts', null as VoidCallback?),
                          ('${me ? theirs!.length : (f?.following ?? 0)}', 'friends', () => _list('Friends', theirs)),
                        ])
                          Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: tap, child: FittedBox(fit: BoxFit.scaleDown, child: _stat(n, label)))),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Text(pzNameOf(id), style: TextStyle(color: kFg, fontWeight: FontWeight.w900, fontSize: 19)),
                  if (bio.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(bio, style: TextStyle(color: kFg, fontSize: 15, height: 1.3))),
                  if (!me && mutual) Padding(padding: const EdgeInsets.only(top: 14), child: PzStreakCard(friend: f!)),
                  const SizedBox(height: 16),
                  if (me)
                    row2(button('Edit profile', () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const PzEditProfilePage())), icon: CupertinoIcons.pencil), button('New post', () => newPzPost(context), gold: true, icon: CupertinoIcons.plus))
                  else ...[
                    if (f?.theirs == 'req') ...[
                      Text('Sent you a friend request', style: TextStyle(color: kGold, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      row2(button('Accept', () => pzDo(context, () => pz.approve(id)), gold: true), button('Decline', () => pzDo(context, () => pz.decline(id)))),
                    ] else
                      followButton(),
                    if (mutual) ...[
                      const SizedBox(height: 10),
                      row2(
                        button('Message', () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => PzChatPage(peer: id))), icon: CupertinoIcons.chat_bubble_fill),
                        button('Send a Pzzz', () => openPzCameraFor(context, id), icon: CupertinoIcons.camera_fill),
                      ),
                    ],
                    if (pz.pxWants.contains(id)) ...[
                      const SizedBox(height: 10),
                      PzPeerxAsk(id: id),
                    ],
                    if (peerx == null && mutual) ...[
                      const SizedBox(height: 10),
                      pz.pxRefused(id)
                          ? button('Said no. Ask again tomorrow', () {}, icon: CupertinoIcons.clock)
                          : pz.pxAsked(id)
                          ? button('Asked to add on PeerX', () {}, icon: CupertinoIcons.clock)
                          : button('Add on PeerX', () => pzDo(context, () => pz.pxAsk(id)), icon: CupertinoIcons.person_badge_plus),
                    ],
                    if (peerx != null) ...[
                      const SizedBox(height: 10),
                      button('Message on PeerX', () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => ChatPage(conversationId: peerx)))),
                    ],
                  ],
                ]),
              ),
            ),
            if (!me && f != null && mutual)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Material(color: kCard, borderRadius: BorderRadius.circular(18), clipBehavior: Clip.antiAlias, child: Column(children: [
                    SwitchListTile(
                      activeThumbColor: Colors.black,
                      activeTrackColor: kGold,
                      secondary: Icon(CupertinoIcons.bell_fill, color: kFg70),
                      title: Text('Notifications', style: TextStyle(color: kFg, fontWeight: FontWeight.w600)),
                      value: !f.muted,
                      onChanged: (v) => pz.setFriendMuted(id, !v),
                    ),
                    if (mutual) ...[
                      Divider(height: 1, color: kLine),
                      ListTile(
                        leading: Icon(CupertinoIcons.trash, color: kFg70),
                        title: Text('Clear chat', style: TextStyle(color: kFg, fontWeight: FontWeight.w600)),
                        onTap: () => confirmDeletePzChat(context, id),
                      ),
                    ],
                  ])),
                ),
              ),
            SliverToBoxAdapter(child: Divider(height: 1, color: kLine)),
            if (!see)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(40),
                  child: Column(children: [
                    Icon(CupertinoIcons.lock_fill, color: kMuted, size: 34),
                    const SizedBox(height: 10),
                    Text('Add them as a friend to see their posts', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
                  ]),
                ),
              )
            else if (posts.isEmpty)
              SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(40), child: Center(child: Text('No posts yet', style: TextStyle(color: kMuted)))))
            else
              SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2),
                itemCount: posts.length,
                itemBuilder: (_, i) {
                  final p = posts[i];
                  return GestureDetector(
                    onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => PzPostPage(post: p))),
                    child: Stack(fit: StackFit.expand, children: [
                      PzThumb(path: p.media.isEmpty ? '' : p.media.first, cache: 400),
                      if (p.media.length > 1) const Positioned(top: 6, right: 6, child: Icon(CupertinoIcons.square_on_square, color: Colors.white, size: 17, shadows: [Shadow(blurRadius: 6, color: Colors.black54)])),
                      if (p.from == pz.me && p.fresh > 0)
                        Positioned(
                          left: 6,
                          bottom: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(color: kHot, borderRadius: BorderRadius.circular(100)),
                            child: Text('${p.fresh}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
                          ),
                        ),
                    ]),
                  );
                },
              ),
            // Blogs, under the posts. On my own page, a way to write one.
            if (see) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 8, 6),
                  child: Row(children: [
                    Text('BLOGS', style: TextStyle(color: kMuted, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: 1)),
                    const Spacer(),
                    if (id == pz.me)
                      TextButton.icon(
                        key: const ValueKey('pz-new-blog'),
                        onPressed: () => Navigator.of(context).push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const PzWriteBlogPage())),
                        icon: Icon(CupertinoIcons.square_pencil, color: kGold, size: 18),
                        label: Text('New blog', style: TextStyle(color: kGold, fontWeight: FontWeight.w800)),
                      ),
                  ]),
                ),
              ),
              if (blogs.isEmpty)
                SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 10), child: Text('No blogs yet', style: TextStyle(color: kMuted))))
              else
                SliverList.builder(itemCount: blogs.length, itemBuilder: (_, i) => PzBlogCard(key: ValueKey(blogs[i].id), post: blogs[i])),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
          ]),
        );
      },
    );
  }

  Widget _stat(String n, String label, {bool show = true}) => Column(children: [
        Text(show ? n : '-', style: TextStyle(color: kFg, fontWeight: FontWeight.w900, fontSize: 18)),
        Text(label, style: TextStyle(color: kMuted, fontSize: 13)),
      ]);
}

/// One post on its own page (from a profile).
class PzPostPage extends StatelessWidget {
  final PzPost post;
  const PzPostPage({super.key, required this.post});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PeerZ.instance,
      builder: (context, _) {
        final gone = !PeerZ.instance.posts.contains(post);
        if (!gone && post.from == PeerZ.instance.me) WidgetsBinding.instance.addPostFrameCallback((_) => PeerZ.instance.markPostSeen(post));
        return Scaffold(
          backgroundColor: kBg,
          appBar: AppBar(backgroundColor: kBg, foregroundColor: kFg, elevation: 0, title: const Text('Post', style: TextStyle(fontWeight: FontWeight.w900))),
          body: gone ? Center(child: Text('This post was deleted', style: TextStyle(color: kMuted))) : ListView(children: [PzPostCard(post: post)]),
        );
      },
    );
  }
}

/// My name, bio and avatar.
class PzEditProfilePage extends StatefulWidget {
  const PzEditProfilePage({super.key});
  @override
  State<PzEditProfilePage> createState() => _PzEditProfilePageState();
}

class _PzEditProfilePageState extends State<PzEditProfilePage> {
  late final _name = TextEditingController(text: PeerZ.instance.myName);
  late final _bio = TextEditingController(text: PeerZ.instance.myBio);
  late final _user = TextEditingController(text: PeerZ.instance.username);
  late AvatarCfg _avatar = PeerZ.instance.myAvatar;

  @override
  void dispose() {
    _name.dispose();
    _user.dispose();
    _debounce?.cancel();
    _bio.dispose();
    super.dispose();
  }

  Timer? _debounce;
  String _note = '';
  bool _bad = false;
  int _asked = 0;

  void _check(String v) {
    _debounce?.cancel();
    final n = v.trim().toLowerCase();
    final ask = ++_asked;
    setState(() {
      _bad = false;
      _note = '';
    });
    if (n == PeerZ.instance.username || n.isEmpty) return;
    if (!RegExp(r'^[a-z0-9_.]{3,20}$').hasMatch(n)) {
      setState(() {
        _bad = true;
        _note = '3 to 20 letters, numbers, dots or underscores';
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 450), () async {
      try {
        final free = await PeerZ.instance.usernameFree(n);
        if (mounted && ask == _asked) {
          setState(() {
            _bad = !free;
            _note = free ? '@$n is free' : '@$n is taken';
          });
        }
      } on PzApiError catch (_) {}
    });
  }

  Future<void> _save() async {
    final n = _name.text.trim();
    final u = _user.text.trim().toLowerCase();
    final messenger = ScaffoldMessenger.of(context);
    final err = await PeerZ.instance.setProfile(name: n.isEmpty ? null : n, bio: _bio.text, avatar: _avatar, username: u == PeerZ.instance.username ? null : u);
    if (err != null) {
      messenger.showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kBg,
        foregroundColor: kFg,
        elevation: 0,
        title: const Text('Edit profile', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [TextButton(onPressed: _save, child: Text('Save', style: TextStyle(color: kGold, fontWeight: FontWeight.w900, fontSize: 17)))],
      ),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Center(
          child: GestureDetector(
            onTap: () async {
              final r = await Navigator.of(context).push<AvatarCfg>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => AvatarEditor(start: _avatar)));
              if (r != null) setState(() => _avatar = r);
            },
            child: Stack(clipBehavior: Clip.none, children: [
              PzAvatar(cfg: _avatar, size: 130, round: false),
              Positioned(right: -6, bottom: -6, child: Container(width: 40, height: 40, decoration: BoxDecoration(color: kGold, shape: BoxShape.circle, border: Border.all(color: kBg, width: 3)), child: const Icon(CupertinoIcons.pencil, color: Colors.black, size: 18))),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        const PzFieldLabel('Username'),
        TextField(controller: _user, maxLength: 20, autocorrect: false, style: TextStyle(color: kFg, fontSize: 16), decoration: pzFieldDecoration('username').copyWith(prefixText: '@ ', counterText: ''), onChanged: _check),
        if (_note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6, left: 4), child: Text(_note, style: TextStyle(color: _bad ? kHot : kGold, fontWeight: FontWeight.w700))),
        const PzFieldLabel('Name'),
        TextField(controller: _name, maxLength: 24, style: TextStyle(color: kFg, fontSize: 16), decoration: pzFieldDecoration('Your name')),
        const PzFieldLabel('Bio'),
        TextField(controller: _bio, maxLength: 150, minLines: 3, maxLines: 5, style: TextStyle(color: kFg, fontSize: 16), textCapitalization: TextCapitalization.sentences, decoration: pzFieldDecoration('Tell people about you')),
      ]),
    );
  }
}


/// Changes a post's caption and location.
class PzEditPostPage extends StatefulWidget {
  final PzPost post;
  const PzEditPostPage({super.key, required this.post});
  @override
  State<PzEditPostPage> createState() => _PzEditPostPageState();
}

class _PzEditPostPageState extends State<PzEditPostPage> {
  late final _caption = TextEditingController(text: widget.post.caption);
  late final _place = TextEditingController(text: widget.post.place);

  @override
  void dispose() {
    _caption.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await PeerZ.instance.editPost(widget.post, caption: _caption.text, place: _place.text);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.post;
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kBg,
        foregroundColor: kFg,
        elevation: 0,
        title: const Text('Edit post', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [TextButton(onPressed: _save, child: Text('Save', style: TextStyle(color: kGold, fontWeight: FontWeight.w900, fontSize: 17)))],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 30), children: [
        SizedBox(height: 220, child: ClipRRect(borderRadius: BorderRadius.circular(18), child: PzThumb(path: p.media.isEmpty ? '' : p.media.first, cache: 700))),
        const PzFieldLabel('Caption'),
        TextField(controller: _caption, maxLength: 2200, minLines: 3, maxLines: 8, style: TextStyle(color: kFg, fontSize: 16), textCapitalization: TextCapitalization.sentences, decoration: pzFieldDecoration('Write a caption')),
        const PzFieldLabel('Location'),
        TextField(controller: _place, maxLength: 80, style: TextStyle(color: kFg, fontSize: 16), textCapitalization: TextCapitalization.words, decoration: pzFieldDecoration('Add a place').copyWith(prefixIcon: Icon(CupertinoIcons.location_solid, color: kGold, size: 18))),
      ]),
    );
  }
}


/// The streak with one friend: how long it is, who has sent since it last grew,
/// and how long is left before it runs out.
class PzStreakCard extends StatefulWidget {
  final PzFriend friend;
  const PzStreakCard({super.key, required this.friend});
  @override
  State<PzStreakCard> createState() => _PzStreakCardState();
}

class _PzStreakCardState extends State<PzStreakCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 20), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String _left(int ms) {
    final d = Duration(milliseconds: ms.clamp(0, 1 << 40));
    if (d.inHours >= 1) return '${d.inHours}h ${d.inMinutes % 60}m';
    return '${d.inMinutes.clamp(1, 59)}m';
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.friend;
    final name = pzNameOf(f.id);
    final n = f.streak;
    final left = f.streakEnds - DateTime.now().millisecondsSinceEpoch;
    final urgent = n > 0 && left < 6 * 3600 * 1000;
    Widget who(String label, bool sent) => Expanded(
          child: Row(children: [
            Icon(sent ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle, color: sent ? kGold : kFg38, size: 19),
            const SizedBox(width: 7),
            Flexible(child: Text(sent ? '$label sent' : '$label not yet', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: sent ? kFg : kFg54, fontWeight: FontWeight.w700, fontSize: 14))),
          ]),
        );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(18), border: urgent ? Border.all(color: kHot.withValues(alpha: 0.6)) : null),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(n > 0 ? '🔥' : '✨', style: const TextStyle(fontSize: 26)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n > 0 ? '$n day${n == 1 ? '' : 's'} streak' : 'No streak yet', style: TextStyle(color: kFg, fontWeight: FontWeight.w900, fontSize: 17)),
              Text(
                n > 0 ? (urgent ? 'Ends in ${_left(left)}. Send something!' : 'Ends in ${_left(left)} unless you both send') : 'Send each other a Pzzz or a chat to start one',
                style: TextStyle(color: urgent ? kHot : kMuted, fontSize: 13, fontWeight: urgent ? FontWeight.w700 : FontWeight.w400),
              ),
            ]),
          ),
        ]),
        if (n > 0) ...[
          const SizedBox(height: 12),
          Row(children: [who('You', f.iSent), const SizedBox(width: 8), who(name.split(' ').first, f.theySent)]),
        ],
      ]),
    );
  }
}
