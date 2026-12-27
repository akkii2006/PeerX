import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../crypto/local_crypt.dart';
import '../relay/relay_service.dart';
import '../server/server_registry.dart';
import '../settings/settings_service.dart';

/// Chat links: anyone with the link can chat with me from a browser
/// (chat.peerx.win/c/<id>#k=<key>) until it ends.
///
/// Every message is sealed here with the link's key, which stays after "#"
/// and never reaches the server (AES-256-GCM, nonce|ct|tag, base64). The
/// server only passes sealed messages along and holds them in memory while
/// this phone is away. It never learns my PeerX ID: this phone talks to it on
/// a separate, anonymous connection. Pushes go to a random topic per link.
///
/// Sealed messages (must match PeerX-relay/src/chatWeb.ts):
///   {k:"hey", name}                     the browser says hello
///   {k:"hi", name, temp, pic?}          my answer (pic only for a temp ID)
///   {k:"text", id, text, at}
///   {k:"file", id, n, m, s, i, of, b}   piece i of "of", b = base64 bytes
///   {k:"end"}
const chatWebBase = 'https://chat.peerx.win';
const _piece = 192 * 1024;
const maxWebFile = 25 * 1024 * 1024;

String _b64u(List<int> b) => base64Url.encode(b).replaceAll('=', '');
Uint8List _rand(int n) {
  final r = Random.secure();
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

/// How long a link lasts. 0 = until I end it.
const chatLinkDurations = <int, String>{5: '5 min', 10: '10 min', 120: '2 hours', 720: '12 hours', 1440: '24 hours', 0: 'Forever'};

class ChatLink {
  final String id, secret, topic;
  final Uint8List key;
  final int at, expires; // expires 0 = forever
  /// Chatting as a temp ID (its own name) or as me (my name, never my picture).
  final bool temp;
  String name;
  /// A picture for a temp ID (shown in the browser), base64 JPEG.
  String? pic;
  ChatLink({required this.id, required this.secret, required this.topic, required this.key, required this.at, required this.expires, required this.temp, required this.name, this.pic});

  String get url => '$chatWebBase/c/$id#k=${_b64u(key)}';
  bool get forever => expires == 0;
  bool get live => forever || expires > DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {'i': id, 's': secret, 'p': topic, 'k': base64Encode(key), 'a': at, 'e': expires, 't': temp, 'n': name, if (pic != null) 'pic': pic};
  static ChatLink? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return ChatLink(
        id: j['i'] as String, secret: j['s'] as String, topic: j['p'] as String, key: base64Decode(j['k'] as String),
        at: (j['a'] as num).toInt(), expires: (j['e'] as num).toInt(), temp: j['t'] == true, name: j['n'] as String? ?? '', pic: j['pic'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

class WebMessage {
  final String id;
  final bool mine;
  final String text;
  final String? file, fileName, mime;
  final int at;
  const WebMessage({required this.id, required this.mine, this.text = '', this.file, this.fileName, this.mime, required this.at});
  Map<String, dynamic> toJson() => {'i': id, 'm': mine, 't': text, if (file != null) 'f': file, if (fileName != null) 'n': fileName, if (mime != null) 'y': mime, 'a': at};
  static WebMessage? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return WebMessage(id: j['i'] as String, mine: j['m'] == true, text: j['t'] as String? ?? '', file: j['f'] as String?, fileName: j['n'] as String?, mime: j['y'] as String?, at: (j['a'] as num).toInt());
    } catch (_) {
      return null;
    }
  }
}

/// One person chatting with me through one of my links.
class WebChat {
  final String link, visitor;
  String name;
  int unread;
  final List<WebMessage> messages;
  WebChat({required this.link, required this.visitor, this.name = 'Guest', this.unread = 0, List<WebMessage>? messages}) : messages = messages ?? [];
  String get key => '$link:$visitor';
  int get last => messages.isEmpty ? 0 : messages.last.at;
  Map<String, dynamic> toJson() => {'l': link, 'v': visitor, 'n': name, 'u': unread, 'm': [for (final m in messages) m.toJson()]};
  static WebChat? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return WebChat(
        link: j['l'] as String, visitor: j['v'] as String, name: j['n'] as String? ?? 'Guest', unread: (j['u'] as num?)?.toInt() ?? 0,
        messages: [for (final m in (j['m'] as List? ?? [])) WebMessage.fromJson(m)].whereType<WebMessage>().toList(),
      );
    } catch (_) {
      return null;
    }
  }
}

