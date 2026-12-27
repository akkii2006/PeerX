import 'dart:async';
import '../design/widgets/slide_select.dart';
import '../core/notifications/sounds.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/people/people.dart';
import '../data/db/database.dart';
import 'pz_avatar.dart';
import 'pz_blog.dart';
import 'pz_camera.dart';
import 'pz_chat.dart';
import 'pz_foryou.dart';
import 'pz_posts.dart';
import 'pz_store.dart';
import 'pz_theme.dart';
import 'pz_views.dart';
import 'pz_widgets.dart';

/// The pages of the PeerZ tab, left to right. Requests is only there while
/// someone is waiting to be accepted.
enum _T { requests, chats, camera, stories, posts, blog, forYou }

/// The PeerZ tab: setup the first time; then requests (when there are any),
/// chats, the camera, stories, posts and the blog, side by side.
class PeerZTab extends StatefulWidget {
  final double bottomInset; // the app's tab bar
  final bool active; // this tab is the one showing
  final VoidCallback? onExit; // full screen PeerZ: the way out
  const PeerZTab({super.key, required this.bottomInset, required this.active, this.onExit});
  @override
  State<PeerZTab> createState() => _PeerZTabState();
}

class _PeerZTabState extends State<PeerZTab> {
  late List<_T> _tabs = _tabsNow();
  final _slotKeys = <_T, GlobalKey>{};
  late _T _cur = _startTab();
  late final _pages = PageController(initialPage: _tabs.indexOf(_cur));
  int _opened = 0; // which tap has been followed

  static const _dotsHeight = 44.0;

  /// Stories, posts and blogs live in For You, unless the older layout
  /// (separate pages) is chosen.
  static List<_T> _tabsNow() {
    final pz = PeerZ.instance;
    return [
      if (pz.requests.isNotEmpty || pz.pxWants.isNotEmpty) _T.requests,
      _T.chats,
      _T.camera,
      if (pz.separateTabs) ...[_T.stories, _T.posts, _T.blog],
      _T.forYou,
    ];
  }

  /// The page chosen in settings ("Open to").
  static _T _startTab() => switch (PeerZ.instance.startPage) {
        'chats' => _T.chats,
        'foryou' => _T.forYou,
        'stories' => _T.stories,
        'posts' => _T.posts,
        'blog' => _T.blog,
        _ => _T.camera,
      };

  /// Where [t] is shown now: For You holds stories, posts and blogs unless
  /// they have their own pages.
  _T _place(_T t) => _tabs.contains(t) ? t : ((t == _T.stories || t == _T.posts || t == _T.blog) ? _T.forYou : _T.chats);

  @override
  void initState() {
    super.initState();
    PeerZ.instance.load();
    unawaited(PeerZ.instance.start());
    PeerZ.instance.addListener(_onPz);
    PeerZ.instance.openTab.addListener(_onTap);
    if (widget.active) WidgetsBinding.instance.addPostFrameCallback((_) => _arrive());
  }

  @override
  void didUpdateWidget(PeerZTab old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _arrive();
  }

  @override
  void dispose() {
    PeerZ.instance.removeListener(_onPz);
    PeerZ.instance.openTab.removeListener(_onTap);
    _pages.dispose();
    super.dispose();
  }

  /// A request came in or was dealt with: the Requests page appears or goes,
  /// and the pages keep their place (the one showing stays showing).
  void _onPz() {
    final now = _tabsNow();
    if (listEquals(now, _tabs) || !mounted) return;
    _tabs = now;
    final keep = _place(_cur);
    setState(() {});
    _cur = keep;
    if (_pages.hasClients) _pages.jumpToPage(now.indexOf(keep));
  }

