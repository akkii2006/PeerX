import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/wallet/activity_log.dart';
import '../../core/wallet/btc_wallet.dart';
import '../../core/wallet/eth_wallet.dart';
import '../../core/wallet/fee_pref.dart';
import '../../core/wallet/pay_uri.dart';
import '../../core/wallet/rates.dart';
import '../../core/wallet/wallet_auth.dart';
import '../../core/wallet/wallet_service.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import 'qr_scan_page.dart';
import 'addresses_page.dart';
import 'eth_sweep_page.dart';
import 'move_phone.dart';
import 'receive_sheet.dart';
import 'send_page.dart';
import 'sweep_page.dart';
import 'wallet_servers_page.dart';
import 'watch_page.dart';
import 'wallet_setup.dart';
import 'wallet_widgets.dart';

/// You > Money: your Bitcoin and Ethereum wallets.
class MoneyPage extends StatefulWidget {
  const MoneyPage({super.key});

  @override
  State<MoneyPage> createState() => _MoneyPageState();
}

class _MoneyPageState extends State<MoneyPage> {
  Coin _tab = Coin.btc;
  final _svc = WalletService.instance;

  @override
  void initState() {
    super.initState();
    _svc.addListener(_changed);
    Rates.instance.addListener(_changed);
    BtcWallet.instance.state.addListener(_changed);
    EthWallet.instance.state.addListener(_changed);
    Rates.instance.refresh();
    if (_svc.hasWallet) {
      BtcWallet.instance.refresh();
      EthWallet.instance.refresh();
      _svc.poke();
    }
  }

