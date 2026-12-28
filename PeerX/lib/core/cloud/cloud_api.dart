import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'cloud_keys.dart';

/// Something the server said no to, in words to show.
class CloudError implements Exception {
  final String message;
  final int status;
  const CloudError(this.message, [this.status = 0]);
  @override
  String toString() => message;
}

/// Talks to PeerX Cloud on the PeerX server (see PeerX-relay/src/cloud.ts).
/// Logs in again by itself when its pass runs out.
class CloudApi {
  CloudApi(this.base, {http.Client? client}) : _http = client ?? http.Client();

  /// e.g. https://peerx-relay.example.ts.net
  final String base;
  final http.Client _http;
  CloudKeys? keys;
  String? _token;

  static String httpsOf(String relayUrl) => relayUrl.replaceFirst(RegExp(r'^wss://'), 'https://').replaceFirst(RegExp(r'^ws://'), 'http://').replaceAll(RegExp(r'/+$'), '');

  Uri _u(String path) => Uri.parse('$base$path');

  Map<String, dynamic> _decode(http.Response r) {
    Map<String, dynamic> j;
    try {
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      j = d is Map<String, dynamic> ? d : {};
    } catch (_) {
      j = {};
    }
    if (r.statusCode >= 200 && r.statusCode < 300) return j;
    throw CloudError((j['error'] as String?) ?? _plain(r.statusCode), r.statusCode);
  }

