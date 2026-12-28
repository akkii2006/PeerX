import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../crypto/local_crypt.dart';
import 'cloud_crypto.dart';
import 'cloud_store.dart';

/// One kind of small item kept in PeerX Cloud: notes, calendar events,
/// passwords, authenticator codes. Each item is a JSON map with an 'id' and a
/// 'u' (last changed, ms). It's sealed on this phone with a key made from the
/// Cloud key (one key per kind) before it goes to the Pi; see
/// PeerX-relay/src/records.ts.
///
/// Works without a connection (and, with [cloud] off, without Cloud at all):
/// changes are kept on the phone, sealed with this phone's own key, and sent
/// when they can be. If two devices change the same item, the later change
/// wins, unless [onConflict] keeps both (each change remembers, in 'b', the
/// version it was made on).
class CloudRecords extends ChangeNotifier {
  CloudRecords(this.kind, {this.cloud = true, this.onConflict});
  final String kind; // 'notes' | 'cal' | 'pw' | 'auth'
  /// Synced through Cloud (if logged in). Off: this phone only.
  bool cloud;

  /// Changed here and elsewhere since the last sync: theirs is kept under the
  /// id, and what this returns (made from mine, with a new id) is added.
  /// Null (or returning null): the later change wins.
  final Map<String, dynamic>? Function(Map<String, dynamic> mine, Map<String, dynamic> theirs)? onConflict;

  final items = <String, Map<String, dynamic>>{};
  final _pending = <String, bool>{}; // id -> deleted?
  int _cursor = 0;
  String _account = '';
  bool _loaded = false;
  bool syncing = false;
  Timer? _soon;

  /// Replaced in tests.
  static Future<Directory> Function() dir = () async => Directory('${(await getApplicationSupportDirectory()).path}/cloud_records');

  static String newId() {
    final r = Random.secure();
    return base64Url.encode(List.generate(15, (_) => r.nextInt(256))).replaceAll('=', '');
  }

  /// The key for this kind, from the Cloud key (never the Cloud key itself).
  static Future<Uint8List> keyFor(Uint8List cloudSeed, String kind) async {
    final k = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(secretKey: SecretKey(cloudSeed), nonce: utf8.encode('peerx-cloud'), info: utf8.encode('rec-$kind'));
    return Uint8List.fromList(await k.extractBytes());
  }

  Future<File> _file() async {
    final d = await dir();
    await d.create(recursive: true);
    return File('${d.path}/$kind${_account.isEmpty ? '' : '-${_tag(_account)}'}.bin');
  }

  Future<List<int>> _localKey() async => await LocalCrypt().keyBytes() ?? List.filled(32, 0);

  /// Loads what's on this phone (once, or again after a Cloud log-in change).
  Future<void> load() async {
    final acct = cloud && CloudStore.instance.loggedIn ? (CloudStore.instance.keys?.id ?? '') : '';
    if (_loaded && acct == _account) return;
    _account = acct;
    items.clear();
    _pending.clear();
    _cursor = 0;
    try {
      final f = await _file();
      if (await f.exists()) {
        final plain = await cloudOpen(Uint8List.fromList(await _localKey()), await f.readAsBytes());
        final j = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
        _cursor = (j['c'] as num?)?.toInt() ?? 0;
        for (final e in (j['i'] as Map? ?? const {}).entries) {
          items[e.key as String] = Map<String, dynamic>.from(e.value as Map);
        }
        for (final e in (j['p'] as Map? ?? const {}).entries) {
          _pending[e.key as String] = e.value == true;
        }
      }
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      final plain = utf8.encode(jsonEncode({'c': _cursor, 'i': items, 'p': _pending}));
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsBytes(await cloudSeal(Uint8List.fromList(await _localKey()), Uint8List.fromList(plain)), flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  /// Same name every run (String.hashCode isn't promised to be).
  static String _tag(String s) {
    var h = 0x811c9dc5;
    for (final c in utf8.encode(s)) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16);
  }

  /// Adds or changes an item (sets 'u').
  Future<void> put(Map<String, dynamic> item) async {
    await load();
    final id = item['id'] as String;
    final had = items[id];
    // The version this change was made on: the synced one, or (changed again
    // before it went up) the same one as the change before.
    final Object? base = _pending.containsKey(id) ? (had == null ? null : had['b']) : (had == null ? null : had['u']);
    var u = DateTime.now().millisecondsSinceEpoch;
    if (had != null && u <= ((had['u'] as num?)?.toInt() ?? 0)) u = (had['u'] as num).toInt() + 1;
    final next = {...item, 'u': u}..remove('b');
    if (base != null) next['b'] = base;
    items[id] = next;
    _pending[id] = false;
    await _save();
    notifyListeners();
    _syncSoon();
  }

  Future<void> remove(String id) async {
    await load();
    items.remove(id);
    _pending[id] = true;
    await _save();
    notifyListeners();
    _syncSoon();
  }

  void _syncSoon() {
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 600), () => unawaited(sync()));
  }

