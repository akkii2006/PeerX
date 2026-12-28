import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/shield/shield.dart';
import '../../core/vpn/vpn.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import '../../app/bar_prefs.dart';
import '../you/bottom_bar_page.dart';

/// You › VPN: the PeerX VPN, Shield, and a speed test.
class VpnPage extends StatefulWidget {
  final int tab;
  /// In the bottom bar (not opened from You).
  final bool inTab;
  const VpnPage({super.key, this.tab = 0, this.inTab = false});
  @override
  State<VpnPage> createState() => _VpnPageState();
}

class _VpnPageState extends State<VpnPage> with WidgetsBindingObserver {
  late int _tab = widget.tab;
  Vpn get _v => Vpn.instance;
  Shield get _s => Shield.instance;
  Timer? _tick;
  bool _about = false;

  // Speed test
  String _phase = ''; // '', ping, down, up, done
  int _ping = 0;
  double _down = 0, _up = 0, _live = 0;
  String _via = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _v.watch(true);
    unawaited(_v.refresh().then((_) => _v.loadUsage()));
    unawaited(_s.loadStats());
    _tick = Timer.periodic(const Duration(seconds: 5), (_) => _s.loadStats());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _v.watch(false);
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_v.refresh());
      unawaited(_s.refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_v, _s, CloudStore.instance, BarPrefs.instance]),
      builder: (context, _) => PxListPage(title: 'VPN', children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<int>(
              key: const ValueKey('vpn-tabs'),
              groupValue: _tab,
              children: const {0: Text('VPN'), 1: Text('Shield'), 2: Text('Speed')},
              onValueChanged: (v) {
                if (v == null) return;
                Haptics.tick();
                setState(() => _tab = v);
              },
            ),
          ),
        ),
        ...switch (_tab) { 0 => _vpnTab(context), 1 => _shieldTab(context), _ => _speedTab(context) },
      ]),
    );
  }

  /// The one line at the top of a tab: how it is, and a detail on the right.
  Widget _status(String key, String title, String? value) => PxSection(children: [
        PxRow(key: ValueKey(key), title: title, value: value),
      ]);

  // ── VPN ──

  static String _gbText(int bytes) {
    final g = bytes / 1e9;
    return g < 10 ? g.toStringAsFixed(1) : g.round().toString();
  }

  static String _date(int ms) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.day} ${months[d.month - 1]}';
  }

  List<Widget> _vpnTab(BuildContext context) {
    final c = context.px;
    final s = _v.server;
    final on = _v.wanted && _v.status == 'on';
    final connecting = _v.busy || (_v.wanted && _v.status != 'on');
    final title = _v.offForMe
        ? (_v.offReason.isEmpty ? 'VPN is off for your account' : _v.offReason)
        : _v.error.isNotEmpty && !_v.wanted
            ? _v.error
            : on
                ? 'Connected'
                : connecting
                    ? 'Connecting'
                    : 'Off';
    return [
      _status('vpn-status', title, on && s != null ? '${s.flag} ${s.name}' : null),
      PxSection(children: [
        PxSwitchRow(
          key: const ValueKey('vpn-toggle'),
          title: 'VPN',
          value: _v.wanted,
          onChanged: (v) {
            if (_v.offForMe || _v.busy) return;
            Haptics.tick();
            unawaited(v ? _v.connect() : _v.disconnect());
          },
        ),
      ]),
      if (_v.servers.isNotEmpty)
        PxSection(header: 'Location', children: [
          for (final x in _v.servers)
            PxRow(
              key: ValueKey('vpn-server-${x.id}'),
              leading: Text(x.flag, style: const TextStyle(fontSize: 24)),
              title: x.name,
              trailing: (_v.server?.id == x.id) ? Icon(CupertinoIcons.checkmark_alt, color: c.accent) : null,
              onTap: () {
                Haptics.tick();
                if (_v.wanted) {
                  if (_v.server?.id != x.id) unawaited(_v.connect(x.id));
                } else {
                  unawaited(_v.chooseServer(x.id));
                }
              },
            ),
        ]),
      if (_v.loaded)
        PxSection(children: [
          PxRow(title: 'This month', value: _v.gb > 0 ? '${_gbText(_v.used)} of ${_v.gb} GB' : '${_gbText(_v.used)} GB'),
          PxRow(title: 'Speed', value: _v.slowed ? 'Slowed until ${_date(_v.resets)}' : (_v.mbps > 0 ? '${_v.mbps} Mbit/s' : 'No limit')),
          PxRow(key: const ValueKey('vpn-devices'), title: 'Devices', chevron: true, onTap: () => _devices(context)),
        ]),
      PxSection(children: [
        PxRow(
          key: const ValueKey('vpn-about'),
          title: 'About PeerX VPN',
          trailing: AnimatedRotation(turns: _about ? 0.25 : 0, duration: const Duration(milliseconds: 200), child: Icon(CupertinoIcons.chevron_right, size: 16, color: c.tertiaryLabel)),
          onTap: () => setState(() => _about = !_about),
        ),
        if (_about)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.l),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (h, t) in const [
                ('Our own servers', 'Each location is a server we rent in that city and run ourselves. No VPN company is involved.'),
                ('Nothing is kept', 'No logs, no history, no record of the sites you visit. The servers don\'t know who you are.'),
                ('Your usage is yours', 'Only you can see how much data you\'ve used.'),
                ('Ads and trackers blocked', 'Shield runs on the VPN too, at the level you choose.'),
              ]) ...[
                const SizedBox(height: Space.m),
                Text(h, style: PxType.headline.copyWith(color: c.label)),
                const SizedBox(height: 2),
                Text(t, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
              ],
            ]),
          ),
      ]),
      PxSection(children: [
          PxSwitchRow(
            key: const ValueKey('vpn-in-bar'),
            title: 'Show in bottom bar',
            value: BarPrefs.instance.vpnTab,
            onChanged: (v) {
              if (v && !BottomBarPage.roomForOne()) {
                showToast(context, 'Seven tabs at most. Hide one in Appearance › Extra › Bottom bar');
                return;
              }
              Haptics.tick();
              unawaited(BarPrefs.instance.setVpnTab(v));
            },
          ),
      ]),
    ];
  }

  Future<void> _devices(BuildContext context) async {
    List<VpnDevice>? list;
    var max = _v.maxDevices;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.px.groupedBackground,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        if (list == null) {
          _v.devices().then((d) => set(() => list = d)).catchError((_) => set(() => list = const []));
        }
        final c = ctx.px;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.xl),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.l), child: Text('Devices', style: PxType.title3.copyWith(color: c.label))),
              if (list == null)
                const Padding(padding: EdgeInsets.all(Space.xl), child: Center(child: CupertinoActivityIndicator()))
              else
                PxSection(footer: '${list!.length} of $max', children: [
                  for (final d in list!)
                    PxRow(
                      title: d.me ? '${d.label.isEmpty ? 'Device' : d.label} (this one)' : (d.label.isEmpty ? 'Device' : d.label),
                      trailing: CupertinoButton(
                        padding: EdgeInsets.zero,
                        minSize: 30,
                        onPressed: () async {
                          try {
                            await _v.removeDevice(d);
                            set(() => list = [...list!]..remove(d));
                          } catch (_) {
                            if (ctx.mounted) showToast(ctx, "Can't reach PeerX");
                          }
                        },
                        child: const Icon(CupertinoIcons.minus_circle_fill, color: Color(0xFFFF3B30)),
                      ),
                    ),
                ]),
            ]),
          ),
        );
      }),
    );
  }

  // ── Shield ──

  List<Widget> _shieldTab(BuildContext context) {
    final c = context.px;
    final noCloud = _s.needsCloud;
    final viaVpn = _v.wanted;
    final protected = _s.on && !_s.busy && _s.error.isEmpty && !_s.paused && !noCloud && (viaVpn || !_s.lightNeedsSettings);
    final status = noCloud
        ? 'Needs PeerX Cloud'
        : !_s.on
            ? 'Off'
            : _s.busy
                ? 'Turning on'
                : _s.paused
                    ? 'Paused'
                    : (_s.error.isNotEmpty ? _s.error : (!viaVpn && _s.lightNeedsSettings ? 'Almost on' : 'Protected'));
    return [
      _status('shield-status', status, _s.on && protected ? '${_s.blockedToday} blocked today' : null),
      PxSection(children: [
        PxSwitchRow(
          key: const ValueKey('shield-toggle'),
          title: 'Shield',
          value: _s.on,
          onChanged: (v) {
            if (noCloud) return;
            Haptics.tick();
            unawaited(_s.setOn(v));
          },
        ),
        if (_s.on && !noCloud)
          _s.paused
              ? PxRow(key: const ValueKey('shield-resume'), title: 'Resume now', accentTitle: true, onTap: _s.resume)
              : PxRow(key: const ValueKey('shield-pause'), title: 'Pause 10 min', onTap: _s.pause),
      ]),
      if (!noCloud)
        PxSection(header: 'Blocking', children: [
          for (final (lv, t) in const [(1, 'Standard'), (2, 'Strong'), (3, 'Strict')])
            PxRow(
              key: ValueKey('shield-level-$lv'),
              title: t,
              trailing: _s.level == lv ? Icon(CupertinoIcons.checkmark_alt, color: c.accent) : null,
              onTap: () {
                Haptics.tick();
                unawaited(_s.setLevel(lv));
              },
            ),
        ]),
      if (!noCloud)
        PxSection(header: 'Allowed sites', children: [
          for (final d in _s.allow)
            PxRow(
              title: d,
              trailing: CupertinoButton(
                padding: EdgeInsets.zero,
                minSize: 30,
                onPressed: () => _s.unallowSite(d),
                child: const Icon(CupertinoIcons.minus_circle_fill, color: Color(0xFFFF3B30)),
              ),
            ),
          PxRow(
            key: const ValueKey('shield-allow-site'),
            title: 'Allow a site',
            accentTitle: true,
            onTap: () async {
              final v = await showTextInput(context, title: 'Allow a site', placeholder: 'example.com', confirm: 'Allow', maxLength: 253);
              if (v != null) await _s.allowSite(v);
            },
          ),
        ]),
      if (_s.lightAvailable && !noCloud && !viaVpn)
        PxSection(header: 'Mode', children: [
          for (final (m, t) in const [('p', 'Private'), ('l', 'Light')])
            PxRow(
              key: ValueKey('shield-mode-$m'),
              title: t,
              trailing: _s.mode == m ? Icon(CupertinoIcons.checkmark_alt, color: c.accent) : null,
              onTap: () {
                Haptics.tick();
                unawaited(_s.setMode(m));
              },
            ),
        ]),
      if (_s.lightNeedsSettings && !viaVpn)
        PxSection(header: 'Settings › General › VPN & Device Management › DNS', children: const [
          PxRow(key: ValueKey('shield-light-settings'), title: 'Turn on PeerX Shield there'),
        ]),
    ];
  }

  // ── Speed ──

  Future<void> _runSpeed() async {
    if (_phase.isNotEmpty && _phase != 'done') return;
    Haptics.tick();
    final s = _v.server;
    setState(() {
      _via = _v.wanted && _v.status == 'on' && s != null ? 'Through ${s.name}' : 'Without VPN';
      _phase = 'ping';
      _ping = 0;
      _down = 0;
      _up = 0;
      _live = 0;
    });
    try {
      final p = await SpeedTest.ping();
      if (!mounted) return;
      setState(() {
        _ping = p;
        _phase = 'down';
      });
      final d = await SpeedTest.download(onProgress: (m) => mounted ? setState(() => _live = m) : null);
      if (!mounted) return;
      setState(() {
        _down = d;
        _live = 0;
        _phase = 'up';
      });
      final u = await SpeedTest.upload(onProgress: (m) => mounted ? setState(() => _live = m) : null);
      if (!mounted) return;
      setState(() {
        _up = u;
        _phase = 'done';
      });
      Haptics.success();
    } catch (_) {
      if (mounted) {
        setState(() => _phase = '');
        showToast(context, "Couldn't run the test");
      }
    }
  }

  static String _mbps(double v) => v <= 0 ? '–' : (v < 10 ? v.toStringAsFixed(1) : v.round().toString());

  List<Widget> _speedTab(BuildContext context) {
    final c = context.px;
    final running = _phase.isNotEmpty && _phase != 'done';
    Widget stat(String label, String value, String unit, bool live) => Expanded(
          child: Column(children: [
            Text(label, style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            const SizedBox(height: 6),
            Text(value, style: PxType.largeTitle.copyWith(color: live ? c.accent : c.label, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
            Text(unit, style: PxType.caption.copyWith(color: c.tertiaryLabel)),
          ]),
        );
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.l, Space.page, Space.xl),
        child: Column(children: [
          Row(children: [
            stat('Download', _phase == 'down' ? _mbps(_live) : _mbps(_down), 'Mbit/s', _phase == 'down'),
            stat('Upload', _phase == 'up' ? _mbps(_live) : _mbps(_up), 'Mbit/s', _phase == 'up'),
            stat('Ping', _ping > 0 ? '$_ping' : '–', 'ms', _phase == 'ping'),
          ]),
          const SizedBox(height: Space.xl),
          if (_via.isNotEmpty) Text(_via, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
          const SizedBox(height: Space.xl),
          SizedBox(
            width: double.infinity,
            child: PxButton(running ? 'Testing' : (_phase == 'done' ? 'Again' : 'Start'), key: const ValueKey('speed-start'), onPressed: running ? null : _runSpeed),
          ),
        ]),
      ),
    ];
  }
}