  static String _plain(int status) => switch (status) {
        503 => 'PeerX Cloud is offline right now',
        404 => 'Not found',
        429 => 'Slow down a little',
        _ => 'The server had a problem',
      };

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body, {bool auth = false}) async {
    final r = await _http
        .post(_u(path), headers: {'content-type': 'application/json', if (auth && _token != null) 'authorization': 'Bearer $_token'}, body: jsonEncode(body))
        .timeout(const Duration(seconds: 30));
    return _decode(r);
  }

  Future<Map<String, dynamic>> _get(String path, {bool auth = false}) async {
    final r = await _http
        .get(_u(path), headers: {if (auth && _token != null) 'authorization': 'Bearer $_token'})
        .timeout(const Duration(seconds: 30));
    return _decode(r);
  }

  /// Runs [fn] signed in, logging in first or again if needed.
  Future<T> _authed<T>(Future<T> Function() fn) async {
    if (_token == null) await login();
    try {
      return await fn();
    } on CloudError catch (e) {
      if (e.status != 401) rethrow;
      await login();
      return fn();
    }
  }

  void forget() {
    keys = null;
    _token = null;
  }

  // ── Before an account ──────────────────────────────────────────────────

  /// Whether the server still lets a first account (the admin) in without a code.
  Future<bool> setupOpen() async => (await _get('/cloud/setup'))['open'] == true;

  /// Whether an invite code works, and how much storage it gives.
  Future<({bool ok, int quota})> checkInvite(String code) async {
    final j = await _post('/cloud/invite/check', {'code': code});
    return (ok: j['ok'] == true, quota: (j['quota'] as num?)?.toInt() ?? 0);
  }

  static String normCode(String code) =>
      code.toUpperCase().replaceAll(RegExp(r'[^0-9A-Z]'), '').replaceAll('O', '0').replaceAll(RegExp(r'[IL]'), '1');

  Future<Map<String, dynamic>> register(CloudKeys k, String code) async {
    final at = DateTime.now().millisecondsSinceEpoch;
    final c = normCode(code);
    final j = await _post('/cloud/register', {
      'pub': k.publicKey,
      'code': c,
      'at': at,
      'sig': await k.sign('peerx-cloud-register|${k.publicKey}|$c|$at'),
    });
    keys = k;
    _token = j['token'] as String?;
    return j;
  }

  Future<Map<String, dynamic>> login([CloudKeys? k]) async {
    final key = k ?? keys;
    if (key == null) throw const CloudError('Log in first', 401);
    final ch = await _post('/cloud/challenge', {'id': key.id});
    final nonce = ch['nonce'] as String? ?? '';
    final j = await _post('/cloud/login', {'id': key.id, 'nonce': nonce, 'sig': await key.sign('peerx-cloud-login|${key.id}|$nonce')});
    keys = key;
    _token = j['token'] as String?;
    return j;
  }

  // ── Signed in ──────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> me() => _authed(() => _get('/cloud/me', auth: true));
  Future<Map<String, dynamic>> files() => _authed(() => _get('/cloud/files', auth: true));

  Future<String> newFile({required int size, required int chunks, required String meta}) =>
      _authed(() async => (await _post('/cloud/files', {'size': size, 'chunks': chunks, 'meta': meta}, auth: true))['id'] as String);

  Future<void> putPiece(String id, int index, Uint8List bytes) => _authed(() async {
        final r = await _http
            .put(_u('/cloud/files/$id/c/$index'), headers: {'content-type': 'application/octet-stream', 'authorization': 'Bearer $_token'}, body: bytes)
            .timeout(const Duration(minutes: 3));
        _decode(r);
      });

  Future<Uint8List> getPiece(String id, int index) => _authed(() async {
        final r = await _http.get(_u('/cloud/files/$id/c/$index'), headers: {'authorization': 'Bearer $_token'}).timeout(const Duration(minutes: 3));
        if (r.statusCode != 200) _decode(r);
        return r.bodyBytes;
      });

  Future<void> finish(String id) => _authed(() => _post('/cloud/files/$id/done', {}, auth: true));
  Future<void> setMeta(String id, String meta) => _authed(() => _post('/cloud/files/$id/meta', {'meta': meta}, auth: true));
  Future<void> delete(String id) => _authed(() => _post('/cloud/files/$id/delete', {}, auth: true));
  Future<void> deleteAccount() => _authed(() => _post('/cloud/account/delete', {}, auth: true));

  Future<String> newLink({required String file, required int expires, required int max, required String lmeta}) =>
      _authed(() async => (await _post('/cloud/links', {'file': file, 'expires': expires, 'max': max, 'lmeta': lmeta}, auth: true))['id'] as String);
  Future<List<Map<String, dynamic>>> links() =>
      _authed(() async => [for (final l in ((await _get('/cloud/links', auth: true))['links'] as List? ?? [])) Map<String, dynamic>.from(l as Map)]);
  Future<void> deleteLink(String id) => _authed(() => _post('/cloud/links/$id/delete', {}, auth: true));

  // ── Shared folders ─────────────────────────────────────────────────────
  //
  // [member] is "id.secret" for someone in the folder without an account;
  // null means the signed-in owner.

  Future<http.Response> _send(String method, String path, {Map<String, dynamic>? body, Uint8List? bytes, String? member, Duration timeout = const Duration(seconds: 30), Map<String, String>? headers}) {
    final req = http.Request(method, _u(path));
    if (headers != null) req.headers.addAll(headers);
    if (member != null) {
      req.headers['authorization'] = 'Member $member';
    } else if (_token != null) {
      req.headers['authorization'] = 'Bearer $_token';
    }
    if (bytes != null) {
      req.headers['content-type'] = 'application/octet-stream';
      req.bodyBytes = bytes;
    } else if (body != null) {
      req.headers['content-type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    return _http.send(req).then(http.Response.fromStream).timeout(timeout);
  }

  Future<T> _as<T>(String? member, Future<T> Function() fn) => member != null ? fn() : _authed(fn);

  Future<Map<String, dynamic>> shareJson(String method, String path, {Map<String, dynamic>? body, String? member}) =>
      _as(member, () async => _decode(await _send(method, path, body: body ?? (method == 'POST' ? {} : null), member: member)));

  Future<void> sharePut(String path, Uint8List bytes, {String? member}) =>
      _as(member, () async => _decode(await _send('PUT', path, bytes: bytes, member: member, timeout: const Duration(minutes: 3))));

  Future<Uint8List> shareGet(String path, {String? member}) => _as(member, () async {
        final r = await _send('GET', path, member: member, timeout: const Duration(minutes: 3));
        if (r.statusCode != 200) _decode(r);
        return r.bodyBytes;
      });

  Future<Map<String, dynamic>> join(String invite) => _post('/pub/f/join', {'invite': invite});

  // ── PeerX Mail (same sign-in as Cloud) ─────────────────────────────────

  /// A JSON call to PeerX Mail, signed in.
  Future<Map<String, dynamic>> mailJson(String method, String path, [Map<String, dynamic>? body]) => _authed(() async {
        final r = await _send(method, path, body: body ?? (method == 'POST' ? {} : null), timeout: const Duration(seconds: 40));
        return _decode(r);
      });

  /// JSON, signed in, with extra headers.
  Future<Map<String, dynamic>> mailJsonHeaders(String method, String path, Map<String, String> headers) => _authed(() async => _decode(await _send(method, path, headers: headers)));

  /// Bytes to or from PeerX Mail, signed in.
  Future<Uint8List> mailBytes(String method, String path, [Uint8List? bytes]) => _authed(() async {
        final r = await _send(method, path, bytes: bytes, timeout: const Duration(minutes: 5));
        if (r.statusCode != 200) _decode(r);
        return r.bodyBytes;
      });

  // ── Short links ────────────────────────────────────────────────────────

  Future<void> newShort(String tag, String ct, int expires, bool pw) =>
      _authed(() => _post('/cloud/short', {'tag': tag, 'ct': ct, 'expires': expires, 'pw': pw}, auth: true));
  Future<List<Map<String, dynamic>>> shorts() =>
      _authed(() async => [for (final l in ((await _get('/cloud/short', auth: true))['shorts'] as List? ?? [])) Map<String, dynamic>.from(l as Map)]);
  Future<void> deleteShort(String tag) => _authed(() => _post('/cloud/short/$tag/delete', {}, auth: true));

  // ── Admin ──────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> overview() => _authed(() => _get('/cloud/admin', auth: true));
  Future<Map<String, dynamic>> makeInvite(int quota) => _authed(() => _post('/cloud/admin/invite', {'quota': quota}, auth: true));
  Future<void> cancelInvite(String code) => _authed(() => _post('/cloud/admin/invite/cancel', {'code': code}, auth: true));
  Future<void> setQuota(String id, int quota) => _authed(() => _post('/cloud/admin/quota', {'id': id, 'quota': quota}, auth: true));
  Future<void> adminDelete(String id) => _authed(() => _post('/cloud/admin/delete', {'id': id}, auth: true));
  Future<void> setLinksOff(String id, bool off) => _authed(() => _post('/cloud/admin/links', {'id': id, 'off': off}, auth: true));
  Future<void> setSharesOff(String id, bool off) => _authed(() => _post('/cloud/admin/shares', {'id': id, 'off': off}, auth: true));
  Future<void> setServerText(String notice, String desc) => _authed(() => _post('/cloud/admin/text', {'notice': notice, 'desc': desc}, auth: true));
  Future<int> broadcast(String text) => _authed(() async => ((await _post('/cloud/admin/broadcast', {'text': text}, auth: true))['sent'] as num?)?.toInt() ?? 0);
  /// Asks every Android phone to download the newest app now. How many were asked.
  Future<int> pushUpdate() => _authed(() async => ((await _post('/cloud/admin/pushupdate', {}, auth: true))['sent'] as num?)?.toInt() ?? 0);
  Future<void> setChatLinksOff(bool off) => _authed(() => _post('/cloud/admin/chatlinks', {'off': off}, auth: true));
}
