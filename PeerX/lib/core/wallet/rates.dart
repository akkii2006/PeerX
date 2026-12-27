import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../settings/settings_service.dart';

enum Coin { btc, eth }

/// How amounts are shown: in the coin itself, or in dollars or rupees.
enum ShowAs { native, usd, inr }

/// Prices, for showing amounts in dollars or rupees. Only for display; a
/// payment is always for an exact amount of the coin.
class Rates extends ChangeNotifier {
  Rates._();
  static final Rates instance = Rates._();

  static const _kCache = 'wallet_rates';

  final _prices = <String, double>{}; // 'btc_usd' -> price
  DateTime _at = DateTime.fromMillisecondsSinceEpoch(0);
  bool _loading = false;

  /// Amounts are always shown in rupees, with the coin amount under them.
  ShowAs get showAs => ShowAs.inr;

  void load() {
    try {
      final raw = SettingsService().rawString(_kCache);
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((k, v) => _prices[k as String] = (v as num).toDouble());
      }
    } catch (_) {}
  }

  /// Prices come from several exchanges that need no key (Coinbase, Kraken,
  /// Binance); the middle value is used. Asked at most every 5 minutes, which
  /// keeps well inside every free limit. CoinGecko is only a last resort.
  Future<void> refresh({bool force = false}) async {
    if (_loading) return;
    if (!force && DateTime.now().difference(_at) < const Duration(minutes: 5)) return;
    _loading = true;
    try {
      final usd = <String, List<double>>{'btc': [], 'eth': []};
      final inr = <String, double>{};
      Future<dynamic> get(String url) async {
        final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 8));
        if (r.statusCode != 200) throw Exception('status ${r.statusCode}');
        return jsonDecode(r.body);
      }

      await Future.wait([
        () async {
          for (final c in ['btc', 'eth']) {
            try {
              final j = await get('https://api.coinbase.com/v2/prices/${c.toUpperCase()}-USD/spot') as Map;
              usd[c]!.add(double.parse((j['data'] as Map)['amount'] as String));
            } catch (_) {}
            try {
              final j = await get('https://api.coinbase.com/v2/prices/${c.toUpperCase()}-INR/spot') as Map;
              inr[c] = double.parse((j['data'] as Map)['amount'] as String);
            } catch (_) {}
          }
        }(),
        () async {
          try {
            final j = await get('https://api.kraken.com/0/public/Ticker?pair=XBTUSD,ETHUSD') as Map;
            final res = j['result'] as Map;
            for (final e in res.entries) {
              final k = (e.key as String).toUpperCase();
              final last = double.parse(((e.value as Map)['c'] as List).first as String);
              if (k.contains('XBT') || k.contains('BTC')) usd['btc']!.add(last);
              if (k.contains('ETH')) usd['eth']!.add(last);
            }
          } catch (_) {}
        }(),
        () async {
          try {
            final j = await get('https://api.binance.com/api/v3/ticker/price?symbols=%5B%22BTCUSDT%22,%22ETHUSDT%22%5D') as List;
            for (final e in j) {
              final m = e as Map;
              final v = double.parse(m['price'] as String);
              if (m['symbol'] == 'BTCUSDT') usd['btc']!.add(v);
              if (m['symbol'] == 'ETHUSDT') usd['eth']!.add(v);
            }
          } catch (_) {}
        }(),
      ]);

      double? fx;
      if (inr.length < 2 && usd.values.any((l) => l.isNotEmpty)) {
        try {
          final j = await get('https://open.er-api.com/v6/latest/USD') as Map;
          fx = ((j['rates'] as Map)['INR'] as num).toDouble();
        } catch (_) {}
      }

      double median(List<double> l) {
        final s = [...l]..sort();
        return s.length.isOdd ? s[s.length ~/ 2] : (s[s.length ~/ 2 - 1] + s[s.length ~/ 2]) / 2;
      }

      var got = false;
      for (final c in ['btc', 'eth']) {
        if (usd[c]!.isEmpty) continue;
        got = true;
        final u = median(usd[c]!);
        _prices['${c}_usd'] = u;
        if (inr[c] != null) {
          _prices['${c}_inr'] = inr[c]!;
        } else if (fx != null) {
          _prices['${c}_inr'] = u * fx;
        }
      }
      if (!got) got = await _coingecko();
      if (got) {
        _at = DateTime.now();
        await SettingsService().putString(_kCache, jsonEncode(_prices));
        notifyListeners();
      }
    } catch (_) {
    } finally {
      _loading = false;
    }
  }

  Future<bool> _coingecko() async {
    try {
      final r = await http
          .get(Uri.parse('https://api.coingecko.com/api/v3/simple/price?ids=bitcoin,ethereum&vs_currencies=usd,inr'))
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return false;
      final j = jsonDecode(r.body) as Map;
      for (final e in {'bitcoin': 'btc', 'ethereum': 'eth'}.entries) {
        final m = j[e.key] as Map?;
        if (m == null) continue;
        _prices['${e.value}_usd'] = (m['usd'] as num).toDouble();
        _prices['${e.value}_inr'] = (m['inr'] as num).toDouble();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  double? price(Coin c, ShowAs to) => to == ShowAs.native ? 1 : _prices['${c.name}_${to.name}'];

  /// The coin amount in [to] (a number), or null if no price is known yet.
  double? fiat(Coin c, double coinAmount, ShowAs to) {
    final p = price(c, to);
    return p == null ? null : coinAmount * p;
  }

  /// How much coin is [fiatAmount] worth, or null with no price.
  double? coinFor(Coin c, double fiatAmount, ShowAs from) {
    final p = price(c, from);
    return (p == null || p == 0) ? null : fiatAmount / p;
  }

  static String _group(String whole) {
    final b = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) b.write(',');
      b.write(whole[i]);
    }
    return b.toString();
  }

  /// Formats a fiat number: $1,234.50 or ₹1,23,456 style grouping is kept simple.
  static String money(double v, ShowAs to) {
    final sym = to == ShowAs.usd ? r'$' : '₹';
    final s = v.abs() >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
    final parts = s.split('.');
    return '${v < 0 ? '-' : ''}$sym${_group(parts[0])}${parts.length > 1 ? '.${parts[1]}' : ''}';
  }

  static String btc(int sats) {
    final s = (sats / 100000000).toStringAsFixed(8).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return s.isEmpty ? '0' : s;
  }
}
