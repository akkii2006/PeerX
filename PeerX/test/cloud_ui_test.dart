import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:peerx/core/cloud/cloud_api.dart';
import 'package:peerx/core/cloud/cloud_crypto.dart';
import 'package:peerx/core/cloud/cloud_invite.dart';
import 'package:peerx/core/cloud/cloud_keys.dart';
import 'package:peerx/core/cloud/cloud_store.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/identity/identity_service.dart';
import 'package:peerx/core/messages/reply.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/data/db/database.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/features/cloud/cloud_admin.dart';
import 'package:peerx/features/cloud/cloud_browser.dart';
import 'package:peerx/features/cloud/cloud_invite_card.dart';
import 'package:peerx/features/cloud/cloud_setup.dart';
import 'package:shared_preferences/shared_preferences.dart';

const gb = 1024 * 1024 * 1024;

/// A stand-in server: answers like the real one for what the screens use.
class FakeServer {
  final codes = <String, int>{'7KQ2M9XA': 5 * gb};
  bool open = false;
  final calls = <String>[];
  List<Map<String, dynamic>> files = [];

  MockClient get client => MockClient((r) async {
        calls.add('${r.method} ${r.url.path}');
        final body = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
        http.Response json(Object o, [int s = 200]) => http.Response(jsonEncode(o), s, headers: {'content-type': 'application/json'});
        switch (r.url.path) {
          case '/cloud/setup':
            return json({'open': open});
          case '/cloud/invite/check':
            final q = codes[CloudApi.normCode(body['code'] as String)];
            return json(q == null ? {'ok': false} : {'ok': true, 'quota': q});
          case '/cloud/register':
            final c = body['code'] as String;
            if (!open && !codes.containsKey(c)) return json({'error': "That code doesn't work"}, 403);
            final q = codes.remove(c) ?? 5 * gb;
            return json({'token': 't', 'quota': q, 'used': 0, 'admin': open, 'deleteAt': 0});
          case '/cloud/challenge':
            return json({'nonce': 'n'});
          case '/cloud/login':
            return json({'token': 't', 'quota': 5 * gb, 'used': 0, 'admin': false, 'deleteAt': 0});
          case '/cloud/files':
            return json({'files': files, 'quota': 5 * gb, 'used': 3 * gb ~/ 2, 'admin': true, 'deleteAt': 0});
        }
        return json({'error': 'Not found'}, 404);
      });
}

