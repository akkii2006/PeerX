import 'dart:convert';
import 'dart:io';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:peerx/core/attachments/prepare_attachment.dart';
import 'package:peerx/core/calls/call_service.dart';
import 'package:peerx/core/cloud/cloud_store.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/identity/identity_service.dart';
import 'package:peerx/core/messages/disappearing.dart';
import 'package:peerx/core/people/presence.dart';
import 'package:peerx/core/server/server_migration.dart';
import 'package:peerx/core/server/server_registry.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/core/split/split_store.dart';
import 'package:peerx/data/db/database.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/design/widgets/slide_select.dart';
import 'package:peerx/features/chat/photo_batch_page.dart';
import 'package:peerx/features/chats/offline_dot.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

const me = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const asha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const key = 'zo060cy2M+x7cMF4FKXHbs0CloUFDTRHRboFhw5YfVk=';

void main() {
  late AppDatabase db;
  setUp(() async {
    PathProviderPlatform.instance = _Paths(Directory.systemTemp.createTempSync('b81').path);
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    AppPrefs.instance.load();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 9)));
    db = AppDatabase.forTesting(NativeDatabase.memory());
    useDatabaseForTesting(db);
    IdentityService().useForTesting(deviceId: me, publicKey: key);
    await db.contactsDao.upsertContact(ContactsCompanion.insert(deviceId: asha, publicKey: key, createdAt: 1, nickname: const Value('Asha')));
  });
  tearDown(() => db.close());

  Widget app(Widget home) => MaterialApp(theme: buildPxTheme(Brightness.light, Colors.blue), home: home);

  group('not connected: a dot, only after 3 seconds', () {
    testWidgets('nothing at first, a dot after 3 s, gone when back', (t) async {
      Presence.instance.setConnectedForTesting(true);
      await t.pumpWidget(app(const Scaffold(body: Center(child: OfflineDot()))));
      Presence.instance.setConnectedForTesting(false);
      await t.pump(const Duration(seconds: 2));
      expect(find.byKey(const ValueKey('offline-dot')), findsNothing, reason: 'a short blip shows nothing');
      await t.pump(const Duration(milliseconds: 1100));
      expect(find.byKey(const ValueKey('offline-dot')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('offline-dot')));
      await t.pump();
      expect(find.textContaining("Can't reach PeerX right now"), findsOneWidget);
      Presence.instance.setConnectedForTesting(true);
      await t.pump(const Duration(seconds: 3));
      expect(find.byKey(const ValueKey('offline-dot')), findsNothing);
    });
    test('nobody shows as online until connected', () {
      Presence.instance.setConnectedForTesting(false);
      expect(Presence.instance.isOnline(asha), false);
      Presence.instance.setConnectedForTesting(true);
    });
  });

  group('calls', () {
    test('addresses are read from a newer copy of the call, by section', () {
      const sdp = 'v=0\r\no=- 1 2 IN IP4 0.0.0.0\r\na=group:BUNDLE 0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=mid:0\r\n'
          'a=candidate:1 1 udp 2122260223 192.168.1.5 50000 typ host\r\n'
          'a=candidate:2 1 udp 1686052607 49.36.1.2 50001 typ srflx raddr 192.168.1.5 rport 50000\r\n';
      final c = candidatesInSdp(sdp);
      expect(c.length, 2);
      expect(c[0].candidate, startsWith('candidate:1 '));
      expect(c[1].candidate, contains('typ srflx'));
      expect(c[1].sdpMid, '0');
      expect(c[1].sdpMLineIndex, 0);
    });
    test('the timing readout', () async {
      final out = CallTiming(outgoing: true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      out.mark('sent');
      out.mark('ringing');
      out.mark('answered');
      out.mark('connected');
      expect(out.summary(), matches(RegExp(r'^call sent \d\.\d s · ringing \d\.\d s · connected \d\.\d s after answer$')));
      final inn = CallTiming(outgoing: false)..mark('accepted')..mark('connected');
      expect(inn.summary(), matches(RegExp(r'^connected \d\.\d s after you answered$')));
    });
  });

  group('Split without PeerX Pay', () {
    test('a payment can be marked, confirmed with "Got it", and survives being sent', () async {
      final s = const Settlement(id: 's1', from: asha, to: me, paise: 50000, ts: 1);
      expect(s.ok, false);
      final c = s.confirmed();
      expect(c.ok, true);
      expect(c.ver, s.ver + 1);
      expect(Settlement.from_(jsonDecode(jsonEncode(c.toJson())))!.ok, true);
      // From an older app (no "ok"): not confirmed.
      expect(Settlement.from_({'i': 'x', 'f': asha, 't': me, 'a': 100, 'ts': 1})!.ok, false);
    });
    test('notes from a contact are taken without PeerX Pay', () async {
      final store = SplitStore.instance;
      final settle = const Settlement(id: 'p1', from: asha, to: me, paise: 25000, ts: 2);
      await store.receive(asha, '\u0001peerx:sx:${jsonEncode({'k': 's', 's': settle.toJson()})}');
      final l = await store.ledger(asha);
      expect(l.settlements['p1']?.paise, 25000);
      // Someone who isn't a contact: ignored.
      await store.receive('cccccccccccccccccccccccccccccccc', '\u0001peerx:sx:${jsonEncode({'k': 's', 's': const Settlement(id: 'p2', from: 'c', to: me, paise: 1, ts: 1).toJson()})}');
      expect((await store.ledger('cccccccccccccccccccccccccccccccc')).settlements, isEmpty);
    });
  });

  group('PeerZ out of Beta', () {
    test('on by default, and off stays off', () {
      expect(AppPrefs.instance.b('pzOn'), true);
      AppPrefs.instance.set('pzOn', false);
      AppPrefs.instance.load();
      expect(AppPrefs.instance.b('pzOn'), false);
      AppPrefs.instance.set('pzOn', true);
    });
  });

  group('view once', () {
    test('photos and videos only, with a new view-once name', () {
      final photo = PreparedAttachment(kind: 'image', name: 'beach.jpg', mime: 'image/jpeg', data: Uint8List(1), wireData: Uint8List(1), compressed: false);
      final once = toViewOnce(photo);
      expect(isOnceName(once.name), true);
      expect(once.name, endsWith('.jpg'));
      expect(toViewOnce(photo).name, isNot(once.name), reason: 'each its own');
      final doc = PreparedAttachment(kind: 'file', name: 'a.pdf', mime: 'application/pdf', data: Uint8List(1), wireData: Uint8List(1), compressed: false);
      expect(toViewOnce(doc).name, 'a.pdf');
    });
    testWidgets('the "1" on the photo preview: off at first, not in my own chat', (t) async {
      final pic = XFile('/nope.jpg');
      PhotoBatchResult? got;
      await t.pumpWidget(app(Builder(builder: (ctx) => CupertinoButton(
            child: const Text('go'),
            onPressed: () async => got = await Navigator.of(ctx).push<PhotoBatchResult>(MaterialPageRoute(builder: (_) => PhotoBatchPage(photos: [pic])))),
      )));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('once-chip')), findsOneWidget);
      expect(find.text('Send photo'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('once-chip')));
      await t.pump();
      expect(find.text('Send view once'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('batch-send')));
      await t.pumpAndSettle();
      expect(got!.once, true);
      await t.pumpWidget(app(PhotoBatchPage(photos: [pic], allowOnce: false)));
      await t.pump();
      expect(find.byKey(const ValueKey('once-chip')), findsNothing);
    });
  });

  group('sliding tab bar', () {
    Widget bar(List<GlobalKey> keys, ValueChanged<int> on, {bool enabled = true}) => app(Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: 60,
              child: SlideSelect(
                itemKeys: keys,
                enabled: enabled,
                onSelect: on,
                child: Row(children: [
                  for (var i = 0; i < keys.length; i++) Expanded(child: GestureDetector(key: keys[i], onTap: () => on(100 + i), child: Center(child: Text('tab$i')))),
                ]),
              ),
            ),
          ),
        ));

    testWidgets('slide from the first to the third: switches on lift', (t) async {
      final keys = List.generate(4, (_) => GlobalKey());
      int? picked;
      await t.pumpWidget(bar(keys, (i) => picked = i));
      final g = await t.startGesture(t.getCenter(find.text('tab0')));
      await g.moveBy(const Offset(40, 0));
      await t.pump();
      await g.moveTo(t.getCenter(find.text('tab2')));
      await t.pump();
      expect(picked, isNull, reason: 'nothing switches until lifted');
      expect(find.byKey(const ValueKey('slide-bubble')), findsOneWidget);
      await g.up();
      await t.pump();
      expect(picked, 2);
    });
    testWidgets('slide off the bar and let go: nothing changes', (t) async {
      final keys = List.generate(3, (_) => GlobalKey());
      int? picked;
      await t.pumpWidget(bar(keys, (i) => picked = i));
      final g = await t.startGesture(t.getCenter(find.text('tab0')));
      await g.moveBy(const Offset(60, 0));
      await t.pump();
      await g.moveBy(const Offset(0, -200));
      await t.pump();
      await g.up();
      await t.pump();
      expect(picked, isNull);
    });
    testWidgets('a tap still works, and off (Android) does nothing extra', (t) async {
      final keys = List.generate(3, (_) => GlobalKey());
      int? picked;
      await t.pumpWidget(bar(keys, (i) => picked = i));
      await t.tap(find.text('tab1'));
      expect(picked, 101);
      picked = null;
      await t.pumpWidget(bar(keys, (i) => picked = i, enabled: false));
      final g = await t.startGesture(t.getCenter(find.text('tab0')));
      await g.moveTo(t.getCenter(find.text('tab2')));
      await g.up();
      await t.pump();
      expect(picked, isNull);
    });
  });

  group('servers', () {
    test('shared Cloud links always use peerx.win', () {
      expect(CloudStore.publicBase, 'https://public.peerx.win');
    });
    test('"also lives at" notices are understood; another address is kept', () async {
      final n = ServerMigration.parse(jsonEncode({'v': 1, 'm': 'alias', 'u': 'wss://relay.peerx.win', 'k': 'K', 's': 'K'}));
      expect(n?.mode, 'alias');
      expect(n?.url, 'wss://relay.peerx.win');
      final reg = ServerRegistry.instance..load();
      await reg.addAlias(reg.defaultUrl, 'relay.peerx.win');
      reg.load();
      expect(reg.aliasesOf(reg.defaultUrl), ['wss://relay.peerx.win']);
      await reg.addAlias(reg.defaultUrl, 'wss://relay.peerx.win');
      expect(reg.aliasesOf(reg.defaultUrl).length, 1, reason: 'no doubles');
    });
  });
}
