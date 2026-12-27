import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/io.dart';
import '../core/crypto/crypto_service.dart';
import 'package:peerx/core/worker/bg.dart';

// PeerZ's own line to the server. It has its own ID and keys, apart from
// PeerX, so someone who finds me on PeerZ learns nothing about my PeerX. No
// Flutter plugins here, so it can be tested against a real server.

/// The PeerZ identity of this person.
class PzKeys {
  final String id, publicKey, privateKey;
  final SimpleKeyPair pair;
  const PzKeys(this.id, this.publicKey, this.privateKey, this.pair);

  static Future<PzKeys> generate() async {
    final crypto = CryptoService();
    final pair = await crypto.generateKeyPair();
    final r = math.Random.secure();
    final id = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    return PzKeys(id, await crypto.exportPublicKey(pair), await crypto.exportPrivateKey(pair), pair);
  }

  String toJson() => jsonEncode({'id': id, 'pub': publicKey, 'priv': privateKey});

  static Future<PzKeys?> fromJson(String s) async {
    try {
      final j = jsonDecode(s) as Map<String, dynamic>;
      final crypto = CryptoService();
      final pair = await crypto.importKeyPair(j['priv'] as String);
      final id = j['id'] as String;
      final pub = j['pub'] as String;
      if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id) || await crypto.exportPublicKey(pair) != pub) return null;
      return PzKeys(id, pub, j['priv'] as String, pair);
    } catch (_) {
      return null;
    }
  }
}

// ── Locking things up ────────────────────────────────────────────────────────