class ChatLinkService extends ChangeNotifier {
  ChatLinkService._();
  static final instance = ChatLinkService._();

  /// Shown when a message comes in while the app is open (set by the app).
  static void Function(WebChat chat, String text)? onIncoming;
  /// Replaced in tests.
  static Future<WebSocketChannel> Function(Uri url) connectTo = (u) async {
    final c = IOWebSocketChannel.connect(u, pingInterval: const Duration(seconds: 20), connectTimeout: const Duration(seconds: 10));
    await c.ready;
    return c;
  };
  static List<String> Function() relayUrls = () {
    final d = RelayService.defaultRelayUrl;
    return [d, ...ServerRegistry.instance.aliasesOf(d)];
  };
  static Future<Directory> Function() filesDir = () async => Directory('${(await getApplicationSupportDirectory()).path}/webchat');
  static Future<void> Function(String topic, bool on) topics = (t, on) async {
    try {
      on ? await FirebaseMessaging.instance.subscribeToTopic(t) : await FirebaseMessaging.instance.unsubscribeFromTopic(t);
    } catch (_) {}
  };

  final links = <ChatLink>[];
  final chats = <WebChat>[];
  /// The chat on screen now (no banner for it).
  String? openChat;
  bool _loaded = false;
  WebSocketChannel? _ws;
  StreamSubscription? _sub;
  Timer? _retry, _tick;
  int _tries = 0;
  bool _wanted = false;
  final _incoming = <String, Map<int, Uint8List>>{};

  bool get hasAny => links.isNotEmpty || chats.isNotEmpty;
  int get unread => chats.fold(0, (a, c) => a + c.unread);
  bool get connected => _ws != null;

