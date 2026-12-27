import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../settings/settings_service.dart';

/// The server every install starts with. It can be switched off, never removed.
const kDefaultServerUrl = 'wss://peerx-relay.tailef5b81.ts.net';

class ServerEntry {
  final String url;
  final String name;
  final bool enabled;
  const ServerEntry({required this.url, required this.name, required this.enabled});

  bool get isDefault => url == ServerRegistry.instance.defaultUrl;

  ServerEntry copyWith({String? name, bool? enabled}) =>
      ServerEntry(url: url, name: name ?? this.name, enabled: enabled ?? this.enabled);

  Map<String, dynamic> toJson() => {'u': url, 'n': name, 'e': enabled};
}

/// The servers this phone uses, in the person's priority order, and whether to
/// switch between them automatically.
class ServerRegistry extends ChangeNotifier {
  ServerRegistry._();
  static final ServerRegistry instance = ServerRegistry._();

  static const _kList  = 'servers_v1';
  static const _kSmart = 'servers_smart';
  static const _kLegacy = 'relay_url';
  static const _kDefault = 'server_default_url';
  static const _kRetire  = 'server_retire';
  static const _kMoved   = 'server_moved_on';
  static const _kAliases = 'server_aliases_v1';

  /// Other addresses of a server (same server, same key): url -> addresses.
  /// Learned from the server's signed "also lives at" notice.
  final _aliases = <String, List<String>>{};

  List<String> aliasesOf(String url) => List.unmodifiable(_aliases[url] ?? const []);

  Future<void> addAlias(String url, String alias) async {
    final a = normalize(alias);
    if (a == null || a == url) return;
    final l = _aliases[url] ??= [];
    if (l.contains(a)) return;
    l.add(a);
    await SettingsService().putString(_kAliases, jsonEncode(_aliases));
    notifyListeners();
  }

  /// The default server's address. Starts as [kDefaultServerUrl]; a signed
  /// "I'm moving" notice from the server can change it without an app update.
  String _defaultUrl = kDefaultServerUrl;
  String get defaultUrl => _defaultUrl;

  /// Old default servers kept for a while after a move, so messages still
  /// waiting there are picked up. url -> when to drop it (ms).
  final Map<String, int> _retire = {};
  int? _movedOn;

  /// When the default server last moved, if it ever did.
  DateTime? get movedOn => _movedOn == null ? null : DateTime.fromMillisecondsSinceEpoch(_movedOn!);

  /// The default and any old default still being kept: their addresses are
  /// never shown.
  bool isManaged(String url) => url == _defaultUrl || _retire.containsKey(url);

  List<ServerEntry> _entries = const [
    ServerEntry(url: kDefaultServerUrl, name: 'Default Server', enabled: true),
  ];
  bool _smart = true;

  List<ServerEntry> get entries => List.unmodifiable(_entries);
  bool get smart => _smart;

  List<String> get enabledUrls => [for (final e in _entries) if (e.enabled) e.url];

  /// What to put in a QR code or invite. Left empty when only the Default
  /// Server is in use, which keeps the code small and works with older apps.
  List<String> forInvite() {
    final on = enabledUrls;
    if (on.length == 1 && on.first == kDefaultServerUrl && _defaultUrl == kDefaultServerUrl) return const [];
    return on;
  }

  /// Where the entry sits in the person's order; lower is preferred.
  int priorityOf(String url) {
    final i = _entries.indexWhere((e) => e.url == url);
    return i < 0 ? 1000 : i;
  }

  ServerEntry? byUrl(String url) {
    for (final e in _entries) {
      if (e.url == url) return e;
    }
    return null;
  }

  /// Returns a clean wss:// address, or null if [raw] isn't one. Accepts
  /// wss://host, https://host (the same server) or just the host. Plain
  /// ws:// and http:// are refused.
  static String? normalize(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    if (RegExp(r'\s').hasMatch(s)) return null;
    final lower = s.toLowerCase();
    var bare = false;
    if (lower.startsWith('https://')) {
      s = 'wss://${s.substring(8)}';
    } else if (lower.startsWith('wss://')) {
      // already right
    } else if (s.contains('://')) {
      return null; // ws://, http://, anything else
    } else {
      s = 'wss://$s';
      bare = true;
    }
    final uri = Uri.tryParse(s);
    if (uri == null || uri.host.isEmpty || uri.host.contains(' ')) return null;
    // A bare word like "hello" is a typo, not a server.
    if (bare && !uri.host.contains('.')) return null;
    final port = uri.hasPort && uri.port != 443 ? ':${uri.port}' : '';
    return 'wss://${uri.host.toLowerCase()}$port';
  }

