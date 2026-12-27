import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/wallet/btc_wallet.dart';
import '../../core/wallet/eth_wallet.dart';
import '../../core/wallet/pay_uri.dart';
import '../../core/wallet/rates.dart';
import '../../core/wallet/watch_list.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import 'qr_scan_page.dart';
import 'wallet_widgets.dart';

/// Follow any public wallet: add an address and see its balance and activity.
class WatchWalletsPage extends StatefulWidget {
  const WatchWalletsPage({super.key});

  @override
  State<WatchWalletsPage> createState() => _WatchWalletsPageState();
}

class _WatchWalletsPageState extends State<WatchWalletsPage> {
  final _list = WatchList.instance;
  final _balances = <String, BigInt>{}; // 'btc:addr' -> sats / wei

  @override
  void initState() {
    super.initState();
    _list.addListener(_changed);
    Rates.instance.refresh();
    _loadAll();
  }

  @override
  void dispose() {
    _list.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
    _loadAll();
  }

  Future<void> _loadAll() async {
    for (final w in _list.items) {
      final k = '${w.coin.name}:${w.address}';
      if (_balances.containsKey(k)) continue;
      try {
        final BigInt b;
        if (w.coin == Coin.btc) {
          b = BigInt.from((await BtcWallet.instance.lookupAddress(w.address)).total);
        } else {
          b = (await EthWallet.instance.lookupAddress(w.address)).balance;
        }
        if (mounted) setState(() => _balances[k] = b);
      } catch (_) {}
    }
  }

  Future<void> _add({String? scanned}) async {
    var raw = scanned;
    raw ??= await showTextInput(context, title: 'Add a wallet', message: 'A Bitcoin or Ethereum address to follow.', placeholder: 'Address', maxLength: 120);
    if (raw == null || raw.trim().isEmpty || !mounted) return;
    final t = parsePayTarget(raw);
    if (t == null || (t.coin == Coin.btc && BtcWallet.instance.parseAddress(t.address) == null) || (t.coin == Coin.eth && !EthWallet.isAddress(t.address))) {
      showToast(context, 'That is not a valid address');
      return;
    }
    if (_list.has(t.coin, t.address)) {
      showToast(context, 'Already in your list');
      return;
    }
    final name = await showTextInput(context, title: 'Name it', message: 'Only you see this.', placeholder: 'Whose wallet is it?', maxLength: 30);
    if (name == null || !mounted) return;
    await _list.add(t.coin, t.address, name);
    Haptics.success();
  }

  Future<void> _scan() async {
    final raw = await Navigator.of(context).push<String>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const QrScanPage(hint: 'Scan a wallet address')));
    if (raw != null && mounted) await _add(scanned: raw);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final items = _list.items;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: PxTopBar(title: const Text('Watch wallets'), actions: [PxIconButton(CupertinoIcons.qrcode_viewfinder, onPressed: _scan)]),
      body: ListView(
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.xl, bottom: Space.xxxl),
        children: [
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.xxl, vertical: Space.xxl),
              child: Column(children: [
                Icon(CupertinoIcons.eye, size: 48, color: c.tertiaryLabel),
                const SizedBox(height: Space.m),
                Text('Follow any public wallet', style: PxType.headline.copyWith(color: c.label)),
                const SizedBox(height: Space.xs),
                Text('Add an address to see its balance and activity. You cannot spend from it.', textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
              ]),
            )
          else
            PxSection(children: [
              for (final w in items)
                PxRow(
                  leading: CoinBadge(w.coin, size: 36),
                  title: w.name,
                  subtitle: shortAddress(w.address),
                  trailing: _balances['${w.coin.name}:${w.address}'] == null ? null : AmountStack(w.coin, _balances['${w.coin.name}:${w.address}']!),
                  chevron: true,
                  onTap: () => pushPage(context, WatchDetailPage(item: w)),
                ),
            ]),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m),
            child: PxButton('Add a wallet', icon: CupertinoIcons.add, onPressed: () => _add()),
          ),
        ],
      ),
    );
  }
}

class WatchDetailPage extends StatefulWidget {
  final WatchItem item;
  const WatchDetailPage({super.key, required this.item});

  @override
  State<WatchDetailPage> createState() => _WatchDetailPageState();
}

class _WatchDetailPageState extends State<WatchDetailPage> {
  BigInt? _balance;
  final _rows = <({BigInt amount, bool incoming, bool confirmed, DateTime? time, String url})>[];
  List<EthToken> _tokens = const [];
  String? _error;
  bool _loading = true;