  // ── Saving (encrypted on this phone) ───────────────────────────────────

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await LocalCrypt().decrypt(SettingsService().rawString('chat_links_v1'));
      final j = jsonDecode(raw ?? '{}') as Map;
      links
        ..clear()
        ..addAll([for (final x in (j['links'] as List? ?? [])) ChatLink.fromJson(x)].whereType<ChatLink>());
      chats
        ..clear()
        ..addAll([for (final x in (j['chats'] as List? ?? [])) WebChat.fromJson(x)].whereType<WebChat>());
    } catch (_) {}
    await _dropEnded();
    notifyListeners();
    _tick ??= Timer.periodic(const Duration(seconds: 30), (_) => unawaited(_dropEnded()));
  }

  Timer? _saveSoon;
  void _save() {
    _saveSoon?.cancel();
    _saveSoon = Timer(const Duration(milliseconds: 400), () async {
      final j = jsonEncode({'links': [for (final l in links) l.toJson()], 'chats': [for (final c in chats) c.toJson()]});
      await SettingsService().putString('chat_links_v1', await LocalCrypt().encrypt(j) ?? '');
    });
  }

  /// Ended links go, with their chats and files: nothing is kept.
  Future<void> _dropEnded() async {
    final ended = links.where((l) => !l.live).toList();
    if (ended.isEmpty) return;
    for (final l in ended) {
      await _forget(l);
    }
    notifyListeners();
  }

  Future<void> _forget(ChatLink l) async {
    links.removeWhere((x) => x.id == l.id);
    for (final c in chats.where((c) => c.link == l.id).toList()) {
      await _dropFiles(c);
      chats.remove(c);
    }
    unawaited(topics(l.topic, false));
    _save();
  }

  Future<void> _dropFiles(WebChat c) async {
    for (final m in c.messages) {
      if (m.file == null) continue;
      try {
        await File(m.file!).delete();
      } catch (_) {}
    }
  }

  ChatLink? linkOf(String id) => links.where((l) => l.id == id).firstOrNull;

  // ── Making and ending links ────────────────────────────────────────────

  /// A new link lasting [minutes] (0 = forever).
  Future<ChatLink> create({required int minutes, required bool temp, required String name, String? pic}) async {
    await load();
    final now = DateTime.now().millisecondsSinceEpoch;
    final l = ChatLink(
      id: _b64u(_rand(12)), secret: _b64u(_rand(24)), topic: 'cl_${_b64u(_rand(15))}', key: _rand(32), at: now,
      expires: minutes == 0 ? 0 : now + minutes * 60000, temp: temp, name: name.trim().isEmpty ? (temp ? 'Anonymous' : 'PeerX') : name.trim(), pic: temp ? pic : null,
    );
    await _connect();
    final ok = await _open(l);
    if (!ok) throw Exception("Couldn't make the link. Check your connection");
    links.insert(0, l);
    _save();
    unawaited(topics(l.topic, true));
    notifyListeners();
    return l;
  }

  Completer<bool>? _opening;
  Future<bool> _open(ChatLink l) async {
    final ws = _ws;
    if (ws == null) return false;
    _opening = Completer<bool>();
    ws.sink.add(jsonEncode({'t': 'open', 'id': l.id, 's': l.secret, 'expires': l.expires, 'topic': l.topic}));
    return _opening!.future.timeout(const Duration(seconds: 10), onTimeout: () => false);
  }

  Future<void> end(ChatLink l) async {
    try {
      final key = l.key;
      for (final c in chats.where((c) => c.link == l.id)) {
        _send(l.id, c.visitor, await _seal(key, {'k': 'end'}));
      }
      _ws?.sink.add(jsonEncode({'t': 'end', 'l': l.id}));
    } catch (_) {}
    await _forget(l);
    notifyListeners();
    if (links.isEmpty) _disconnect();
  }

  Future<void> deleteChat(WebChat c) async {
    await _dropFiles(c);
    chats.remove(c);
    _save();
    notifyListeners();
  }

  // ── The connection ─────────────────────────────────────────────────────

  /// The app came to the front (or a link was made): pick up messages.
  Future<void> resume() async {
    await load();
    _wanted = links.isNotEmpty;
    if (_wanted) await _connect();
  }

  /// The app went to the back: the server holds messages and pushes.
  void pause() {
    _wanted = false;
    _disconnect();
  }

  void _disconnect() {
    _retry?.cancel();
    _sub?.cancel();
    _sub = null;
    try {
      _ws?.sink.close();
    } catch (_) {}
    _ws = null;
  }

  Future<void>? _connecting;
  Future<void> _connect() => _connecting ??= _connectNow().whenComplete(() => _connecting = null);

  Future<void> _connectNow() async {
    if (_ws != null) return;
    for (final base in relayUrls()) {
      try {
        final u = Uri.parse('${base.replaceAll(RegExp(r'/+$'), '')}/pub/c/ws?role=owner');
        final ws = await connectTo(u);
        _ws = ws;
        _tries = 0;
        _sub = ws.stream.listen(_onFrame, onDone: _dropped, onError: (_) => _dropped(), cancelOnError: true);
        final live = links.where((l) => l.live).toList();
        if (live.isNotEmpty) ws.sink.add(jsonEncode({'t': 'sub', 'links': [for (final l in live) {'id': l.id, 's': l.secret}]}));
        return;
      } catch (_) {}
    }
    _later();
  }

  void _dropped() {
    _sub = null;
    _ws = null;
    _later();
  }

  void _later() {
    if (!_wanted && links.isEmpty) return;
    _retry?.cancel();
    _retry = Timer(Duration(seconds: min(30, 2 << min(_tries++, 4))), () {
      if (_wanted) unawaited(_connect());
    });
  }

  @visibleForTesting
  Future<void> debugFrame(String raw) => _onFrame(raw);

  Future<void> _onFrame(Object? data) async {
    Map m;
    try {
      m = jsonDecode(data as String) as Map;
    } catch (_) {
      return;
    }
    final t = m['t'];
    if (t == 'ok') {
      final o = _opening;
      if (o != null && !o.isCompleted) o.complete(true);
      return;
    }
    if (t == 'refused') {
      final o = _opening;
      if (o != null && !o.isCompleted) o.complete(false);
      return;
    }
    if (t == 'gone') {
      final l = linkOf(m['l'] as String? ?? '');
      if (l != null) {
        await _forget(l);
        notifyListeners();
      }
      return;
    }
    if (t != 'm') return;
    final l = linkOf(m['l'] as String? ?? '');
    final v = m['v'] as String? ?? '';
    if (l == null || !l.live || v.isEmpty) return;
    Map o;
    try {
      o = jsonDecode(utf8.decode(await _open1(l.key, base64Decode(m['d'] as String)))) as Map;
    } catch (_) {
      return;
    }
    await _handle(l, v, o, (m['at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch);
  }

  WebChat _chat(String link, String v) {
    final found = chats.where((c) => c.link == link && c.visitor == v).firstOrNull;
    if (found != null) return found;
    final c = WebChat(link: link, visitor: v);
    chats.insert(0, c);
    return c;
  }

  Future<void> _handle(ChatLink l, String v, Map o, int at) async {
    final k = o['k'];
    if (k == 'hey') {
      final c = _chat(l.id, v);
      final n = (o['name'] as String? ?? '').trim();
      if (n.isNotEmpty) c.name = n.length > 40 ? n.substring(0, 40) : n;
      try {
        _send(l.id, v, await _seal(l.key, {'k': 'hi', 'name': l.name, 'temp': l.temp, if (l.temp && l.pic != null) 'pic': l.pic}));
      } catch (_) {} // the connection dropped: they ask again on reconnecting
      _save();
      notifyListeners();
      return;
    }
    if (k == 'text') {
      final text = (o['text'] as String? ?? '');
      if (text.isEmpty) return;
      final c = _chat(l.id, v);
      final id = (o['id'] as String? ?? '$at');
      if (c.messages.any((x) => x.id == id && !x.mine)) return;
      c.messages.add(WebMessage(id: id, mine: false, text: text.length > 4000 ? text.substring(0, 4000) : text, at: at));
      _arrived(c, text);
      return;
    }
    if (k == 'file') {
      final id = o['id'] as String? ?? '';
      final i = (o['i'] as num?)?.toInt() ?? -1;
      final of = (o['of'] as num?)?.toInt() ?? 0;
      final size = (o['s'] as num?)?.toInt() ?? 0;
      if (id.isEmpty || of <= 0 || i < 0 || i >= of || size > maxWebFile || of > maxWebFile ~/ _piece + 1) return;
      final key = '${l.id}:$v:$id';
      final parts = _incoming.putIfAbsent(key, () => {});
      parts[i] = base64Decode(o['b'] as String? ?? '');
      if (parts.length < of) return;
      _incoming.remove(key);
      final b = BytesBuilder(copy: false);
      for (var n = 0; n < of; n++) {
        final p = parts[n];
        if (p == null) return;
        b.add(p);
      }
      final name = (o['n'] as String? ?? 'file').replaceAll(RegExp(r'[/\\:]'), '_');
      final dir = await filesDir();
      await dir.create(recursive: true);
      final f = File('${dir.path}/${DateTime.now().microsecondsSinceEpoch}_$name');
      await f.writeAsBytes(b.takeBytes(), flush: true);
      final c = _chat(l.id, v);
      c.messages.add(WebMessage(id: id, mine: false, file: f.path, fileName: name, mime: o['m'] as String?, at: at));
      _arrived(c, name);
    }
  }

  void _arrived(WebChat c, String text) {
    if (openChat != c.key) {
      c.unread++;
      onIncoming?.call(c, text);
    }
    _save();
    notifyListeners();
  }

  // ── Sending ────────────────────────────────────────────────────────────

  void _send(String link, String v, String sealed) {
    final ws = _ws;
    if (ws == null) throw Exception('Not connected');
    ws.sink.add(jsonEncode({'t': 'm', 'l': link, 'v': v, 'd': sealed}));
  }

  Future<void> sendText(WebChat c, String text) async {
    final l = linkOf(c.link);
    if (l == null || !l.live) throw Exception('This chat link has ended');
    if (_ws == null) await _connect();
    final id = _b64u(_rand(8));
    final at = DateTime.now().millisecondsSinceEpoch;
    _send(l.id, c.visitor, await _seal(l.key, {'k': 'text', 'id': id, 'text': text, 'at': at}));
    c.messages.add(WebMessage(id: id, mine: true, text: text, at: at));
    _save();
    notifyListeners();
  }

  Future<void> sendFile(WebChat c, String path, String name, String mime) async {
    final l = linkOf(c.link);
    if (l == null || !l.live) throw Exception('This chat link has ended');
    final bytes = await File(path).readAsBytes();
    if (bytes.length > maxWebFile) throw Exception('Up to 25 MB');
    if (_ws == null) await _connect();
    final id = _b64u(_rand(8));
    final of = max(1, (bytes.length + _piece - 1) ~/ _piece);
    for (var i = 0; i < of; i++) {
      final part = bytes.sublist(i * _piece, min(bytes.length, (i + 1) * _piece));
      _send(l.id, c.visitor, await _seal(l.key, {'k': 'file', 'id': id, 'n': name, 'm': mime, 's': bytes.length, 'i': i, 'of': of, 'b': base64Encode(part)}));
    }
    final dir = await filesDir();
    await dir.create(recursive: true);
    final copy = await File(path).copy('${dir.path}/${DateTime.now().microsecondsSinceEpoch}_${name.replaceAll(RegExp(r'[/\\:]'), '_')}');
    c.messages.add(WebMessage(id: id, mine: true, file: copy.path, fileName: name, mime: mime, at: DateTime.now().millisecondsSinceEpoch));
    _save();
    notifyListeners();
  }

  void markRead(WebChat c) {
    if (c.unread == 0) return;
    c.unread = 0;
    _save();
    notifyListeners();
  }

  // ── Sealing ────────────────────────────────────────────────────────────

  static Future<String> _seal(Uint8List key, Map<String, dynamic> obj) async {
    final aes = AesGcm.with256bits();
    final box = await aes.encrypt(utf8.encode(jsonEncode(obj)), secretKey: SecretKey(key), nonce: aes.newNonce());
    return base64Encode([...box.nonce, ...box.cipherText, ...box.mac.bytes]);
  }

  static Future<List<int>> _open1(Uint8List key, Uint8List blob) {
    if (blob.length < 28) throw const FormatException('short');
    return AesGcm.with256bits().decrypt(
      SecretBox(blob.sublist(12, blob.length - 16), nonce: blob.sublist(0, 12), mac: Mac(blob.sublist(blob.length - 16))),
      secretKey: SecretKey(key),
    );
  }

  @visibleForTesting
  static Future<String> sealForTest(Uint8List key, Map<String, dynamic> obj) => _seal(key, obj);
  @visibleForTesting
  static Future<List<int>> openForTest(Uint8List key, Uint8List blob) => _open1(key, blob);

  @visibleForTesting
  void resetForTests() {
    _disconnect();
    links.clear();
    chats.clear();
    _loaded = false;
    _incoming.clear();
    openChat = null;
  }
}
