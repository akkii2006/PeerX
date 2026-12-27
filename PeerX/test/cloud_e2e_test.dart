// Cloud Storage from end to end: the real relay (needs `npm run build` in
// PeerX-relay; skipped without it), the real phone code, and the real link
// page code run in Node.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:peerx/core/cloud/cloud_api.dart';
import 'package:peerx/core/cloud/cloud_crypto.dart';
import 'package:peerx/core/cloud/cloud_invite.dart';
import 'package:peerx/core/cloud/cloud_keys.dart';
import 'package:peerx/core/cloud/cloud_store.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final relayDir = Platform.environment['PEERX_RELAY'] ?? '${Platform.environment['HOME']}/Desktop/PeerX/PeerX-relay';
const mb = 1024 * 1024;

/// Fails one piece upload on purpose, once, to test carrying on.
class _Flaky extends http.BaseClient {
  _Flaky(this.inner);
  final http.Client inner;
  Set<int> failPuts = {}; // which PUTs (counting from 1) fail
  int puts = 0;
  final putPieces = <String>[];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.method == 'PUT') {
      puts++;
      putPieces.add(request.url.path.split('/').last);
      if (failPuts.contains(puts)) throw const SocketException('cut off');
    }
    return inner.send(request);
  }
}

Uint8List bytes(int n, int seed) {
  final r = Random(seed);
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

void main() {
  final built = File('$relayDir/dist/cloud.js').existsSync();
  late Directory tmp;
  late Process relay;
  late String base;
  final log = <String>[];
  String? seed;
  final store = CloudStore.instance;
  late _Flaky flaky;

  setUpAll(() async {
    if (!built) return;
    tmp = await Directory.systemTemp.createTemp('cloud_e2e');
    final s = await ServerSocket.bind('127.0.0.1', 0);
    final port = s.port;
    await s.close();
    await Directory('${tmp.path}/drive').create();
    relay = await Process.start('node', ['$relayDir/dist/server.js'], environment: {
      'PORT': '$port',
      'STATE_FILE': '${tmp.path}/relay/state.json',
      'PZ_MIN_FREE_MB': '1',
      'CLOUD_ROOT': '${tmp.path}/drive',
      'CLOUD_REQUIRE_MOUNT': '0',
      'CLOUD_CAPACITY_MB': '2048',
    });
    relay.stdout.transform(const SystemEncoding().decoder).listen(log.add);
    relay.stderr.transform(const SystemEncoding().decoder).listen(log.add);
    base = 'http://127.0.0.1:$port';
    for (var i = 0; i < 80; i++) {
      try {
        final r = await http.get(Uri.parse('$base/health'));
        if (r.statusCode == 200) break;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    CloudStore.baseUrl = () => base;
    CloudStore.publicBase = base;
    CloudStore.outboxDir = () async => Directory('${tmp.path}/outbox');
    CloudStore.cacheDir = () async => Directory('${tmp.path}/cache');
    CloudStore.loadSeed = () async => seed;
    CloudStore.saveSeed = (s) async => seed = s;
    store.resetForTests();
    flaky = _Flaky(http.Client());
    store.useApi(CloudApi(base, client: flaky));
  });

  tearDownAll(() async {
    if (!built) return;
    relay.kill();
    await relay.exitCode;
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> uploadsFinish() async {
    for (var i = 0; i < 600 && store.uploads.any((u) => u.state == UploadState.queued || u.state == UploadState.running); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<File> localFile(String name, Uint8List data) async {
    final f = File('${tmp.path}/$name');
    await f.writeAsBytes(data);
    return f;
  }

  /// Opens a shared link the way a browser does, with the page's own code.
  Future<({Map meta, Uint8List data})> openLinkInBrowser(String url, {String password = ''}) async {
    final u = Uri.parse(url);
    final id = u.path.split('/').last;
    final info = jsonDecode((await http.get(Uri.parse('$base/cloud/l/$id'))).body) as Map;
    final files = <String>[];
    for (var i = 0; i < (info['chunks'] as num).toInt(); i++) {
      final r = await http.get(Uri.parse('$base/cloud/l/$id/c/$i'));
      expect(r.statusCode, 200);
      final f = '${tmp.path}/piece_${id}_$i';
      await File(f).writeAsBytes(r.bodyBytes);
      files.add(f);
    }
    final script = File('${tmp.path}/open.js')
      ..writeAsStringSync('''
const { cloudCore } = require(process.argv[2]);
const core = new Function(cloudCore + '; return { pxFileKey, pxMeta, pxPiece };')();
const fs = require('fs');
(async () => {
  const [frag, pw, lmeta, out, ...pieces] = process.argv.slice(3);
  const key = await core.pxFileKey(frag, pw);
  const meta = await core.pxMeta(key, lmeta);
  const parts = [];
  for (const p of pieces) parts.push(Buffer.from(await core.pxPiece(key, new Uint8Array(fs.readFileSync(p)))));
  fs.writeFileSync(out, Buffer.concat(parts));
  console.log(JSON.stringify(meta));
})().catch((e) => { console.error(e.message); process.exit(3); });
''');
    final out = '${tmp.path}/opened_$id';
    final r = await Process.run('node', [script.path, '$relayDir/dist/cloudWeb.js', '#${u.fragment}', password, info['lmeta'] as String, out, ...files]);
    if (r.exitCode != 0) throw Exception('page code failed: ${r.stderr}');
    return (meta: jsonDecode((r.stdout as String).trim()) as Map, data: await File(out).readAsBytes());
  }

  group('keys', () {
    test('written down and read back, typos caught', () async {
      final k = await CloudKeys.create();
      final text = await k.toText();
      expect(text, startsWith('pxk-'));
      final back = await CloudKeys.fromText(text);
      expect(back!.id, k.id);
      expect(back.publicKey, k.publicKey);
      expect(k.id, matches(RegExp(r'^PeerX-[0-9a-f]{20}$')));
      // Lower case, spaces and look-alike letters still read.
      expect((await CloudKeys.fromText(text.toLowerCase().replaceAll('-', ' ')))!.id, k.id);
      // One wrong character is caught by the check, not a different account.
      final chars = text.split('');
      final i = chars.lastIndexWhere((c) => c != '-' && c != 'X');
      chars[i] = chars[i] == '7' ? '8' : '7';
      expect(await CloudKeys.fromText(chars.join()), isNull);
      expect(await CloudKeys.fromText('pxk-1234'), isNull);
    });
  });

  test('the whole thing, against the real server', () async {
    if (!built) {
      markTestSkipped('relay not built');
      return;
    }

    // ── The admin's account: the first one, no code ──
    expect(await store.api.setupOpen(), true);
    final adminKeys = await store.register('');
    final adminText = await adminKeys.toText();
    expect(store.admin, true);
    expect(store.quota, 2048 * mb < 5 * 1024 * mb ? 2048 * mb : 5 * 1024 * mb);
    expect(seed, isNotNull, reason: 'remembered on this phone');
    expect(await store.api.setupOpen(), false);

    // ── Invites: can't give more than the drive has ──
    await store.api.setQuota(store.id, 300 * mb);
    final ov = await store.api.overview();
    expect(ov['left'], 1748 * mb);
    await expectLater(store.api.makeInvite(1800 * mb), throwsA(isA<CloudError>().having((e) => e.message, 'message', contains('left to give'))));
    final inv = await store.api.makeInvite(128 * mb);
    final code = inv['code'] as String;
    final card = CloudInvite(code, 128 * mb).encode();
    expect(CloudInvite.parse(card)!.code, code);
    await ReceivedInvites.arrived('friend-peerx-id', card);
    expect(ReceivedInvites.all().first.code, code);

    // ── A friend signs up with it (on "their phone") ──
    final friendApi = CloudApi(base);
    expect((await friendApi.checkInvite(code.toLowerCase())).ok, true);
    final friendKeys = await CloudKeys.create();
    final reg = await friendApi.register(friendKeys, code);
    expect(reg['quota'], 128 * mb);
    expect(reg['admin'], false);
    await expectLater(CloudApi(base).register(await CloudKeys.create(), code), throwsA(isA<CloudError>()));
    expect((await friendApi.checkInvite(code)).ok, false);
    await expectLater(friendApi.overview(), throwsA(isA<CloudError>()));

    // ── Upload: 9 MB (3 pieces) and a small note ──
    // The second piece is cut off on every try, so the upload stops there.
    final big = bytes(9 * mb + 123, 1);
    final note = Uint8List.fromList(utf8.encode('Rent is due on the 5th'));
    flaky.failPuts = {2, 3, 4};
    expect(await store.upload((await localFile('beach.jpg', big)).path, name: 'beach.jpg', mime: 'image/jpeg'), isNull);
    await uploadsFinish();
    final stuck = store.uploads.single;
    expect(stuck.state, UploadState.failed);
    expect(stuck.done, 1, reason: 'one piece made it before the cut');
    expect(store.used, cloudLayout(big.length).size, reason: 'the space is held while it is unfinished');
    // Carry on: only the missing pieces go up again.
    flaky.putPieces.clear();
    store.resume(stuck);
    await uploadsFinish();
    expect(store.uploads, isEmpty);
    expect(flaky.putPieces, ['1', '2'], reason: 'piece 0 was not sent again');
    expect(await store.upload((await localFile('note.txt', note)).path, name: 'note.txt', mime: 'text/plain'), isNull);
    await uploadsFinish();
    expect(store.uploads, isEmpty);

    // ── The list shows names only this phone can read ──
    await store.refresh();
    final photo = store.items.firstWhere((i) => i.name == 'beach.jpg');
    final txt = store.items.firstWhere((i) => i.name == 'note.txt');
    expect(photo.meta.size, big.length);
    expect(photo.isImage, true);
    expect(photo.chunks, 3);
    final onDrive = Directory('${tmp.path}/drive/files/${store.id}/${photo.id}');
    final stored = await File('${onDrive.path}/0').readAsBytes();
    expect(utf8.decode(stored, allowMalformed: true).contains('beach'), false, reason: 'nothing readable on the drive');
    expect(stored.sublist(12, 40), isNot(big.sublist(0, 28)), reason: 'the drive has ciphertext');
    final state = await File('${tmp.path}/drive/cloud.json').readAsString();
    expect(state.contains('beach'), false);
    expect(state.contains('Rent'), false);

    // ── Download: the same bytes come back ──
    expect(await (await store.open(photo)).readAsBytes(), big);
    expect(await (await store.open(txt)).readAsString(), 'Rent is due on the 5th');

    // ── Folders: make, move into, delete with what's inside ──
    await store.newFolder('Trip', '');
    final trip = store.items.firstWhere((i) => i.isFolder && i.name == 'Trip');
    await store.move([photo], trip.id);
    expect(store.inFolder(trip.id).map((i) => i.name), ['beach.jpg']);
    expect(store.inFolder('').map((i) => i.name), ['Trip', 'note.txt']);
    await store.move([trip], trip.id); // not into itself
    expect(store.byId(trip.id)!.meta.folder, '');
    await store.rename(store.byId(trip.id)!, 'Goa trip');
    expect(store.byId(trip.id)!.name, 'Goa trip');

    // ── Over the limit is refused before anything goes up ──
    final tooBig = await localFile('huge.bin', bytes(1, 2));
    await tooBig.writeAsBytes(bytes(300 * mb - store.used + 1, 3));
    expect(await store.upload(tooBig.path, name: 'huge.bin', mime: 'application/octet-stream'), contains('Not enough'));

    // ── Shared links, opened by the real page code ──
    final url = await store.share(store.byId(photo.id)!, expiresIn: const Duration(days: 1), maxDownloads: 5);
    expect(url, startsWith('$base/s/'));
    expect(Uri.parse(url).fragment, startsWith('k='));
    final opened = await openLinkInBrowser(url);
    expect(opened.meta['n'], 'beach.jpg');
    expect(opened.meta['m'], 'image/jpeg');
    expect(opened.data, big);
    final locked = await store.share(txt, password: 'tiger');
    expect(Uri.parse(locked).fragment, startsWith('p='));
    expect((await openLinkInBrowser(locked, password: 'tiger')).data, note);
    await expectLater(openLinkInBrowser(locked, password: 'lion'), throwsA(isA<Exception>()));
    final page = await http.get(Uri.parse(url));
    expect(page.statusCode, 200);
    expect(page.body.contains(Uri.parse(url).fragment), false, reason: 'the key never reaches the server');
    final links = await store.links();
    expect(links.length, 2);
    expect(links.firstWhere((l) => l.file == photo.id).downloads, 1);
    expect(links.firstWhere((l) => l.file == photo.id).url, url, reason: 'this phone can copy it again');
    final linkId = Uri.parse(url).pathSegments.last;
    await store.unshare(linkId);
    expect((await http.get(Uri.parse('$base/cloud/l/$linkId'))).statusCode, 404);

    // ── Deleting a folder deletes what's in it ──
    await store.delete([store.byId(trip.id)!]);
    expect(store.items.map((i) => i.name), ['note.txt']);
    expect(await onDrive.exists(), false);

    // ── Another phone: log out, log back in with the written key ──
    final myId = store.id;
    await store.logout();
    expect(store.loggedIn, false);
    expect(seed, isNull);
    await expectLater(store.login(adminText, expectId: friendKeys.id), throwsA(isA<CloudError>()));
    final typo = adminText.replaceRange(adminText.length - 1, adminText.length, adminText.endsWith('0') ? '1' : '0');
    await expectLater(store.login(typo), throwsA(isA<CloudError>()));
    await store.login(adminText, expectId: myId);
    expect(store.id, myId);
    expect(store.items.map((i) => i.name), ['note.txt']);
    expect(await (await store.open(store.items.single)).readAsString(), 'Rent is due on the 5th');

    // ── The friend can't see any of it ──
    final theirs = await friendApi.files();
    expect(theirs['files'], isEmpty);
    await expectLater(friendApi.getPiece(txt.id, 0), throwsA(isA<CloudError>()));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
