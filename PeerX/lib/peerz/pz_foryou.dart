import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'pz_avatar.dart';
import 'pz_blog.dart';
import 'pz_home.dart';
import 'pz_posts.dart';
import 'pz_store.dart';
import 'pz_theme.dart';
import 'pz_views.dart';
import 'pz_widgets.dart';

/// Everything in one scroll: stories at the top (mine first), Pzzz waiting
/// for me, then posts and blogs, and now and then someone to follow.
/// "Top" is worked out on this phone from how I use it; "Latest" is newest
/// first. Nothing about it is sent anywhere.
class PzForYouPage extends StatefulWidget {
  final double bottomInset;
  final bool active;
  final VoidCallback? onCamera; // to add a story
  const PzForYouPage({super.key, this.bottomInset = 0, this.active = false, this.onCamera});
  @override
  State<PzForYouPage> createState() => _PzForYouPageState();
}

class _PzForYouPageState extends State<PzForYouPage> {
  List<String> _order = const []; // held still while reading
  bool _orderLatest = false;
  List<String> _people = const [];
  final _since = <String, int>{}; // post id -> when it came on screen

  @override
  void initState() {
    super.initState();
    _arrange();
  }

  @override
  void didUpdateWidget(PzForYouPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _arrange();
    if (!widget.active && old.active) _flushLooks();
  }

  @override
  void dispose() {
    _flushLooks();
    super.dispose();
  }

  /// Works the order out again: only on arriving, refreshing or switching
  /// between Top and Latest, never while reading.
  void _arrange() {
    final pz = PeerZ.instance;
    _orderLatest = pz.feedLatest;
    _order = [for (final p in pz.forYou()) p.id];
    pz.suggestions().then((l) {
      if (mounted) setState(() => _people = [for (final f in l) f.id]);
    }).catchError((_) {});
  }