  void _jump(_T to) {
    final t = _place(to);
    final i = _tabs.indexOf(t);
    if (i < 0) return;
    _cur = t;
    if (_pages.hasClients) {
      _pages.jumpToPage(i);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_pages.hasClients) _pages.jumpToPage(_tabs.indexOf(t));
      });
    }
    if (mounted) setState(() {});
  }

  void _onTap() {
    if (mounted) WidgetsBinding.instance.addPostFrameCallback((_) => _arrive());
  }

  /// Coming into PeerZ: go where a tapped notification points, else to the
  /// newest thing not looked at, else stay on the camera.
  Future<void> _arrive() async {
    final pz = PeerZ.instance;
    await pz.load();
    if (!mounted || !pz.registered) return;
    final target = pz.target;
    if (target != null && _opened != pz.openTab.value) {
      _opened = pz.openTab.value;
      pz.target = null;
      await _openTarget(target);
      return;
    }
    if (_cur != _place(_startTab())) return; // already somewhere: don't move them
    final newest = <_T, int>{};
    void note(_T t, int at) {
      if (at > (newest[t] ?? 0)) newest[t] = at;
    }
    for (final f in pz.friendList) {
      final mine = pz.items.where((i) => i.peer == f.id && !i.mine && (i.unopened || (i.kind != 'snap' && i.at > f.readAt)));
      for (final i in mine) {
        note(_T.chats, i.at);
      }
    }
    for (final s in pz.stories.where(pz.isNewStory)) {
      note(_T.stories, s.at);
    }
    for (final p in pz.posts) {
      final fresh = p.from == pz.me ? p.fresh > 0 : (!p.seen && p.ready && pz.iFollow(p.from));
      if (fresh) note(p.blog ? _T.blog : _T.posts, p.comments.isEmpty || p.from != pz.me ? p.at : p.comments.last.at);
    }
    if (newest.isNotEmpty) {
      final go = _place(newest.entries.reduce((a, b) => a.value >= b.value ? a : b).key);
      // Something new in For You: it is shown at the top there, no need to
      // move off the page they chose, unless that page is the camera.
      if (go == _T.forYou && _cur != _T.camera) return;
      _jump(go);
    } else if (pz.requests.isNotEmpty || pz.pxWants.isNotEmpty) {
      _jump(_T.requests);
    }
  }

  Future<void> _openTarget(PzTarget t) async {
    final pz = PeerZ.instance;
    // What it is about may not have arrived yet.
    bool there() => switch (t.type) {
          'story' || 'react' => pz.story(t.id) != null && pz.story(t.id)!.ready,
          'post' || 'blog' || 'like' || 'comment' || 'reply' => pz.post(t.id)?.ready ?? false,
          'msg' || 'media' || 'snap' => pz.friends[t.from]?.friends ?? false,
          _ => true,
        };
    if (!there()) {
      for (var i = 0; i < 40 && !there(); i++) {
        if (i % 10 == 0) unawaited(pz.refresh());
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (!mounted) return;
      }
    }
    final nav = Navigator.of(context);
    // Whatever PeerZ page is open on top is closed first.
    nav.popUntil((r) => r.isFirst);
    switch (t.type) {
      case 'msg' || 'media' || 'snap':
        _jump(_T.chats);
        if (there()) await nav.push(CupertinoPageRoute(builder: (_) => PzChatPage(peer: t.from)));
      case 'story':
        _jump(_T.stories);
        if (there()) await nav.push(pzFullRoute<void>((_) => PzStoryViewer(owner: t.from, start: t.id)));
      case 'react':
        _jump(_T.stories);
        if (there()) await nav.push(pzFullRoute<void>((_) => PzStoryViewer(owner: pz.me, start: t.id)));
      case 'post' || 'like' || 'comment' || 'reply' || 'blog':
        final p = pz.post(t.id);
        _jump(p?.blog ?? t.type == 'blog' ? _T.blog : _T.posts);
        if (p == null) return;
        if (p.blog) {
          openPzThread(context, p);
        } else {
          await nav.push(CupertinoPageRoute(builder: (_) => PzPostPage(post: p)));
          if (mounted && (t.type == 'comment' || t.type == 'reply')) await showPzComments(context, p);
        }
      case 'fr':
        await pz.refresh();
        if (mounted) pz.requests.isNotEmpty ? _jump(_T.requests) : openPzProfile(context, t.from);
      case 'ok':
        openPzProfile(context, t.from);
      case 'px':
        for (var i = 0; i < 40 && !pz.pxWants.contains(t.from); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          if (!mounted) return;
        }
        openPzProfile(context, t.from);
    }
  }

  void _goTo(_T to) {
    final i = _tabs.indexOf(_place(to));
    if (i >= 0) _pages.animateToPage(i, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  void _find() => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const PzFindPage()));

  /// 0 on the camera page, 1 away from it (a fraction while swiping).
  double get _away {
    final cam = _tabs.indexOf(_T.camera).toDouble();
    final page = _pages.hasClients && _pages.position.haveDimensions ? (_pages.page ?? cam) : _tabs.indexOf(_cur).toDouble();
    return (page - cam).abs().clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    applyPzBrightness(Theme.of(context).brightness);
    // Everything inside sits above the app's tab bar and the page switcher.
    final inner = widget.bottomInset + _dotsHeight;
    return PopScope(
      canPop: widget.onExit == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onExit?.call();
      },
      child: ListenableBuilder(
        listenable: PeerZ.instance,
        builder: (context, _) {
          final pz = PeerZ.instance;
          if (!pz.registered) return PzSetupPage(bottomInset: widget.bottomInset, onExit: widget.onExit);
          int badge(_T t) => switch (t) {
                _T.requests => pz.requests.length + pz.pxWants.length,
                _T.chats => pz.chatBadge,
                _T.camera => 0,
                _T.stories => pz.storyBadge,
                _T.posts => pz.postBadge,
                _T.blog => pz.blogBadge,
                // Stories, posts and blogs are all here unless they have pages.
                _T.forYou => pz.separateTabs ? 0 : pz.storyBadge + pz.postBadge + pz.blogBadge,
              };
          Widget page(_T t) => switch (t) {
                _T.requests => PzRequestsTab(bottomInset: inner),
                _T.chats => PzChatsPage(onAdd: _find, bottomInset: inner),
                _T.camera => PzCameraPage(active: widget.active && _cur == _T.camera, bottomInset: inner, topInset: 58),
                _T.stories => PzStoriesPage(onCamera: () => _goTo(_T.camera), bottomInset: inner),
                _T.posts => PzPostsPage(bottomInset: inner, active: widget.active && _cur == _T.posts),
                _T.blog => PzBlogPage(bottomInset: inner, active: widget.active && _cur == _T.blog),
                _T.forYou => PzForYouPage(bottomInset: inner, active: widget.active && _cur == _T.forYou, onCamera: () => _goTo(_T.camera)),
              };
          IconData icon(_T t) => switch (t) {
                _T.requests => CupertinoIcons.person_2_fill,
                _T.chats => CupertinoIcons.chat_bubble_fill,
                _T.camera => CupertinoIcons.camera_fill,
                _T.stories => CupertinoIcons.circle_grid_hex_fill,
                _T.posts => CupertinoIcons.square_grid_2x2_fill,
                _T.blog => CupertinoIcons.text_quote,
                _T.forYou => CupertinoIcons.sparkles,
              };
          return Stack(fit: StackFit.expand, children: [
            PageView(
              controller: _pages,
              onPageChanged: (i) => setState(() => _cur = _tabs[i]),
              children: [for (final t in _tabs) KeyedSubtree(key: ValueKey(t), child: page(t))],
            ),
            // A solid bar behind the header on every page but the camera, so
            // lists slide under it and never cross the title.
            Positioned(top: 0, left: 0, right: 0, height: mq.padding.top + 56, child: IgnorePointer(child: _barBg(top: true))),
            Positioned(
              top: mq.padding.top + 6,
              left: 14,
              right: 14,
              child: AnimatedBuilder(
                animation: _pages,
                builder: (context, _) {
                  final fg = Color.lerp(Colors.white, kFg, _away)!;
                  return Row(children: [
                    if (widget.onExit != null) ...[_headerButton(CupertinoIcons.xmark, widget.onExit!, fg), const SizedBox(width: 8)],
                    GestureDetector(
                      onTap: () => openPzProfile(context, pz.me),
                      child: Container(padding: const EdgeInsets.all(2), decoration: BoxDecoration(shape: BoxShape.circle, color: kGold), child: PzAvatar(cfg: pz.myAvatar, size: 38)),
                    ),
                    const SizedBox(width: 10),
                    const PzLogo(size: 28),
                    const SizedBox(width: 7),
                    Flexible(child: Text('PeerZ', maxLines: 1, overflow: TextOverflow.clip, style: TextStyle(color: fg, fontWeight: FontWeight.w900, fontSize: 20, letterSpacing: -0.4, shadows: _away < 0.5 ? const [Shadow(blurRadius: 8, color: Colors.black54)] : null))),
                    const Spacer(),
                    if (!pz.online || pz.problem.isNotEmpty) ...[
                      GestureDetector(
                        onTap: () {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(pz.problem.isNotEmpty ? pz.problem : 'Connecting to the server...')));
                          pz.resumed();
                        },
                        child: Icon(CupertinoIcons.exclamationmark_circle_fill, color: const Color(0xFFFF9F0A), size: 22),
                      ),
                      const SizedBox(width: 10),
                    ],
                    _headerButton(CupertinoIcons.search, _find, fg),
                  ]);
                },
              ),
            ),
            // In full screen nothing of PeerX's sits below the switcher: its
            // background runs down to the edge, so nothing shows through
            // above the home bar.
            if (widget.onExit != null)
              Positioned(bottom: 0, left: 0, right: 0, height: widget.bottomInset + _dotsHeight, child: IgnorePointer(child: _barBg(top: false))),
            // Page switcher, just above the app's tab bar. Each shows what is new there.
            Positioned(
              bottom: widget.bottomInset,
              left: 0,
              right: 0,
              height: _dotsHeight,
              child: Stack(fit: StackFit.expand, children: [
                if (widget.onExit == null) IgnorePointer(child: _barBg(top: false)),
                AnimatedBuilder(
                  animation: _pages,
                  builder: (context, _) {
                    final idle = Color.lerp(Colors.white60, kFg54, _away)!;
                    // Slide along to switch (iPhone): lift on the one you want.
                    return SlideSelect(
                      key: const ValueKey('pz-slide'),
                      itemKeys: [for (final t in _tabs) _slotKeys.putIfAbsent(t, GlobalKey.new)],
                      dark: !kLight || _away < 0.5,
                      onSelect: (i) {
                        if (i < _tabs.length) _goTo(_tabs[i]);
                      },
                      child: Row(children: [
                      for (final t in _tabs)
                        Expanded(
                          child: GestureDetector(
                            key: _slotKeys.putIfAbsent(t, GlobalKey.new),
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              _goTo(t);
                            },
                            child: Center(
                              child: Stack(clipBehavior: Clip.none, children: [
                                Icon(icon(t), color: _cur == t ? kGold : idle, size: _cur == t ? 24 : 20, shadows: _away < 0.5 ? const [Shadow(blurRadius: 8, color: Colors.black45)] : null),
                                if (badge(t) > 0) Positioned(right: -12, top: -7, child: PzCount(badge(t))),
                              ]),
                            ),
                          ),
                        ),
                    ]),
                    );
                  },
                ),
              ]),
            ),
          ]);
        },
      ),
    );
  }

  /// Solid, fading out toward the camera page.
  Widget _barBg({required bool top}) => AnimatedBuilder(
        animation: _pages,
        builder: (context, _) => Opacity(
          opacity: _away,
          child: DecoratedBox(
            decoration: BoxDecoration(color: kBg, border: Border(top: top ? BorderSide.none : BorderSide(color: kLine, width: 0.5), bottom: top ? BorderSide(color: kLine, width: 0.5) : BorderSide.none)),
          ),
        ),
      );

  Widget _headerButton(IconData i, VoidCallback t, Color fg) => GestureDetector(
        onTap: t,
        child: Container(width: 40, height: 40, decoration: BoxDecoration(color: Color.lerp(Colors.black38, kFg10, _away), shape: BoxShape.circle), child: Icon(i, color: fg, size: 19)),
      );
}

