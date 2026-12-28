import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../cloud/cloud_records.dart';
import '../cloud/cloud_store.dart';
import '../settings/settings_service.dart';
import '../crypto/secure_options.dart';
import '../mail/mail_crypto.dart';
import 'otp.dart';

/// The authenticator: codes for two-step sign-in. Kept on this phone, and in
/// PeerX Cloud (sealed with its own key) when Cloud is logged in. Without
/// Cloud: a password backup file, or a move to a new phone.
class AuthStore extends ChangeNotifier {
  AuthStore._() {
    records.addListener(_changed);
    CloudStore.instance.addListener(_cloudChanged);
  }
  static final instance = AuthStore._();

  final records = CloudRecords('auth');
  bool _wasLoggedIn = CloudStore.instance.loggedIn;

  /// Seconds to add to this phone's clock (from the Pi's), so codes are right
  /// even when the phone's time is off.
  int clockFix = 0;

  List<OtpAccount> get accounts {
    final list = [for (final j in records.items.values) OtpAccount.fromJson(j)].whereType<OtpAccount>().toList();
    list.sort((a, b) => a.order != b.order ? a.order.compareTo(b.order) : a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return list;
  }

  /// Kept in PeerX Cloud (sealed with its own key). Off: this phone only.
  bool get keepInCloud => SettingsService().rawString('auth_cloud') != '0';
  bool get synced => CloudStore.instance.loggedIn && keepInCloud;

  /// Switching Keep in Cloud: the codes stay on this phone either way. Off
  /// takes the copy off the Pi (fails, changing nothing, if it can't reach it).
  Future<void> setKeepInCloud(bool v) async {
    if (v == keepInCloud) return;
    await records.load();
    final before = [for (final j in records.items.values) Map<String, dynamic>.from(j)];
    if (!v && CloudStore.instance.loggedIn) {
      for (final j in before) {
        await CloudStore.instance.api.mailJson('POST', '/cloud/r/auth/delete', {'id': j['id']});
      }
    }
    await SettingsService().putString('auth_cloud', v ? '1' : '0');
    if (!v) await SettingsService().putString('auth_web', '0');
    records.cloud = v;
    await records.load();
    for (final j in before) {
      if (!records.items.containsKey(j['id'])) await records.put(j);
    }
    if (v) unawaited(records.sync());
    notifyListeners();
  }
  int get now => DateTime.now().millisecondsSinceEpoch ~/ 1000 + clockFix;

  Future<void> start() async {
    records.cloud = keepInCloud;
    await records.load();
    unawaited(records.sync());
    unawaited(_fixClock());
    unawaited(_shareForAutofill());
  }

  void _changed() {
    notifyListeners();
    unawaited(_shareForAutofill());
  }

  /// Logging in to Cloud brings this phone's codes along; logging out keeps
  /// them here (codes are never lost by logging out).
  Future<void> _cloudChanged() async {
    final now = CloudStore.instance.loggedIn;
    if (now == _wasLoggedIn) return;
    _wasLoggedIn = now;
    if (!keepInCloud) return; // this phone only: Cloud logging in or out changes nothing
    final before = [for (final j in records.items.values) Map<String, dynamic>.from(j)];
    await records.load();
    for (final j in before) {
      if (!records.items.containsKey(j['id'])) await records.put(j);
    }
    if (now) unawaited(records.sync());
  }

  Future<void> _fixClock() async {
    try {
      final t0 = DateTime.now().millisecondsSinceEpoch;
      final r = await http.get(Uri.parse('${CloudStore.baseUrl()}/health')).timeout(const Duration(seconds: 8));
      final t1 = DateTime.now().millisecondsSinceEpoch;
      final server = (jsonDecode(r.body)['ts'] as num).toInt();
      final off = ((server - (t0 + t1) / 2) / 1000).round();
      // Only a real difference (a phone a few seconds off is fine as it is).
      clockFix = off.abs() >= 5 ? off : 0;
      notifyListeners();
    } catch (_) {}
  }

  static String newId() => CloudRecords.newId();

  /// Adds accounts, skipping ones already here (same secret and name).
  Future<int> add(Iterable<OtpAccount> list) async {
    final have = {for (final a in accounts) '${base32Encode(a.secret)}|${a.label.toLowerCase()}'};
    var n = 0;
    var order = accounts.isEmpty ? 0 : accounts.map((a) => a.order).reduce(max) + 1;
    for (final a in list) {
      if (!have.add('${base32Encode(a.secret)}|${a.label.toLowerCase()}')) continue;
      await records.put(a.copy(order: order++).toJson());
      n++;
    }
    return n;
  }

  Future<void> update(OtpAccount a) => records.put(a.toJson());
  Future<void> remove(String id) => records.remove(id);

  Future<void> reorder(List<OtpAccount> list) async {
    for (var i = 0; i < list.length; i++) {
      // The latest copy (a code may have moved on since), with its new place.
      final now = records.items[list[i].id];
      final cur = now == null ? list[i] : (OtpAccount.fromJson(now) ?? list[i]);
      if (cur.order != i) await records.put(cur.copy(order: i).toJson());
    }
  }

  /// HOTP: the next code.
  Future<void> nextHotp(OtpAccount a) => records.put(a.copy(counter: a.counter + 1).toJson());

  // ── Backup file (without Cloud) ──────────────────────────────────────────

  static const _rounds = 310000;

  /// A file only [password] opens: {v, salt, n, ct}.
  Future<Uint8List> backup(String password) async {
    final salt = _random(16);
    final key = await _passwordKey(password, salt, _rounds);
    final plain = utf8.encode(jsonEncode([for (final a in accounts) a.toJson()]));
    final box = await AesGcm.with256bits().encrypt(plain, secretKey: SecretKey(key));
    return Uint8List.fromList(utf8.encode(jsonEncode({
      'peerx': 'authenticator', 'v': 1, 'salt': base64Encode(salt), 'n': _rounds,
      'ct': base64Encode([...box.nonce, ...box.cipherText, ...box.mac.bytes]),
    })));
  }

  /// Reads a backup file. Null if the password is wrong or it isn't one.
  Future<List<OtpAccount>?> readBackup(Uint8List file, String password) async {
    try {
      final j = jsonDecode(utf8.decode(file)) as Map<String, dynamic>;
      if (j['peerx'] != 'authenticator') return null;
      final key = await _passwordKey(password, base64Decode(j['salt'] as String), (j['n'] as num).toInt().clamp(10000, 5000000));
      final ct = base64Decode(j['ct'] as String);
      final plain = await AesGcm.with256bits().decrypt(SecretBox(ct.sublist(12, ct.length - 16), nonce: ct.sublist(0, 12), mac: Mac(ct.sublist(ct.length - 16))), secretKey: SecretKey(key));
      return [for (final x in jsonDecode(utf8.decode(plain)) as List) OtpAccount.fromJson(Map<String, dynamic>.from(x as Map))]
          .whereType<OtpAccount>()
          .map((a) => OtpAccount(id: newId(), issuer: a.issuer, label: a.label, secret: a.secret, algo: a.algo, digits: a.digits, period: a.period, hotp: a.hotp, counter: a.counter))
          .toList();
    } catch (_) {
      return null;
    }
  }

  static Future<List<int>> _passwordKey(String password, List<int> salt, int rounds) async {
    final k = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: rounds, bits: 256).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
    return k.extractBytes();
  }

