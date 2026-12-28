import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../cloud/cloud_api.dart';
import '../cloud/cloud_store.dart';
import '../crypto/secure_options.dart';
import '../relay/relay_service.dart';
import '../server/server_keys.dart';
import '../settings/settings_service.dart';

/// PeerX Shield on this phone: blind passes, and the DNS tunnel (Private) or
/// Apple's encrypted DNS setting (Light). See PeerX-relay/src/shield.ts.
class Shield extends ChangeNotifier {
  Shield._();
  static final instance = Shield._();

  static const _ch = MethodChannel('peerx/shield');
  /// Where passes are swapped and lookups go (Cloudflare's road). Tests: the local relay.
  static String shieldHost = 'https://dns.peerx.win';
  static const _store = FlutterSecureStorage(
    aOptions: pxAndroidSecure,
    iOptions: IOSOptions(groupId: 'F8WG3W8WKS.com.mistyozai.peerx.shared', accountName: 'peerx_shared', accessibility: KeychainAccessibility.first_unlock),
  );

  /// Tests: stand-ins for the network and the phone's own parts.
  @visibleForTesting
  static Future<http.Response> Function(String method, Uri url, {Map<String, String>? headers, Object? body}) net = _net;
  static Future<http.Response> _net(String method, Uri url, {Map<String, String>? headers, Object? body}) =>
      (method == 'GET' ? http.get(url, headers: headers) : http.post(url, headers: headers, body: body)).timeout(const Duration(seconds: 15));
  /// Where the passes are kept (the phone's secure storage). Tests: memory.
  @visibleForTesting
  static Future<String?> Function() readPasses = () => _store.read(key: 'shield_passes');
  @visibleForTesting
  static Future<void> Function(String v) writePasses = (v) => _store.write(key: 'shield_passes', value: v);
  @visibleForTesting
  static Future<Object?> Function(String method, [Object? args]) native = (m, [a]) => _ch.invokeMethod<Object?>(m, a);

  /// The VPN (see core/vpn/vpn.dart) when it's on: Shield's blocking then
  /// happens on the VPN server, so Shield hands its settings over instead.
  static bool Function() vpnActive = () => false;
  static Future<void> Function() pushToVpn = () async {};

  bool on = false;
  String mode = 'p'; // 'p' Private, 'l' Light
  /// Sites never blocked on this phone (kept only here).
  List<String> allow = const [];
  /// How hard it blocks: 1 Standard, 2 Strong, 3 Strict.
  int level = 1;
  bool busy = false;
  String error = '';
  int blockedToday = 0;
  int pausedUntil = 0;
  @visibleForTesting
  String lastError = '';
  /// Light (iPhone): set up, but still to be turned on in Settings.
  bool lightNeedsSettings = false;

  bool get supported => defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android;
  bool get lightAvailable => defaultTargetPlatform == TargetPlatform.iOS;
  bool get needsCloud => !CloudStore.instance.loggedIn;

  /// Shown in the app only with PeerX Cloud, and only if the admin allows it.
  bool get visible => supported && CloudStore.instance.loggedIn && !CloudStore.instance.shieldOff;

  /// [visible], to listen to (changes only when it does).
  final shown = ValueNotifier<bool>(false);
  bool get paused => pausedUntil > DateTime.now().millisecondsSinceEpoch;

  static String dayOf(DateTime t) {
    final u = t.toUtc();
    return '${u.year}${u.month.toString().padLeft(2, '0')}${u.day.toString().padLeft(2, '0')}';
  }

