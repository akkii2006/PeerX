import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'pz_avatar.dart';
import 'pz_posts.dart';
import 'pz_store.dart';
import 'pz_theme.dart';
import 'pz_widgets.dart';

/// Longest blog or reply, in characters.
const pzBlogLimit = 500;

// ── The Blog page ────────────────────────────────────────────────────────────

class PzBlogPage extends StatefulWidget {
  final double bottomInset;
  final bool active; // the page showing: new blogs count as seen
  const PzBlogPage({super.key, this.bottomInset = 0, this.active = false});
  @override
  State<PzBlogPage> createState() => _PzBlogPageState();
}

class _PzBlogPageState extends State<PzBlogPage> {
  @override
  void initState() {
    super.initState();
    if (widget.active) _seen();
  }

  @override
  void didUpdateWidget(PzBlogPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      _seen();
      PeerZ.instance.refresh();
    }
  }

  void _seen() => WidgetsBinding.instance.addPostFrameCallback((_) => PeerZ.instance.markAllPostsSeen(blogs: true));

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return ListenableBuilder(
      listenable: PeerZ.instance,
      builder: (context, _) {
        final feed = PeerZ.instance.blogFeed;
        if (widget.active) _seen();
        return Container(
          color: kBg,
          child: CustomScrollView(physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()), slivers: [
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
                  'Blog',
                  trailing: GestureDetector(
                    onTap: () => Navigator.of(context).push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const PzWriteBlogPage())),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(color: kGold, borderRadius: BorderRadius.circular(100)),
                      child: const Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(CupertinoIcons.pencil, color: Colors.black, size: 17),
                        SizedBox(width: 4),
                        Text('Write', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
            if (feed.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(40, 60, 40, 40),
                  child: Column(children: [
                    const Text('✍️', style: TextStyle(fontSize: 50)),
                    const SizedBox(height: 12),
                    Text('Nothing written yet', style: TextStyle(color: kFg, fontSize: 19, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text('Short thoughts from you and your friends show up here', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
                  ]),
                ),
              ),
            SliverList.builder(itemCount: feed.length, itemBuilder: (_, i) => PzBlogCard(post: feed[i], key: ValueKey(feed[i].id))),
            SliverToBoxAdapter(child: SizedBox(height: widget.bottomInset + 30)),
          ]),
        );
      },
    );
  }
}

// ── One blog in the list ─────────────────────────────────────────────────────

Future<bool> _ask(BuildContext context, String title, String body, String yes) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: kCard,
      title: Text(title, style: TextStyle(color: kFg)),
      content: Text(body, style: TextStyle(color: kFg70)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text('Cancel', style: TextStyle(color: kFg70))),
        TextButton(onPressed: () => Navigator.pop(d, true), child: Text(yes, style: const TextStyle(color: kHot, fontWeight: FontWeight.w800))),
      ],
    ),
  );
  return ok == true;
}

void _blogMenu(BuildContext context, PzPost p) {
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
            title: Text('Edit', style: TextStyle(color: kFg)),
            onTap: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => PzWriteBlogPage(edit: p)));
            },
          ),
        if (mine)
          ListTile(
            leading: Icon(muted ? CupertinoIcons.bell : CupertinoIcons.bell_slash, color: kFg),
            title: Text(muted ? 'Turn on notifications for this blog' : 'Turn off notifications for this blog', style: TextStyle(color: kFg)),
            onTap: () {
              Navigator.pop(ctx);
              pz.setPostMuted(p.id, !muted);
            },
          ),
        if (mine)
          ListTile(
            leading: const Icon(CupertinoIcons.trash, color: kHot),
            title: const Text('Delete', style: TextStyle(color: kHot, fontWeight: FontWeight.w700)),
            onTap: () async {
              Navigator.pop(ctx);
              if (await _ask(context, 'Delete this blog?', 'It comes off your friends\' phones too.', 'Delete')) await pz.deletePost(p);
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

void openPzThread(BuildContext context, PzPost p) => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => PzThreadPage(postId: p.id)));