void main() {
  late FakeServer server;
  late AppDatabase db;
  String? seed;
  final store = CloudStore.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    AppPrefs.instance.load();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 9)));
    db = AppDatabase.forTesting(NativeDatabase.memory());
    useDatabaseForTesting(db);
    IdentityService().useForTesting(deviceId: 'a' * 32, publicKey: 'zo060cy2M+x7cMF4FKXHbs0CloUFDTRHRboFhw5YfVk=');
    server = FakeServer();
    seed = null;
    CloudStore.loadSeed = () async => seed;
    CloudStore.saveSeed = (s) async => seed = s;
    CloudStore.outboxDir = () async => Directory.systemTemp.createTempSync('ob');
    store.resetForTests();
    store.useApi(CloudApi('https://x', client: server.client));
  });
  tearDown(() => db.close());

  Widget app(Widget home) => MaterialApp(theme: buildPxTheme(Brightness.light, Colors.blue), home: home);

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('create with an invite: code, and straight in (no key step)', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(const CloudPage()));
    await t.ensureVisible(find.byKey(const ValueKey('cloud-create')));
    await t.tap(find.byKey(const ValueKey('cloud-create')));
    await settle(t);
    await t.enterText(find.byType(TextField).first, 'aaaa-bbbb');
    await settle(t);
    expect(find.text("That code doesn't work"), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '7kq2-m9xa');
    await settle(t);
    expect(find.textContaining('5 GB'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('cloud-continue')));
    await t.tap(find.byKey(const ValueKey('cloud-continue')));
    await settle(t);
    // The account exists now, straight in: no key step.
    expect(store.loggedIn, true);
    expect(seed, isNotNull);
    expect(find.byKey(const ValueKey('cloud-key-text')), findsNothing);
    // Back on Cloud Storage, which now shows the files.
    expect(find.byKey(const ValueKey('cloud-usage')), findsOneWidget);
  });

  testWidgets('the first account needs no code', (t) async {
    server.open = true;
    await t.pumpWidget(app(const CloudCreatePage()));
    await settle(t);
    expect(find.text('You are the first here'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('cloud-continue')));
    await t.tap(find.byKey(const ValueKey('cloud-continue')));
    await settle(t);
    expect(store.admin, true);
  });

  testWidgets('an invite that came in a chat is offered on Create', (t) async {
    await ReceivedInvites.arrived('b' * 32, const CloudInvite('7KQ2-M9XA', 5 * gb).encode());
    await t.pumpWidget(app(const CloudCreatePage()));
    await settle(t);
    expect(find.textContaining('You have an invite'), findsOneWidget);
    await t.tap(find.text('Use it'));
    await settle(t);
    expect((t.widget(find.byType(TextField).first) as TextField).controller!.text, '7KQ2-M9XA');
  });

  testWidgets('log in: a key with a typo is caught', (t) async {
    await t.pumpWidget(app(const CloudLoginPage()));
    final k = (await t.runAsync(CloudKeys.create))!;
    final text = (await t.runAsync(k.toText))!;
    await t.enterText(find.byType(TextField).at(1), '${text.substring(0, 10)}Z${text.substring(11)}');
    await t.ensureVisible(find.byKey(const ValueKey('cloud-login-go')));
    await t.tap(find.byKey(const ValueKey('cloud-login-go')));
    await settle(t);
    expect(find.textContaining('typo'), findsOneWidget);
    expect(store.loggedIn, false);
    await t.enterText(find.byType(TextField).at(0), k.id);
    await t.enterText(find.byType(TextField).at(1), text);
    await t.ensureVisible(find.byKey(const ValueKey('cloud-login-go')));
    await t.tap(find.byKey(const ValueKey('cloud-login-go')));
    await settle(t);
    expect(store.loggedIn, true);
    expect(store.id, k.id);
  });

  testWidgets('the invite card: Set up for them, the amount for me', (t) async {
    const inv = CloudInvite('7KQ2-M9XA', 5 * gb);
    expect(messagePreview(inv.encode()), CloudInvite.preview);
    await t.pumpWidget(app(const Scaffold(body: Column(children: [
      CloudInviteCard(invite: inv, mine: false, from: 'bbbb'),
      CloudInviteCard(invite: inv, mine: true, from: 'aaaa'),
    ]))));
    await settle(t);
    expect(find.byKey(const ValueKey('cloud-card-setup')), findsOneWidget, reason: 'only theirs has the button');
    expect(find.textContaining('7KQ2-M9XA'), findsOneWidget, reason: 'mine shows the code');
  });

  testWidgets('a used invite says so', (t) async {
    server.codes.clear();
    await t.pumpWidget(app(const Scaffold(body: CloudInviteCard(invite: CloudInvite('XXXX-YYYY', gb), mine: false, from: 'bbbb'))));
    await settle(t);
    expect(find.byKey(const ValueKey('cloud-card-setup')), findsNothing);
    expect(find.textContaining('was used'), findsOneWidget);
  });

  testWidgets("the admin can't give more than is left", (t) async {
    await t.pumpWidget(app(const Scaffold(body: CloudInviteSheet(left: 3 * gb))));
    // 5 GB is the default: more than the 3 GB left.
    expect(find.text('Only 3 GB left to give'), findsOneWidget);
    expect((t.widget(find.byKey(const ValueKey('cloud-send-invite'))).runtimeType.toString()), isNotEmpty);
    await t.tap(find.text('1 GB'));
    await t.pump();
    expect(find.text('3 GB left to give'), findsOneWidget);
    await t.tap(find.text('Custom'));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('cloud-custom-gb')), '3.5');
    await t.pump();
    expect(find.text('Only 3 GB left to give'), findsOneWidget);
  });

  testWidgets('the browser: storage bar, folders first, names it decrypted', (t) async {
    final k = (await t.runAsync(CloudKeys.create))!;
    store.api.keys = k;
    Future<Map<String, dynamic>> f(String id, CloudMeta m, int size, int chunks) async =>
        {'id': id, 'size': size, 'chunks': chunks, 'meta': await m.seal(k.files), 'at': 1, 'done': true, 'have': ''};
    server.files = (await t.runAsync(() async => [
          await f('a' * 22, CloudMeta(kind: 'file', name: 'Rent agreement.pdf', mime: 'application/pdf', size: 1200000, added: 2, key: randomBytes(32)), 1200028, 1),
          await f('b' * 22, const CloudMeta(kind: 'folder', name: 'Trip', added: 1), 0, 0),
        ]))!;
    await t.pumpWidget(app(const CloudBrowser(folder: '')));
    await settle(t);
    expect(find.text('1.5 GB of 5 GB'), findsOneWidget);
    expect(find.text('Trip'), findsOneWidget);
    expect(find.text('Rent agreement.pdf'), findsOneWidget);
    expect(t.getTopLeft(find.text('Trip')).dy, lessThan(t.getTopLeft(find.text('Rent agreement.pdf')).dy));
  });
}