/// A small red count.
class PzCount extends StatelessWidget {
  final int n;
  const PzCount(this.n, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 18),
        height: 18,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: kHot, borderRadius: BorderRadius.circular(9), border: Border.all(color: kBg, width: 1.5)),
        child: Text(n > 99 ? '99+' : '$n', style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900, height: 1.1)),
      );
}

// ── Setup ────────────────────────────────────────────────────────────────────

/// The first time: welcome, a username, then avatar and name. Nothing is made
/// until the last button.
class PzSetupPage extends StatefulWidget {
  final double bottomInset;
  final VoidCallback? onExit;
  const PzSetupPage({super.key, this.bottomInset = 0, this.onExit});
  @override
  State<PzSetupPage> createState() => _PzSetupPageState();
}

class _PzSetupPageState extends State<PzSetupPage> {
  final _pages = PageController();
  final _user = TextEditingController();
  late final _name = TextEditingController(text: PeerZ.instance.myName);
  late AvatarCfg _avatar = PeerZ.instance.myAvatar;
  int _page = 0;
  bool _find = true, _busy = false;
  bool? _free; // null: not known yet
  String _note = '';
  Timer? _debounce;
  int _asked = 0;

  static final _rule = RegExp(r'^[a-z0-9_.]{3,20}$');

