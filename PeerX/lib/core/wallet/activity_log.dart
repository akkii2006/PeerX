import 'dart:convert';
import '../settings/settings_service.dart';
import 'rates.dart';

/// A payment this phone saw happen (sent, or received through a PeerX chat).
/// Kept so the activity list shows it at once, even before a public explorer
/// has caught up.
class ActivityEntry {
  final Coin coin;
  final String id; // transaction id or hash
  final BigInt amount;
  final bool incoming;
  final int time; // ms since epoch
  const ActivityEntry(this.coin, this.id, this.amount, this.incoming, this.time);

  Map<String, dynamic> toJson() => {'c': coin.name, 'i': id, 'a': amount.toString(), 'in': incoming, 't': time};
}

class ActivityLog {
  ActivityLog._();
  static final ActivityLog instance = ActivityLog._();

  static const _key = 'wallet_activity';
  final _items = <ActivityEntry>[];
  bool _loaded = false;

  void _load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = SettingsService().rawString(_key);
      if (raw == null) return;
      for (final e in jsonDecode(raw) as List) {
        final m = e as Map;
        _items.add(ActivityEntry(
          Coin.values.firstWhere((c) => c.name == m['c']),
          m['i'] as String,
          BigInt.parse(m['a'] as String),
          m['in'] == true,
          (m['t'] as num).toInt(),
        ));
      }
    } catch (_) {}
  }

  List<ActivityEntry> of(Coin c) {
    _load();
    return _items.where((e) => e.coin == c).toList();
  }

  Future<void> add(Coin coin, String id, BigInt amount, {required bool incoming}) async {
    _load();
    if (_items.any((e) => e.coin == coin && e.id == id && e.incoming == incoming)) return;
    _items.add(ActivityEntry(coin, id, amount, incoming, DateTime.now().millisecondsSinceEpoch));
    if (_items.length > 120) _items.removeRange(0, _items.length - 120);
    await SettingsService().putString(_key, jsonEncode([for (final e in _items) e.toJson()]));
  }
}