/// The text and pictures of a blog, shared by the list and the thread page.
class _BlogBody extends StatelessWidget {
  final PzPost p;
  final bool full;
  const _BlogBody({required this.p, required this.full});

  @override
  Widget build(BuildContext context) {
    final media = p.media.where((m) => m.isNotEmpty).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (p.caption.isNotEmpty)
        full
            ? SelectableText(p.caption, style: TextStyle(color: kFg, fontSize: 18, height: 1.35))
            : Text(p.caption, maxLines: 12, overflow: TextOverflow.ellipsis, style: TextStyle(color: kFg, fontSize: 16.5, height: 1.35)),
      if (media.isNotEmpty) ...[
        const SizedBox(height: 10),
        LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          if (media.length == 1) {
            return ClipRRect(borderRadius: BorderRadius.circular(16), child: SizedBox(width: w, height: w * 0.75, child: PzThumb(path: media.first, cache: 900)));
          }
          final cell = (w - 6) / 2;
          return Wrap(spacing: 6, runSpacing: 6, children: [
            for (final m in media) ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(width: cell, height: cell * 0.8, child: PzThumb(path: m, cache: 500))),
          ]);
        }),
      ],
    ]);
  }
}

class PzBlogCard extends StatelessWidget {
  final PzPost post;
  const PzBlogCard({super.key, required this.post});

  @override
  Widget build(BuildContext context) {
    final pz = PeerZ.instance;
    final p = post;
    final liked = p.likes.contains(pz.me);
    return InkWell(
      onTap: () => openPzThread(context, p),
      child: Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: kLine, width: 0.5))),
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            GestureDetector(onTap: () => openPzProfile(context, p.from), child: PzAvatar(cfg: pzAvatarOf(p.from), size: 38)),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                onTap: () => openPzProfile(context, p.from),
                child: Row(children: [
                  Flexible(child: Text(pzNameOf(p.from), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kFg, fontWeight: FontWeight.w800, fontSize: 15.5))),
                  const SizedBox(width: 6),
                  Text(p.edited ? '${pzAgo(p.at)} · edited' : pzAgo(p.at), style: TextStyle(color: kFg38, fontSize: 13)),
                ]),
              ),
            ),
            IconButton(visualDensity: VisualDensity.compact, icon: Icon(Icons.more_horiz, color: kFg54), onPressed: () => _blogMenu(context, p)),
          ]),
          Padding(padding: const EdgeInsets.fromLTRB(48, 2, 8, 0), child: _BlogBody(p: p, full: false)),
          Padding(
            padding: const EdgeInsets.only(left: 38),
            child: Row(children: [
              _Act(
                icon: liked ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
                color: liked ? kHot : kFg54,
                n: p.likes.length,
                onTap: () {
                  HapticFeedback.lightImpact();
                  pz.toggleLike(p);
                },
              ),
              _Act(icon: CupertinoIcons.chat_bubble, color: kFg54, n: p.comments.length, onTap: () => openPzThread(context, p)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Act extends StatelessWidget {
  final IconData icon;
  final Color color;
  final int n;
  final VoidCallback onTap;
  const _Act({required this.icon, required this.color, required this.n, required this.onTap});
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(100),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: color, size: 20),
            if (n > 0) ...[const SizedBox(width: 5), Text('$n', style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 14))],
          ]),
        ),
      );
}

// ── The thread: a blog and every reply under it ──────────────────────────────

class PzThreadPage extends StatefulWidget {
  final String postId;
  const PzThreadPage({super.key, required this.postId});
  @override
  State<PzThreadPage> createState() => _PzThreadPageState();
}