  @override
  void dispose() {
    _debounce?.cancel();
    _pages.dispose();
    _user.dispose();
    _name.dispose();
    super.dispose();
  }

  void _go(int p) {
    FocusScope.of(context).unfocus();
    _pages.animateToPage(p, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
  }

  void _check(String v) {
    _debounce?.cancel();
    final n = v.trim().toLowerCase();
    final ask = ++_asked;
    setState(() {
      _free = null;
      _note = n.isEmpty ? '' : (_rule.hasMatch(n) ? 'Checking...' : '3 to 20 letters, numbers, dots or underscores');
    });
    if (!_rule.hasMatch(n)) return;
    _debounce = Timer(const Duration(milliseconds: 450), () async {
      try {
        final free = await PeerZ.instance.usernameFree(n);
        if (!mounted || ask != _asked) return;
        setState(() {
          _free = free;
          _note = free ? '@$n is yours to take' : '@$n is taken';
        });
      } on PzApiError catch (e) {
        if (mounted && ask == _asked) setState(() => _note = e.message);
      }
    });
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    final pz = PeerZ.instance;
    final err = await pz.register(username: _user.text, name: _name.text.trim().isEmpty ? _user.text : _name.text, avatar: _avatar, find: _find);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    HapticFeedback.mediumImpact();
    unawaited(pz.shareFindMe());
  }

  Widget _title(String t, [String? sub]) => Column(children: [
        Text(t, textAlign: TextAlign.center, style: TextStyle(color: kFg, fontSize: 28, fontWeight: FontWeight.w900)),
        if (sub != null) ...[const SizedBox(height: 8), Text(sub, textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 15))],
      ]);

  Widget _sheet(List<Widget> children) => LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: ConstrainedBox(constraints: BoxConstraints(minHeight: box.maxHeight), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: children)),
        ),
      );

  Widget _arrow(IconData i, VoidCallback? tap) => GestureDetector(
        onTap: tap,
        child: Container(width: 52, height: 52, decoration: BoxDecoration(shape: BoxShape.circle, color: tap == null ? kFg10 : kGold), child: Icon(i, color: tap == null ? kFg30 : Colors.black, size: 22)),
      );

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    applyPzBrightness(Theme.of(context).brightness);
    final canNext = _page == 0 || (_page == 1 && _free == true);
    return Container(
      color: kBg,
      padding: EdgeInsets.only(top: mq.padding.top, bottom: widget.bottomInset),
      child: Column(children: [
        SizedBox(
          height: 48,
          child: Row(children: [
            if (widget.onExit != null) IconButton(icon: Icon(CupertinoIcons.xmark, color: kFg), onPressed: widget.onExit),
          ]),
        ),
        Expanded(
          child: PageView(
            controller: _pages,
            physics: const NeverScrollableScrollPhysics(),
            onPageChanged: (p) => setState(() => _page = p),
            children: [
              _sheet([
                const PzLogo(size: 96),
                const SizedBox(height: 24),
                _title('PeerZ', 'Stories, posts, blogs and chats with your friends.'),
              ]),
              _sheet([
                _title('Pick a username'),
                const SizedBox(height: 24),
                TextField(
                  controller: _user,
                  maxLength: 20,
                  autocorrect: false,
                  enableSuggestions: false,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_.]'))],
                  style: TextStyle(color: kFg, fontSize: 20, fontWeight: FontWeight.w700),
                  decoration: pzFieldDecoration('username').copyWith(prefixText: '@ ', prefixStyle: TextStyle(color: kMuted, fontSize: 20), counterText: ''),
                  onChanged: _check,
                ),
                const SizedBox(height: 10),
                Text(_note, textAlign: TextAlign.center, style: TextStyle(color: _free == true ? kGold : (_free == false ? kHot : kMuted), fontWeight: FontWeight.w700)),
              ]),
              _sheet([
                _title('You'),
                const SizedBox(height: 8),
                // Made right here: every part, and Mix for a random one.
                SizedBox(height: 440, child: AvatarEditorBody(value: _avatar, onChanged: (v) => setState(() => _avatar = v), previewSize: 120)),
                const SizedBox(height: 18),
                TextField(controller: _name, maxLength: 24, style: TextStyle(color: kFg, fontSize: 17), decoration: pzFieldDecoration('Your name').copyWith(counterText: '')),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: Colors.black,
                  activeTrackColor: kGold,
                  title: Text('Let my PeerX contacts find me', style: TextStyle(color: kFg, fontWeight: FontWeight.w600)),
                  value: _find,
                  onChanged: (v) => setState(() => _find = v),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy || _free != true ? null : _create,
                    style: FilledButton.styleFrom(backgroundColor: kGold, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(100))),
                    child: _busy ? const CupertinoActivityIndicator() : const Text('Start', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  ),
                ),
              ]),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: Row(children: [
            _arrow(CupertinoIcons.arrow_left, _page == 0 ? null : () => _go(_page - 1)),
            Expanded(
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < 3; i++)
                  AnimatedContainer(duration: const Duration(milliseconds: 200), margin: const EdgeInsets.symmetric(horizontal: 4), width: i == _page ? 20 : 8, height: 8, decoration: BoxDecoration(color: i == _page ? kGold : kFg24, borderRadius: BorderRadius.circular(8))),
              ]),
            ),
            _page == 2 ? const SizedBox(width: 52) : _arrow(CupertinoIcons.arrow_right, canNext ? () => _go(_page + 1) : null),
          ]),
        ),
      ]),
    );
  }
}

