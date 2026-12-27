import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/chats/open_chat.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/identity/identity_service.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/data/db/database.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/features/notify/in_app_banner.dart';
import 'package:peerx/main.dart' show openConversationFrom;
import 'package:shared_preferences/shared_preferences.dart';

const me = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const alice = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const gone = 'cccccccccccccccccccccccccccccccc';
const key = 'zo060cy2M+x7cMF4FKXHbs0CloUFDTRHRboFhw5YfVk=';

void main() {
  late AppDatabase db;
  final nav = GlobalKey<NavigatorState>();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    AppPrefs.instance.load();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 9)));
    db = AppDatabase.forTesting(NativeDatabase.memory());
    useDatabaseForTesting(db);
    IdentityService().useForTesting(deviceId: me, publicKey: key);
    await db.contactsDao.upsertContact(ContactsCompanion.insert(deviceId: alice, publicKey: key, createdAt: 1, nickname: const Value('Alice')));
    await db.contactsDao.upsertContact(ContactsCompanion.insert(deviceId: gone, publicKey: key, createdAt: 1, status: const Value('removed')));
    OpenChats.reset();
    InAppBanner.dismiss();
    InAppBanner.navigator = nav;
  });
  tearDown(() async {
    InAppBanner.dismiss();
    await db.close();
  });

  Widget app() => MaterialApp(navigatorKey: nav, theme: buildPxTheme(Brightness.light, Colors.blue), home: const Scaffold(body: Text('home')));

  group('in-app banner', () {
    testWidgets('shows who and what, and a tap opens that chat', (tester) async {
      await tester.pumpWidget(app());
      String? opened;
      InAppBanner.message(conversationId: alice, title: 'Alice', body: '📷 Sent a photo', avatarId: alice, avatarName: 'Alice', onTap: () => opened = alice);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Alice'), findsOneWidget);
      expect(find.text('📷 Sent a photo'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('in-app-banner')));
      await tester.pump();
      expect(opened, alice);
      expect(find.text('Alice'), findsNothing);
      InAppBanner.dismiss();
    });

    testWidgets('nothing for the chat you are in, or a muted one', (tester) async {
      await tester.pumpWidget(app());
      OpenChats.opened(alice);
      InAppBanner.message(conversationId: alice, title: 'Alice', body: 'hi', avatarId: alice, avatarName: 'Alice');
      await tester.pump(const Duration(milliseconds: 300));
      expect(InAppBanner.shownTitle, isNull);
      OpenChats.closed(alice);
      await SettingsService().setMute(alice, -1);
      InAppBanner.message(conversationId: alice, title: 'Alice', body: 'hi', avatarId: alice, avatarName: 'Alice');
      await tester.pump(const Duration(milliseconds: 300));
      expect(InAppBanner.shownTitle, isNull);
    });

    testWidgets('another chat open: the banner still shows', (tester) async {
      await tester.pumpWidget(app());
      OpenChats.opened(gone);
      InAppBanner.message(conversationId: alice, title: 'Alice', body: 'hi', avatarId: alice, avatarName: 'Alice');
      await tester.pump(const Duration(milliseconds: 300));
      expect(InAppBanner.shownTitle, 'Alice');
      InAppBanner.dismiss();
    });

    testWidgets('quick messages update one banner, and it goes by itself', (tester) async {
      await tester.pumpWidget(app());
      for (final t in ['one', 'two', 'three']) {
        InAppBanner.message(conversationId: alice, title: 'Alice', body: t, avatarId: alice, avatarName: 'Alice');
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('three  (+2)'), findsOneWidget);
      expect(find.byKey(const ValueKey('in-app-banner')), findsOneWidget);
      await tester.pump(InAppBanner.showFor + const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('in-app-banner')), findsNothing);
    });

    testWidgets('turned off in settings: nothing', (tester) async {
      await tester.pumpWidget(app());
      AppPrefs.instance.set('inAppBanners', false);
      InAppBanner.message(conversationId: alice, title: 'Alice', body: 'hi', avatarId: alice, avatarName: 'Alice');
      await tester.pump(const Duration(milliseconds: 300));
      expect(InAppBanner.shownTitle, isNull);
      AppPrefs.instance.set('inAppBanners', true);
    });

    testWidgets('with App Lock on it says nothing about who or what', (tester) async {
      await tester.pumpWidget(app());
      await SettingsService().putString('app_lock_on', '1');
      InAppBanner.message(conversationId: alice, title: 'Alice', body: 'secret', avatarId: alice, avatarName: 'Alice');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('secret'), findsNothing);
      expect(find.text('New message'), findsOneWidget);
      await SettingsService().putString('app_lock_on', '0');
      InAppBanner.dismiss();
    });

    testWidgets('PeerZ: nothing if that PeerZ chat is open', (tester) async {
      await tester.pumpWidget(app());
      OpenChats.openedPz('pz1');
      InAppBanner.peerz(peer: 'pz1', title: 'PeerZ · Bo', body: 'Bo: yo', onTap: () {});
      await tester.pump(const Duration(milliseconds: 300));
      expect(InAppBanner.shownTitle, isNull);
      InAppBanner.peerz(peer: 'pz2', title: 'PeerZ · Cy', body: 'Cy: yo', onTap: () {});
      await tester.pump(const Duration(milliseconds: 300));
      expect(InAppBanner.shownTitle, 'PeerZ · Cy');
      InAppBanner.dismiss();
    });
  });

  group('opening a chat from a notification', () {
    testWidgets('a removed contact opens nothing; the open chat stays put', (tester) async {
      await tester.pumpWidget(app());
      await tester.runAsync(() => openConversationFrom(nav, gone));
      await tester.pump();
      expect(find.text('home'), findsOneWidget);
      OpenChats.opened(alice);
      await tester.runAsync(() => openConversationFrom(nav, alice));
      await tester.pump();
      expect(nav.currentState!.canPop(), false);
    });

    testWidgets('other screens close first, then the chat opens', (tester) async {
      await tester.pumpWidget(app());
      nav.currentState!.push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('settings'))));
      await tester.pumpAndSettle();
      final tabs = OpenChats.showChatsTab.value;
      await tester.runAsync(() => openConversationFrom(nav, alice, page: (id, _) => Scaffold(body: Text('chat $id'))));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('settings', skipOffstage: false), findsNothing);
      expect(OpenChats.showChatsTab.value, tabs + 1);
      expect(find.text('chat $alice'), findsOneWidget);
      expect(nav.currentState!.canPop(), true, reason: 'the chat is open');
    });
  });
}