  void _seen(String id, bool on) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (on) {
      _since.putIfAbsent(id, () => now);
      return;
    }
    final from = _since.remove(id);
    final p = PeerZ.instance.post(id);
    if (from != null && p != null) PeerZ.instance.noteLooked(p, now - from);
  }

  void _flushLooks() {
    for (final id in _since.keys.toList()) {
      _seen(id, false);
    }
  }

  void _add() {
    HapticFeedback.selectionClick();
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            key: const ValueKey('pz-add-story'),
            onPressed: () {
              Navigator.pop(ctx);
              widget.onCamera?.call();
            },
            child: const Text('Story'),
          ),
          CupertinoActionSheetAction(
            key: const ValueKey('pz-add-post'),
            onPressed: () {
              Navigator.pop(ctx);
              newPzPost(context);
            },
            child: const Text('Post'),
          ),
          CupertinoActionSheetAction(
            key: const ValueKey('pz-add-blog'),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const PzWriteBlogPage()));
            },
            child: const Text('Blog'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ),
    );
  }

  Widget _sortSwitch(PeerZ pz) {
    Widget seg(String label, bool latest) {
      final on = pz.feedLatest == latest;
      return GestureDetector(
        key: ValueKey(latest ? 'pz-sort-latest' : 'pz-sort-top'),
        onTap: () async {
          if (on) return;
          HapticFeedback.selectionClick();
          await pz.setFeedLatest(latest);
          if (mounted) setState(_arrange);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: on ? kGold : Colors.transparent, borderRadius: BorderRadius.circular(100)),
          child: Text(label, style: TextStyle(color: on ? Colors.black : kMuted, fontWeight: FontWeight.w800, fontSize: 13)),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(100)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [seg('Top', false), seg('Latest', true)]),
    );
  }

  Widget _storyRow(PeerZ pz) {
    final others = pz.followingList.where((f) => f.id != pz.me && pz.storiesOf(f.id).isNotEmpty).toList()
      ..sort((a, b) {
        final na = pz.newStoriesFrom(a.id) > 0 ? 1 : 0, nb = pz.newStoriesFrom(b.id) > 0 ? 1 : 0;
        if (na != nb) return nb - na;
        return pz.affinity(b.id).compareTo(pz.affinity(a.id));
      });
    final mine = pz.storiesOf(pz.me).isNotEmpty;
    return SizedBox(
      height: 96,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
        GestureDetector(
          key: const ValueKey('pz-your-story'),
          onTap: () => mine ? openPzStory(context, pz.me, (o) => PzStoryViewer(owner: o)) : widget.onCamera?.call(),
          onLongPress: mine ? () => openPzStory(context, pz.me, (o) => PzStoryViewer(owner: o)) : null,
          child: SizedBox(
            width: 76,
            child: Column(children: [
              Stack(clipBehavior: Clip.none, children: [
                mine ? PzRingAvatar(id: pz.me, size: 56) : PzAvatar(cfg: pz.myAvatar, size: 56),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: GestureDetector(
                    key: const ValueKey('pz-your-story-add'),
                    onTap: widget.onCamera,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(color: kGold, shape: BoxShape.circle, border: Border.all(color: kBg, width: 2)),
                      child: const Icon(CupertinoIcons.add, color: Colors.black, size: 14),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 4),
              Text('Your story', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted, fontSize: 11.5)),
            ]),
          ),
        ),
        for (final f in others)
          GestureDetector(
            onTap: () => openPzStory(context, f.id, (o) => PzStoryViewer(owner: o)),
            child: SizedBox(
              width: 76,
              child: Column(children: [
                PzRingAvatar(id: f.id, size: 56),
                const SizedBox(height: 4),
                Text(pz.nameOf(f.id), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted, fontSize: 11.5)),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget? _onThisDay(PeerZ pz) {
    if (pz.onThisDayDismissed) return null;
    final hits = pz.onThisDayPosts();
    if (hits.isEmpty) return null;
    final p = hits.first;
    final years = DateTime.now().year - DateTime.fromMillisecondsSinceEpoch(p.at).year;
    return Padding(
      key: const ValueKey('pz-on-this-day'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Material(
        color: kCard,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => p.blog ? openPzThread(context, p) : Navigator.of(context).push(CupertinoPageRoute(builder: (_) => PzPostPage(post: p))),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 62,
                  height: 62,
                  child: p.media.isEmpty
                      ? ColoredBox(color: kGold.withValues(alpha: 0.18), child: Icon(CupertinoIcons.text_quote, color: kGold))
                      : PzThumb(path: p.media.first, cache: 200),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('On this day', style: TextStyle(color: kGold, fontWeight: FontWeight.w900, fontSize: 13)),
                  const SizedBox(height: 2),
                  Text(years == 1 ? '1 year ago' : '$years years ago', style: TextStyle(color: kFg, fontWeight: FontWeight.w800, fontSize: 16)),
                  if (p.caption.trim().isNotEmpty) Text(p.caption.trim(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted, fontSize: 13)),
                ]),
              ),
              IconButton(
                key: const ValueKey('pz-on-this-day-close'),
                onPressed: pz.dismissOnThisDay,
                icon: Icon(CupertinoIcons.xmark, color: kFg38, size: 18),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return ListenableBuilder(
      listenable: PeerZ.instance,
      builder: (context, _) {
        final pz = PeerZ.instance;
        if (pz.feedLatest != _orderLatest) _arrange();
        // New things join at the top; what is being read doesn't move.
        final now = [for (final p in pz.forYou()) p.id];
        final kept = [for (final id in _order) if (now.contains(id)) id];
        _order = [...now.where((id) => !kept.contains(id)), ...kept];
        final posts = [for (final id in _order) pz.post(id)!];
        final pzzz = pz.items.where((i) => i.unopened && i.path.isNotEmpty).toList()..sort((a, b) => b.at.compareTo(a.at));
        final memory = _onThisDay(pz);
        final rows = <Widget>[
          PzPageTitle(
            'For You',
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              _sortSwitch(pz),
              const SizedBox(width: 8),
              GestureDetector(
                key: const ValueKey('pz-add'),
                onTap: _add,
                child: Container(width: 36, height: 36, decoration: BoxDecoration(color: kGold, shape: BoxShape.circle), child: const Icon(CupertinoIcons.add, color: Colors.black, size: 20)),
              ),
            ]),
          ),
          _storyRow(pz),
          if (memory != null) memory,
          for (final it in pzzz.take(3))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Material(
                color: kHot,
                borderRadius: BorderRadius.circular(18),
                child: ListTile(
                  leading: PzAvatar(cfg: pz.friends[it.peer]?.avatar ?? AvatarCfg.fromName(it.peer), size: 40),
                  title: Text('${pz.nameOf(it.peer)} sent you a Pzzz', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  subtitle: const Text('Tap to view', style: TextStyle(color: Colors.white70)),
                  onTap: () => Navigator.of(context).push(pzFullRoute<void>((_) => PzViewer(item: it))),
                ),
              ),
            ),
          if (posts.isEmpty)
            Padding(padding: const EdgeInsets.all(40), child: Center(child: Text('Add friends to fill this up', textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 15)))),
        ];
        for (var i = 0; i < posts.length; i++) {
          final p = posts[i];
          rows.add(VisibilityDetector(
            key: ValueKey('fy-${p.id}'),
            onVisibilityChanged: (v) {
              if (!mounted) return;
              _seen(p.id, widget.active && v.visibleFraction >= 0.6);
            },
            child: p.blog ? PzBlogCard(key: ValueKey(p.id), post: p) : PzPostCard(key: ValueKey(p.id), post: p),
          ));
          if (i == 2 && _people.isNotEmpty) rows.add(_suggested(pz));
        }
        if (posts.length < 3 && _people.isNotEmpty) rows.add(_suggested(pz));
        return Container(
          color: kBg,
          child: RefreshIndicator(
            color: kGold,
            backgroundColor: kCard,
            displacement: mq.padding.top + 70,
            onRefresh: () async {
              await pz.refresh();
              if (mounted) setState(_arrange);
            },
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(0, mq.padding.top + 62, 0, widget.bottomInset + 40),
              itemCount: rows.length,
              itemBuilder: (_, i) => rows[i],
            ),
          ),
        );
      },
    );
  }

  Widget _suggested(PeerZ pz) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('SUGGESTED', style: TextStyle(color: kMuted, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: 1))),
          for (final id in _people.take(3)) PzPersonRow(id: id),
        ]),
      );
}