// ── Following buttons ────────────────────────────────────────────────────────

Future<void> pzDo(BuildContext context, Future<String?> Function() action) async {
  HapticFeedback.mediumImpact();
  final messenger = ScaffoldMessenger.of(context);
  final err = await action();
  if (err != null) messenger.showSnackBar(SnackBar(content: Text(err), duration: const Duration(seconds: 2)));
}

Widget _gold(String t, VoidCallback tap) => FilledButton(
      onPressed: tap,
      style: FilledButton.styleFrom(backgroundColor: kGold, foregroundColor: Colors.black, visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 14), minimumSize: const Size(0, 36), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)),
    );

Widget _quiet(String t, VoidCallback tap) => TextButton(
      onPressed: tap,
      style: TextButton.styleFrom(foregroundColor: kFg70, visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 36), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)),
    );

/// Add friend, Requested or Friends, whichever fits.
class PzFollowButton extends StatelessWidget {
  final String id;
  const PzFollowButton({super.key, required this.id});
  @override
  Widget build(BuildContext context) {
    final pz = PeerZ.instance;
    final f = pz.friends[id];
    if (pz.blocked.contains(id)) return _quiet('Unblock', () => pzDo(context, () => pz.unblock(id)));
    if (pz.isFriend(id)) return _quiet('Friends', () => openPzProfile(context, id));
    if (f?.theirs == 'req') return _gold('Accept', () => pzDo(context, () => pz.approve(id)));
    if (f?.mine == 'req') return _quiet('Requested', () => pzDo(context, () => pz.unfollow(id)));
    return _gold('Add friend', () => pzDo(context, () => pz.follow(id)));
  }
}

/// One person in a list.
class PzPersonRow extends StatelessWidget {
  final String id;
  final String? note;
  final Widget? trailing;
  const PzPersonRow({super.key, required this.id, this.note, this.trailing});

  @override
  Widget build(BuildContext context) {
    final pz = PeerZ.instance;
    final f = pz.friends[id];
    final handle = f == null || f.username.isEmpty ? '' : '@${f.username}';
    final sub = [handle, if (note != null) note!].where((e) => e.isNotEmpty).join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => openPzProfile(context, id),
            child: Row(children: [
              PzAvatar(cfg: id == pz.me ? pz.myAvatar : (f?.avatar ?? AvatarCfg.fromName(id)), size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(pz.nameOf(id), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kFg, fontWeight: FontWeight.w800, fontSize: 16)),
                  if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted, fontSize: 13)),
                ]),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        trailing ?? (id == pz.me ? const SizedBox.shrink() : PzFollowButton(id: id)),
      ]),
    );
  }
}

Future<void> _pickPzSound(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: kCard,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.7,
          child: StatefulBuilder(
            builder: (ctx, redraw) => ListView(children: [
              for (final s in Sounds.pzChoices)
                ListTile(
                  title: Text(s.label, style: TextStyle(color: kFg)),
                  trailing: Sounds.pz == s.id ? Icon(CupertinoIcons.checkmark_alt, color: kGold) : null,
                  onTap: () async {
                    Sounds.preview(s.id);
                    await Sounds.setPz(s.id);
                    redraw(() {});
                  },
                ),
            ]),
          ),
        ),
      ),
    );

Widget _head(String t) => Padding(padding: const EdgeInsets.fromLTRB(4, 18, 4, 8), child: Text(t.toUpperCase(), style: TextStyle(color: kMuted, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: 1)));

