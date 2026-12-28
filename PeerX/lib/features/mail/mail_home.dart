import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/mail/mail_box.dart';
import '../../core/mail/mail_service.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/slide_select.dart';
import 'mail_compose.dart';
import 'mail_settings.dart';
import 'mail_setup.dart';
import 'mail_thread.dart';
import 'mail_widgets.dart';

/// PeerX Mail: setup the first time, the inbox after. [inTab]: shown in the
/// bottom bar (no back button).
class MailPage extends StatefulWidget {
  final bool inTab;
  final double bottomInset;

  /// In the bottom bar: whether its tab is the one showing.
  final bool active;
  const MailPage({
    super.key,
    this.inTab = false,
    this.bottomInset = 0,
    this.active = true,
  });
  @override
  State<MailPage> createState() => _MailPageState();
}

class _MailPageState extends State<MailPage> {
  static int _showing = 0; // pushed Mail pages
  static bool _tabShowing = false;

  @override
  void initState() {
    super.initState();
    if (widget.inTab) {
      _tabShowing = widget.active;
    } else {
      _showing++;
    }
    MailService.onScreen = () => _showing > 0 || _tabShowing;
    unawaited(MailService.instance.start());
  }

  @override
  void didUpdateWidget(MailPage old) {
    super.didUpdateWidget(old);
    if (widget.inTab) {
      _tabShowing = widget.active;
      if (widget.active && !old.active) unawaited(MailService.instance.sync());
    }
  }

  @override
  void dispose() {
    if (widget.inTab) {
      _tabShowing = false;
    } else {
      _showing--;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([MailService.instance, CloudStore.instance]),
      builder: (context, _) {
        final s = MailService.instance;
        if (!CloudStore.instance.loggedIn)
          return _Plain(
            inTab: widget.inTab,
            icon: CupertinoIcons.envelope,
            text: 'Log in to PeerX Cloud first',
          );
        return switch (s.status) {
          MailStatus.notSetUp => MailSetupPage(inTab: widget.inTab),
          MailStatus.elsewhere => _Elsewhere(inTab: widget.inTab),
          MailStatus.ready => MailInbox(
            inTab: widget.inTab,
            bottomInset: widget.bottomInset,
          ),
          MailStatus.off =>
            s.error.isNotEmpty
                ? _Plain(
                    inTab: widget.inTab,
                    icon: CupertinoIcons.envelope_badge,
                    text: s.error,
                  )
                : _Plain(
                    inTab: widget.inTab,
                    icon: CupertinoIcons.envelope,
                    text: '',
                    loading: true,
                  ),
        };
      },
    );
  }
}

class _Plain extends StatelessWidget {
  final bool inTab, loading;
  final IconData icon;
  final String text;
  const _Plain({
    required this.inTab,
    required this.icon,
    required this.text,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: PxTopBar(title: const Text('Mail'), back: !inTab),
      body: Center(
        child: loading
            ? const CupertinoActivityIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 56, color: c.tertiaryLabel),
                  const SizedBox(height: Space.m),
                  Text(
                    text,
                    style: PxType.body.copyWith(color: c.secondaryLabel),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
      ),
    );
  }
}

/// Mail is active on another device.
class _Elsewhere extends StatefulWidget {
  final bool inTab;
  const _Elsewhere({required this.inTab});
  @override
  State<_Elsewhere> createState() => _ElsewhereState();
}

class _ElsewhereState extends State<_Elsewhere> {
  bool _busy = false;

