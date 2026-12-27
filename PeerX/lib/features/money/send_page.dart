import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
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
import 'receive_sheet.dart';
import 'wallet_widgets.dart';

/// Send Bitcoin or Ether to an address, or to a contact (then [peerId] is set
/// and the person gets a card in the chat). When [requestId] is set this pays
/// a request: the address and amount are fixed.
class SendPage extends StatefulWidget {
  final Coin coin;
  final String? address;
  final BigInt? amount;
  final bool lockAddress;
  final bool lockAmount;
  final String? peerId;
  final String? peerName;
  final String? requestId;
  final String note;
  const SendPage({
    super.key,
    required this.coin,
    this.address,
    this.amount,
    this.lockAddress = false,
    this.lockAmount = false,
    this.peerId,
    this.peerName,
    this.requestId,
    this.note = '',
  });

  @override
  State<SendPage> createState() => _SendPageState();
}

class _SendPageState extends State<SendPage> {
  late final _to = TextEditingController(text: widget.address ?? '');
  late final _amount = TextEditingController();
  late final _note = TextEditingController(text: widget.note);
  late ShowAs _unit = widget.amount != null ? ShowAs.native : Rates.instance.showAs;
  int _fee = FeePref.index; // 0 low, 1 medium, 2 high
  List<EthFeeTier>? _ethTiers;
  late int _from = EthWallet.instance.selected;
  BtcFees _fees = const BtcFees(2, 5, 10);
  bool _max = false;
  bool _busy = false;
  String? _error;

  Coin get _coin => widget.coin;

  @override
  void initState() {
    super.initState();
    if (widget.amount != null) _amount.text = coinNumber(_coin, widget.amount!);
    if (_coin == Coin.btc) {
      BtcWallet.instance.fees().then((f) => mounted ? setState(() => _fees = f) : null);
    } else {
      EthWallet.instance.feeTiers().then((t) => mounted ? setState(() => _ethTiers = t) : null).catchError((_) {});
    }
    Rates.instance.refresh();
  }