/// Accept and decline a friend request.
Widget _answer(BuildContext context, String id) => Row(mainAxisSize: MainAxisSize.min, children: [
      if (MediaQuery.sizeOf(context).width < 360)
        IconButton(visualDensity: VisualDensity.compact, icon: Icon(CupertinoIcons.xmark, color: kFg54, size: 20), onPressed: () => pzDo(context, () => PeerZ.instance.decline(id)))
      else
        _quiet('Decline', () => pzDo(context, () => PeerZ.instance.decline(id))),
      _gold('Accept', () => pzDo(context, () => PeerZ.instance.approve(id))),
    ]);

// ── Requests ─────────────────────────────────────────────────────────────────

/// A friend asking for my PeerX.
class PzPeerxAsk extends StatelessWidget {
  final String id;
  const PzPeerxAsk({super.key, required this.id});
  @override
  Widget build(BuildContext context) {
    final pz = PeerZ.instance;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(18)),
      child: Column(children: [
        Text('${pz.nameOf(id)} wants to add you on PeerX', textAlign: TextAlign.center, style: TextStyle(color: kFg, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _quiet('No', () => pz.pxDeny(id)),
          const SizedBox(width: 12),
          _gold('Allow', () => pz.pxAllow(id)),
        ]),
      ]),
    );
  }
}

/// The Requests page of the PeerZ tab: friend requests.
class PzRequestsTab extends StatelessWidget {
  final double bottomInset;
  const PzRequestsTab({super.key, this.bottomInset = 0});

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return ListenableBuilder(
      listenable: PeerZ.instance,
      builder: (context, _) {
        final pz = PeerZ.instance;
        return Container(
          color: kBg,
          child: ListView(padding: EdgeInsets.fromLTRB(16, mq.padding.top + 62, 16, bottomInset + 60), children: [
            const PzPageTitle('Requests'),
            for (final id in pz.pxWants) PzPeerxAsk(id: id),
            if (pz.requests.isEmpty && pz.pxWants.isEmpty) Padding(padding: const EdgeInsets.all(50), child: Center(child: Text('No requests', style: TextStyle(color: kMuted)))),
            for (final f in pz.requests) PzPersonRow(id: f.id, trailing: _answer(context, f.id)),
          ]),
        );
      },
    );
  }
}

// ── Finding people ───────────────────────────────────────────────────────────

class PzFindPage extends StatefulWidget {
  const PzFindPage({super.key});
  @override
  State<PzFindPage> createState() => _PzFindPageState();
}

