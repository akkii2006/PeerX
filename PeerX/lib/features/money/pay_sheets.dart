import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/wallet/rates.dart';
import '../../core/wallet/wallet_service.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import 'send_page.dart';
import 'wallet_widgets.dart';

/// "Pay" from a chat: pick the coin if they take both, then the send screen
/// opens with their address already filled in.
Future<void> startPay(BuildContext context, String peerId, String peerName) async {
  final svc = WalletService.instance;
  final coins = svc.payableCoins(peerId);
  if (coins.isEmpty) return;
  Coin? coin = coins.length == 1 ? coins.first : null;
  if (coin == null) {
    coin = await _pickCoin(context, 'Pay $peerName', coins);
    if (coin == null || !context.mounted) return;
  }
  final address = svc.infoOf(peerId)?.addressFor(coin);
  if (address == null) return;
  await pushPage(context, SendPage(coin: coin, address: address, lockAddress: true, peerId: peerId, peerName: peerName));
}

Future<Coin?> _pickCoin(BuildContext context, String title, List<Coin> coins) {
  return showPxSheet<Coin>(context, builder: (ctx) {
    final c = ctx.px;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xxl),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(title, style: PxType.title2.copyWith(color: c.label)),
        const SizedBox(height: Space.l),
        PxSection(margin: EdgeInsets.zero, children: [
          for (final k in coins) PxRow(leading: CoinBadge(k, size: 32), title: coinName(k), chevron: true, onTap: () => Navigator.pop(ctx, k)),
        ]),
      ]),
    );
  });
}

/// "Request" from a chat.
Future<void> startRequest(BuildContext context, String peerId, String peerName) async {
  final coins = WalletService.instance.payableCoins(peerId);
  if (coins.isEmpty) return;
  await showPxSheet<void>(context, builder: (ctx) => _RequestBody(peerId: peerId, peerName: peerName, coins: coins));
}

class _RequestBody extends StatefulWidget {
  final String peerId;
  final String peerName;
  final List<Coin> coins;
  const _RequestBody({required this.peerId, required this.peerName, required this.coins});

  @override
  State<_RequestBody> createState() => _RequestBodyState();
}

class _RequestBodyState extends State<_RequestBody> {
  late Coin _coin = widget.coins.first;
  late ShowAs _unit = Rates.instance.showAs;
  final _amount = TextEditingController();
  final _note = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Rates.instance.refresh();
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final v = parseAmountText(_coin, _amount.text, _unit);
    if (v == null || v <= BigInt.zero) {
      setState(() => _error = _unit != ShowAs.native && Rates.instance.price(_coin, _unit) == null ? 'Prices are not loaded yet' : 'Enter an amount');
      return;
    }
    setState(() => _busy = true);
    final ok = await WalletService.instance.sendRequest(widget.peerId, _coin, v, _note.text.trim());
    if (!mounted) return;
    if (ok) {
      Haptics.success();
      Navigator.pop(context);
    } else {
      setState(() {
        _busy = false;
        _error = 'Could not send the request';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final parsed = parseAmountText(_coin, _amount.text, _unit);
    final hint = parsed == null ? null : (_unit == ShowAs.native ? showAmountAlt(_coin, parsed, ShowAs.native) : '${coinNumber(_coin, parsed)} ${coinSymbol(_coin)}');
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xxl),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Request from ${widget.peerName}', style: PxType.title2.copyWith(color: c.label)),
        const SizedBox(height: Space.l),
        if (widget.coins.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.m),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<Coin>(
                groupValue: _coin,
                onValueChanged: (v) => setState(() {
                  _coin = v ?? _coin;
                  _error = null;
                }),
                children: {for (final k in widget.coins) k: Text(coinName(k))},
              ),
            ),
          ),
        PxSection(margin: EdgeInsets.zero, footer: hint, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _amount,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() => _error = null),
                  style: PxType.title2.copyWith(color: c.label),
                  decoration: InputDecoration(border: InputBorder.none, hintText: '0', hintStyle: PxType.title2.copyWith(color: c.tertiaryLabel)),
                ),
              ),
              Pressable(
                onTap: () {
                  Haptics.tick();
                  final order = [ShowAs.inr, ShowAs.native];
                  setState(() {
                    _unit = order[(order.indexOf(_unit) + 1) % order.length];
                    _amount.text = '';
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
                  decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(100)),
                  child: Text(_unit == ShowAs.native ? coinSymbol(_coin) : _unit.name.toUpperCase(), style: PxType.subhead.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
                ),
              ),
            ]),
          ),
        ]),
        PxSection(margin: EdgeInsets.zero, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
            child: TextField(
              controller: _note,
              maxLength: 80,
              style: PxType.body.copyWith(color: c.label),
              decoration: InputDecoration(border: InputBorder.none, counterText: '', hintText: 'Note (optional)', hintStyle: PxType.body.copyWith(color: c.tertiaryLabel)),
            ),
          ),
        ]),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: Space.s), child: Text(_error!, style: PxType.subhead.copyWith(color: c.destructive))),
        PxButton('Request', busy: _busy, onPressed: _busy ? null : _send),
      ]),
    );
  }
}
