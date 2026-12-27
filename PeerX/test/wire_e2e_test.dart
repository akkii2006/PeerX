// The encrypted wire and address racing, from the phone's side, against the
// real relay (needs `npm run build` in PeerX-relay; skipped without it) and
// against fake servers that try to cheat.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/crypto/crypto_service.dart';
import 'package:peerx/core/relay/server_link.dart';
import 'package:peerx/core/relay/wire.dart';

final relayDir = Platform.environment['PEERX_RELAY'] ?? '${Platform.environment['HOME']}/Desktop/PeerX/PeerX-relay';

Future<int> freePort() async {
  final s = await ServerSocket.bind('127.0.0.1', 0);
  final p = s.port;
  await s.close();
  return p;
}

/// A link that records everything it hears.
({ServerLink link, List<Map<String, dynamic>> got}) makeLink(String url, {List<String> aliases = const [], String? pinned}) {
  final got = <Map<String, dynamic>>[];
  late ServerLink link;
  link = ServerLink(
    url: url,
    deviceId: 'test-device-0001',
    onData: (l, raw) => got.add(jsonDecode(raw as String) as Map<String, dynamic>),
    onDown: (_) {},
    isStopped: () => false,
    alternates: () => aliases,
    pinnedKey: () => pinned,
  );
  return (link: link, got: got);
}

