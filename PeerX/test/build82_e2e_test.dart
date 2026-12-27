// Build 82 from end to end against the real relay (needs `npm run build` in
// PeerX-relay; skipped without it): the PeerX Cloud list cache, PeerX- IDs,
// shared folders (a member with no account), short links, and a chat link
// with a "browser" on the other end.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:peerx/core/chatlinks/chat_link_service.dart';
import 'package:peerx/core/cloud/cloud_api.dart';
import 'package:peerx/core/cloud/cloud_crypto.dart';
import 'package:peerx/core/cloud/cloud_shares.dart';
import 'package:peerx/core/cloud/cloud_store.dart';
import 'package:peerx/core/cloud/short_link.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final relayDir = Platform.environment['PEERX_RELAY'] ?? '${Platform.environment['HOME']}/Desktop/PeerX/PeerX-relay';

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
  @override
  Future<String?> getTemporaryPath() async => dir;
}

void main() {
  final built = File('$relayDir/dist/chatlink.js').existsSync();
  late Directory tmp;
  late Process relay;
  late String base;
  late int port;
  String? seed;
  String joined = '[]';
  final store = CloudStore.instance;

  setUpAll(() async {
    if (!built) return;
    tmp = await Directory.systemTemp.createTemp('b82_e2e');
    PathProviderPlatform.instance = _Paths(tmp.path);
    final s = await ServerSocket.bind('127.0.0.1', 0);
    port = s.port;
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
    relay.stdout.drain<void>();
    relay.stderr.drain<void>();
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
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 3)));
    CloudStore.baseUrl = () => base;
    CloudStore.publicBase = base;
    CloudStore.outboxDir = () async => Directory('${tmp.path}/outbox');
    CloudStore.cacheDir = () async => Directory('${tmp.path}/cache');
    CloudStore.listDir = () async => Directory(tmp.path);
    CloudStore.loadSeed = () async => seed;
    CloudStore.saveSeed = (s) async => seed = s;
    CloudShares.loadJoined = () async => joined;
    CloudShares.saveJoined = (s) async => joined = s;
    store.resetForTests();
    store.useApi(CloudApi(base));
  });

  tearDownAll(() async {
    if (!built) return;
    relay.kill();
    await relay.exitCode;
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  test('a new account is PeerX-; the list and storage show from the phone before the server answers', () async {
    if (!built) return;
    final k = await store.register('');
    expect(k.id, startsWith('PeerX-'));
    expect(store.admin, true);
    await store.newFolder('Photos', '');
    expect(store.items.single.name, 'Photos');
    final used = store.used, quota = store.quota;
    expect(quota, greaterThan(0));
    // The app starts again, with the server out of reach.
    store.resetForTests();
    store.useApi(CloudApi('http://127.0.0.1:1'));
    await store.start();
    expect(store.loggedIn, true);
    expect(store.items.map((i) => i.name).toList(), ['Photos']);
    expect(store.used, used);
    expect(store.quota, quota);
    expect(store.admin, true);
    // The cached list keeps names sealed.
    final cached = File('${tmp.path}/cloud_list_${store.id}.json').readAsStringSync();
    expect(cached.contains('Photos'), false);
    final keys = store.keys;
    store.useApi(CloudApi(base));
    await store.api.login(keys);
  });

  test('shared folders: someone without an account joins, adds, and can only delete their own', () async {
    if (!built) return;
    final shares = CloudShares.instance..resetForTests();
    await shares.create('Trip', '');
    final item = store.items.firstWhere((i) => i.meta.isShared);
    expect(item.name, 'Trip');
    final mine = shares.own(item);
    final f1 = File('${tmp.path}/owner.txt')..writeAsStringSync('from the owner');
    await shares.upload(mine, f1.path, name: 'owner.txt', mime: 'text/plain');

    // An invite in a chat card: a phone with no Cloud account joins.
    final inv = await shares.invite(mine, expires: DateTime.now().add(const Duration(days: 1)));
    final card = FolderInvite.parse(FolderInvite(inv, mine.key, 'Trip').encode())!;
    final member = await shares.join(card.invite, card.key);
    expect(member.mine, false);
    expect(member.name, 'Trip');
    expect(shares.hasJoined(member.id), true);
    final f2 = File('${tmp.path}/member.txt')..writeAsStringSync('from a member');
    await shares.upload(member, f2.path, name: 'member.txt', mime: 'text/plain');
    await shares.newFolder(member, 'Sub', '');

    var list = (await shares.list(member)).items;
    expect(list.map((i) => i.name).toSet(), {'owner.txt', 'member.txt', 'Sub'});
    final theirs = list.firstWhere((i) => i.name == 'owner.txt');
    expect(theirs.mine, false);
    expect((await shares.open(member, theirs)).readAsStringSync(), 'from the owner');
    await expectLater(shares.delete(member, list, theirs), throwsA(isA<CloudError>()));

    // The owner sees who added what, and may delete anything.
    list = (await shares.list(mine)).items;
    final added = list.firstWhere((i) => i.name == 'member.txt');
    expect((await shares.open(mine, added)).readAsStringSync(), 'from a member');
    await shares.delete(mine, list, added);
    expect((await shares.list(member)).items.any((i) => i.name == 'member.txt'), false);

    // The invite works once.
    await expectLater(shares.join(card.invite, card.key), throwsA(isA<CloudError>()));

    // A link invite opens in a browser at cloud.peerx.win.
    final linkInv = await shares.invite(mine, expires: DateTime.now().add(const Duration(days: 1)), max: 5);
    expect(shares.inviteLink(mine, linkInv), startsWith('https://cloud.peerx.win/f/$linkInv#k='));
    final page = await http.get(Uri.parse('$base/f/$linkInv'));
    expect(page.statusCode, 200);
    expect(page.body.contains('Mistyoz AI'), true);

    // The owner deletes the folder: gone for the member too.
    await shares.deleteShare(item);
    await expectLater(shares.list(member), throwsA(isA<CloudError>()));
    expect(store.items.any((i) => i.meta.isShared), false);
  });

  test('short links: only a tag and a sealed address on the server, opened back with the code', () async {
    if (!built) return;
    final s = await ShortLinks.instance.make('https://example.com/x?y=1');
    expect(s.link, matches(RegExp(r'^https://[a-z0-9]{5}\.peerx\.win$')));
    final r = await http.get(Uri.parse('$base/pub/s/${s.tag}'));
    expect(r.statusCode, 200);
    final j = jsonDecode(r.body) as Map;
    expect(await openShort(s.code, j['ct'] as String, ''), 'https://example.com/x?y=1');
    expect(ShortLinks.instance.all().single.code, s.code);
    final disk = File('${tmp.path}/drive/cloud.json');
    await Future<void>.delayed(const Duration(seconds: 4));
    expect(disk.readAsStringSync().contains('example.com'), false);
    await ShortLinks.instance.remove(s);
    expect((await http.get(Uri.parse('$base/pub/s/${s.tag}'))).statusCode, 404);
    // The admin screen never lists short links.
    final ov = await store.api.overview();
    expect(jsonEncode(ov).contains('short'), false);
  });

  test('a chat link: the phone and a browser chat both ways, end to end sealed', () async {
    if (!built) return;
    final s = ChatLinkService.instance..resetForTests();
    ChatLinkService.relayUrls = () => ['ws://127.0.0.1:$port'];
    ChatLinkService.topics = (_, __) async {};
    ChatLinkService.filesDir = () async => Directory('${tmp.path}/webchat');
    final got = <String>[];
    ChatLinkService.onIncoming = (c, t) => got.add(t);
    final link = await s.create(minutes: 5, temp: true, name: 'Anonymous');
    expect(link.url, startsWith('https://chat.peerx.win/c/${link.id}#k='));
    final page = await http.get(Uri.parse('$base/c/${link.id}'));
    expect(page.statusCode, 200);
    expect(page.body.contains('Start chat'), true);

    // The browser.
    final ws = await WebSocket.connect('ws://127.0.0.1:$port/pub/c/ws?l=${link.id}&v=BBBBBBBBBBBBBBBB');
    final inbox = StreamController<Map>.broadcast();
    ws.listen((d) => inbox.add(jsonDecode(d as String) as Map));
    Future<Map> next(bool Function(Map) want) => inbox.stream.firstWhere(want).timeout(const Duration(seconds: 5));
    final info = next((m) => m['t'] == 'info');
    expect((await info)['expires'], link.expires);
    final hi = next((m) => m['t'] == 'm');
    ws.add(jsonEncode({'t': 'm', 'd': await ChatLinkService.sealForTest(link.key, {'k': 'hey', 'name': 'Guest'})}));
    final hello = jsonDecode(utf8.decode(await ChatLinkService.openForTest(link.key, base64Decode((await hi)['d'] as String)))) as Map;
    expect(hello['k'], 'hi');
    expect(hello['name'], 'Anonymous');
    expect(hello['temp'], true);

    ws.add(jsonEncode({'t': 'm', 'd': await ChatLinkService.sealForTest(link.key, {'k': 'text', 'id': 'a1', 'text': 'hello from the web'})}));
    for (var i = 0; i < 50 && got.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(got, ['hello from the web']);
    final chat = s.chats.single;
    expect(chat.name, 'Guest');

    final reply = next((m) => m['t'] == 'm');
    await s.sendText(chat, 'hello back');
    final back = jsonDecode(utf8.decode(await ChatLinkService.openForTest(link.key, base64Decode((await reply)['d'] as String)))) as Map;
    expect(back['text'], 'hello back');

    // Ending it tells the browser and leaves nothing on the phone.
    final gone = next((m) => m['t'] == 'gone' || (m['t'] == 'm'));
    await s.end(link);
    expect((await gone)['t'], anyOf('gone', 'm'));
    expect(s.links, isEmpty);
    expect(s.chats, isEmpty);
    await ws.close();
  });
}
