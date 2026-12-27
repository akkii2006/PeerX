import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/wallet/eth_wallet.dart';
import '../../core/wallet/rates.dart';
import '../../core/wallet/wallet_keys.dart';
import '../../design/tokens.dart';

/// Set to false when you no longer want the big warnings around real money.
const walletBigWarnings = true;

String coinName(Coin c) => c == Coin.btc ? 'Bitcoin' : 'Ethereum';
String coinSymbol(Coin c) => c == Coin.btc ? 'BTC' : 'ETH';
Color coinColor(Coin c) => c == Coin.btc ? const Color(0xFFF7931A) : const Color(0xFF627EEA);

/// "0.0015" for Bitcoin, "0.05" for Ether (no symbol).
String coinNumber(Coin c, BigInt base) => c == Coin.btc ? Rates.btc(base.toInt()) : EthWallet.toEth(base);

double coinDouble(Coin c, BigInt base) => c == Coin.btc ? base.toInt() / 1e8 : base.toDouble() / 1e18;

/// An amount as the person wants to see it: coin, dollars or rupees.
String showAmount(Coin c, BigInt base, ShowAs as) {
  if (as != ShowAs.native) {
    final f = Rates.instance.fiat(c, coinDouble(c, base), as);
    if (f != null) return Rates.money(f, as);
  }
  return '${coinNumber(c, base)} ${coinSymbol(c)}';
}

/// The same amount in the other form, small, under the main one.
String? showAmountAlt(Coin c, BigInt base, ShowAs as) {
  if (as == ShowAs.native) {
    final f = Rates.instance.fiat(c, coinDouble(c, base), ShowAs.inr);
    return f == null ? null : '≈ ${Rates.money(f, ShowAs.inr)}';
  }
  return '${coinNumber(c, base)} ${coinSymbol(c)}';
}

BigInt? _btcFromText(String text) {
  final t = text.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d*\.?\d{0,8}$').hasMatch(t) || t.isEmpty || t == '.') return null;
  final p = t.split('.');
  final whole = BigInt.parse(p[0].isEmpty ? '0' : p[0]);
  final frac = BigInt.parse((p.length > 1 ? p[1] : '').padRight(8, '0'));
  return whole * BigInt.from(100000000) + frac;
}

/// What the person typed, in [unit], as sats or wei. Null if it isn't usable.
BigInt? parseAmountText(Coin c, String text, ShowAs unit) {
  if (unit == ShowAs.native) return c == Coin.btc ? _btcFromText(text) : EthWallet.fromEth(text);
  final d = double.tryParse(text.trim().replaceAll(',', '.'));
  if (d == null || d <= 0) return null;
  final coin = Rates.instance.coinFor(c, d, unit);
  if (coin == null) return null;
  return c == Coin.btc ? BigInt.from((coin * 1e8).round()) : EthWallet.fromEth(coin.toStringAsFixed(18));
}

String shortAddress(String a) => a.length <= 18 ? a : '${a.substring(0, 8)}...${a.substring(a.length - 6)}';

/// A round badge with the coin's symbol.
class CoinBadge extends StatelessWidget {
  final Coin coin;
  final double size;
  const CoinBadge(this.coin, {super.key, this.size = 40});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: coinColor(coin), shape: BoxShape.circle),
        child: Text(coin == Coin.btc ? '₿' : 'Ξ',
            style: TextStyle(color: Colors.white, fontSize: size * 0.5, fontWeight: FontWeight.w700, height: 1)),
      );
}

/// "Test coins" in orange while practising; nothing at all on the real network.
class NetworkChip extends StatelessWidget {
  const NetworkChip({super.key});

  @override
  Widget build(BuildContext context) {
    if (WalletKeys.instance.isReal) return const SizedBox.shrink();
    final c = context.px;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 3),
      decoration: BoxDecoration(color: c.warning.withOpacity(0.15), borderRadius: BorderRadius.circular(100)),
      child: Text('Test coins', style: PxType.caption.copyWith(color: c.warning, fontWeight: FontWeight.w600)),
    );
  }
}

String agoText(DateTime? t) {
  if (t == null) return 'Pending';
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'Just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  if (d.inDays < 30) return '${d.inDays} d ago';
  return '${t.day}/${t.month}/${t.year}';
}

/// A row's amount: rupees on top, the coin amount small under it.
class AmountStack extends StatelessWidget {
  final Coin coin;
  final BigInt amount;
  final String sign;
  const AmountStack(this.coin, this.amount, {super.key, this.sign = ''});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final f = Rates.instance.fiat(coin, coinDouble(coin, amount), ShowAs.inr);
    final coinText = '$sign${coinNumber(coin, amount)} ${coinSymbol(coin)}';
    if (f == null) return Text(coinText, style: PxType.body.copyWith(color: c.secondaryLabel));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
      Text('$sign${Rates.money(f, ShowAs.inr)}', style: PxType.body.copyWith(color: c.label)),
      Text(coinText, style: PxType.caption.copyWith(color: c.secondaryLabel)),
    ]);
  }
}