Future<Map<String, dynamic>?> waitFor(List<Map<String, dynamic>> got, String type, {Duration within = const Duration(seconds: 8)}) async {
  final end = DateTime.now().add(within);
  while (DateTime.now().isBefore(end)) {
    final i = got.indexWhere((m) => m['type'] == type);
    if (i >= 0) return got.removeAt(i);
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return null;
}

/// A fake server: sends [first] as soon as someone connects, records what it gets.
Future<({HttpServer server, List<Object> got})> fakeServer(Object Function(Uri uri) first) async {
  final got = <Object>[];
  final server = await HttpServer.bind('127.0.0.1', 0);
  server.listen((req) async {
    final ws = await WebSocketTransformer.upgrade(req);
    ws.add(first(req.uri));
    ws.listen((Object? m) { if (m != null) got.add(m); });
  });
  return (server: server, got: got);
}

void main() {
  final built = File('$relayDir/dist/wire.js').existsSync();
  late Process relay;
  late int port;
  late Directory tmp;

  setUpAll(() async {
    if (!built) return;
    tmp = await Directory.systemTemp.createTemp('wire_e2e');
    port = await freePort();
    relay = await Process.start('node', ['$relayDir/dist/server.js'], environment: {
      'PORT': '$port',
      'STATE_FILE': '${tmp.path}/state.json',
      'CLOUD': 'off',
      'PZ_MIN_FREE_MB': '1',
    });
    for (var i = 0; i < 100; i++) {
      try {
        final c = HttpClient();
        final r = await (await c.getUrl(Uri.parse('http://127.0.0.1:$port/health'))).close();
        await r.drain<void>();
        c.close();
        break;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });
  tearDownAll(() async {
    if (!built) return;
    relay.kill();
    await relay.exitCode;
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  test('the real relay: encrypted, logged in, talking, racing two addresses', () async {
    if (!built) return markTestSkipped('relay not built');
    // Two ways to the same server; one is "another address" (needs the wire).
    final (:link, :got) = makeLink('ws://127.0.0.1:$port', aliases: ['ws://localhost:$port']);
    await link.connect();
    final ch = await waitFor(got, 'challenge');
    expect(ch, isNotNull, reason: 'the challenge came through the encrypted wire');
    expect(link.encrypted, true);
    expect(link.activeUrl, anyOf('ws://127.0.0.1:$port', 'ws://localhost:$port'));
    // Log in, exactly as the app does.
    final crypto = CryptoService();
    final me = await crypto.generateKeyPair();
    final proof = await crypto.signChallenge(ourKeyPair: me, serverKeyB64: ch!['serverKey'] as String, nonce: ch['nonce'] as String, deviceId: 'test-device-0001');
    link.send({'type': 'handshake', 'from': 'test-device-0001', 'messageId': 'h1', 'sentAt': DateTime.now().millisecondsSinceEpoch, 'publicKey': await crypto.exportPublicKey(me), 'proof': proof, 'contacts': <String>[]});
    expect(await waitFor(got, 'ack'), isNotNull);
    // Many quick messages, big and small, all come back in order.
    for (var i = 0; i < 30; i++) {
      link.send({'type': 'ping', 'from': 'test-device-0001', 'messageId': 'p$i', 'sentAt': i, if (i % 7 == 0) 'pad': 'x' * 90000});
    }
    final pongs = <String>[];
    for (var i = 0; i < 30; i++) {
      final p = await waitFor(got, 'pong');
      expect(p, isNotNull, reason: 'pong $i');
      pongs.add(p!['messageId'] as String);
    }
    expect(pongs, [for (var i = 0; i < 30; i++) 'p$i']);
    link.close();
  });

  test('a server that signs with the wrong identity is refused', () async {
    if (!built) return markTestSkipped('relay not built');
    final someoneElse = await Ed25519().newKeyPair();
    final theirId = base64Encode((await someoneElse.extractPublicKey()).bytes);
    // The real relay, but this phone remembers a different identity for it.
    final (:link, :got) = makeLink('ws://127.0.0.1:$port', pinned: theirId);
    await link.connect();
    expect(await waitFor(got, 'challenge', within: const Duration(seconds: 3)), isNull);
    expect(link.connected, false);
    link.close();
  });

  test('a forged hello is refused', () async {
    final fake = await fakeServer((uri) {
      // Pretends to be the server, with a signature it can't really make.
      return jsonEncode({'type': 'wire', 'e': base64Encode(List.filled(32, 7)), 'sig': base64Encode(List.filled(64, 1)), 'serverId': base64Encode(List.filled(32, 9))});
    });
    final (:link, :got) = makeLink('ws://127.0.0.1:${fake.server.port}');
    await link.connect();
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(got, isEmpty);
    expect(link.encrypted, false);
    expect(fake.got, isEmpty, reason: 'nothing was sent to it');
    link.close();
    await fake.server.close(force: true);
  });

  test('an old plain server: fine on its own address, never as another address', () async {
    Object plainChallenge(Uri _) => jsonEncode({'type': 'challenge', 'nonce': 'n', 'serverKey': base64Encode(List.filled(32, 3)), 'serverId': base64Encode(List.filled(32, 4))});
    final old = await fakeServer(plainChallenge);
    final own = makeLink('ws://127.0.0.1:${old.server.port}');
    await own.link.connect();
    expect(await waitFor(own.got, 'challenge'), isNotNull);
    expect(own.link.encrypted, false);
    own.link.close();
    // The same plain server as "another address", with the real one down.
    final downPort = await freePort();
    final asAlias = makeLink('ws://127.0.0.1:$downPort', aliases: ['ws://localhost:${old.server.port}']);
    await asAlias.link.connect();
    expect(await waitFor(asAlias.got, 'challenge', within: const Duration(seconds: 3)), isNull, reason: 'a plain answer on another address could be someone in between');
    asAlias.link.close();
    await old.server.close(force: true);
  });

  test('frames must arrive in order: a replayed one breaks the session', () async {
    final k1 = WireSession.forKeys(Uint8List.fromList(List.filled(32, 1)), Uint8List.fromList(List.filled(32, 2)));
    // What the server would send: frames 0 and 1, sealed toward the phone.
    final f0 = await wireSeal(Uint8List.fromList(List.filled(32, 2)), false, 0, Uint8List.fromList(utf8.encode('{"a":0}')));
    final f1 = await wireSeal(Uint8List.fromList(List.filled(32, 2)), false, 1, Uint8List.fromList(utf8.encode('{"a":1}')));
    final out = <String>[];
    var failed = false;
    k1.receive(f0, out.add, () => failed = true);
    k1.receive(f0, out.add, () => failed = true); // the same frame again
    k1.receive(f1, out.add, () => failed = true);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(out, ['{"a":0}']);
    expect(failed, true);
  });
}