  @override
  void dispose() {
    _svc.removeListener(_changed);
    Rates.instance.removeListener(_changed);
    BtcWallet.instance.state.removeListener(_changed);
    EthWallet.instance.state.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    await Future.wait([BtcWallet.instance.refresh(), EthWallet.instance.refresh(), Rates.instance.refresh(force: true)]);
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  Future<void> _scanToSend() async {
    final raw = await Navigator.of(context).push<String>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const QrScanPage(hint: 'Scan a payment QR code')));
    if (raw == null || !mounted) return;
    final t = parsePayTarget(raw);
    if (t == null) {
      showToast(context, 'That is not a payment code');
      return;
    }
    await pushPage(context, SendPage(coin: t.coin, address: t.address, amount: t.amount));
  }

  Future<void> _showPhrase() async {
    if (!await WalletAuth.confirm('Show your recovery phrase')) return;
    if (mounted) pushPage(context, const ShowPhrasePage());
  }

  Future<void> _remove() async {
    final yes = await showConfirm(
      context,
      title: 'Remove wallet?',
      message: 'Your money stays on the network. Without your 24 words you cannot get it back.',
      confirm: 'Remove',
      destructive: true,
    );
    if (yes) await _svc.removeWallet();
  }

  // ── Pieces ────────────────────────────────────────────────────────────────

  Widget _intro(PxColors c) {
    return Column(children: [
      const SizedBox(height: Space.xl),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: const [CoinBadge(Coin.btc, size: 56), SizedBox(width: Space.m), CoinBadge(Coin.eth, size: 56)]),
      const SizedBox(height: Space.xl),
      Text('Your money', style: PxType.title1.copyWith(color: c.label)),
      const SizedBox(height: Space.s),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xxl),
        child: Text('Bitcoin and Ethereum. Only you hold the keys.', textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
      ),
      const SizedBox(height: Space.xxl),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Column(children: [
          PxButton('Create wallet', onPressed: () => pushPage(context, const CreateWalletPage())),
          const SizedBox(height: Space.s),
          PxButton('I have a recovery phrase', style: PxButtonStyle.plain, onPressed: () => pushPage(context, const RestoreWalletPage())),
          PxButton('Scan from my old phone', style: PxButtonStyle.plain, icon: CupertinoIcons.qrcode_viewfinder, onPressed: () => scanToMoveHere(context)),
        ]),
      ),
    ]);
  }

  Widget _action(PxColors c, IconData icon, String label, VoidCallback onTap) => Expanded(
        child: Pressable(
          onTap: onTap,
          scale: 0.94,
          child: Column(children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
              child: Icon(icon, color: Colors.white, size: 26),
            ),
            const SizedBox(height: Space.xs),
            Text(label, style: PxType.footnote.copyWith(color: c.label)),
          ]),
        ),
      );

  Widget _coinView(PxColors c) {
    final coin = _tab;
    final as = Rates.instance.showAs;
    final BigInt total;
    final bool loading;
    final String? error;
    final int pendingSats;
    if (coin == Coin.btc) {
      final s = BtcWallet.instance.state.value;
      total = BigInt.from(s.total);
      loading = s.loading;
      error = s.error;
      pendingSats = s.pending;
    } else {
      final s = EthWallet.instance.state.value;
      total = s.balance;
      loading = s.loading;
      error = s.error;
      pendingSats = 0;
    }
    final alt = showAmountAlt(coin, total, as);
    // What the network lists, plus what this phone saw that it hasn't listed yet.
    final rows = <({BigInt amount, bool incoming, bool confirmed, DateTime? time, String url, String id})>[];
    if (coin == Coin.btc) {
      for (final t in BtcWallet.instance.state.value.txs) {
        rows.add((amount: BigInt.from(t.sats.abs()), incoming: t.sats >= 0, confirmed: t.confirmed, time: t.time, url: '${BtcWallet.instance.explorer}/tx/${t.txid}', id: t.txid));
      }
    } else {
      for (final t in EthWallet.instance.state.value.txs) {
        rows.add((amount: t.wei, incoming: t.incoming, confirmed: t.confirmed, time: t.time, url: '${EthWallet.instance.explorer}/tx/${t.hash}', id: t.hash));
      }
    }
    final known = rows.map((r) => r.id.toLowerCase()).toSet();
    for (final e in ActivityLog.instance.of(coin)) {
      if (known.contains(e.id.toLowerCase())) continue;
      final base = coin == Coin.btc ? BtcWallet.instance.explorer : EthWallet.instance.explorer;
      rows.add((amount: e.amount, incoming: e.incoming, confirmed: false, time: DateTime.fromMillisecondsSinceEpoch(e.time), url: '$base/tx/${e.id}', id: e.id));
    }
    rows.sort((a, b) => (b.time ?? DateTime.now()).compareTo(a.time ?? DateTime.now()));
    final history = [for (final r in rows.take(40)) _txRow(c, coin, r.amount, r.incoming, r.confirmed, r.time, r.url)];
    return Column(children: [
      const SizedBox(height: Space.l),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [CoinBadge(coin, size: 24), const SizedBox(width: Space.s), const SizedBox.shrink()]),
      const SizedBox(height: Space.s),
      Text(showAmount(coin, total, as), style: PxType.title1.copyWith(color: c.label, fontSize: 36, fontWeight: FontWeight.w700)),
      if (alt != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(alt, style: PxType.subhead.copyWith(color: c.secondaryLabel))),
      if (pendingSats != 0)
        Padding(padding: const EdgeInsets.only(top: 2), child: Text('${pendingSats > 0 ? '+' : ''}${Rates.btc(pendingSats)} BTC pending', style: PxType.footnote.copyWith(color: c.warning))),
      if (coin == Coin.btc && BtcWallet.instance.state.value.warning != null)
        Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text(BtcWallet.instance.state.value.warning!, style: PxType.footnote.copyWith(color: c.warning))),
      if (error != null && !loading) Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text(error, style: PxType.footnote.copyWith(color: c.destructive))),
      const SizedBox(height: Space.l),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xl),
        child: Row(children: [
          _action(c, CupertinoIcons.arrow_up, 'Send', () => pushPage(context, SendPage(coin: coin))),
          _action(c, CupertinoIcons.arrow_down, 'Receive', () => showReceive(context, coin)),
          _action(c, CupertinoIcons.qrcode_viewfinder, 'Scan', _scanToSend),
        ]),
      ),
      const SizedBox(height: Space.xl),
      PxSection(children: [
        PxRow(leading: const PxRowIcon(CupertinoIcons.square_list, Color(0xFF5E5CE6)), title: 'Addresses', subtitle: 'Make more from your recovery phrase', chevron: true, onTap: () => pushPage(context, AddressesPage(coin: coin))),
        PxRow(
          leading: const PxRowIcon(CupertinoIcons.doc_text_viewfinder, Color(0xFFF7931A)),
          title: 'Paper wallet',
          subtitle: 'Move funds from a private key',
          chevron: true,
          onTap: () => pushPage(context, coin == Coin.btc ? const SweepPage() : const EthSweepPage()),
        ),
      ]),
      if (coin == Coin.eth) _tokens(c),
      PxSection(
        header: 'Activity',
        children: history.isEmpty
            ? [Padding(padding: const EdgeInsets.all(Space.xl), child: Center(child: Text(loading ? 'Loading...' : 'Nothing yet', style: PxType.subhead.copyWith(color: c.secondaryLabel))))]
            : history,
      ),
    ]);
  }

  Widget _tokens(PxColors c) {
    final tokens = EthWallet.instance.state.value.tokens;
    return PxSection(header: 'Tokens', children: [
      if (tokens.isEmpty)
        PxRow(
          leading: Container(width: 36, height: 36, alignment: Alignment.center, decoration: BoxDecoration(color: c.fill, shape: BoxShape.circle), child: Icon(CupertinoIcons.circle_grid_hex, size: 18, color: c.secondaryLabel)),
          title: 'No tokens yet',
          subtitle: 'Tap to receive tokens',
          chevron: true,
          onTap: () => showReceive(context, Coin.eth),
        ),
      for (final t in tokens)
        PxRow(
          leading: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.fill, shape: BoxShape.circle),
            child: Text(t.symbol.isEmpty ? '?' : t.symbol.substring(0, 1).toUpperCase(), style: PxType.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700)),
          ),
          title: t.symbol,
          subtitle: t.name,
          value: t.amount,
          onTap: () => _tokenSheet(c, t),
        ),
    ]);
  }

  void _tokenSheet(PxColors c, EthToken t) {
    showPxSheet<void>(context, builder: (ctx) {
      final k = ctx.px;
      return Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.m, Space.xl, Space.xxl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(t.name, style: PxType.title2.copyWith(color: k.label)),
          const SizedBox(height: Space.xs),
          Text('${t.amount} ${t.symbol}', style: PxType.headline.copyWith(color: k.secondaryLabel)),
          const SizedBox(height: Space.xl),
          PxButton('Receive ${t.symbol}', icon: CupertinoIcons.arrow_down, onPressed: () {
            Navigator.pop(ctx);
            showReceive(context, Coin.eth);
          }),
          const SizedBox(height: Space.s),
          PxButton('Copy token contract', style: PxButtonStyle.tinted, onPressed: () {
            Clipboard.setData(ClipboardData(text: t.contract));
            showToast(ctx, 'Contract copied');
          }),
        ]),
      );
    });
  }

  Widget _txRow(PxColors c, Coin coin, BigInt amount, bool incoming, bool confirmed, DateTime? time, String url) {
    return PxRow(
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: (incoming ? c.success : c.accent).withOpacity(0.15), shape: BoxShape.circle),
        child: Icon(incoming ? CupertinoIcons.arrow_down : CupertinoIcons.arrow_up, size: 18, color: incoming ? c.success : c.accent),
      ),
      title: incoming ? 'Received' : 'Sent',
      subtitle: confirmed ? agoText(time) : 'Pending',
      trailing: AmountStack(coin, amount, sign: incoming ? '+' : '-'),
      onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
    );
  }

  Widget _settings(PxColors c) {
    return Column(children: [
      PxSection(
        header: 'Accept payments',
        footer: 'Your contacts see Pay and Request in your chat.',
        children: [
          PxSwitchRow(leading: const CoinBadge(Coin.btc, size: 30), title: 'Bitcoin', value: _svc.shares(Coin.btc), onChanged: (v) => _svc.setShares(Coin.btc, v)),
          PxSwitchRow(leading: const CoinBadge(Coin.eth, size: 30), title: 'Ethereum', value: _svc.shares(Coin.eth), onChanged: (v) => _svc.setShares(Coin.eth, v)),
        ],
      ),
      PxSection(header: 'Wallet', children: [
        PxRow(
          title: 'Default fee',
          value: FeePref.name,
          chevron: true,
          onTap: () => showActions(context, title: 'Default fee', actions: [
            for (var i = 0; i < 3; i++) PxAction(FeePref.names[i], () async {
              await FeePref.set(i);
              if (mounted) setState(() {});
            }),
          ]),
        ),
        PxRow(title: 'Watch wallets', chevron: true, onTap: () => pushPage(context, const WatchWalletsPage())),
        PxRow(title: 'Servers', chevron: true, onTap: () => pushPage(context, const WalletServersPage())),
        PxRow(title: 'Recovery phrase', chevron: true, onTap: _showPhrase),
        PxRow(title: 'Move to a new phone', chevron: true, onTap: () => showMoveToPhone(context)),
        PxRow(title: 'Remove wallet', destructive: true, onTap: _remove),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: const PxTopBar(title: Text('Money')),
      body: _svc.hasWallet
          ? CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              slivers: [
                CupertinoSliverRefreshControl(onRefresh: _refresh),
                SliverPadding(
                  padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52, bottom: Space.xxxl),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      Padding(
                        padding: const EdgeInsets.fromLTRB(Space.page, Space.l, Space.page, 0),
                        child: SizedBox(
                          width: double.infinity,
                          child: CupertinoSlidingSegmentedControl<Coin>(
                            groupValue: _tab,
                            onValueChanged: (v) {
                              Haptics.tick();
                              if (v != null) setState(() => _tab = v);
                            },
                            children: const {Coin.btc: Text('Bitcoin'), Coin.eth: Text('Ethereum')},
                          ),
                        ),
                      ),
                      _coinView(c),
                      _settings(c),
                    ]),
                  ),
                ),
              ],
            )
          : ListView(
              padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52, bottom: Space.xxxl),
              children: [
                _intro(c),
                const SizedBox(height: Space.xxl),
                // These work without a wallet of your own.
                PxSection(children: [
                  PxRow(title: 'Watch wallets', chevron: true, onTap: () => pushPage(context, const WatchWalletsPage())),
                  PxRow(title: 'Servers', chevron: true, onTap: () => pushPage(context, const WalletServersPage())),
                ]),
              ],
            ),
    );
  }
}
