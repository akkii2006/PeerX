import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../settings/settings_service.dart';
import 'rates.dart';

class ChainServer {
  final String url;
  final String name;
  final bool custom;
  final bool enabled;
  final int fails;      // failures in a row
  final int? rttMs;     // smoothed answer time
  final int deadSince;  // ms since epoch, 0 if working
  final int lastTry;    // ms since epoch
  const ChainServer({required this.url, required this.name, this.custom = false, this.enabled = true, this.fails = 0, this.rttMs, this.deadSince = 0, this.lastTry = 0});

  ChainServer copyWith({String? name, bool? enabled, int? fails, int? rttMs, int? deadSince, int? lastTry}) => ChainServer(
        url: url, custom: custom,
        name: name ?? this.name, enabled: enabled ?? this.enabled, fails: fails ?? this.fails,
        rttMs: rttMs ?? this.rttMs, deadSince: deadSince ?? this.deadSince, lastTry: lastTry ?? this.lastTry,
      );

  /// Three failures in a row means it is not working right now.
  bool get broken => fails >= 3;

  Map<String, dynamic> toJson() => {'u': url, 'n': name, 'c': custom, 'e': enabled, 'f': fails, if (rttMs != null) 'r': rttMs, 'd': deadSince, 't': lastTry};
}

/// The public servers each wallet talks to, which ones are in use, and how
/// healthy they are. Broken ones are skipped on their own and tried again
/// later; custom ones that stay dead for days are removed.
class ChainServers extends ChangeNotifier {
  ChainServers._();
  static final ChainServers instance = ChainServers._();

  static const _kList = 'wallet_servers_v1';
  static const _kCount = 'wallet_servers_count';
  static const _kAuto = 'wallet_servers_auto';
  static const retryAfter = Duration(minutes: 30);
  static const removeAfter = Duration(days: 3);

  static const _btcGenesis = '000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f';

  static const _defaults = <String, List<List<String>>>{
    'btc_r': [
      ['Blockstream', 'https://blockstream.info/api'],
      ['mempool.space', 'https://mempool.space/api'],
      ['Emzy', 'https://mempool.emzy.de/api'],
      ['BTCScan', 'https://btcscan.org/api'],
      ['Mempool Ninja', 'https://mempool.ninja/api'],
    ],
    'eth_r': [
      ['PublicNode', 'https://ethereum-rpc.publicnode.com'],
      ['1RPC', 'https://1rpc.io/eth'],
      ['dRPC', 'https://eth.drpc.org'],
      ['MEV Blocker', 'https://rpc.mevblocker.io'],
      ['BlastAPI', 'https://eth-mainnet.public.blastapi.io'],
    ],
  };

  final _lists = <String, List<ChainServer>>{};
  bool _loaded = false;

  static String key(Coin c, bool real) => '${c.name}_${real ? 'r' : 't'}';

  // ── Settings ──────────────────────────────────────────────────────────────

  /// How many servers are asked at once (and must agree).
  int get count => (int.tryParse(SettingsService().rawString(_kCount) ?? '') ?? 3).clamp(1, 5);
  Future<void> setCount(int n) async {
    await SettingsService().putString(_kCount, '${n.clamp(1, 5)}');
    notifyListeners();
  }

  bool get auto => SettingsService().rawString(_kAuto) != 'off';
  Future<void> setAuto(bool on) async {
    await SettingsService().putString(_kAuto, on ? 'on' : 'off');
    notifyListeners();
  }

  // ── Lists ─────────────────────────────────────────────────────────────────