class _PzFindPageState extends State<PzFindPage> {
  final _q = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;
  List<String> _found = const [];
  List<Contact> _contacts = const [];
  bool _searching = true, _more = false;
  String _problem = '';
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    unawaited(PeerZ.instance.askFindMe()); // who has joined since
    _load(0);
    _scroll.addListener(() {
      if (_more && !_searching && _scroll.position.extentAfter < 400) _load(_found.length);
    });
    database.contactsDao.getHandshakeContacts().then((l) {
      if (mounted) setState(() => _contacts = l.where((c) => c.status != 'blocked' && c.status != 'removed' && c.publicKey != c.deviceId).toList());
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load(int from) async {
    final ask = ++_asked;
    setState(() => _searching = true);
    try {
      final r = await PeerZ.instance.everyone(_q.text.trim(), from);
      if (!mounted || ask != _asked) return;
      setState(() {
        _found = [if (from > 0) ..._found, for (final f in r.people) f.id];
        _more = r.more;
        _searching = false;
        _problem = '';
      });
    } on PzApiError catch (e) {
      if (mounted && ask == _asked) {
        setState(() {
          _searching = false;
          _problem = e.message;
        });
      }
    }
  }

  void _search(String v) {
    _debounce?.cancel();
    _asked++; // an answer to the old words is no longer wanted
    _debounce = Timer(const Duration(milliseconds: 300), () => _load(0));
    setState(() {
      _searching = true;
      _more = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PeerZ.instance,
      builder: (context, _) {
        final pz = PeerZ.instance;
        final typed = _q.text.trim().isNotEmpty;
        final onPeerx = [for (final c in _contacts) if (pz.contacts.containsValue(c.deviceId)) c];
        final away = [for (final c in _contacts) if (!pz.contacts.containsValue(c.deviceId)) c];
        // Those listed under "on PeerX" aren't listed twice.
        final rest = [for (final id in _found) if (typed || !onPeerx.any((c) => pz.contacts[id] == c.deviceId)) id];
        return Scaffold(
          backgroundColor: kBg,
          appBar: AppBar(backgroundColor: kBg, foregroundColor: kFg, elevation: 0, title: const Text('Find people', style: TextStyle(fontWeight: FontWeight.w900))),
          body: ListView(controller: _scroll, keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: [
            TextField(controller: _q, autocorrect: false, style: TextStyle(color: kFg), decoration: pzFieldDecoration('Search by username or name').copyWith(prefixIcon: Icon(CupertinoIcons.search, color: kFg38, size: 19)), onChanged: _search),
            if (_problem.isNotEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(_problem, textAlign: TextAlign.center, style: TextStyle(color: kMuted))),
            if (!typed) ...[
              if (pz.requests.isNotEmpty) _head('Friend requests'),
              for (final f in pz.requests) PzPersonRow(id: f.id, trailing: _answer(context, f.id)),
              if (onPeerx.isNotEmpty) _head('You know them on PeerX'),
              for (final c in onPeerx) _known(c, pz),
              if (rest.isNotEmpty) _head('Everyone on PeerZ'),
            ] else
              const SizedBox(height: 12),
            for (final id in rest) PzPersonRow(id: id),
            if (_searching) const Padding(padding: EdgeInsets.all(20), child: CupertinoActivityIndicator()),
            if (typed && !_searching && rest.isEmpty && _problem.isEmpty) Padding(padding: const EdgeInsets.all(30), child: Text('Nobody found', textAlign: TextAlign.center, style: TextStyle(color: kMuted))),
            if (!typed && away.isNotEmpty) _head('Invite from PeerX'),
            if (!typed)
              for (final c in away) _invite(c, pz),
          ]),
        );
      },
    );
  }

  /// Someone from PeerX who is on PeerZ: add them, with a card in PeerX too.
  Widget _known(Contact c, PeerZ pz) {
    final id = pz.contacts.entries.firstWhere((e) => e.value == c.deviceId).key;
    final f = pz.friends[id];
    final Widget trailing;
    if (pz.isFriend(id)) {
      trailing = _quiet('Friends', () => openPzProfile(context, id));
    } else if (f?.theirs == 'req') {
      trailing = _gold('Accept', () => pzDo(context, () => pz.approve(id)));
    } else if (f?.mine == 'req') {
      trailing = _quiet('Requested', () => pzDo(context, () => pz.unfollow(id)));
    } else {
      trailing = _gold('Add friend', () => pzDo(context, () => pz.requestOnPeerX(id, c.deviceId)));
    }
    return PzPersonRow(id: id, note: People.instance.nameOf(c.deviceId), trailing: trailing);
  }

  Widget _invite(Contact c, PeerZ pz) {
    final wait = pz.nudgeAvailable(c.deviceId);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        PzAvatar(cfg: AvatarCfg.fromName(c.deviceId), size: 46),
        const SizedBox(width: 12),
        Expanded(child: Text(People.instance.nameOf(c.deviceId), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kFg, fontWeight: FontWeight.w800, fontSize: 16))),
        if (wait != null)
          Text('Invited', style: TextStyle(color: kFg38, fontWeight: FontWeight.w700))
        else
          OutlinedButton(
            onPressed: () async {
              await pzDo(context, () => pz.nudge(c.deviceId));
              if (mounted) setState(() {});
            },
            style: OutlinedButton.styleFrom(side: BorderSide(color: kGold), foregroundColor: kGold, visualDensity: VisualDensity.compact),
            child: const Text('Invite', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
      ]),
    );
  }
}

/// Followers, following or blocked.
class PzPeoplePage extends StatelessWidget {
  final String title;
  final List<String> Function() ids;
  const PzPeoplePage({super.key, required this.title, required this.ids});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PeerZ.instance,
      builder: (context, _) {
        final list = ids();
        return Scaffold(
          backgroundColor: kBg,
          appBar: AppBar(backgroundColor: kBg, foregroundColor: kFg, elevation: 0, title: Text(title, style: const TextStyle(fontWeight: FontWeight.w900))),
          body: list.isEmpty
              ? Center(child: Text('Nobody yet', style: TextStyle(color: kMuted)))
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [for (final id in list) PzPersonRow(id: id)]),
        );
      },
    );
  }
}

// ── Settings ─────────────────────────────────────────────────────────────────

/// What each page is called, for "Open to".
const pzPageNames = {'chats': 'Chats', 'camera': 'Camera', 'foryou': 'For You', 'stories': 'Stories', 'posts': 'Posts', 'blog': 'Blog'};

Future<void> _pickStart(BuildContext context) async {
  final pz = PeerZ.instance;
  final choices = pz.separateTabs ? const ['chats', 'camera', 'stories', 'posts', 'blog', 'foryou'] : const ['chats', 'camera', 'foryou'];
  await showCupertinoModalPopup<void>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: const Text('Open PeerZ to'),
      actions: [
        for (final k in choices)
          CupertinoActionSheetAction(
            key: ValueKey('pz-start-$k'),
            isDefaultAction: pz.startPage == k,
            onPressed: () {
              Navigator.pop(ctx);
              pz.setStartPage(k);
            },
            child: Text(pzPageNames[k]!),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
    ),
  );
}