  @override
  void dispose() {
    _to.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  BigInt? get _parsed => parseAmountText(_coin, _amount.text, _unit);

  static const _btcTimes = ['about an hour', 'about 30 minutes', 'about 10 minutes'];
  static const _ethTimes = ['a few minutes', 'about a minute', 'under a minute'];

  /// The current rate for the chosen speed, with a rough cost and wait.
  String? _feeFooter() {
    final as = Rates.instance.showAs;
    String cost(BigInt base) {
      final f = Rates.instance.fiat(_coin, coinDouble(_coin, base), as == ShowAs.native ? ShowAs.usd : as);
      final shown = f == null ? '${coinNumber(_coin, base)} ${coinSymbol(_coin)}' : Rates.money(f, as == ShowAs.native ? ShowAs.usd : as);
      return shown;
    }
    if (_coin == Coin.btc) {
      final rate = [_fees.slow, _fees.normal, _fees.fast][_fee];
      final fee = BigInt.from(rate * 141); // a typical payment: one input, two outputs
      return '$rate sat/vB, about ${cost(fee)}, ${_btcTimes[_fee]}';
    }
    final t = _ethTiers;
    if (t == null) return 'Checking the current fee...';
    final tier = t[_fee];
    return '${tier.gwei.toStringAsFixed(tier.gwei < 10 ? 2 : 1)} gwei, about ${cost(tier.expectedFee)}, ${_ethTimes[_fee]}';
  }

  /// Puts the largest sendable amount in the box.
  Future<void> _fillMax() async {
    Haptics.tick();
    try {
      final BigInt max;
      if (_coin == Coin.btc) {
        final rate = [_fees.slow, _fees.normal, _fees.fast][_fee];
        max = BigInt.from(await BtcWallet.instance.maxSendable(rate));
      } else {
        max = await EthWallet.instance.maxSendable(from: _from, speed: _fee);
      }
      if (!mounted) return;
      if (max <= BigInt.zero) {
        setState(() => _error = 'Nothing to send yet');
        return;
      }
      setState(() {
        _max = true;
        _error = null;
        if (_unit == ShowAs.native) {
          _amount.text = coinNumber(_coin, max);
        } else {
          final f = Rates.instance.fiat(_coin, coinDouble(_coin, max), _unit);
          _amount.text = f == null ? coinNumber(_coin, max) : f.toStringAsFixed(2);
          if (f == null) _unit = ShowAs.native;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// A QR so the payment can be made from another wallet app instead.
  void _showQr() {
    final to = _to.text.trim();
    final amount = _parsed;
    if (to.isEmpty) {
      setState(() => _error = 'Add an address first');
      return;
    }
    final uri = _coin == Coin.btc
        ? bitcoinUri(to, sats: amount)
        : ethereumUri(to, wei: amount, chainId: EthWallet.instance.chainId);
    showPayQr(
      context,
      title: 'Pay from another wallet',
      subtitle: amount == null ? null : '${coinNumber(_coin, amount)} ${coinSymbol(_coin)}',
      uri: uri,
      address: to,
    );
  }

  Future<void> _scan() async {
    final raw = await Navigator.of(context).push<String>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const QrScanPage(hint: 'Scan a payment QR code')));
    if (raw == null || !mounted) return;
    final t = parsePayTarget(raw);
    if (t == null || t.coin != _coin) {
      showToast(context, t == null ? 'That is not a payment code' : 'That code is for ${coinName(t.coin)}');
      return;
    }
    setState(() {
      _to.text = t.address;
      if (t.amount != null) {
        _unit = ShowAs.native;
        _amount.text = coinNumber(_coin, t.amount!);
        _max = false;
      }
    });
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = parsePayTarget(d?.text ?? '');
    if (t != null && t.coin == _coin) setState(() => _to.text = t.address);
  }

  Future<void> _review() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final to = _to.text.trim();
      final wei = _max ? BigInt.zero : _parsed;
      if (!_max && (wei == null || wei <= BigInt.zero)) throw 'Enter an amount';
      if (_coin == Coin.btc) {
        final rate = [_fees.slow, _fees.normal, _fees.fast][_fee];
        final plan = await BtcWallet.instance.plan(to, wei!.toInt(), rate, all: _max);
        if (!mounted) return;
        final ok = await _confirm(amount: BigInt.from(plan.sats), fee: BigInt.from(plan.fee), total: BigInt.from(plan.total), to: to);
        if (ok != true) return;
        final txid = await BtcWallet.instance.send(plan);
        await _done(txid, BigInt.from(plan.sats), to);
      } else {
        final plan = await EthWallet.instance.plan(to, wei ?? BigInt.zero, all: _max, from: _from, speed: _fee);
        if (!mounted) return;
        final ok = await _confirm(amount: plan.wei, fee: plan.expectedFee, total: plan.total, to: to);
        if (ok != true) return;
        final hash = await EthWallet.instance.send(plan);
        await _done(hash, plan.wei, to);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirm({required BigInt amount, required BigInt fee, required BigInt total, required String to}) async {
    final as = Rates.instance.showAs;
    final alt = as == ShowAs.native ? ShowAs.usd : as;
    final r = await showPxSheet<bool>(context, builder: (ctx) {
      final c = ctx.px;
      Widget line(String k, String v, {String? sub, bool strong = false}) => Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.s),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(k, style: PxType.body.copyWith(color: c.secondaryLabel)),
              const SizedBox(width: Space.l),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(v, textAlign: TextAlign.right, style: (strong ? PxType.headline : PxType.body).copyWith(color: c.label)),
                  if (sub != null) Text(sub, style: PxType.footnote.copyWith(color: c.secondaryLabel)),
                ]),
              ),
            ]),
          );
      return Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.m, Space.xl, Space.xxl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const NetworkChip(),
          Text(widget.requestId != null ? 'Pay request' : 'Confirm', style: PxType.title2.copyWith(color: c.label)),
          const SizedBox(height: Space.l),
          line('To', widget.peerName ?? shortAddress(to), sub: widget.peerName != null ? shortAddress(to) : null),
          line('Amount', '${coinNumber(_coin, amount)} ${coinSymbol(_coin)}', sub: _fiatText(amount, alt)),
          line('Network fee', '${coinNumber(_coin, fee)} ${coinSymbol(_coin)}'),
          Container(height: 0.5, color: c.separator),
          line('Total', '${coinNumber(_coin, total)} ${coinSymbol(_coin)}', strong: true),
          if (walletBigWarnings && WalletService.instance.real) ...[
            const SizedBox(height: Space.s),
            Text('Payments cannot be undone.', style: PxType.footnote.copyWith(color: c.destructive)),
          ],
          const SizedBox(height: Space.l),
          PxButton('Send', icon: CupertinoIcons.arrow_up, onPressed: () async {
            final ok = await WalletAuth.confirm('Confirm this payment');
            if (ctx.mounted) Navigator.pop(ctx, ok);
          }),
          const SizedBox(height: Space.s),
          PxButton('Cancel', style: PxButtonStyle.plain, onPressed: () => Navigator.pop(ctx, false)),
        ]),
      );
    });
    return r;
  }

  String? _fiatText(BigInt base, ShowAs to) {
    final f = Rates.instance.fiat(_coin, coinDouble(_coin, base), to);
    return f == null ? null : Rates.money(f, to);
  }

  Future<void> _done(String tx, BigInt amount, String to) async {
    if (widget.peerId != null) {
      await WalletService.instance.afterPaid(
        peerId: widget.peerId!,
        coin: _coin,
        amount: amount,
        address: to,
        tx: tx,
        note: _note.text.trim(),
        requestId: widget.requestId,
      );
    }
    Haptics.success();
    if (!mounted) return;
    final base = _coin == Coin.btc ? BtcWallet.instance.explorer : EthWallet.instance.explorer;
    final url = _coin == Coin.btc ? '$base/tx/$tx' : '$base/tx/$tx';
    await showPxSheet<void>(context, builder: (ctx) {
      final c = ctx.px;
      return Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.xxl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(CupertinoIcons.checkmark_circle_fill, size: 56, color: c.success),
          const SizedBox(height: Space.m),
          Text('Sent', style: PxType.title2.copyWith(color: c.label)),
          const SizedBox(height: Space.xs),
          Text('${coinNumber(_coin, amount)} ${coinSymbol(_coin)}', style: PxType.headline.copyWith(color: c.secondaryLabel)),
          const SizedBox(height: Space.xl),
          PxButton('Done', onPressed: () => Navigator.pop(ctx)),
          const SizedBox(height: Space.s),
          PxButton('View on explorer', style: PxButtonStyle.plain, onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)),
        ]),
      );
    });
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final rates = Rates.instance;
    final parsed = _parsed;
    final hint = _max
        ? 'Everything, minus the fee'
        : (parsed == null ? null : (_unit == ShowAs.native ? showAmountAlt(_coin, parsed, ShowAs.native) : '${coinNumber(_coin, parsed)} ${coinSymbol(_coin)}'));
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: PxTopBar(title: Text(widget.requestId != null ? 'Pay' : 'Send ${coinSymbol(_coin)}')),
      body: ListView(
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.xl, bottom: Space.xxxl),
        children: [
          Center(child: Padding(padding: const EdgeInsets.only(bottom: Space.l), child: Row(mainAxisSize: MainAxisSize.min, children: [CoinBadge(_coin, size: 28), const SizedBox(width: Space.s), const NetworkChip()]))),
          if (_coin == Coin.eth && EthWallet.instance.visibleIndexes.length > 1)
            PxSection(header: 'From', children: [
              PxRow(
                title: 'Address ${_from + 1}',
                subtitle: shortAddress(EthWallet.instance.addressAt(_from)),
                value: _from < EthWallet.instance.state.value.perAddress.length ? '${coinNumber(Coin.eth, EthWallet.instance.state.value.perAddress[_from])} ETH' : null,
                chevron: true,
                onTap: () => showActions(context, title: 'Pay from', actions: [
                  for (final i in EthWallet.instance.visibleIndexes)
                    PxAction('Address ${i + 1}  ${i < EthWallet.instance.state.value.perAddress.length ? coinNumber(Coin.eth, EthWallet.instance.state.value.perAddress[i]) : ''} ETH', () => setState(() => _from = i)),
                ]),
              ),
            ]),
          PxSection(header: widget.peerName != null ? 'To ${widget.peerName}' : 'To', children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _to,
                    enabled: !widget.lockAddress,
                    autocorrect: false,
                    enableSuggestions: false,
                    minLines: 1,
                    maxLines: 3,
                    style: PxType.body.copyWith(color: c.label),
                    decoration: InputDecoration(border: InputBorder.none, hintText: _coin == Coin.btc ? 'Bitcoin address' : '0x... address', hintStyle: PxType.body.copyWith(color: c.tertiaryLabel)),
                  ),
                ),
                if (!widget.lockAddress) ...[
                  PxIconButton(CupertinoIcons.doc_on_clipboard, onPressed: _paste),
                  PxIconButton(CupertinoIcons.qrcode_viewfinder, onPressed: _scan),
                ],
              ]),
            ),
          ]),
          PxSection(header: 'Amount', footer: hint, children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _amount,
                    enabled: !widget.lockAmount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {
                      _max = false;
                      _error = null;
                    }),
                    style: PxType.title2.copyWith(color: c.label),
                    decoration: InputDecoration(border: InputBorder.none, hintText: '0', hintStyle: PxType.title2.copyWith(color: c.tertiaryLabel)),
                  ),
                ),
                if (!widget.lockAmount) ...[
                  Pressable(
                    onTap: () {
                      Haptics.tick();
                      final order = [ShowAs.inr, ShowAs.native];
                      final next = order[(order.indexOf(_unit) + 1) % order.length];
                      // Keep the same value: re-express what is typed.
                      final cur = _parsed;
                      setState(() {
                        _unit = next;
                        if (cur != null) {
                          if (next == ShowAs.native) {
                            _amount.text = coinNumber(_coin, cur);
                          } else {
                            final f = rates.fiat(_coin, coinDouble(_coin, cur), next);
                            _amount.text = f == null ? '' : f.toStringAsFixed(2);
                          }
                        }
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
                      decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(100)),
                      child: Text(_unit == ShowAs.native ? coinSymbol(_coin) : _unit.name.toUpperCase(), style: PxType.subhead.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(width: Space.s),
                  Pressable(
                    onTap: _fillMax,
                    child: Text('Max', style: PxType.subhead.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
                  ),
                ],
              ]),
            ),
          ]),
          PxSection(header: 'Fee', footer: _feeFooter(), children: [
            Padding(
              padding: const EdgeInsets.all(Space.m),
              child: SizedBox(
                width: double.infinity,
                child: CupertinoSlidingSegmentedControl<int>(
                  groupValue: _fee,
                  onValueChanged: (v) {
                    Haptics.tick();
                    setState(() => _fee = v ?? 1);
                    if (_max) _fillMax(); // the largest amount changes with the fee
                  },
                  children: const {0: Text('Low'), 1: Text('Medium'), 2: Text('High')},
                ),
              ),
            ),
          ]),
          if (widget.peerId != null && widget.requestId == null)
            PxSection(header: 'Note', children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
                child: TextField(
                  controller: _note,
                  maxLength: 80,
                  style: PxType.body.copyWith(color: c.label),
                  decoration: InputDecoration(border: InputBorder.none, counterText: '', hintText: 'Optional', hintStyle: PxType.body.copyWith(color: c.tertiaryLabel)),
                ),
              ),
            ]),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.s),
              child: Text(_error!, style: PxType.subhead.copyWith(color: c.destructive)),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m),
            child: PxButton('Review', busy: _busy, onPressed: _busy ? null : _review),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: PxButton('Pay from another wallet', icon: CupertinoIcons.qrcode, style: PxButtonStyle.plain, onPressed: _showQr),
          ),
        ],
      ),
    );
  }
}
