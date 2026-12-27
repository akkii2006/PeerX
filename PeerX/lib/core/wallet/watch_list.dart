import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../settings/settings_service.dart';
import 'rates.dart';

class WatchItem {
  final Coin coin;
  final String address;
  final String name;
  const WatchItem(this.coin, this.address, this.name);
  Map<String, dynamic> toJson() => {'c': coin.name, 'a': address, 'n': name};
}

/// Public wallets the person follows: anyone's address, read only. No keys.
class WatchList extends ChangeNotifier {
  WatchList._();
  static final WatchList instance = WatchList._();

  static const _key = 'wallet_watch_list';
  final _items = <WatchItem>[];
  bool _loaded = false;

  List<WatchItem> get items {
    _load();
    return List.unmodifiable(_items);
  }

  void _load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = SettingsService().rawString(_key);
      if (raw == null) return;
      for (final e in jsonDecode(raw) as List) {
        final m = e as Map;
        _items.add(WatchItem(Coin.values.firstWhere((c) => c.name == m['c']), m['a'] as String, (m['n'] as String?) ?? ''));
      }
    } catch (_) {}
  }

  bool has(Coin c, String address) => items.any((w) => w.coin == c && w.address.toLowerCase() == address.toLowerCase());

  Future<void> add(Coin c, String address, String name) async {
    _load();
    if (has(c, address)) return;
    final n = name.trim();
    _items.add(WatchItem(c, address.trim(), n.isEmpty ? (c == Coin.btc ? 'Bitcoin wallet' : 'Ethereum wallet') : (n.length > 30 ? n.substring(0, 30) : n)));
    await _save();
  }

  Future<void> remove(WatchItem w) async {
    _load();
    _items.removeWhere((x) => x.coin == w.coin && x.address == w.address);
    await _save();
  }

  Future<void> _save() async {
    notifyListeners();
    await SettingsService().putString(_key, jsonEncode([for (final w in _items) w.toJson()]));
  }
}
