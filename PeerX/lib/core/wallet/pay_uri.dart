import 'rates.dart';

/// What a payment QR or link holds: a Bitcoin or Ethereum address, and maybe
/// an amount. Reads BIP21 (bitcoin:), EIP-681 (ethereum:) and plain addresses.
class PayTarget {
  final Coin coin;
  final String address;
  final BigInt? amount; // sats or wei
  final String? label;
  const PayTarget(this.coin, this.address, {this.amount, this.label});
}

final _btcAddr = RegExp(r'^(bc1|tb1)[0-9a-z]{20,90}$|^[13mn2][1-9A-HJ-NP-Za-km-z]{25,40}$', caseSensitive: true);
final _ethAddr = RegExp(r'^0x[0-9a-fA-F]{40}$');

PayTarget? parsePayTarget(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final lower = text.toLowerCase();

  if (lower.startsWith('bitcoin:')) {
    final rest = text.substring(8);
    final q = rest.indexOf('?');
    final addr = q < 0 ? rest : rest.substring(0, q);
    if (!_btcAddr.hasMatch(addr) && !_btcAddr.hasMatch(addr.toLowerCase())) return null;
    BigInt? sats;
    String? label;
    if (q >= 0) {
      final params = Uri.splitQueryString(rest.substring(q + 1));
      final amt = params['amount'];
      if (amt != null) sats = _exact(amt, 8); // exact: no rounding through a double
      label = params['label'] ?? params['message'];
    }
    return PayTarget(Coin.btc, addr, amount: sats, label: label);
  }

  if (lower.startsWith('ethereum:')) {
    var rest = text.substring(9);
    if (rest.startsWith('pay-')) rest = rest.substring(4);
    final q = rest.indexOf('?');
    var addr = q < 0 ? rest : rest.substring(0, q);
    final at = addr.indexOf('@'); // 0x..@chainId
    if (at >= 0) {
      // Only Ethereum itself (chain 1): a link for another network is refused
      // rather than paid on the wrong one.
      final chain = addr.substring(at + 1);
      if (chain != '1' && chain.toLowerCase() != '0x1') return null;
      addr = addr.substring(0, at);
    }
    if (!_ethAddr.hasMatch(addr)) return null;
    BigInt? wei;
    if (q >= 0) {
      final params = Uri.splitQueryString(rest.substring(q + 1));
      final v = params['value'];
      if (v != null) {
        // Values may be written like 1e18 or plain digits.
        wei = BigInt.tryParse(v) ?? _scientific(v);
        if (wei != null && wei <= BigInt.zero) wei = null;
      }
    }
    return PayTarget(Coin.eth, addr, amount: wei);
  }

  if (_ethAddr.hasMatch(text)) return PayTarget(Coin.eth, text);
  if (_btcAddr.hasMatch(text) || _btcAddr.hasMatch(lower)) return PayTarget(Coin.btc, text);
  return null;
}

/// "0.00012" with up to [decimals] places -> whole units; null if not a
/// plain positive number.
BigInt? _exact(String raw, int decimals) {
  final t = raw.trim();
  final m = RegExp(r'^(\d*)(?:\.(\d*))?$').firstMatch(t);
  if (m == null || t.isEmpty || t == '.') return null;
  final frac = m.group(2) ?? '';
  if (frac.length > decimals) return null;
  final v = BigInt.parse('${m.group(1)!.isEmpty ? '0' : m.group(1)}${frac.padRight(decimals, '0')}');
  return v > BigInt.zero ? v : null;
}

/// "2.5e18" -> 2500000000000000000, exactly; null if it isn't whole.
BigInt? _scientific(String raw) {
  final m = RegExp(r'^(\d+)(?:\.(\d+))?[eE]\+?(\d{1,2})$').firstMatch(raw.trim());
  if (m == null) return null;
  final frac = m.group(2) ?? '';
  final exp = int.parse(m.group(3)!);
  if (frac.length > exp) return null;
  return BigInt.parse('${m.group(1)}${frac.padRight(exp, '0')}');
}

String bitcoinUri(String address, {BigInt? sats, String? label}) {
  final params = <String>[
    if (sats != null && sats > BigInt.zero) 'amount=${(sats.toInt() / 100000000).toStringAsFixed(8).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}',
    if (label != null && label.isNotEmpty) 'label=${Uri.encodeComponent(label)}',
  ];
  return 'bitcoin:$address${params.isEmpty ? '' : '?${params.join('&')}'}';
}

String ethereumUri(String address, {BigInt? wei, int? chainId}) =>
    'ethereum:$address${chainId != null && chainId != 1 ? '@$chainId' : ''}${wei != null && wei > BigInt.zero ? '?value=$wei' : ''}';