  static Uint8List _random(int n) {
    final r = Random.secure();
    return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
  }

  // ── Moving to a new phone ────────────────────────────────────────────────
  //
  // The new phone shows `pxmove:1:<id>:<its one-time key>`; the old phone
  // seals the codes to that key and hands them to the Pi, which keeps them
  // until the new phone picks them up (once) or 10 minutes pass.

  /// New phone: a code to show, and a wait for the codes.
  Future<({String code, Future<List<OtpAccount>?> codes})> receive() async {
    final pair = await X25519().newKeyPair();
    final pub = (await pair.extractPublicKey()).bytes;
    final r = await http.post(Uri.parse('${CloudStore.baseUrl()}/drop/start'), headers: {'content-type': 'application/json'}, body: jsonEncode({'pub': base64Url.encode(pub).replaceAll('=', '')}));
    final id = (jsonDecode(r.body) as Map)['id'] as String;
    Future<List<OtpAccount>?> wait() async {
      final until = DateTime.now().add(const Duration(minutes: 10));
      while (DateTime.now().isBefore(until)) {
        try {
          final w = await http.get(Uri.parse('${CloudStore.baseUrl()}/drop/wait/$id')).timeout(const Duration(seconds: 40));
          if (w.statusCode == 410) return null;
          final j = jsonDecode(w.body) as Map;
          if (j['box'] is String) {
            final seed = await pair.extractPrivateKeyBytes();
            final plain = await MailCrypto.open(MailKeys.forNotify(seed, pair, pub), base64Decode(j['box'] as String));
            return [for (final x in jsonDecode(utf8.decode(plain)) as List) OtpAccount.fromJson(Map<String, dynamic>.from(x as Map))].whereType<OtpAccount>().toList();
          }
        } catch (_) {
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }
      return null;
    }

    return (code: 'pxmove:1:$id:${base64Url.encode(pub).replaceAll('=', '')}', codes: wait());
  }

  /// Old phone: sends every code to the new phone's [code]. Returns an error.
  Future<String?> send(String code) async {
    final p = code.trim().split(':');
    if (p.length != 4 || p[0] != 'pxmove' || p[1] != '1') return "That isn't a PeerX move code";
    try {
      final pub = base64Url.decode(base64Url.normalize(p[3]));
      if (pub.length != 32) return "That isn't a PeerX move code";
      final box = await MailCrypto.seal(pub, utf8.encode(jsonEncode([for (final a in accounts) a.toJson()])));
      final r = await http.post(Uri.parse('${CloudStore.baseUrl()}/drop/put'), headers: {'content-type': 'application/json'}, body: jsonEncode({'id': p[2], 'box': base64Encode(box)}));
      if (r.statusCode != 200) return (jsonDecode(r.body) as Map)['error'] as String? ?? 'That code ran out';
      return null;
    } catch (_) {
      return "Can't reach PeerX";
    }
  }

  // ── AutoFill (iPhone) ────────────────────────────────────────────────────

  static const _shared = FlutterSecureStorage(
    aOptions: pxAndroidSecure,
    iOptions: IOSOptions(groupId: 'F8WG3W8WKS.com.mistyozai.peerx.shared', accountName: 'peerx_shared', accessibility: KeychainAccessibility.first_unlock),
  );

  /// The AutoFill extension reads the codes from the keychain only PeerX's own
  /// parts can open.
  Future<void> _shareForAutofill() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      await _shared.write(key: 'auth_codes', value: jsonEncode([for (final a in accounts) a.toJson()]));
    } catch (_) {}
  }
}