  Future<void> _use() async {
    final bring = await showMailSwitchSheet(context);
    if (bring == null || !mounted) return;
    setState(() => _busy = true);
    final err = await MailService.instance.useHere(bring: bring);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) showToast(context, err);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final s = MailService.instance;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: PxTopBar(title: const Text('Mail'), back: !widget.inTab),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(Space.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.device_phone_portrait,
                size: 56,
                color: c.tertiaryLabel,
              ),
              const SizedBox(height: Space.m),
              Text(
                s.movingOut ? 'Moving mail' : 'Mail moved to another device',
                style: PxType.headline.copyWith(color: c.label),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Space.xl),
              if (s.movingOut)
                const CupertinoActivityIndicator()
              else
                PxButton(
                  'Use here',
                  key: const ValueKey('mail-use-here'),
                  busy: _busy,
                  onPressed: _busy ? null : _use,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Bring my mail here" (true) or "Just send" (false); null if cancelled.
Future<bool?> showMailSwitchSheet(BuildContext context) async {
  bool? pick;
  await showActions(
    context,
    title: 'Mail is on another device',
    actions: [
      PxAction('Bring my mail here', () => pick = true),
      PxAction('Just send', () => pick = false),
    ],
  );
  return pick;
}

const _folderNames = {
  'inbox': 'Inbox',
  'sent': 'Sent',
  'drafts': 'Drafts',
  'archive': 'Archive',
  'spam': 'Spam',
  'trash': 'Trash',
};

class MailInbox extends StatefulWidget {
  final bool inTab;
  final double bottomInset;
  const MailInbox({super.key, required this.inTab, this.bottomInset = 0});

  @visibleForTesting
  static Color swipeColour(String action) =>
      _MailInboxState.swipeLook(action).$2;
  @override
  State<MailInbox> createState() => _MailInboxState();
}

class _MailInboxState extends State<MailInbox> with WidgetsBindingObserver {
  late String _inbox = MailService.instance.mainInbox;
  String _folder = 'inbox';
  String _search = '';
  final _picked = <String>{};
  final _searchCtl = TextEditingController();

  // Hold a row and drag: every row passed is picked; drag back to unpick.
  final _scroll = ScrollController();
  final _listKey = GlobalKey();
  final _rowKeys = <String, GlobalKey>{};
  List<String> _order = const [];
  String? _dragAnchor;
  Set<String> _dragBase = {};
  Offset? _dragAt;
  Timer? _edgeTimer;

  String? _rowAt(Offset global) {
    for (final e in _rowKeys.entries) {
      final box = e.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      if (global.dy >= top && global.dy < top + box.size.height) return e.key;
    }
    return null;
  }

  void _dragStart(LongPressStartDetails d) {
    final t = _rowAt(d.globalPosition);
    if (t == null) return;
    Haptics.lift();
    _dragAnchor = t;
    _dragBase = {..._picked};
    _dragAt = d.globalPosition;
    setState(() => _picked.add(t));
  }

  void _dragMove(LongPressMoveUpdateDetails d) {
    if (_dragAnchor == null) return;
    _dragAt = d.globalPosition;
    _applyDrag();
    _edgeScroll();
  }

  void _dragEnd([Object? _]) {
    _dragAnchor = null;
    _edgeTimer?.cancel();
    _edgeTimer = null;
  }

  void _applyDrag() {
    final at = _dragAt, anchor = _dragAnchor;
    if (at == null || anchor == null) return;
    final t = _rowAt(at);
    if (t == null) return;
    final a = _order.indexOf(anchor), b = _order.indexOf(t);
    if (a < 0 || b < 0) return;
    final next = {
      ..._dragBase,
      ..._order.sublist(math.min(a, b), math.max(a, b) + 1),
    };
    if (next.length != _picked.length || !next.containsAll(_picked)) {
      Haptics.tick();
      setState(
        () => _picked
          ..clear()
          ..addAll(next),
      );
    }
  }

  /// Near the top or bottom while dragging: the list scrolls by itself.
  void _edgeScroll() {
    final box = _listKey.currentContext?.findRenderObject() as RenderBox?;
    final at = _dragAt;
    if (box == null || at == null || !_scroll.hasClients) return;
    final top = box.localToGlobal(Offset.zero).dy,
        bottom = top + box.size.height;
    const zone = 70.0;
    final dir = at.dy < top + zone
        ? -1
        : (at.dy > bottom - zone - widget.bottomInset ? 1 : 0);
    if (dir == 0) {
      _edgeTimer?.cancel();
      _edgeTimer = null;
      return;
    }
    _edgeTimer ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      final p = _scroll.position;
      final next = (p.pixels + dir * 9).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      );
      if (next == p.pixels) return;
      _scroll.jumpTo(next);
      _applyDrag();
    });
  }

  MailService get _s => MailService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchCtl.dispose();
    _scroll.dispose();
    _edgeTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_s.start());
  }

  String _label(String inbox) =>
      inbox == MailService.allInboxes ? 'All inboxes' : '$inbox@$mailDomain';

  /// Unread in the inboxes not being looked at now.
  int _otherUnread() {
    if (_inbox == MailService.allInboxes) return 0;
    var n = 0;
    for (final a in _s.mailAddresses) {
      if (a.name != _inbox) n += _s.unread(a.name);
    }
    return n;
  }

  Future<void> _pickInbox() async {
    Haptics.tick();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.px.groupedBackground,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet))),
      builder: (ctx) => ListenableBuilder(
        listenable: _s,
        builder: (ctx, _) {
          final s = _s;
          final c = ctx.px;
          Widget row(String key, String title, int unread, bool on, VoidCallback tap, {bool main = false}) => PxRow(
                key: ValueKey(key),
                title: main ? '$title ★' : title,
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (unread > 0) PxBadge(unread),
                  if (on) ...[const SizedBox(width: 8), Icon(CupertinoIcons.checkmark_alt, color: c.accent, size: 20)],
                ]),
                onTap: () {
                  Navigator.of(ctx).pop();
                  tap();
                },
              );
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: Space.xl),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  PxSection(children: [
                    row('mail-inbox-all', 'All inboxes', s.unread(MailService.allInboxes), _inbox == MailService.allInboxes, () => setState(() => _inbox = MailService.allInboxes)),
                    for (final a in s.mailAddresses)
                      row('mail-inbox-${a.name}', a.email, s.unread(a.name), _inbox == a.name, () => setState(() => _inbox = a.name), main: s.mainInbox == a.name),
                  ]),
                  PxSection(children: [
                    PxRow(
                      title: 'Addresses',
                      chevron: true,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        pushPage(context, const MailAddressesPage());
                      },
                    ),
                  ]),
                ]),
              ),
            ),
          );
        },
      ),
    );
    _picked.clear();
  }

  Future<void> _act(String action, Iterable<String> threads) async {
    Haptics.tick();
    for (final t in threads.toList()) {
      switch (action) {
        case 'archive':
          await _s.markThread(t, folder: 'archive');
        case 'delete':
          if (_folder == 'trash') {
            await _s.deleteThread(t);
          } else {
            await _s.markThread(t, folder: 'trash');
          }
        case 'forever':
          await _s.deleteThread(t);
        case 'read':
          await _s.markThread(t, read: _s.threadUnread(t) > 0);
        case 'spam':
          await _s.markThread(t, folder: 'spam');
        case 'inbox' || 'notspam' || 'restore':
          await _s.markThread(t, folder: 'inbox');
      }
    }
  }

  /// Each folder's swipes: left, then right.
  (String, String) _swipes() => switch (_folder) {
    'archive' => ('inbox', 'read'),
    'spam' => ('notspam', 'delete'),
    'trash' => ('forever', 'restore'),
    _ => (_s.swipeLeft, _s.swipeRight),
  };

  static (IconData, Color, String) swipeLook(
    String action, {
    bool unread = false,
  }) => switch (action) {
    'delete' => (CupertinoIcons.trash_fill, const Color(0xFFFF3B30), 'Delete'),
    'forever' => (
      CupertinoIcons.trash_fill,
      const Color(0xFFFF3B30),
      'Delete forever',
    ),
    'read' => (
      unread
          ? CupertinoIcons.envelope_open_fill
          : CupertinoIcons.envelope_badge_fill,
      const Color(0xFF0A84FF),
      unread ? 'Read' : 'Unread',
    ),
    'spam' => (
      CupertinoIcons.xmark_shield_fill,
      const Color(0xFFFF9F0A),
      'Spam',
    ),
    'notspam' => (
      CupertinoIcons.checkmark_shield_fill,
      const Color(0xFF30D158),
      'Not spam',
    ),
    'restore' => (
      CupertinoIcons.arrow_uturn_left,
      const Color(0xFF30D158),
      'Restore',
    ),
    'inbox' => (
      CupertinoIcons.tray_arrow_down_fill,
      const Color(0xFF30D158),
      'Inbox',
    ),
    _ => (CupertinoIcons.archivebox_fill, const Color(0xFF5E5CE6), 'Archive'),
  };

  void _compose([MailDraft? d]) =>
      pushPage(context, MailComposePage(draft: d), fullscreen: true);

  Widget _swipeBg(String action, bool left, bool unread) {
    final (icon, color, label) = swipeLook(action, unread: unread);
    return Container(
      key: ValueKey('mail-swipe-${left ? 'left' : 'right'}-$action'),
      color: color,
      alignment: left ? Alignment.centerRight : Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: Space.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 24),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  final _folderKeys = [for (final _ in MailService.folders) GlobalKey()];

  void _goFolder(String f) {
    if (f == _folder) return;
    Haptics.tick();
    setState(() {
      _folder = f;
      _picked.clear();
    });
  }

  Widget _folderBar(MailService s) {
    final c = context.px;
    final folders = MailService.folders;
    int count(String f) => switch (f) {
      'inbox' => s.unread(_inbox),
      'drafts' => s.drafts.length,
      'spam' =>
        s
            .threads('spam', _inbox)
            .where((m) => s.threadUnread(m.thread) > 0)
            .length,
      _ => 0,
    };
    final sel = folders.indexOf(_folder);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.m, 2, Space.m, 6),
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: c.fill,
          borderRadius: BorderRadius.circular(13),
        ),
        child: SlideSelect(
          key: const ValueKey('mail-folder-slide'),
          itemKeys: _folderKeys,
          dark: c.isDark,
          onSelect: (i) => _goFolder(folders[i]),
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth / folders.length;
              return Stack(
                children: [
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    left: sel * w + 3,
                    top: 3,
                    width: w - 6,
                    height: 34,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.isDark
                            ? const Color(0xFF636366)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.12),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < folders.length; i++)
                        Expanded(
                          child: GestureDetector(
                            key: _folderKeys[i],
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _goFolder(folders[i]),
                            child: Container(
                              key: ValueKey('mail-folder-${folders[i]}'),
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        _folderNames[folders[i]]!,
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: c.label,
                                          fontWeight: i == sel
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (count(folders[i]) > 0)
                                    Container(
                                      margin: const EdgeInsets.only(left: 3),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      constraints: const BoxConstraints(
                                        minWidth: 16,
                                      ),
                                      height: 16,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: folders[i] == 'inbox'
                                            ? c.accent
                                            : c.secondaryLabel.withOpacity(
                                                0.35,
                                              ),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        count(folders[i]) > 99
                                            ? '99+'
                                            : '${count(folders[i])}',
                                        style: TextStyle(
                                          fontSize: 10,
                                          height: 1,
                                          color: folders[i] == 'inbox'
                                              ? c.onAccent
                                              : c.label,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: _s,
      builder: (context, _) {
        final s = _s;
        if (_inbox != MailService.allInboxes &&
            !s.mailAddresses.any((a) => a.name == _inbox))
          _inbox = s.mainInbox;
        final rows = _folder == 'drafts'
            ? const <MailMsg>[]
            : s.threads(_folder, _inbox, search: _search);
        final drafts = _folder == 'drafts' ? s.drafts : const <MailDraft>[];
        _picked.removeWhere((t) => !rows.any((m) => m.thread == t));
        _order = [for (final m in rows) m.thread];
        _rowKeys.removeWhere((t, _) => !_order.contains(t));
        final picking = _picked.isNotEmpty;
        final (swl, swr) = _swipes();
        return Scaffold(
          backgroundColor: c.background,
          appBar: PxTopBar(
            back: !widget.inTab && !picking,
            leading: picking
                ? Padding(
                    padding: const EdgeInsets.only(left: Space.m),
                    child: CupertinoButton(
                      key: const ValueKey('mail-pick-done'),
                      padding: EdgeInsets.zero,
                      onPressed: () => setState(_picked.clear),
                      child: const Text('Done'),
                    ),
                  )
                : null,
            title: picking
                ? Text('${_picked.length} selected')
                : GestureDetector(
                    key: const ValueKey('mail-inbox-pick'),
                    onTap: _pickInbox,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _label(_inbox),
                            overflow: TextOverflow.ellipsis,
                            style: PxType.headline.copyWith(color: c.label),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          CupertinoIcons.chevron_down,
                          size: 14,
                          color: c.secondaryLabel,
                        ),
                        // New mail in the other inboxes.
                        if (_otherUnread() > 0) ...[
                          const SizedBox(width: 6),
                          PxBadge(_otherUnread(), key: const ValueKey('mail-other-unread')),
                        ],
                      ],
                    ),
                  ),
            actions: picking
                ? [
                    CupertinoButton(
                      key: const ValueKey('mail-pick-all'),
                      padding: const EdgeInsets.only(right: 6),
                      onPressed: () => setState(
                        () => _picked.length == rows.length
                            ? _picked.clear()
                            : _picked.addAll(rows.map((m) => m.thread)),
                      ),
                      child: Text(
                        _picked.length == rows.length ? 'None' : 'All',
                      ),
                    ),
                  ]
                : [
                    CupertinoButton(
                      key: const ValueKey('mail-settings'),
                      padding: EdgeInsets.zero,
                      onPressed: () =>
                          pushPage(context, const MailSettingsPage()),
                      child: const Icon(CupertinoIcons.gear),
                    ),
                  ],
          ),
          body: Stack(
            children: [
              Column(
                children: [
                  _folderBar(s),
                  if (s.moving != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Space.l,
                        0,
                        Space.l,
                        6,
                      ),
                      child: Text(
                        s.moving!.total == 0
                            ? 'Waiting for your other device'
                            : 'Moving · ${s.moving!.done}/${s.moving!.total}',
                        style: PxType.footnote.copyWith(
                          color: c.secondaryLabel,
                        ),
                      ),
                    ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: s.sync,
                      child: GestureDetector(
                        key: _listKey,
                        onLongPressStart: _folder == 'drafts'
                            ? null
                            : _dragStart,
                        onLongPressMoveUpdate: _folder == 'drafts'
                            ? null
                            : _dragMove,
                        onLongPressEnd: _dragEnd,
                        onLongPressCancel: _dragEnd,
                        child: ListView.builder(
                          controller: _scroll,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.only(
                            bottom: widget.bottomInset + 96,
                          ),
                          itemCount:
                              (_folder == 'drafts'
                                  ? drafts.length
                                  : rows.length) +
                              1,
                          itemBuilder: (context, i) {
                            if (i == 0) {
                              final empty = _folder == 'drafts'
                                  ? drafts.isEmpty
                                  : rows.isEmpty;
                              return Column(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      Space.l,
                                      2,
                                      Space.l,
                                      4,
                                    ),
                                    child: CupertinoSearchTextField(
                                      key: const ValueKey('mail-search'),
                                      controller: _searchCtl,
                                      onChanged: (v) =>
                                          setState(() => _search = v),
                                    ),
                                  ),
                                  if (empty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 90),
                                      child: Column(
                                        children: [
                                          Icon(
                                            _emptyIcon(_folder),
                                            size: 46,
                                            color: c.tertiaryLabel,
                                          ),
                                          const SizedBox(height: Space.s),
                                          Text(
                                            'No mail',
                                            style: PxType.body.copyWith(
                                              color: c.secondaryLabel,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              );
                            }
                            if (_folder == 'drafts') {
                              final d = drafts[i - 1];
                              return Dismissible(
                                key: ValueKey('mail-draft-${d.id}'),
                                direction: DismissDirection.endToStart,
                                background: const SizedBox.shrink(),
                                secondaryBackground: _swipeBg(
                                  'delete',
                                  true,
                                  false,
                                ),
                                confirmDismiss: (_) async {
                                  await _s.dropDraft(d.id);
                                  return true;
                                },
                                child: _DraftRow(
                                  draft: d,
                                  onTap: () => _compose(d),
                                ),
                              );
                            }
                            final m = rows[i - 1];
                            final unread = s.threadUnread(m.thread) > 0;
                            final row = _MailRow(
                              msg: m,
                              unread: unread,
                              sentFolder: _folder == 'sent',
                              picked: _picked.contains(m.thread),
                              picking: picking,
                              onTap: () {
                                if (picking) {
                                  Haptics.tick();
                                  setState(
                                    () => _picked.contains(m.thread)
                                        ? _picked.remove(m.thread)
                                        : _picked.add(m.thread),
                                  );
                                  return;
                                }
                                pushPage(
                                  context,
                                  MailThreadPage(thread: m.thread),
                                );
                              },
                            );
                            final keyed = KeyedSubtree(
                              key: _rowKeys.putIfAbsent(
                                m.thread,
                                GlobalKey.new,
                              ),
                              child: row,
                            );
                            if (picking) return keyed;
                            return Dismissible(
                              key: ValueKey('mail-row-${m.thread}'),
                              background: _swipeBg(swr, false, unread),
                              secondaryBackground: _swipeBg(swl, true, unread),
                              confirmDismiss: (dir) async {
                                final a = dir == DismissDirection.endToStart
                                    ? swl
                                    : swr;
                                await _act(a, [m.thread]);
                                // Read/unread stays in the list; the others leave it.
                                return a != 'read';
                              },
                              child: keyed,
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (picking)
                Positioned(
                  left: Space.m,
                  right: Space.m,
                  bottom:
                      widget.bottomInset +
                      Space.s +
                      (widget.inTab
                          ? 0
                          : MediaQuery.of(context).padding.bottom),
                  child: Container(
                    height: 62,
                    decoration: BoxDecoration(
                      color: c.elevated,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: c.separator.withOpacity(0.5),
                        width: 0.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.18),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        for (final a in [
                          'read',
                          if (_folder == 'archive' || _folder == 'trash')
                            'inbox'
                          else
                            'archive',
                          if (_folder == 'spam') 'notspam' else 'spam',
                          if (_folder == 'trash') 'forever' else 'delete',
                        ])
                          Expanded(child: _pickButton(a, rows)),
                      ],
                    ),
                  ),
                )
              else
                Positioned(
                  right: Space.l,
                  bottom:
                      widget.bottomInset +
                      Space.l +
                      (widget.inTab
                          ? 0
                          : MediaQuery.of(context).padding.bottom),
                  child: FloatingActionButton(
                    key: const ValueKey('mail-compose'),
                    heroTag: 'mail-compose',
                    backgroundColor: c.accent,
                    foregroundColor: c.onAccent,
                    onPressed: () => _compose(),
                    child: const Icon(CupertinoIcons.pencil),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _pickButton(String a, List<MailMsg> rows) {
    final c = context.px;
    final anyUnread = _picked.any((t) => _s.threadUnread(t) > 0);
    final (icon, color, label) = swipeLook(a, unread: anyUnread);
    final short = a == 'forever' ? 'Delete' : label;
    final col = a == 'delete' || a == 'forever' ? color : c.label;
    return CupertinoButton(
      key: ValueKey('mail-pick-$a'),
      padding: EdgeInsets.zero,
      onPressed: () async {
        if (a == 'forever' &&
            !await showConfirm(
              context,
              title: 'Delete forever?',
              confirm: 'Delete',
              destructive: true,
            ))
          return;
        if (a == 'read') {
          // All read, or all unread: one choice for the lot.
          for (final t in _picked.toList()) {
            await _s.markThread(t, read: anyUnread);
          }
        } else {
          await _act(a, _picked);
        }
        if (mounted) setState(_picked.clear);
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: col, size: 22),
          const SizedBox(height: 3),
          Text(short, maxLines: 1, style: TextStyle(fontSize: 11, color: col)),
        ],
      ),
    );
  }

  static IconData _emptyIcon(String f) => switch (f) {
    'sent' => CupertinoIcons.paperplane,
    'drafts' => CupertinoIcons.doc_text,
    'archive' => CupertinoIcons.archivebox,
    'spam' => CupertinoIcons.xmark_shield,
    'trash' => CupertinoIcons.trash,
    _ => CupertinoIcons.tray,
  };
}

class _MailRow extends StatelessWidget {
  final MailMsg msg;
  final bool unread, sentFolder, picked, picking;
  final VoidCallback onTap;
  const _MailRow({
    required this.msg,
    required this.unread,
    required this.sentFolder,
    required this.picked,
    required this.picking,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final s = MailService.instance;
    final m = msg;
    final toThem = sentFolder || m.kind == 'sent';
    final who = toThem ? (m.to.isEmpty ? '' : nameIn(m.to.first)) : m.who;
    final local = m.rcpt.split('@').first.replaceAll(RegExp(r'\+.*$'), '');
    final viaAlias = m.kind == 'in' && s.aliases.any((a) => a.name == local);
    final count = s.thread(m.thread).length;
    final avatar = SizedBox(
      width: 42,
      height: 42,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 160),
        transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
        child: picking
            ? Container(
                key: ValueKey(picked),
                decoration: BoxDecoration(
                  color: picked ? c.accent : c.fill,
                  shape: BoxShape.circle,
                  border: picked
                      ? null
                      : Border.all(color: c.separator, width: 1.2),
                ),
                child: picked
                    ? Icon(
                        CupertinoIcons.checkmark_alt,
                        color: c.onAccent,
                        size: 22,
                      )
                    : null,
              )
            : MailAvatar(
                key: const ValueKey('av'),
                name: who,
                addr: toThem
                    ? (m.to.isEmpty ? '' : addrIn(m.to.first))
                    : m.fromAddr,
                size: 42,
              ),
      ),
    );
    return Material(
      color: picked ? c.accent.withOpacity(0.09) : c.background,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 11, Space.l, 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: Space.l,
                height: 42,
                child: unread
                    ? Center(
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: c.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      )
                    : null,
              ),
              avatar,
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // Name (and count) take the room; the time sits at the right edge.
                        Expanded(
                          child: Row(
                            children: [
                              if (toThem)
                                Text(
                                  'To: ',
                                  style: PxType.body.copyWith(
                                    color: c.secondaryLabel,
                                  ),
                                ),
                              Flexible(
                                child: Text(
                                  who.isEmpty ? '(No one)' : who,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PxType.body.copyWith(
                                    color: c.label,
                                    fontWeight: unread
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (count > 1)
                                Container(
                                  margin: const EdgeInsets.only(left: 6),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 0.5,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: c.secondaryLabel.withOpacity(0.6),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Text(
                                    '$count',
                                    style: PxType.caption.copyWith(
                                      color: c.secondaryLabel,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (m.e2e)
                          Padding(
                            padding: const EdgeInsets.only(left: 6, right: 4),
                            child: Icon(
                              CupertinoIcons.lock_fill,
                              size: 12,
                              color: c.success,
                            ),
                          ),
                        Padding(
                          key: const ValueKey('mail-row-time'),
                          padding: const EdgeInsets.only(left: 6),
                          child: Text(
                            mailTime(m.date),
                            style: PxType.footnote.copyWith(
                              color: unread ? c.accent : c.secondaryLabel,
                              fontWeight: unread
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            m.subject.isEmpty ? '(No subject)' : m.subject,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PxType.subhead.copyWith(
                              color: c.label,
                              fontWeight: unread
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                        if (m.attachments > 0)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Icon(
                              CupertinoIcons.paperclip,
                              size: 14,
                              color: c.secondaryLabel,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Row(
                      children: [
                        if (viaAlias)
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: c.accent.withOpacity(0.13),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              local,
                              style: PxType.caption.copyWith(
                                color: c.accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        Expanded(
                          child: Text(
                            m.snippet.isEmpty ? ' ' : m.snippet,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PxType.subhead.copyWith(
                              color: c.secondaryLabel,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DraftRow extends StatelessWidget {
  final MailDraft draft;
  final VoidCallback onTap;
  const _DraftRow({required this.draft, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final d = draft;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    d.to.isEmpty ? 'Draft' : nameIn(d.to.first),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PxType.body.copyWith(
                      color: c.destructive,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Text(
                  mailTime(int.tryParse(d.id) ?? 0),
                  style: PxType.footnote.copyWith(color: c.secondaryLabel),
                ),
              ],
            ),
            Text(
              d.subject.isEmpty ? '(No subject)' : d.subject,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PxType.subhead.copyWith(color: c.label),
            ),
            if (d.body.trim().isNotEmpty)
              Text(
                d.body.trim().replaceAll(RegExp(r'\s+'), ' '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PxType.subhead.copyWith(color: c.secondaryLabel),
              ),
          ],
        ),
      ),
    );
  }
}