class _PzThreadPageState extends State<PzThreadPage> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  PzComment? _to; // the reply I am answering (null: the blog itself)
  final _hidden = <String>{}; // replies whose answers are folded away

  @override
  void initState() {
    super.initState();
    final p = PeerZ.instance.post(widget.postId);
    if (p != null && p.from == PeerZ.instance.me) PeerZ.instance.markPostSeen(p);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _send(PzPost p) async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    HapticFeedback.lightImpact();
    final to = _to;
    final messenger = ScaffoldMessenger.of(context);
    _text.clear();
    setState(() => _to = null);
    _focus.unfocus();
    final err = await PeerZ.instance.addComment(p, t, parent: to?.id ?? '');
    if (err == null) return;
    messenger.showSnackBar(SnackBar(content: Text(err)));
    if (mounted && _text.text.isEmpty) {
      _text.text = t;
      setState(() => _to = to);
    }
  }

  /// The replies in reading order, each with how deep it sits.
  List<(PzComment, int)> _flat(PzPost p) {
    final ids = {for (final c in p.comments) c.id};
    final kids = <String, List<PzComment>>{};
    for (final c in p.comments) {
      final key = c.parent.isNotEmpty && ids.contains(c.parent) ? c.parent : '';
      (kids[key] ??= []).add(c);
    }
    for (final l in kids.values) {
      l.sort((a, b) => a.at.compareTo(b.at));
    }
    final out = <(PzComment, int)>[];
    void walk(String key, int depth) {
      for (final c in kids[key] ?? const <PzComment>[]) {
        out.add((c, depth));
        if (!_hidden.contains(c.id)) walk(c.id, depth + 1);
      }
    }
    walk('', 0);
    return out;
  }

  int _below(PzPost p, String id) {
    var n = 0;
    final seen = <String>{id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final c in p.comments) {
        if (c.parent.isNotEmpty && seen.contains(c.parent) && seen.add(c.id)) {
          n++;
          grew = true;
        }
      }
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PeerZ.instance,
      builder: (context, _) {
        final pz = PeerZ.instance;
        final p = pz.post(widget.postId);
        if (p == null) {
          return Scaffold(backgroundColor: kBg, appBar: AppBar(backgroundColor: kBg, foregroundColor: kFg, elevation: 0), body: Center(child: Text('This blog is gone', style: TextStyle(color: kMuted))));
        }
        final rows = _flat(p);
        final liked = p.likes.contains(pz.me);
        return Scaffold(
          backgroundColor: kBg,
          appBar: AppBar(
            backgroundColor: kBg,
            foregroundColor: kFg,
            elevation: 0,
            title: Text('Blog', style: TextStyle(fontWeight: FontWeight.w900, color: kFg)),
            actions: [IconButton(icon: const Icon(Icons.more_horiz), onPressed: () => _blogMenu(context, p))],
          ),
          body: Column(children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.only(bottom: 20), children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      GestureDetector(onTap: () => openPzProfile(context, p.from), child: PzAvatar(cfg: pzAvatarOf(p.from), size: 44)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(pzNameOf(p.from), style: TextStyle(color: kFg, fontWeight: FontWeight.w800, fontSize: 16.5)),
                          Text(p.edited ? '${pzAgo(p.at)} · edited' : pzAgo(p.at), style: TextStyle(color: kFg38, fontSize: 13)),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    _BlogBody(p: p, full: true),
                    const SizedBox(height: 10),
                    Row(children: [
                      _Act(
                        icon: liked ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
                        color: liked ? kHot : kFg54,
                        n: p.likes.length,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          pz.toggleLike(p);
                        },
                      ),
                      _Act(icon: CupertinoIcons.chat_bubble, color: kFg54, n: p.comments.length, onTap: () => _focus.requestFocus()),
                    ]),
                  ]),
                ),
                Divider(height: 1, color: kLine),
                if (rows.isEmpty)
                  Padding(padding: const EdgeInsets.all(36), child: Center(child: Text('No replies yet. Start the thread.', style: TextStyle(color: kMuted)))),
                for (final r in rows) _replyRow(context, p, r.$1, r.$2),
              ]),
            ),
            _composer(p),
          ]),
        );
      },
    );
  }

  Widget _replyRow(BuildContext context, PzPost p, PzComment c, int depth) {
    final pz = PeerZ.instance;
    final liked = c.likes.contains(pz.me);
    final shown = depth > 5 ? 5 : depth; // deeper replies stop sliding right
    final below = _below(p, c.id);
    final folded = _hidden.contains(c.id);
    return Container(
      padding: EdgeInsets.fromLTRB(16 + shown * 16.0, 10, 8, 6),
      decoration: BoxDecoration(border: Border(left: shown > 0 ? BorderSide(color: kLine, width: 2) : BorderSide.none), color: _to?.id == c.id ? kGold.withValues(alpha: 0.08) : null),
      margin: EdgeInsets.only(left: shown > 0 ? 8.0 : 0),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(onTap: () => openPzProfile(context, c.from), child: PzAvatar(cfg: pzAvatarOf(c.from), size: 30)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(pzNameOf(c.from, fallback: c.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kFg, fontWeight: FontWeight.w800, fontSize: 14.5))),
              const SizedBox(width: 6),
              Text(pzAgo(c.at), style: TextStyle(color: kFg38, fontSize: 12.5)),
            ]),
            const SizedBox(height: 2),
            SelectableText(c.text, style: TextStyle(color: kFg, fontSize: 15, height: 1.3)),
            Row(children: [
              _Act(
                icon: liked ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
                color: liked ? kHot : kFg54,
                n: c.likes.length,
                onTap: () {
                  HapticFeedback.selectionClick();
                  pz.toggleCommentLike(p, c);
                },
              ),
              InkWell(
                borderRadius: BorderRadius.circular(100),
                onTap: () {
                  setState(() => _to = c);
                  _focus.requestFocus();
                },
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), child: Text('Reply', style: TextStyle(color: kFg54, fontWeight: FontWeight.w700, fontSize: 13.5))),
              ),
              if (below > 0)
                InkWell(
                  borderRadius: BorderRadius.circular(100),
                  onTap: () => setState(() => folded ? _hidden.remove(c.id) : _hidden.add(c.id)),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), child: Text(folded ? 'Show $below ${below == 1 ? 'reply' : 'replies'}' : 'Hide replies', style: TextStyle(color: kGold, fontWeight: FontWeight.w700, fontSize: 13.5))),
                ),
              const Spacer(),
              if (pz.canDeleteComment(p, c))
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(CupertinoIcons.trash, color: kFg38, size: 17),
                  onPressed: () async {
                    final more = below > 0 ? ' and its $below ${below == 1 ? 'reply' : 'replies'}' : '';
                    if (await _ask(context, 'Delete this reply?', 'The reply$more will be removed for everyone.', 'Delete')) {
                      if (_to?.id == c.id) setState(() => _to = null);
                      await pz.deleteComment(p, c);
                    }
                  },
                ),
            ]),
          ]),
        ),
      ]),
    );
  }

  Widget _composer(PzPost p) {
    final bottom = MediaQuery.of(context).viewPadding.bottom;
    return Container(
      decoration: BoxDecoration(color: kBg, border: Border(top: BorderSide(color: kLine, width: 0.5))),
      padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + (MediaQuery.of(context).viewInsets.bottom > 0 ? 0 : bottom)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_to != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Expanded(child: Text('Replying to ${pzNameOf(_to!.from, fallback: _to!.name)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kGold, fontWeight: FontWeight.w700, fontSize: 13))),
              GestureDetector(onTap: () => setState(() => _to = null), child: Icon(CupertinoIcons.xmark_circle_fill, color: kFg38, size: 20)),
            ]),
          ),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: TextField(
              controller: _text,
              focusNode: _focus,
              maxLength: pzBlogLimit,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(color: kFg, fontSize: 15.5),
              decoration: pzFieldDecoration(_to == null ? 'Reply to this blog' : 'Write a reply').copyWith(counterText: '', isDense: true),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => _send(p),
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: _text.text.trim().isEmpty ? kFg12 : kGold, shape: BoxShape.circle),
              child: Icon(CupertinoIcons.arrow_up, color: _text.text.trim().isEmpty ? kFg38 : Colors.black, size: 20),
            ),
          ),
        ]),
      ]),
    );
  }
}