  WatchItem get _w => widget.item;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (_w.coin == Coin.btc) {
        final r = await BtcWallet.instance.lookupAddress(_w.address);
        _balance = BigInt.from(r.total);
        for (final t in r.txs) {
          _rows.add((amount: BigInt.from(t.sats.abs()), incoming: t.sats >= 0, confirmed: t.confirmed, time: t.time, url: '${BtcWallet.instance.explorer}/tx/${t.txid}'));
        }
      } else {
        final r = await EthWallet.instance.lookupAddress(_w.address);
        _balance = r.balance;
        _tokens = r.tokens;
        for (final t in r.txs) {
          _rows.add((amount: t.wei, incoming: t.incoming, confirmed: t.confirmed, time: t.time, url: '${EthWallet.instance.explorer}/tx/${t.hash}'));
        }
      }
    } catch (_) {
      _error = 'Could not reach the network';
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final as = Rates.instance.showAs;
    final alt = _balance == null ? null : showAmountAlt(_w.coin, _balance!, as);
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: PxTopBar(title: Text(_w.name)),
      body: ListView(
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.xl, bottom: Space.xxxl),
        children: [
          Center(child: CoinBadge(_w.coin, size: 44)),
          const SizedBox(height: Space.m),
          Center(child: Text(_balance == null ? (_loading ? 'Loading...' : '-') : showAmount(_w.coin, _balance!, as), style: PxType.title1.copyWith(color: c.label, fontSize: 34, fontWeight: FontWeight.w700))),
          if (_balance != null && showAmountAlt(_w.coin, _balance!, as) != null)
            Center(child: Text(showAmountAlt(_w.coin, _balance!, as)!, style: PxType.subhead.copyWith(color: c.secondaryLabel))),
          if (alt != null) Center(child: Text(alt, style: PxType.subhead.copyWith(color: c.secondaryLabel))),
          if (_error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: Space.s),
                child: Pressable(
                  onTap: () {
                    setState(() { _error = null; _loading = true; _rows.clear(); });
                    _load();
                  },
                  child: Padding(padding: const EdgeInsets.all(Space.s), child: Text('$_error. Tap to try again', style: PxType.footnote.copyWith(color: c.destructive))),
                ),
              ),
            ),
          const SizedBox(height: Space.l),
          PxSection(children: [
            PxRow(
              title: 'Address',
              subtitle: _w.address,
              trailing: Icon(CupertinoIcons.doc_on_doc, size: 18, color: c.accent),
              onTap: () {
                Clipboard.setData(ClipboardData(text: _w.address));
                Haptics.success();
                showToast(context, 'Address copied');
              },
            ),
          ]),
          if (_w.coin == Coin.eth)
            PxSection(header: 'Tokens', children: _tokens.isEmpty
                ? [Padding(padding: const EdgeInsets.all(Space.xl), child: Center(child: Text(_loading ? 'Loading...' : 'No tokens', style: PxType.subhead.copyWith(color: c.secondaryLabel))))]
                : [for (final t in _tokens) PxRow(title: t.symbol, subtitle: t.name, value: t.amount)]),
          PxSection(
            header: 'Activity',
            children: _rows.isEmpty
                ? [Padding(padding: const EdgeInsets.all(Space.xl), child: Center(child: Text(_loading ? 'Loading...' : 'Nothing yet', style: PxType.subhead.copyWith(color: c.secondaryLabel))))]
                : [
                    for (final r in _rows.take(30))
                      PxRow(
                        leading: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(color: (r.incoming ? c.success : c.accent).withOpacity(0.15), shape: BoxShape.circle),
                          child: Icon(r.incoming ? CupertinoIcons.arrow_down : CupertinoIcons.arrow_up, size: 18, color: r.incoming ? c.success : c.accent),
                        ),
                        title: r.incoming ? 'Received' : 'Sent',
                        subtitle: r.confirmed ? agoText(r.time) : 'Pending',
                        trailing: AmountStack(_w.coin, r.amount, sign: r.incoming ? '+' : '-'),
                        onTap: () => launchUrl(Uri.parse(r.url), mode: LaunchMode.externalApplication),
                      ),
                  ],
          ),
          PxSection(children: [
            PxRow(title: 'Stop watching', destructive: true, onTap: () async {
              final yes = await showConfirm(context, title: 'Stop watching?', confirm: 'Remove', destructive: true);
              if (!yes) return;
              await WatchList.instance.remove(_w);
              if (context.mounted) Navigator.pop(context);
            }),
          ]),
        ],
      ),
    );
  }
}