  Future<void> start() async {
    on = SettingsService().rawString('shield_on') == '1';
    mode = SettingsService().rawString('shield_mode') ?? 'p';
    level = (int.tryParse(SettingsService().rawString('shield_level') ?? '') ?? 1).clamp(1, 3);
    try {
      allow = [for (final a in jsonDecode(SettingsService().rawString('shield_allow') ?? '[]') as List) '$a'];
    } catch (_) {
      allow = const [];
    }
    if (!lightAvailable) mode = 'p';
    notifyListeners();
    if (on) unawaited(refresh());
    if (!_watching) {
      _watching = true;
      // Cloud logged out, or Shield switched off for this account: Shield
      // turns off cleanly (the internet keeps working).
      _wasIn = CloudStore.instance.loggedIn;
      CloudStore.instance.addListener(() {
        final inNow = CloudStore.instance.loggedIn;
        final loggedOut = _wasIn && !inNow;
        _wasIn = inNow;
        if (on && (loggedOut || (inNow && CloudStore.instance.shieldOff))) unawaited(setOn(false));
        shown.value = visible;
        notifyListeners();
      });
      shown.value = visible;
    }
  }

  bool _watching = false;
  bool _wasIn = false;

  Future<void> _remember() async {
    await SettingsService().putString('shield_on', on ? '1' : '0');
    await SettingsService().putString('shield_mode', mode);
    await SettingsService().putString('shield_level', '$level');
  }

  // ── Passes ──────────────────────────────────────────────────────────────

  /// The day keys, checked: signed by the server, and the same by both roads
  /// (so nobody gets a key of their own that could tag them).
  Future<List<Map<String, dynamic>>> _keys() async {
    Future<List<Map<String, dynamic>>> from(String base) async {
      final r = await net('GET', Uri.parse('$base/shield/keys'));
      if (r.statusCode != 200) throw Exception('keys');
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      if (j['on'] == false) throw const ShieldOff();
      return [for (final k in (j['keys'] as List)) Map<String, dynamic>.from(k as Map)];
    }

    final a = await from(CloudStore.baseUrl());
    List<Map<String, dynamic>>? b;
    try {
      b = await from(shieldHost);
    } catch (e) {
      if (e is ShieldOff) rethrow;
    }
    if (b != null) {
      final sa = {for (final k in a) k['day']: k['n']}, sb = {for (final k in b) k['day']: k['n']};
      for (final d in sa.keys) {
        if (sb.containsKey(d) && sb[d] != sa[d]) throw Exception('The server keys don\'t match');
      }
    }
    final pinned = ServerKeys.instance.pinned(RelayService.defaultRelayUrl);
    if (pinned != null) {
      final pub = SimplePublicKey(base64Decode(pinned), type: KeyPairType.ed25519);
      for (final k in a) {
        final ok = await Ed25519().verify(utf8.encode('peerx-shield-key|${k['day']}|${k['n']}|${k['e']}'), signature: Signature(base64Decode(k['sig'] as String), publicKey: pub));
        if (!ok) throw Exception('The server key isn\'t genuine');
      }
    }
    return a;
  }