  bool get _canSync => cloud && CloudStore.instance.loggedIn && CloudStore.instance.keys != null;

  /// Sends what changed here, then takes what changed elsewhere.
  Future<void> sync() async {
    await load();
    if (!_canSync || syncing) return;
    syncing = true;
    try {
      final key = await keyFor(CloudStore.instance.keys!.seed, kind);
      final api = CloudStore.instance.api;
      // Take what changed elsewhere first, so a change made in two places is seen.
      final j = await api.mailJson('GET', '/cloud/r/$kind?since=$_cursor');
      for (final x in (j['items'] as List? ?? const []).cast<Map>()) {
        final id = x['id'] as String;
        final waiting = _pending[id];
        if (x['del'] == true) {
          if (waiting == null) items.remove(id);
          continue;
        }
        try {
          final it = Map<String, dynamic>.from(jsonDecode(utf8.decode(await cloudOpen(key, base64Decode(x['ct'] as String)))) as Map);
          final mine = items[id];
          final theirsU = (it['u'] as num?)?.toInt() ?? 0;
          if (waiting != null) {
            // Changed here too. Both sides changed the same version: keep both if asked.
            final base = (mine?['b'] as num?)?.toInt();
            if (waiting == false && mine != null && onConflict != null && base != null && theirsU != base && theirsU != ((mine['u'] as num?)?.toInt() ?? 0)) {
              final copy = onConflict!(Map.of(mine), it);
              items[id] = it;
              _pending.remove(id);
              if (copy != null) {
                final cid = copy['id'] as String;
                items[cid] = {...copy, 'u': DateTime.now().millisecondsSinceEpoch}..remove('b');
                _pending[cid] = false;
              }
            }
            continue; // ours goes up next
          }
          if (mine == null || theirsU >= ((mine['u'] as num?)?.toInt() ?? 0)) items[id] = it;
        } catch (_) {}
      }
      final cursor = (j['cursor'] as num?)?.toInt() ?? _cursor;
      for (final e in _pending.entries.toList()) {
        if (e.value) {
          await api.mailJson('POST', '/cloud/r/$kind/delete', {'id': e.key});
        } else {
          final it = items[e.key];
          if (it == null) continue;
          final ct = base64Encode(await cloudSeal(key, Uint8List.fromList(utf8.encode(jsonEncode(it)))));
          await api.mailJson('POST', '/cloud/r/$kind', {'id': e.key, 'ct': ct});
        }
        _pending.remove(e.key);
        // Now the synced version is this one.
        final it = items[e.key];
        if (it != null) it.remove('b');
      }
      _cursor = cursor;
      await _save();
      notifyListeners();
    } catch (_) {
    } finally {
      syncing = false;
    }
  }

  /// Cloud logged out on this phone: its synced copy here goes.
  Future<void> forget() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
    } catch (_) {}
    items.clear();
    _pending.clear();
    _cursor = 0;
    _loaded = false;
    notifyListeners();
  }

  @visibleForTesting
  int get cursor => _cursor;
  @visibleForTesting
  int get pendingCount => _pending.length;
}
