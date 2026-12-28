// Build 97 screens open without layout errors on a phone and an iPad,
// light and dark.
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/cloud/cloud_records.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/core/shield/shield.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/features/auth/authenticator_page.dart';
import 'package:peerx/features/cloud_apps/calendar_pages.dart';
import 'package:peerx/features/cloud_apps/cloud_home.dart';
import 'package:peerx/features/cloud_apps/notes_pages.dart';
import 'package:peerx/features/mail/mail_picture_page.dart';
import 'package:peerx/features/shield/shield_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    AppPrefs.instance.load();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 9)));
    final dir = Directory.systemTemp.createTempSync('rec');
    CloudRecords.dir = () async => dir;
    Shield.native = (m, [a]) async => m == 'stats' ? <String, Object?>{'running': false} : null;
    Shield.readPasses = () async => null;
    Shield.writePasses = (_) async {};
    for (final c in ['plugins.it_nomads.com/flutter_secure_storage', 'peerx/autofill', 'peerx/shield', 'plugins.flutter.io/local_auth']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(c), (call) async => null);
    }
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  final screens = <String, Widget Function()>{
    'Notes': () => const Scaffold(body: NotesHome(header: SizedBox())),
    'Calendar': () => const Scaffold(body: CalendarHome(header: SizedBox())),
    'Event': () => const EventPage(),
    'Shield': () => const ShieldPage(),
    'Authenticator': () => const AuthenticatorPage(),
    'Mail picture': () => const MailPicturePage(name: 'akhil'),
  };
  const sizes = {'phone': Size(390, 844), 'small phone': Size(320, 640), 'iPad': Size(1024, 1366)};

  for (final s in screens.entries) {
    for (final z in sizes.entries) {
      for (final b in Brightness.values) {
        testWidgets('${s.key} on a ${z.key}, ${b.name}', (t) async {
          t.view.physicalSize = z.value * 3;
          t.view.devicePixelRatio = 3;
          addTearDown(t.view.reset);
          await t.pumpWidget(MaterialApp(theme: buildPxTheme(b, Colors.blue), home: s.value()));
          await settle(t);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
          await settle(t);
          await t.pump(const Duration(seconds: 2));
        });
      }
    }
  }

  testWidgets('the Cloud switcher shows the four parts and moves between them', (t) async {
    var at = 0;
    await t.pumpWidget(MaterialApp(
      theme: buildPxTheme(Brightness.light, Colors.blue),
      home: Scaffold(body: StatefulBuilder(builder: (c, set) => CloudSwitcher(index: at, onChanged: (i) => set(() => at = i)))),
    ));
    for (final w in ['Files', 'Notes', 'Calendar', 'Passwords']) {
      expect(find.text(w), findsOneWidget);
    }
    await t.tap(find.text('Calendar'));
    await t.pumpAndSettle();
    expect(at, 2);
    expect(t.takeException(), isNull);
  });
}