  static BigInt _big(List<int> b) => b.isEmpty ? BigInt.zero : BigInt.parse(b.map((x) => x.toRadixString(16).padLeft(2, '0')).join(), radix: 16);
  static Uint8List _bytes(BigInt x, int len) {
    var h = x.toRadixString(16);
    if (h.length.isOdd) h = '0$h';
    final raw = [for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)];
    return Uint8List.fromList([...List.filled(len - raw.length, 0), ...raw]);
  }

  /// MGF1-SHA256 over the day and the pass, top bit clear (as shield.ts).
  @visibleForTesting
  static Uint8List passHash(String day, List<int> pass, int modLen) {
    final seed = [...utf8.encode('peerx-shield-v1|$day|'), ...pass];
    final out = <int>[];
    for (var c = 0; out.length < modLen; c++) {
      out.addAll(hash.sha256.convert([...seed, (c >> 24) & 255, (c >> 16) & 255, (c >> 8) & 255, c & 255]).bytes);
    }
    final h = Uint8List.fromList(out.sublist(0, modLen));
    h[0] &= 0x7f;
    return h;
  }

  /// A blind pass for [day]: the server signs it without seeing it.
  Future<Map<String, String>> _newPass(String day, List<Map<String, dynamic>> keys) async {
    final k = keys.firstWhere((x) => x['day'] == day);
    final nb = base64Url.decode(base64Url.normalize(k['n'] as String));
    final n = _big(nb), e = _big(base64Url.decode(base64Url.normalize(k['e'] as String)));
    final len = nb.length;
    final r = Random.secure();
    final pass = List.generate(32, (_) => r.nextInt(256));
    final h = _big(passHash(day, pass, len));
    BigInt rr;
    do {
      rr = _big(List.generate(len, (_) => r.nextInt(256))) % n;
    } while (rr == BigInt.zero || rr.gcd(n) != BigInt.one);
    final blinded = (h * rr.modPow(e, n)) % n;
    final j = await CloudStore.instance.api.mailJson('POST', '/shield/issue', {'day': day, 'blinded': base64Encode(_bytes(blinded, len))});
    final s = (_big(base64Decode(j['sig'] as String)) * rr.modInverse(n)) % n;
    // Checks the signature really is on our pass before keeping it.
    if (s.modPow(e, n) != h) throw Exception('A bad pass');
    return {'day': day, 'pass': base64Encode(pass), 'sig': base64Encode(_bytes(s, len))};
  }

  Future<Map<String, dynamic>> _passes() async {
    try {
      return Map<String, dynamic>.from(jsonDecode(await readPasses() ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }

  /// Today's pass (and tomorrow's, fetched a day early so its first use comes
  /// long after it was given out).
  Future<Map<String, String>?> _todaysPass() async {
    final now = DateTime.now();
    final today = dayOf(now), tomorrow = dayOf(now.add(const Duration(days: 1)));
    final have = await _passes();
    have.removeWhere((d, _) => d.compareTo(dayOf(now.subtract(const Duration(days: 2)))) < 0);
    if (have[today] == null || have[tomorrow] == null) {
      final keys = await _keys();
      if (have[today] == null) have[today] = await _newPass(today, keys);
      if (have[tomorrow] == null) {
        try {
          have[tomorrow] = await _newPass(tomorrow, keys);
        } catch (_) {}
      }
      await writePasses(jsonEncode(have));
    }
    final p = have[today];
    return p == null ? null : Map<String, String>.from(p as Map);
  }

  // ── Turning it on ───────────────────────────────────────────────────────

  /// Hands the phone's tunnel (or DNS setting) a session: the one it has if
  /// still good for a while (no pass spent), else a new one for today's pass.
  /// Called on start, on coming back, and when turned on.
  bool _applied = false;

  Future<void> refresh() async {
    if (vpnActive()) {
      await pushToVpn();
      unawaited(_stats());
      return;
    }
    if (!on || busy) return;
    if (needsCloud) {
      error = 'Needs PeerX Cloud';
      notifyListeners();
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    var kept = await readSession();
    final good = kept != null && kept['mode'] == mode && ((kept['until'] as num?)?.toInt() ?? 0) - now > 6 * 3600000;
    if (good && _applied && error.isEmpty) {
      unawaited(_stats());
      return; // running, and still good for a while
    }
    busy = true;
    error = '';
    notifyListeners();
    try {
      if (!good) {
        kept = null;
        for (var tries = 0; tries < 2 && kept == null; tries++) {
          final p = await _todaysPass();
          if (p == null) throw Exception('No pass');
          try {
            kept = await _redeem(p);
          } on CloudError catch (e) {
            // Used up (or refused): that pass goes; a fresh one, once.
            if (tries == 0 && (e.status == 429 || e.status == 403)) {
              await _dropPass(p['day']!);
              continue;
            }
            rethrow;
          }
        }
        await writeSession(kept!);
      }
      await _startNative(kept);
      if (((kept['level'] as num?)?.toInt() ?? 1) != level) {
        try {
          await _sendLevel(kept['sid'] as String);
          await writeSession({...kept, 'level': level});
        } catch (_) {}
      }
      _applied = true;
      await SettingsService().putString('shield_until', '${kept['until']}');
      await SettingsService().putString('shield_session_mode', mode);
    } on ShieldOff {
      error = 'Shield is off on the server';
    } on CloudError catch (e) {
      error = e.message;
    } on PlatformException catch (e) {
      error = e.message ?? "Couldn't turn Shield on";
      if (e.code == 'denied') {
        on = false;
        await _remember();
      }
    } catch (e) {
      lastError = '$e';
      error = "Can't reach PeerX";
    } finally {
      busy = false;
      notifyListeners();
    }
    unawaited(_stats());
  }

  Future<void> _dropPass(String day) async {
    final have = await _passes();
    have.remove(day);
    await writePasses(jsonEncode(have));
  }

  /// Swaps a pass for a session (Private: with its own encrypted channel).
  Future<Map<String, dynamic>> _redeem(Map<String, String> p) async {
    if (mode == 'l') {
      final r = await net('POST', Uri.parse('$shieldHost/shield/redeem'), headers: {'content-type': 'application/json'}, body: jsonEncode({...p, 'mode': 'l', 'level': level}));
      final j = _ok(r);
      return {'mode': 'l', 'sid': j['sid'], 'until': j['until'], 'url': '$shieldHost/q/${j['sid']}', 'level': level};
    }
    final pair = await X25519().newKeyPair();
    final myPub = (await pair.extractPublicKey()).bytes;
    final r = await net('POST', Uri.parse('$shieldHost/shield/redeem'), headers: {'content-type': 'application/json'}, body: jsonEncode({...p, 'mode': 'p', 'pub': base64Encode(myPub), 'level': level}));
    final j = _ok(r);
    final serverPub = base64Decode(j['pub'] as String);
    final pinned = ServerKeys.instance.pinned(RelayService.defaultRelayUrl);
    if (pinned != null) {
      final ok = await Ed25519().verify(utf8.encode('peerx-shield-session|${j['sid']}|${j['pub']}|${base64Encode(myPub)}'),
          signature: Signature(base64Decode(j['sig'] as String), publicKey: SimplePublicKey(base64Decode(pinned), type: KeyPairType.ed25519)));
      if (!ok) throw Exception("The server isn't genuine");
    }
    final shared = await X25519().sharedSecretKey(keyPair: pair, remotePublicKey: SimplePublicKey(serverPub, type: KeyPairType.x25519));
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(secretKey: shared, nonce: [...myPub, ...serverPub], info: utf8.encode('peerx-shield'));
    return {'mode': 'p', 'sid': j['sid'], 'until': j['until'], 'url': '$shieldHost/shield/q', 'key': base64Encode(await key.extractBytes()), 'level': level};
  }

  Future<void> _startNative(Map<String, dynamic> s) async {
    if (s['mode'] == 'l') {
      await native('lightSet', {'url': s['url']});
      await native('privateStop');
    } else {
      await native('lightRemove');
      await native('privateStart', {'sid': s['sid'], 'key': s['key'], 'url': s['url'], 'until': s['until'], 'pause': pausedUntil, 'allow': allow});
    }
  }

  Future<void> _sendLevel(String sid) async {
    final r = await net('POST', Uri.parse('$shieldHost/shield/level'), headers: {'content-type': 'application/json'}, body: jsonEncode({'sid': sid, 'level': level}));
    if (r.statusCode != 200) throw Exception('level');
  }

  Map<String, dynamic> _ok(http.Response r) {
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    if (r.statusCode != 200) throw CloudError(j['error'] as String? ?? "Couldn't turn Shield on", r.statusCode);
    return j;
  }

  Future<void> setOn(bool v) async {
    on = v;
    await _remember();
    notifyListeners();
    if (vpnActive()) {
      error = '';
      await pushToVpn();
      return;
    }
    if (v) {
      await refresh();
    } else {
      error = '';
      _applied = false;
      try {
        await native('privateStop');
        await native('lightRemove');
      } catch (_) {}
      notifyListeners();
    }
  }

  Future<void> setMode(String m) async {
    if (m == mode || (m == 'l' && !lightAvailable)) return;
    mode = m;
    await _remember();
    notifyListeners();
    if (on) {
      _applied = false;
      await refresh();
    }
  }

  /// The phone's VPN permission for Shield (asked once, kept).
  Future<bool> permitted() async {
    try {
      return await native('permState') == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> askPermission() async {
    try {
      await native('permAsk');
    } catch (_) {}
  }

  /// How hard to block. The running session changes at once (no new pass).
  Future<void> setLevel(int v) async {
    v = v.clamp(1, 3);
    if (v == level) return;
    level = v;
    await _remember();
    notifyListeners();
    if (vpnActive()) {
      await pushToVpn();
      return;
    }
    final kept = await readSession();
    if (kept == null) return; // the next session starts at this level
    try {
      await _sendLevel(kept['sid'] as String);
      await writeSession({...kept, 'level': level});
    } catch (_) {
      // Tried again when Shield next refreshes (still no new pass).
    }
  }

  /// The session in use (sid, key, until, mode, level), kept on this phone.
  @visibleForTesting
  static Future<Map<String, dynamic>?> Function() readSession = () async {
    try {
      final r = await _store.read(key: 'shield_session');
      return r == null ? null : Map<String, dynamic>.from(jsonDecode(r) as Map);
    } catch (_) {
      return null;
    }
  };
  @visibleForTesting
  static Future<void> Function(Map<String, dynamic> s) writeSession = (s) async {
    try {
      await _store.write(key: 'shield_session', value: jsonEncode(s));
    } catch (_) {}
  };

  /// Lets everything through for 10 minutes (when a site breaks).
  Future<void> pause() async {
    pausedUntil = DateTime.now().add(const Duration(minutes: 10)).millisecondsSinceEpoch;
    notifyListeners();
    if (vpnActive()) {
      await pushToVpn();
    } else {
      try {
        await native('pause', {'until': pausedUntil});
      } catch (_) {}
    }
    Timer(const Duration(minutes: 10, seconds: 1), notifyListeners);
  }

  Future<void> resume() async {
    pausedUntil = 0;
    notifyListeners();
    if (vpnActive()) {
      await pushToVpn();
      return;
    }
    try {
      await native('pause', {'until': 0});
    } catch (_) {}
  }

  Future<void> _stats() async {
    try {
      final s = await native('stats');
      if (s is Map) {
        final day = s['day'] as String? ?? '';
        blockedToday = day == dayOf(DateTime.now()) ? (s['blocked'] as num?)?.toInt() ?? 0 : 0;
        lightNeedsSettings = mode == 'l' && on && s['lightEnabled'] == false;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> loadStats() => _stats();

  /// After the VPN goes off: Shield works by itself again (if it's on).
  Future<void> reapply() async {
    _applied = false;
    error = '';
    if (on) {
      await refresh();
    } else {
      notifyListeners();
    }
  }

  /// Never blocks this site (or anything under it) on this phone.
  Future<void> allowSite(String site) async {
    final d = site.trim().toLowerCase().replaceFirst(RegExp(r'^https?://'), '').split('/').first.replaceFirst(RegExp(r'^www\.'), '');
    if (d.isEmpty || !d.contains('.') || allow.contains(d)) return;
    await _setAllow([...allow, d]);
  }

  Future<void> unallowSite(String d) => _setAllow([...allow]..remove(d));

  Future<void> _setAllow(List<String> v) async {
    allow = v;
    await SettingsService().putString('shield_allow', jsonEncode(v));
    notifyListeners();
    if (vpnActive()) {
      await pushToVpn();
      return;
    }
    try {
      await native('allowSet', {'allow': v});
    } catch (_) {}
  }
}

class ShieldOff implements Exception {
  const ShieldOff();
}