  void load() {
    final s = SettingsService();
    _aliases.clear();
    try {
      final r = s.rawString(_kAliases);
      if (r != null) {
        (jsonDecode(r) as Map).forEach((k, v) {
          if (k is String && v is List) _aliases[k] = [for (final x in v) if (x is String && normalize(x) != null) normalize(x)!];
        });
      }
    } catch (_) {}
    final moved = normalize(s.rawString(_kDefault) ?? '');
    _defaultUrl = moved ?? kDefaultServerUrl;
    _movedOn = int.tryParse(s.rawString(_kMoved) ?? '');
    _retire.clear();
    try {
      final r = s.rawString(_kRetire);
      if (r != null) {
        (jsonDecode(r) as Map).forEach((k, v) {
          if (k is String && v is num) _retire[k] = v.toInt();
        });
      }
    } catch (_) {}
    _entries = [ServerEntry(url: _defaultUrl, name: 'Default Server', enabled: true)];
    _smart = s.rawString(_kSmart) != 'off';
    final raw = s.rawString(_kList);
    if (raw != null) {
      try {
        final list = <ServerEntry>[];
        for (final j in jsonDecode(raw) as List) {
          final m = j as Map;
          final u = normalize(m['u'] as String? ?? '');
          if (u == null || list.any((e) => e.url == u)) continue;
          list.add(ServerEntry(url: u, name: (m['n'] as String?) ?? _nameFor(u), enabled: m['e'] != false));
        }
        _entries = _withDefault(list);
        sweepRetired();
        return;
      } catch (_) {}
    }
    // First run of this version: carry over a server chosen before.
    final old = s.rawString(_kLegacy);
    final legacy = old == null ? null : normalize(old);
    if (legacy != null && legacy != _defaultUrl) {
      _entries = [
        ServerEntry(url: legacy, name: _nameFor(legacy), enabled: true),
        ServerEntry(url: _defaultUrl, name: 'Default Server', enabled: false),
      ];
    }
  }

  List<ServerEntry> _withDefault(List<ServerEntry> list) {
    if (list.any((e) => e.isDefault)) {
      // The default keeps its fixed name.
      return [for (final e in list) e.isDefault ? e.copyWith(name: 'Default Server') : e];
    }
    return [...list, ServerEntry(url: _defaultUrl, name: 'Default Server', enabled: false)];
  }

  static String _nameFor(String url) {
    final host = Uri.tryParse(url)?.host ?? url;
    return host.length > 28 ? host.substring(0, 28) : host;
  }

  Future<void> _save() async {
    notifyListeners();
    await SettingsService().putString(_kList, jsonEncode([for (final e in _entries) e.toJson()]));
  }

  /// Adds a server. Returns an error message, or null on success.
  Future<String?> add(String rawUrl, String name) async {
    final u = normalize(rawUrl);
    if (u == null) return 'Enter the server address, like relay.example.com';
    if (byUrl(u) != null) return 'That server is already in the list';
    final n = name.trim().isEmpty ? _nameFor(u) : name.trim();
    _entries = [..._entries, ServerEntry(url: u, name: n.length > 30 ? n.substring(0, 30) : n, enabled: true)];
    await _save();
    return null;
  }

  /// Makes sure [rawUrl] is in the list and switched on (used when moving
  /// from another phone, so the same servers are used).
  Future<void> ensure(String rawUrl) async {
    final u = normalize(rawUrl);
    if (u == null) return;
    final e = byUrl(u);
    if (e == null) {
      await add(u, '');
    } else if (!e.enabled) {
      await setEnabled(u, true);
    }
  }

  /// The server said it is moving: [rawUrl] becomes the default. The old
  /// default stays for 30 days as "Previous server" so anything still waiting
  /// there is picked up, then it goes.
  Future<void> replaceDefault(String rawUrl) async {
    final u = normalize(rawUrl);
    if (u == null || u == _defaultUrl) return;
    final old = _defaultUrl;
    final oldEntry = byUrl(old);
    final rest = [for (final e in _entries) if (e.url != u && e.url != old) e];
    _defaultUrl = u;
    _entries = [
      ServerEntry(url: u, name: 'Default Server', enabled: true),
      ServerEntry(url: old, name: 'Previous server', enabled: oldEntry?.enabled ?? true),
      ...rest,
    ];
    final now = DateTime.now().millisecondsSinceEpoch;
    _retire[old] = now + const Duration(days: 30).inMilliseconds;
    _retire.remove(u);
    _movedOn = now;
    final s = SettingsService();
    await s.putString(_kDefault, u);
    await s.putString(_kMoved, '$now');
    await s.putString(_kRetire, jsonEncode(_retire));
    await _save();
  }