Uint8List pzRandom(int n) {
  final r = math.Random.secure();
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

/// nonce | ciphertext | mac, with AES-256-GCM.
Future<Uint8List> pzSeal(List<int> data, List<int> key) async {
  final aes = AesGcm.with256bits();
  final box = await aes.encrypt(data, secretKey: SecretKey(key), nonce: aes.newNonce());
  return (BytesBuilder(copy: false)
        ..add(box.nonce)
        ..add(box.cipherText)
        ..add(box.mac.bytes))
      .takeBytes();
}

Future<Uint8List> pzOpen(List<int> sealed, List<int> key) async {
  if (sealed.length < 28) throw const FormatException('Too short');
  final box = SecretBox(sealed.sublist(12, sealed.length - 16), nonce: sealed.sublist(0, 12), mac: Mac(sealed.sublist(sealed.length - 16)));
  return Uint8List.fromList(await AesGcm.with256bits().decrypt(box, secretKey: SecretKey(key)));
}

Future<String> pzSealJson(Object json, List<int> key) async => base64Encode(await pzSeal(utf8.encode(jsonEncode(json)), key));

Future<Map<String, dynamic>?> pzOpenJson(String sealed, List<int> key) async {
  try {
    return jsonDecode(utf8.decode(await pzOpen(base64Decode(sealed), key))) as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
}

/// A file locked with a key of its own, in the background so nothing stutters.
Future<void> pzSealFile(String from, String to, List<int> key) => bg(() async => File(to).writeAsBytes(await pzSeal(await File(from).readAsBytes(), key), flush: true)).then((_) {});

Future<void> pzOpenFile(String from, String to, List<int> key) => bg(() async => File(to).writeAsBytes(await pzOpen(await File(from).readAsBytes(), key), flush: true)).then((_) {});

// ── Talking to the server ────────────────────────────────────────────────────

class PzApiError implements Exception {
  final int status;
  final String message;
  const PzApiError(this.status, this.message);
  @override
  String toString() => message;
}

/// A note that arrived from another phone, already unlocked.
class PzNote {
  final String from;
  final Map<String, dynamic> data;
  const PzNote(this.from, this.data);
}

/// What the server calls a note from another phone, before the JSON.
const pzNoteHead = '\u0001peerx:pz:';

class PzClient {
  final PzKeys keys;
  String url; // wss://...
  String? pushToken, platform;
  PzClient({required this.url, required this.keys, this.pushToken, this.platform});

  final _crypto = CryptoService();
  final _uuid = const Uuid();
  IOWebSocketChannel? _ws;
  StreamSubscription<dynamic>? _sub;
  Timer? _ping, _retry;
  int _delay = 1, _gen = 0;
  bool _wanted = false;
  DateTime _lastRx = DateTime.now();

  bool connected = false;
  String? _token;

  /// False when the server is one without PeerZ (or an old one).
  bool serverHasPz = true;

  /// Set by the owner: who sent this, what it says.
  Future<void> Function(PzNote note)? onNote;

  /// Set by the owner: connected and signed in.
  void Function()? onReady;
  void Function()? onDown;

  final _publicKeys = <String, String>{};
  void learnKey(String id, String key) {
    if (key.isNotEmpty) _publicKeys[id] = key;
  }

  String? keyOf(String id) => _publicKeys[id];

  // ── Socket ────────────────────────────────────────────────────────────────

  void connect() {
    _wanted = true;
    if (_ws != null) return;
    _open();
  }

  void close() {
    _wanted = false;
    _retry?.cancel();
    _teardown();
  }

  /// Back from the background: the old socket may be dead though it looks fine.
  void reconnect() {
    if (!_wanted) return;
    _retry?.cancel();
    _delay = 1;
    _teardown();
    _open();
  }

  void _teardown() {
    _gen++;
    _ping?.cancel();
    final wasUp = connected;
    connected = false;
    _sub?.cancel();
    _sub = null;
    final ws = _ws;
    _ws = null;
    if (ws != null) ws.sink.close().catchError((_) {});
    for (final c in _waiting.values) {
      if (!c.isCompleted) c.complete(false);
    }
    _waiting.clear();
    if (wasUp) onDown?.call();
  }

  void _lost() {
    _teardown();
    if (!_wanted) return;
    _retry?.cancel();
    _retry = Timer(Duration(seconds: _delay), _open);
    _delay = math.min(_delay * 2, 15);
  }

  void _open() {
    if (!_wanted || _ws != null) return;
    final gen = ++_gen;
    final hs = _uuid.v4();
    try {
      final ws = IOWebSocketChannel.connect(Uri.parse(url), connectTimeout: const Duration(seconds: 10));
      _ws = ws;
      _lastRx = DateTime.now();
      ws.ready.catchError((_) {
        if (gen == _gen) _lost();
      });
      _sub = ws.stream.listen((raw) {
        if (gen != _gen) return;
        _lastRx = DateTime.now();
        _queue = _queue.then((_) => _onFrame(raw, hs, gen)).catchError((_) {});
      }, onError: (_) {
        if (gen == _gen) _lost();
      }, onDone: () {
        if (gen == _gen) _lost();
      });
      _ping?.cancel();
      _ping = Timer.periodic(const Duration(seconds: 15), (_) {
        if (DateTime.now().difference(_lastRx) > const Duration(seconds: 45)) {
          _lost();
          return;
        }
        _send({'type': 'ping', 'from': keys.id, 'messageId': _uuid.v4(), 'sentAt': _now});
      });
    } catch (_) {
      _lost();
    }
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  // Frames are handled one after another, so notes stay in the order sent.
  Future<void> _queue = Future.value();

  void _send(Map<String, dynamic> m) {
    try {
      _ws?.sink.add(jsonEncode(m));
    } catch (_) {}
  }

  final _waiting = <String, Completer<bool>>{};

  Future<void> _onFrame(dynamic raw, String hs, int gen) async {
    final m = jsonDecode(raw as String) as Map<String, dynamic>;
    switch (m['type']) {
      case 'challenge':
        final proof = await _crypto.signChallenge(ourKeyPair: keys.pair, serverKeyB64: m['serverKey'] as String, nonce: m['nonce'] as String, deviceId: keys.id);
        if (gen != _gen) return;
        _send({
          'type': 'handshake', 'from': keys.id, 'messageId': hs, 'sentAt': _now,
          'publicKey': keys.publicKey, 'proof': proof, 'payload': '[]',
          if (pushToken != null) 'pushToken': pushToken,
          if (platform != null) 'platform': platform,
        });
      case 'ack':
        final id = m['messageId'] as String?;
        if (id == hs) {
          _token = m['pzToken'] as String?;
          serverHasPz = _token != null;
          connected = true;
          _delay = 1;
          onReady?.call();
        } else if (id != null) {
          final c = _waiting.remove(id);
          if (c != null && !c.isCompleted) c.complete(true);
        }
      case 'error':
        final id = m['messageId'] as String?;
        final c = id == null ? null : _waiting.remove(id);
        if (c != null && !c.isCompleted) c.complete(false);
      case 'key_sync':
        learnKey('${m['peerId']}', '${m['publicKey'] ?? ''}');
      case 'message':
        await _onMessage(m);
    }
  }

  Future<void> _onMessage(Map<String, dynamic> m) async {
    final from = m['from'] as String?, id = m['messageId'] as String?, payload = m['payload'] as String?;
    if (from == null || id == null || payload == null) return;
    var key = _publicKeys[from];
    if (key == null) {
      // Someone new: ask the server who they are.
      try {
        final r = await get('/pz/user', {'id': from});
        key = (r['person'] as Map?)?['key'] as String?;
        if (key != null) learnKey(from, key);
      } catch (_) {}
    }
    if (key != null && key.isNotEmpty) {
      try {
        final text = await _crypto.decrypt(payload, await _crypto.deriveSharedSecret(keys.pair, key));
        if (text.startsWith(pzNoteHead)) {
          final data = jsonDecode(text.substring(pzNoteHead.length)) as Map<String, dynamic>;
          await onNote?.call(PzNote(from, data));
        }
      } catch (_) {}
    }
    // Received (or unreadable for good): the server can let go of it.
    _send({'type': 'receipt', 'from': keys.id, 'messageId': _uuid.v4(), 'sentAt': _now, 'payload': id});
  }

  /// Sends a note. [quiet] notes never make a notification; [live] ones are
  /// thrown away if the other phone isn't connected right now.
  Future<bool> send(String to, Map<String, dynamic> data, {bool quiet = true, bool live = false, String? toKey}) async {
    final key = toKey != null && toKey.isNotEmpty ? toKey : _publicKeys[to];
    if (key == null || !connected) return false;
    try {
      final payload = await _crypto.encrypt('$pzNoteHead${jsonEncode(data)}', await _crypto.deriveSharedSecret(keys.pair, key));
      final id = _uuid.v4();
      final done = live ? null : Completer<bool>();
      if (done != null) _waiting[id] = done;
      _send({'type': 'message', 'from': keys.id, 'to': to, 'messageId': id, 'sentAt': _now, 'payload': payload, if (quiet) 'quiet': true, if (live) 'live': true});
      if (done == null) return true;
      return await done.future.timeout(const Duration(seconds: 15), onTimeout: () {
        _waiting.remove(id);
        return false;
      });
    } catch (_) {
      return false;
    }
  }

  // ── Requests ──────────────────────────────────────────────────────────────

  String get _base => url.replaceFirst(RegExp('^ws'), 'http').replaceFirst(RegExp(r'/+$'), '');

  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 10);

  Future<Map<String, dynamic>> _request(String method, String path, {Map<String, String>? query, Object? body}) async {
    if (_token == null) throw PzApiError(503, serverHasPz ? 'Not connected yet' : 'This server doesn\'t have PeerZ');
    var uri = Uri.parse('$_base$path');
    if (query != null) uri = uri.replace(queryParameters: query);
    try {
      final req = await _http.openUrl(method, uri);
      req.headers.set('authorization', 'Bearer $_token');
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        req.headers.contentType = ContentType.json;
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 30));
      Map<String, dynamic> j = const {};
      try {
        j = jsonDecode(text) as Map<String, dynamic>;
      } catch (_) {}
      if (res.statusCode == 401) {
        _token = null;
        reconnect(); // the server restarted: get a new token
      }
      if (res.statusCode != 200) throw PzApiError(res.statusCode, '${j['error'] ?? 'The server said no (${res.statusCode})'}');
      return j;
    } on PzApiError {
      rethrow;
    } catch (_) {
      throw const PzApiError(0, 'Can\'t reach the server');
    }
  }

  Future<Map<String, dynamic>> get(String path, [Map<String, String>? query]) => _request('GET', path, query: query);
  Future<Map<String, dynamic>> post(String path, Object body) => _request('POST', path, body: body);

  /// Uploads an already locked file. [to] names who may fetch it (chat files);
  /// without it, it belongs to a post or story and followers may.
  Future<String> upload(File file, {List<String>? to, int days = 7, void Function(double)? onProgress}) async {
    if (_token == null) throw const PzApiError(503, 'Not connected yet');
    var uri = Uri.parse('$_base/pz/blob');
    if (to != null) uri = uri.replace(queryParameters: {'to': to.join(','), 'days': '$days'});
    final total = await file.length();
    try {
      final req = await _http.postUrl(uri);
      req.headers.set('authorization', 'Bearer $_token');
      req.headers.contentType = ContentType.binary;
      req.contentLength = total;
      var sent = 0;
      await req.addStream(file.openRead().map((chunk) {
        sent += chunk.length;
        onProgress?.call(total == 0 ? 1 : sent / total);
        return chunk;
      }));
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      final j = jsonDecode(text) as Map<String, dynamic>;
      if (res.statusCode != 200) throw PzApiError(res.statusCode, '${j['error'] ?? 'Upload failed'}');
      return j['id'] as String;
    } on PzApiError {
      rethrow;
    } catch (_) {
      throw const PzApiError(0, 'The upload didn\'t get through. Try again');
    }
  }

  /// Fetches a file. A half-finished one (from a dropped connection) carries on
  /// where it stopped, so a slow link never starts over.
  Future<void> download(String id, File out, {void Function(double)? onProgress}) async {
    if (_token == null) throw const PzApiError(503, 'Not connected yet');
    final part = File('${out.path}.part');
    var have = await part.exists() ? await part.length() : 0;
    try {
      final req = await _http.getUrl(Uri.parse('$_base/pz/blob/$id'));
      req.headers.set('authorization', 'Bearer $_token');
      if (have > 0) req.headers.set('range', 'bytes=$have-');
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode == 416) {
        await res.drain<void>();
        await part.delete();
        return await download(id, out, onProgress: onProgress);
      }
      if (res.statusCode != 200 && res.statusCode != 206) {
        await res.drain<void>();
        throw PzApiError(res.statusCode, 'That file is gone');
      }
      if (res.statusCode == 200) have = 0; // a server that sends it whole
      final total = have + (res.contentLength > 0 ? res.contentLength : 0);
      final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      var got = have;
      try {
        await for (final chunk in res.timeout(const Duration(seconds: 60))) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) onProgress?.call(got / total);
        }
      } finally {
        await sink.close(); // what arrived is kept for next time
      }
      if (total > 0 && got < total) throw const PzApiError(0, 'Cut off');
      await part.rename(out.path);
    } on PzApiError {
      rethrow;
    } catch (_) {
      throw const PzApiError(0, 'Can\'t reach the server');
    }
  }
}