// ── Writing a blog ───────────────────────────────────────────────────────────

class PzWriteBlogPage extends StatefulWidget {
  final PzPost? edit; // an existing blog of mine: only its words change
  const PzWriteBlogPage({super.key, this.edit});
  @override
  State<PzWriteBlogPage> createState() => _PzWriteBlogPageState();
}

class _PzWriteBlogPageState extends State<PzWriteBlogPage> {
  late final _text = TextEditingController(text: widget.edit?.caption ?? '');
  final _files = <File>[];
  bool _busy = false;
  double _progress = 0;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final room = 4 - _files.length;
    if (room <= 0) return;
    try {
      final more = await ImagePicker().pickMultipleMedia(limit: room, imageQuality: 92);
      if (more.isEmpty || !mounted) return;
      setState(() => _files.addAll([for (final x in more.take(room)) File(x.path)]));
    } catch (_) {}
  }

  bool get _ok => widget.edit != null ? _text.text.trim().isNotEmpty : (_text.text.trim().isNotEmpty || _files.isNotEmpty);

  Future<void> _post() async {
    if (!_ok || _busy) return;
    final pz = PeerZ.instance;
    HapticFeedback.mediumImpact();
    if (widget.edit != null) {
      await pz.editPost(widget.edit!, caption: _text.text, place: '');
      if (mounted) Navigator.pop(context);
      return;
    }
    setState(() { _busy = true; _progress = 0; });
    final err = await pz.createPost(_files, caption: _text.text, blog: true, onProgress: (v) => mounted ? setState(() => _progress = v) : null);
    if (!mounted) return;
    if (err != null) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final n = _text.text.characters.length;
    final editing = widget.edit != null;
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kBg,
        foregroundColor: kFg,
        elevation: 0,
        leading: IconButton(icon: const Icon(CupertinoIcons.xmark), onPressed: _busy ? null : () => Navigator.pop(context)),
        title: Text(editing ? 'Edit blog' : 'New blog', style: const TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: GestureDetector(
                onTap: _post,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(color: _ok && !_busy ? kGold : kFg12, borderRadius: BorderRadius.circular(100)),
                  child: Text(editing ? 'Save' : 'Post', style: TextStyle(color: _ok && !_busy ? Colors.black : kFg38, fontWeight: FontWeight.w900)),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Stack(children: [
        ListView(padding: const EdgeInsets.all(16), children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PzAvatar(cfg: PeerZ.instance.myAvatar, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _text,
                autofocus: true,
                maxLength: pzBlogLimit,
                minLines: 5,
                maxLines: 14,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(color: kFg, fontSize: 18, height: 1.35),
                decoration: InputDecoration(hintText: "What's on your mind?", hintStyle: TextStyle(color: kFg38), border: InputBorder.none, counterText: ''),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ]),
          if (_files.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 110,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _files.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => Stack(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(width: 110, height: 110, child: PzThumb(path: _files[i].path, cache: 300))),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: GestureDetector(
                      onTap: () => setState(() => _files.removeAt(i)),
                      child: Container(width: 26, height: 26, decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle), child: const Icon(CupertinoIcons.xmark, color: Colors.white, size: 14)),
                    ),
                  ),
                ]),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(children: [
            if (!editing)
              TextButton.icon(
                onPressed: _files.length >= 4 || _busy ? null : _pick,
                icon: Icon(CupertinoIcons.photo, color: _files.length >= 4 ? kFg38 : kGold, size: 20),
                label: Text(_files.isEmpty ? 'Add photos' : '${_files.length}/4', style: TextStyle(color: _files.length >= 4 ? kFg38 : kGold, fontWeight: FontWeight.w800)),
              ),
            const Spacer(),
            Text('$n/$pzBlogLimit', style: TextStyle(color: n > pzBlogLimit - 40 ? kHot : kFg38, fontWeight: FontWeight.w700)),
          ]),
        ]),
        if (_busy)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black54,
              child: Center(
                child: Container(
                  width: 200,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(22)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('Posting', style: TextStyle(color: kFg, fontWeight: FontWeight.w800, fontSize: 17)),
                    const SizedBox(height: 14),
                    ClipRRect(borderRadius: BorderRadius.circular(100), child: LinearProgressIndicator(value: _progress.clamp(0.0, 1.0), minHeight: 6, backgroundColor: kFg12, color: kGold)),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