  /// The server said to also use [rawUrl].
  Future<void> addBackup(String rawUrl) async {
    final u = normalize(rawUrl);
    if (u == null || byUrl(u) != null) return;
    _entries = [..._entries, ServerEntry(url: u, name: 'Backup server', enabled: true)];
    await _save();
  }

  /// Drops old defaults whose 30 days are up (never the last server in use).
  void sweepRetired() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final due = [for (final e in _retire.entries) if (e.value <= now) e.key];
    if (due.isEmpty) return;
    var next = [..._entries];
    for (final url in due) {
      final rest = next.where((e) => e.url != url).toList();
      if (rest.any((e) => e.enabled)) next = rest;
      _retire.remove(url);
    }
    _entries = next;
    unawaited(SettingsService().putString(_kRetire, jsonEncode(_retire)));
    unawaited(_save());
  }

  /// The Default Server can't be removed, only switched off.
  Future<bool> remove(String url) async {
    final e = byUrl(url);
    if (e == null || e.isDefault) return false;
    _retire.remove(url);
    final rest = _entries.where((x) => x.url != url).toList();
    if (!rest.any((x) => x.enabled)) {
      // Never leave the person with no server at all.
      final i = rest.indexWhere((x) => x.isDefault);
      if (i >= 0) rest[i] = rest[i].copyWith(enabled: true);
    }
    _entries = rest;
    await _save();
    return true;
  }

  /// Returns false if this would leave no server switched on.
  Future<bool> setEnabled(String url, bool on) async {
    final i = _entries.indexWhere((e) => e.url == url);
    if (i < 0) return false;
    if (!on && _entries.where((e) => e.enabled && e.url != url).isEmpty) return false;
    final next = [..._entries];
    next[i] = next[i].copyWith(enabled: on);
    _entries = next;
    await _save();
    return true;
  }

  Future<void> rename(String url, String name) async {
    final i = _entries.indexWhere((e) => e.url == url);
    if (i < 0 || _entries[i].isDefault) return;
    final n = name.trim();
    if (n.isEmpty) return;
    final next = [..._entries];
    next[i] = next[i].copyWith(name: n.length > 30 ? n.substring(0, 30) : n);
    _entries = next;
    await _save();
  }

  Future<void> move(int from, int to) async {
    if (from < 0 || from >= _entries.length) return;
    final next = [..._entries];
    final e = next.removeAt(from);
    next.insert(to.clamp(0, next.length), e);
    _entries = next;
    await _save();
  }

  Future<void> setSmart(bool on) async {
    _smart = on;
    notifyListeners();
    await SettingsService().putString(_kSmart, on ? 'on' : 'off');
  }
}

/// Which servers each contact told us they use. Kept only on this phone.
class ContactServers {
  ContactServers._();
  static final ContactServers instance = ContactServers._();

  static const _key = 'contact_servers_v1';
  final _map = <String, List<String>>{};

  void load() {
    _map.clear();
    try {
      final raw = SettingsService().rawString(_key);
      if (raw == null) return;
      (jsonDecode(raw) as Map).forEach((k, v) {
        _map[k as String] = [for (final u in v as List) u as String];
      });
    } catch (_) {}
  }

  List<String> of(String peerId) => _map[peerId] ?? const [];

  /// Replaces what we know about [peerId]. Ignores anything that isn't a
  /// plain wss:// address, and keeps the list short.
  Future<bool> set(String peerId, Iterable<String> urls) async {
    final clean = <String>[];
    for (final u in urls) {
      final n = ServerRegistry.normalize(u);
      if (n != null && !clean.contains(n)) clean.add(n);
      if (clean.length >= 6) break;
    }
    if (clean.isEmpty) return false;
    final old = _map[peerId];
    if (old != null && listEquals(old, clean)) return false;
    _map[peerId] = clean;
    await SettingsService().putString(_key, jsonEncode(_map));
    return true;
  }

  /// How many contacts use [url]; a server many contacts share is a good bet.
  int popularity(String url) => _map.values.where((l) => l.contains(url)).length;

  /// Our own enabled servers, as told to contacts.
  static List<String> mine() => ServerRegistry.instance.enabledUrls;
}


/// What a server address is called on screen and in logs. Addresses
/// themselves are never shown.
String routeName(String url) {
  final host = (Uri.tryParse(url)?.host ?? '').toLowerCase();
  if (host.endsWith('.ts.net')) return 'Old route';
  if (host.endsWith('peerx.win')) return 'New route';
  return 'Server';
}