  void load() {
    _lists.clear();
    Map<String, dynamic> saved = {};
    try {
      final raw = SettingsService().rawString(_kList);
      if (raw != null) saved = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {}
    for (final e in _defaults.entries) {
      final byUrl = <String, ChainServer>{};
      for (final j in (saved[e.key] as List? ?? const [])) {
        final m = j as Map;
        final url = m['u'] as String;
        byUrl[url] = ChainServer(
          url: url,
          name: m['n'] as String? ?? url,
          custom: m['c'] == true,
          enabled: m['e'] != false,
          fails: (m['f'] as num?)?.toInt() ?? 0,
          rttMs: (m['r'] as num?)?.toInt(),
          deadSince: (m['d'] as num?)?.toInt() ?? 0,
          lastTry: (m['t'] as num?)?.toInt() ?? 0,
        );
      }
      final list = <ChainServer>[];
      for (final d in e.value) {
        list.add(byUrl.remove(d[1]) ?? ChainServer(url: d[1], name: d[0]));
      }
      // Built-in servers keep their place; the person's own come after.
      list.addAll(byUrl.values.where((s) => s.custom));
      _lists[e.key] = list;
    }
    _loaded = true;
  }

  List<ChainServer> list(Coin c, bool real) {
    if (!_loaded) load();
    return List.unmodifiable(_lists[key(c, real)] ?? const []);
  }

  Future<void> _save() async {
    notifyListeners();
    await SettingsService().putString(_kList, jsonEncode({for (final e in _lists.entries) e.key: [for (final s in e.value) s.toJson()]}));
  }

  bool _usable(ChainServer s) {
    if (!s.enabled) return false;
    if (!s.broken) return true;
    // A broken one gets another chance after a while.
    return DateTime.now().millisecondsSinceEpoch - s.lastTry > retryAfter.inMilliseconds;
  }

  /// The servers to use now: working and switched on, fastest first, as many
  /// as the person chose. If none look healthy, everything switched on is tried.
  List<ChainServer> active(Coin c, bool real, {int? limit}) {
    final all = list(c, real);
    var ok = all.where(_usable).toList()..sort((a, b) => (a.rttMs ?? 1 << 30).compareTo(b.rttMs ?? 1 << 30));
    if (ok.isEmpty) ok = all.where((s) => s.enabled).toList();
    return ok.take(limit ?? count).toList();
  }

  /// Everything worth trying, best first (for failover beyond the chosen few).
  List<ChainServer> ordered(Coin c, bool real) {
    final all = list(c, real);
    final used = active(c, real).map((s) => s.url).toSet();
    final first = active(c, real);
    final rest = all.where((s) => s.enabled && !used.contains(s.url)).toList()..sort((a, b) => (a.rttMs ?? 1 << 30).compareTo(b.rttMs ?? 1 << 30));
    return [...first, ...rest];
  }

  // ── Health ────────────────────────────────────────────────────────────────

  void report(Coin c, bool real, String url, bool ok, int ms) {
    final k = key(c, real);
    final l = _lists[k];
    if (l == null) return;
    final i = l.indexWhere((s) => s.url == url);
    if (i < 0) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final s = l[i];
    if (ok) {
      final r = s.rttMs == null ? ms : (s.rttMs! * 0.7 + ms * 0.3).round();
      l[i] = s.copyWith(fails: 0, rttMs: r, deadSince: 0, lastTry: now);
    } else {
      final fails = s.fails + 1;
      l[i] = s.copyWith(fails: fails, lastTry: now, deadSince: fails >= 3 && s.deadSince == 0 ? now : s.deadSince);
      // A custom server that stays dead for days is removed.
      if (auto && s.custom && l[i].deadSince > 0 && now - l[i].deadSince > removeAfter.inMilliseconds) l.removeAt(i);
    }
    _dirty();
  }

  Timer? _saveTimer;
  void _dirty() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 3), _save);
  }

  Future<void> setEnabled(Coin c, bool real, String url, bool on) async {
    final l = _lists[key(c, real)];
    final i = l?.indexWhere((s) => s.url == url) ?? -1;
    if (l == null || i < 0) return;
    l[i] = l[i].copyWith(enabled: on, fails: on ? 0 : null, deadSince: on ? 0 : null);
    await _save();
  }

  Future<bool> remove(Coin c, bool real, String url) async {
    final l = _lists[key(c, real)];
    final i = l?.indexWhere((s) => s.url == url) ?? -1;
    if (l == null || i < 0 || !l[i].custom) return false;
    l.removeAt(i);
    await _save();
    return true;
  }

  /// Adds a server after checking that it answers and is on the right network.
  /// Returns an error message, or null when added.
  Future<String?> add(Coin c, bool real, String rawUrl, String name) async {
    var url = rawUrl.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return 'The address must start with https://';
    final l = _lists.putIfAbsent(key(c, real), () => []);
    if (l.any((s) => s.url == url)) return 'That server is already in the list';
    final r = await probe(c, real, url);
    if (!r.ok) return r.error ?? 'That server did not answer';
    final n = name.trim().isEmpty ? uri.host : name.trim();
    l.add(ChainServer(url: url, name: n.length > 30 ? n.substring(0, 30) : n, custom: true, rttMs: r.ms, lastTry: DateTime.now().millisecondsSinceEpoch));
    await _save();
    return null;
  }

  /// Asks a server a simple question and checks it is the right network.
  Future<({bool ok, int ms, String? error})> probe(Coin c, bool real, String url) async {
    final sw = Stopwatch()..start();
    try {
      if (c == Coin.btc) {
        final r = await http.get(Uri.parse('$url/block-height/0'), headers: const {'user-agent': 'PeerX'}).timeout(const Duration(seconds: 8));
        if (r.statusCode != 200) return (ok: false, ms: 0, error: 'The server did not answer (${r.statusCode})');
        if (r.body.trim() != _btcGenesis) return (ok: false, ms: 0, error: 'That server is on a different network');
      } else {
        final r = await http
            .post(Uri.parse(url), headers: const {'content-type': 'application/json'}, body: jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'eth_chainId', 'params': []}))
            .timeout(const Duration(seconds: 8));
        if (r.statusCode != 200) return (ok: false, ms: 0, error: 'The server did not answer (${r.statusCode})');
        final id = int.tryParse(((jsonDecode(r.body) as Map)['result'] as String?)?.replaceFirst('0x', '') ?? '', radix: 16);
        if (id != (real ? 1 : 11155111)) return (ok: false, ms: 0, error: 'That server is on a different network');
      }
      return (ok: true, ms: sw.elapsedMilliseconds, error: null);
    } catch (_) {
      return (ok: false, ms: 0, error: 'Could not reach that server');
    }
  }

  /// Tests every server in a list and records the result.
  Future<void> checkAll(Coin c, bool real) async {
    await Future.wait([
      for (final s in list(c, real))
        probe(c, real, s.url).then((r) => report(c, real, s.url, r.ok, r.ms)),
    ]);
    await _save();
  }
}