class PzSettingsPage extends StatelessWidget {
  const PzSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PeerZ.instance,
      builder: (context, _) {
        final pz = PeerZ.instance;
        final quiet = pz.quietKinds;
        Widget card(List<Widget> children) => Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Material(color: kCard, borderRadius: BorderRadius.circular(18), clipBehavior: Clip.antiAlias, child: Column(children: children)),
            );
        Widget sw(String title, bool v, ValueChanged<bool>? on) => SwitchListTile(
              activeThumbColor: Colors.black,
              activeTrackColor: kGold,
              title: Text(title, style: TextStyle(color: on == null ? kFg38 : kFg, fontWeight: FontWeight.w600)),
              value: v,
              onChanged: on,
            );
        Widget nav(IconData i, String t, VoidCallback tap, {Widget? extra}) => ListTile(
              leading: Icon(i, color: kGold),
              title: Text(t, style: TextStyle(color: kFg, fontWeight: FontWeight.w700)),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (extra != null) extra,
                const SizedBox(width: 6),
                Icon(CupertinoIcons.chevron_right, color: kFg38, size: 18),
              ]),
              onTap: tap,
            );
        void push(Widget w) => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => w));
        return Scaffold(
          backgroundColor: kBg,
          appBar: AppBar(backgroundColor: kBg, foregroundColor: kFg, elevation: 0, title: const Text('PeerZ settings', style: TextStyle(fontWeight: FontWeight.w900))),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            card([
              nav(CupertinoIcons.person_crop_circle, 'Edit profile', () => push(const PzEditProfilePage())),
              nav(CupertinoIcons.person_2_fill, 'Friend requests', () => push(PzPeoplePage(title: 'Requests', ids: () => [for (final f in pz.requests) f.id])), extra: pz.requests.isNotEmpty ? PzCount(pz.requests.length) : null),
              nav(CupertinoIcons.nosign, 'Blocked', () => push(PzPeoplePage(title: 'Blocked', ids: () => pz.blocked.toList()))),
              sw('Let my PeerX contacts find me', pz.findMe, pz.setFindMe),
              sw('Full screen PeerZ', pz.fullScreen, pz.setFullScreen),
            ]),
            _head('Layout'),
            card([
              sw('Separate tabs', pz.separateTabs, pz.setSeparateTabs),
              Divider(height: 1, color: kLine),
              ListTile(
                key: const ValueKey('pz-open-to'),
                title: Text('Open to', style: TextStyle(color: kFg, fontWeight: FontWeight.w600)),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(pzPageNames[pz.startPage] ?? 'Camera', style: TextStyle(color: kMuted)),
                  const SizedBox(width: 6),
                  Icon(CupertinoIcons.chevron_right, color: kFg38, size: 18),
                ]),
                onTap: () => _pickStart(context),
              ),
            ]),
            _head('Color'),
            card([
              Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(spacing: 14, runSpacing: 14, children: [
                  for (var i = 0; i < pzAccents.length; i++)
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        pz.setAccent(i);
                      },
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(color: pzAccents[i].$2, shape: BoxShape.circle, border: Border.all(color: pz.accentIndex == i ? kFg : Colors.transparent, width: 3)),
                          child: pz.accentIndex == i ? const Icon(CupertinoIcons.checkmark_alt, color: Colors.black, size: 22) : null,
                        ),
                        const SizedBox(height: 4),
                        Text(pzAccents[i].$1, style: TextStyle(color: pz.accentIndex == i ? kFg : kMuted, fontSize: 11.5, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                ]),
              ),
            ]),
            _head('Notifications'),
            card([
              sw('All PeerZ notifications', pz.notifications, pz.setNotifications),
              Divider(height: 1, color: kLine),
              StatefulBuilder(
                builder: (context, redraw) => ListTile(
                  enabled: pz.notifications,
                  title: Text('Sound', style: TextStyle(color: kFg, fontWeight: FontWeight.w600)),
                  trailing: Text(Sounds.pzChoices.where((s) => s.id == Sounds.pz).map((s) => s.label).firstOrNull ?? 'PeerZ', style: TextStyle(color: kMuted)),
                  onTap: () async {
                    await _pickPzSound(context);
                    if (context.mounted) redraw(() {});
                  },
                ),
              ),
              Divider(height: 1, color: kLine),
              for (final e in pzAlertKinds.entries) sw(e.value, !quiet.contains(e.key), pz.notifications ? (v) => pz.setAlertKind(e.key, v) : null),
            ]),
            card([
              ListTile(
                title: const Text('Turn off PeerZ', style: TextStyle(color: kHot, fontWeight: FontWeight.w700)),
                onTap: () async {
                  final ok = await _confirm(context, 'Turn off PeerZ?', 'The tab goes away. Your account and everything in it stays.', 'Turn off');
                  if (ok) {
                    await pz.setEnabled(false);
                    if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                  }
                },
              ),
              Divider(height: 1, color: kLine),
              ListTile(
                title: const Text('Delete PeerZ account', style: TextStyle(color: kHot, fontWeight: FontWeight.w700)),
                onTap: () async {
                  final ok = await _confirm(context, 'Delete PeerZ account?', 'Your username, friends, stories, posts and chats are deleted. This can\'t be undone.', 'Delete');
                  if (!ok || !context.mounted) return;
                  final messenger = ScaffoldMessenger.of(context);
                  final nav = Navigator.of(context);
                  final err = await pz.wipe();
                  if (err != null) {
                    messenger.showSnackBar(SnackBar(content: Text(err)));
                  } else {
                    nav.popUntil((r) => r.isFirst);
                  }
                },
              ),
            ]),
          ]),
        );
      },
    );
  }
}

Future<bool> _confirm(BuildContext context, String title, String body, String yes) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: kCard,
      title: Text(title, style: TextStyle(color: kFg)),
      content: Text(body, style: TextStyle(color: kFg70)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: TextStyle(color: kFg70))),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes, style: const TextStyle(color: kHot, fontWeight: FontWeight.w800))),
      ],
    ),
  );
  return ok == true;
}
