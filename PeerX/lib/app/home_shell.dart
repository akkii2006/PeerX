import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../core/settings/app_prefs.dart';
import '../core/chats/open_chat.dart';
import '../design/glass.dart';
import '../design/haptics.dart';
import '../design/tokens.dart';
import '../design/widgets/controls.dart';
import '../design/widgets/slide_select.dart';
import '../features/calls/calls_tab.dart';
import '../features/cloud/cloud_setup.dart';
import '../features/chats/chat_list_data.dart';
import '../core/mail/mail_service.dart';
import '../core/cloud/cloud_store.dart';
import '../features/mail/mail_home.dart';
import 'open_tabs.dart';
import '../features/vpn/vpn_page.dart';
import '../core/shield/shield.dart';
import 'bar_prefs.dart';
import '../features/chats/chats_tab.dart';
import '../features/you/you_tab.dart';
import '../peerz/pz_home.dart';
import '../peerz/pz_store.dart';
import '../peerz/pz_theme.dart';

/// The three tabs, with a liquid-glass bar floating at the bottom.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = AppPrefs.instance.i('startTab');
  int _before = 0; // where to go back to on leaving full screen PeerZ
  // Unread in the chats the list shows: a message nobody can open never keeps
  // a badge up. Listened to once, here, for as long as the app is open: the
  // tab bar comes and goes (full screen PeerZ) and must not listen again.
  final _unread = ValueNotifier<int>(0);
  StreamSubscription<List<ChatItem>>? _unreadSub;
  // One per tab (Chats, Calls, You, PeerZ, PeerX Cloud, Mail), for sliding between them.
  final _tabKeys = List.generate(7, (_) => GlobalKey());
  // Only these PeerZ changes rebuild the shell (not every post or save).
  late bool _pzOn = PeerZ.instance.enabled, _pzFull = PeerZ.instance.fullScreen;

  @override
  void initState() {
    super.initState();
    // A PeerZ notification was tapped: show PeerZ.
    PeerZ.instance.openTab.addListener(_openPeerZ);
    PeerZ.instance.addListener(_pzChanged);
    // A chat was opened from a banner or notification: show Chats under it.
    OpenChats.showChatsTab.addListener(_openChats);
    MailService.instance.addListener(_mailChanged);
    OpenTabs.mail = () {
      if (mounted) setState(() => _tab = 5);
    };
    _mailTab = MailService.instance.status == MailStatus.off ? MailService.tabRemembered : MailService.instance.setUp && MailService.instance.inBottomBar;
    _mailUnread = MailService.instance.unreadTotal;
    _unreadSub = watchChatItems().listen((items) {
      _unread.value = items.where((i) => !i.hidden && !i.isSelf).fold<int>(0, (a, s) => a + s.unread);
    });
  }

  void _openChats() {
    if (!mounted || _tab == 0) return;
    setState(() => _tab = 0);
  }

  @override
  void dispose() {
    PeerZ.instance.openTab.removeListener(_openPeerZ);
    PeerZ.instance.removeListener(_pzChanged);
    OpenChats.showChatsTab.removeListener(_openChats);
    MailService.instance.removeListener(_mailChanged);
    OpenTabs.mail = null;
    _unreadSub?.cancel();
    _unread.dispose();
    super.dispose();
  }

  // Only whether Mail sits in the bar (and its unread count) redraws the shell.
  bool _mailTab = false;
  int _mailUnread = 0;
  void _mailChanged() {
    final s = MailService.instance;
    final tab = s.status == MailStatus.off ? MailService.tabRemembered && CloudStore.instance.loggedIn : s.setUp && s.inBottomBar;
    final unread = s.unreadTotal;
    if (tab == _mailTab && unread == _mailUnread) return;
    _mailTab = tab;
    _mailUnread = unread;
    if (mounted) setState(() {});
  }

  void _pzChanged() {
    final on = PeerZ.instance.enabled, full = PeerZ.instance.fullScreen;
    if (on == _pzOn && full == _pzFull) return;
    _pzOn = on;
    _pzFull = full;
    if (mounted) setState(() {});
  }

  void _openPeerZ() {
    if (!PeerZ.instance.enabled || !mounted) return;
    setState(() {
      if (_tab != 3) _before = _tab;
      _tab = 3;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Listenable.merge([AppPrefs.instance, BarPrefs.instance, Shield.instance.shown]), builder: (context, _) => _build(context));

  /// Whether the bar shows words under the icons (not with seven tabs).
  static bool _labels = true;

  static const _ids = {'chats': 0, 'calls': 1, 'you': 2, 'peerz': 3, 'cloud': 4, 'mail': 5, 'vpn': 6};

  Widget _build(BuildContext context) {
    final c = context.px;
    // With calls turned off in Privacy, the Calls tab goes away.
    final calls = AppPrefs.instance.b('allowCalls');
    final pz = _pzOn;
    final cloud = AppPrefs.instance.b('cloudBeta') && AppPrefs.instance.b('cloudTab');
    // Full screen PeerZ works either way. With PeerX Cloud in the bar there is
    // no room for the gold PeerZ button, so PeerZ shows as a plain tab icon.
    final pzFull = _pzFull;
    final pzTile = pzFull && !cloud;
    final mail = _mailTab;
    final bar = BarPrefs.instance;
    final vpn = bar.vpnTab && Shield.instance.shown.value;
    // In the bar, in the person's order (at most six).
    final inBar = <String>[
      for (final id in bar.order)
        if (switch (id) {
          'calls' => calls && !bar.hidden('calls'),
          'peerz' => pz && !bar.hidden('peerz'),
          'cloud' => cloud,
          'mail' => mail,
          'vpn' => vpn,
          _ => true,
        })
          id,
    ].take(BarPrefs.most).toList();
    final shown = (!calls && _tab == 1) || (!pz && _tab == 3) || (!cloud && _tab == 4) || (!mail && _tab == 5) || (!vpn && _tab == 6) || _tab > 6 || _tab < 0 ? 0 : _tab;
    final bottom = MediaQuery.of(context).padding.bottom;
    final labels = AppPrefs.instance.tabLabels && inBar.length <= BarPrefs.withLabels;
    _labels = labels;
    final barH = (labels ? (AppPrefs.instance.b('tabBarCompact') ? 50.0 : 58.0) : (AppPrefs.instance.b('tabBarCompact') ? 42.0 : 48.0)) + bottom;
    // Full screen PeerZ covers PeerX's tabs; its own exit button leads back.
    // PeerZ hidden from the bar but opened (from You): full screen, with its own way back.
    final full = shown == 3 && (pzFull || !inBar.contains('peerz'));
    return Scaffold(
      backgroundColor: c.background,
      body: Stack(children: [
        Positioned.fill(
          child: IndexedStack(index: shown, children: [
            ChatsTab(bottomInset: barH),
            CallsTab(bottomInset: barH),
            YouTab(bottomInset: barH),
            if (pz) PeerZTab(bottomInset: full ? bottom : barH, active: shown == 3, onExit: full ? () => setState(() => _tab = _before == 3 ? 0 : _before) : null) else const SizedBox.shrink(),
            if (cloud) Padding(padding: EdgeInsets.only(bottom: barH), child: MediaQuery.removePadding(context: context, removeBottom: true, child: const CloudPage())) else const SizedBox.shrink(),
            if (mail) MailPage(inTab: true, bottomInset: barH, active: shown == 5) else const SizedBox.shrink(),
            if (vpn) Padding(padding: EdgeInsets.only(bottom: barH), child: MediaQuery.removePadding(context: context, removeBottom: true, child: const VpnPage(inTab: true))) else const SizedBox.shrink(),
          ]),
        ),
        if (!full)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: GlassSurface(
            border: false,
            child: Container(
              height: barH,
              padding: EdgeInsets.only(bottom: bottom),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: c.separator.withOpacity(0.5), width: 0.5))),
              child: ValueListenableBuilder<int>(
                valueListenable: _unread,
                builder: (context, unread, _) {
                  // The tabs shown, in order: slide along them to switch (iPhone).
                  final ids = [for (final id in inBar) _ids[id]!];
                  Widget tab(String id) {
                    final i = _ids[id]!;
                    final ic = BarPrefs.icons[id];
                    final v = bar.iconOf(id);
                    final (off, on) = ic == null ? (CupertinoIcons.circle, CupertinoIcons.circle_fill) : ic[v];
                    switch (id) {
                      case 'peerz':
                        if (pzTile) {
                          return Row(mainAxisSize: MainAxisSize.min, children: [
                            Container(width: 1, height: 28, color: c.separator),
                            ListenableBuilder(listenable: PeerZ.instance, builder: (context, _) => _PzTile(key: _tabKeys[3], selected: shown == 3, badge: PeerZ.instance.unopened, onTap: () => _select(3))),
                          ]);
                        }
                        return Expanded(
                          child: ListenableBuilder(
                            listenable: PeerZ.instance,
                            builder: (context, _) => _Tab(key: _tabKeys[3], icon: CupertinoIcons.camera, iconOn: CupertinoIcons.camera_fill, custom: (on) => PzLogo(size: 26, dim: !on), label: 'PeerZ', selected: shown == 3, badge: PeerZ.instance.unopened, onTap: () => _select(3), expand: false),
                          ),
                        );
                      case 'vpn':
                        return _Tab(
                          key: _tabKeys[6],
                          icon: off,
                          iconOn: on,
                          custom: v == 0 ? (sel) => VpnMark(size: 26, color: sel ? c.accent : c.secondaryLabel, filled: sel) : null,
                          label: 'VPN',
                          selected: shown == 6,
                          onTap: () => _select(6),
                        );
                      default:
                        return _Tab(
                          key: _tabKeys[i],
                          icon: off,
                          iconOn: on,
                          label: BarPrefs.names[id]!,
                          selected: shown == i,
                          badge: id == 'chats' ? unread : (id == 'mail' ? _mailUnread : 0),
                          onTap: () => _select(i),
                        );
                    }
                  }

                  return SlideSelect(
                    key: const ValueKey('tabbar-slide'),
                    itemKeys: [for (final i in ids) _tabKeys[i]],
                    dark: c.isDark,
                    onSelect: (i) => _select(ids[i]),
                    child: Row(children: [for (final id in inBar) tab(id)                  ]),
                  );
                },
              ),
            ),
          ),
        ),
      ]),
    );
  }

  void _select(int i) {
    if (i == _tab) return;
    Haptics.tick();
    setState(() {
      if (i == 3) _before = _tab;
      _tab = i;
    });
  }
}

