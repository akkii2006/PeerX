import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/wallet/chain_servers.dart';
import '../../core/wallet/rates.dart';
import '../../core/wallet/wallet_keys.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';

/// Which public servers the wallets ask, how many at once, and what to do
/// when one stops working.
class WalletServersPage extends StatefulWidget {
  const WalletServersPage({super.key});

  @override
  State<WalletServersPage> createState() => _WalletServersPageState();
}

class _WalletServersPageState extends State<WalletServersPage> {
  final _reg = ChainServers.instance;
  Coin _coin = Coin.btc;
  bool _busy = false;

  bool get _real => WalletKeys.instance.isReal;

  @override
  void initState() {
    super.initState();
    _reg.addListener(_changed);
    _checkAll();
  }

  @override
  void dispose() {
    _reg.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _checkAll() async {
    setState(() => _busy = true);
    await _reg.checkAll(_coin, _real);
    if (mounted) setState(() => _busy = false);
  }

  String _subtitle(ChainServer s) {
    if (!s.enabled) return 'Off';
    if (s.broken) return 'Not working';
    return s.rttMs == null ? 'Not checked yet' : '${s.rttMs} ms';
  }

  Color _dot(PxColors c, ChainServer s) {
    if (!s.enabled) return c.tertiaryLabel;
    if (s.broken) return c.destructive;
    return s.rttMs == null ? c.tertiaryLabel : c.success;
  }

  Future<void> _add() async {
    final url = await showTextInput(
      context,
      title: 'Add a server',
      message: _coin == Coin.btc ? 'An Esplora address, like https://mempool.space/api' : 'An Ethereum RPC address starting with https://',
      placeholder: 'https://',
      maxLength: 200,
    );
    if (url == null || url.trim().isEmpty || !mounted) return;
    final name = await showTextInput(context, title: 'Name it', message: 'Only you see this.', placeholder: 'My server', maxLength: 30);
    if (name == null || !mounted) return;
    setState(() => _busy = true);
    final err = await _reg.add(_coin, _real, url, name);
    if (!mounted) return;
    setState(() => _busy = false);
    showToast(context, err ?? 'Server added');
  }

  void _options(ChainServer s) {
    showActions(context, title: s.name, message: s.custom ? s.url : null, actions: [
      PxAction('Test now', () async {
        final r = await _reg.probe(_coin, _real, s.url);
        _reg.report(_coin, _real, s.url, r.ok, r.ms);
        if (mounted) showToast(context, r.ok ? 'Working, ${r.ms} ms' : (r.error ?? 'Not working'));
      }, icon: CupertinoIcons.arrow_clockwise),
      if (s.custom)
        PxAction('Remove', () => _reg.remove(_coin, _real, s.url), icon: CupertinoIcons.trash, destructive: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final servers = _reg.list(_coin, _real);
    final working = servers.where((s) => s.enabled && !s.broken).length;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: const PxTopBar(title: Text('Money servers')),
      body: ListView(
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.l, bottom: Space.xxxl),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.l),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<Coin>(
                groupValue: _coin,
                onValueChanged: (v) {
                  Haptics.tick();
                  if (v == null) return;
                  setState(() => _coin = v);
                  _checkAll();
                },
                children: const {Coin.btc: Text('Bitcoin'), Coin.eth: Text('Ethereum')},
              ),
            ),
          ),
          PxSection(
            header: 'Servers',
            footer: '$working working',
            children: [
              for (final s in servers)
                PxRow(
                  leading: Container(width: 12, height: 12, margin: const EdgeInsets.all(9), decoration: BoxDecoration(color: _dot(c, s), shape: BoxShape.circle)),
                  title: s.custom ? '${s.name} (yours)' : s.name,
                  subtitle: _subtitle(s),
                  trailing: PxSwitch(value: s.enabled, onChanged: (v) => _reg.setEnabled(_coin, _real, s.url, v)),
                  onTap: () => _options(s),
                ),
              PxRow(title: 'Add a server', accentTitle: true, onTap: _busy ? null : _add),
            ],
          ),
          PxSection(
            header: 'Ask at once',
            footer: 'They must agree before a payment counts.',
            children: [
              Padding(
                padding: const EdgeInsets.all(Space.m),
                child: SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<int>(
                    groupValue: _reg.count,
                    onValueChanged: (v) {
                      Haptics.tick();
                      if (v != null) _reg.setCount(v);
                    },
                    children: {for (var i = 1; i <= 5; i++) i: Text('$i')},
                  ),
                ),
              ),
            ],
          ),
          PxSection(
            footer: 'Servers that stop working are skipped and tried again later. Your own that stay down for 3 days are removed.',
            children: [PxSwitchRow(title: 'Skip broken servers', value: _reg.auto, onChanged: (v) => _reg.setAuto(v))],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: PxButton('Test all', style: PxButtonStyle.tinted, busy: _busy, onPressed: _busy ? null : _checkAll),
          ),
        ],
      ),
    );
  }
}