/// The PeerZ button: filled with its colour, apart from PeerX's tabs.
class _PzTile extends StatelessWidget {
  final bool selected;
  final int badge;
  final VoidCallback onTap;
  const _PzTile({super.key, required this.selected, required this.badge, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Center(
            child: Stack(clipBehavior: Clip.none, children: [
              AnimatedContainer(
                duration: Motion.normal,
                curve: Curves.easeOutCubic,
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: kGold,
                  borderRadius: BorderRadius.circular(17),
                  boxShadow: [BoxShadow(color: kGold.withValues(alpha: selected ? 0.55 : 0.2), blurRadius: selected ? 14 : 6)],
                ),
                child: MediaQuery.withNoTextScaling(child: const Text('PeerZ', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 15, letterSpacing: -0.3))),
              ),
              if (badge > 0) Positioned(top: -6, right: -8, child: PxBadge(badge)),
            ]),
          ),
        ),
      );
}

class _Tab extends StatelessWidget {
  final IconData icon;
  final IconData iconOn;
  final String label;
  final bool selected;
  final int badge;
  final VoidCallback onTap;
  final Widget Function(bool selected)? custom;
  final bool expand;
  const _Tab({super.key, required this.icon, required this.iconOn, required this.label, required this.selected, this.badge = 0, required this.onTap, this.custom, this.expand = true});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final color = selected ? c.accent : c.secondaryLabel;
    final tab = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Stack(clipBehavior: Clip.none, children: [
            AnimatedScale(
              scale: selected ? 1.08 : 1,
              duration: Motion.normal,
              curve: Curves.easeOutBack,
              child: custom != null ? custom!(selected) : Icon(selected ? iconOn : icon, color: color, size: 26),
            ),
            if (badge > 0) Positioned(top: -4, right: -14, child: PxBadge(badge)),
          ]),
          if (_HomeShellState._labels) const SizedBox(height: 3),
          if (_HomeShellState._labels) Text(label, style: PxType.caption2.copyWith(color: color, fontWeight: selected ? FontWeight.w600 : FontWeight.w500)),
        ]),
      );
    return expand ? Expanded(child: tab) : tab;
  }
}
