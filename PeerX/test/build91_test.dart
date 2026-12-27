// Build 91: Android live location keeps its connection in the background,
// and You > Privacy > Permissions.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:peerx/core/relay/relay_service.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/features/you/permissions_page.dart';
import 'package:peerx/main.dart' show AppLifecycleObserver;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    AppPrefs.instance.load();
  });

  group('live location in the background (Android)', () {
    tearDown(() {
      RelayService.holdForLocation = () => false;
      AppLifecycleObserver.isInForeground = true;
    });

    test('sharing keeps the connection when the app goes to the background, and coming back is as before', () async {
      final r = RelayService();
      RelayService.holdForLocation = () => true;
      AppLifecycleObserver.isInForeground = false;
      await r.suspend();
      expect(r.heldInBackground, true, reason: 'held open, not closed');
      AppLifecycleObserver.isInForeground = true;
      r.stayed();
      expect(r.heldInBackground, false);
    });

    test('when sharing stops in the background, the connection closes as usual', () async {
      final r = RelayService();
      RelayService.holdForLocation = () => true;
      AppLifecycleObserver.isInForeground = false;
      await r.suspend();
      expect(r.heldInBackground, true);
      RelayService.holdForLocation = () => false;
      await r.locationStopped();
      expect(r.heldInBackground, false);
      expect(r.isConnected, false);
    });

    test('not sharing: nothing is held, and nothing reconnects for location', () async {
      final r = RelayService();
      AppLifecycleObserver.isInForeground = false;
      await r.suspend();
      expect(r.heldInBackground, false);
      expect(await r.readyForLocation(), false);
    });
  });

  group('permissions', () {
    test('what each answer from the phone means', () {
      expect(permStateOf(PermissionStatus.granted), PermState.allowed);
      expect(permStateOf(PermissionStatus.limited), PermState.limited);
      expect(permStateOf(PermissionStatus.provisional), PermState.limited);
      expect(permStateOf(PermissionStatus.denied), PermState.notAllowed);
      expect(permStateOf(PermissionStatus.permanentlyDenied), PermState.off);
      expect(permStateOf(PermissionStatus.restricted), PermState.off);
    });

    test('the right rows for each phone', () {
      final ios = permItems(ios: true).map((i) => i.id).toList();
      final android = permItems(ios: false).map((i) => i.id).toList();
      expect(ios, containsAll(['notifications', 'camera', 'microphone', 'photos', 'location', 'biometrics', 'speech']));
      expect(ios, isNot(contains('install')));
      expect(android, containsAll(['notifications', 'camera', 'microphone', 'location', 'biometrics', 'install', 'alarms', 'fullscreen', 'battery']));
      expect(android, isNot(contains('photos')));
      expect(android, isNot(contains('calllog')), reason: 'only with calls in phone history on');
    });

    testWidgets('not asked: the pop-up; already answered: Settings; the switches show the real state', (t) async {
      var settings = 0, asked = 0;
      var cam = PermState.notAllowed;
      var mic = PermState.notAllowed; // already refused: the phone won't show anything
      Future<void> slowAsk() async {
        asked++;
        await Future<void>.delayed(const Duration(seconds: 1)); // a person answering
        cam = PermState.allowed;
      }

      final items = [
        PermItem(id: 'camera', title: 'Camera', reason: 'r', icon: CupertinoIcons.camera, color: Colors.grey, read: () async => cam, ask: slowAsk),
        PermItem(id: 'mic', title: 'Microphone', reason: 'r', icon: CupertinoIcons.mic, color: Colors.grey, read: () async => mic, ask: () async => asked++),
        PermItem(id: 'loc', title: 'Location', reason: 'r', icon: CupertinoIcons.location, color: Colors.grey, read: () async => PermState.off, ask: () async => asked++),
      ];
      await t.pumpWidget(MaterialApp(theme: buildPxTheme(Brightness.light, Colors.blue), home: PermissionsPage(items: items, openSettings: () async => settings++)));
      await t.pumpAndSettle();
      expect(t.widget<CupertinoSwitch>(find.byKey(const ValueKey('perm-switch-camera'))).value, false);
      expect(find.text('Off'), findsOneWidget);

      // Not asked: the pop-up.
      await t.runAsync(() async {
        await t.tap(find.byKey(const ValueKey('perm-camera')));
        await Future<void>.delayed(const Duration(milliseconds: 1300));
      });
      await t.pumpAndSettle();
      expect(asked, 1);
      expect(settings, 0);
      expect(t.widget<CupertinoSwitch>(find.byKey(const ValueKey('perm-switch-camera'))).value, true);

      // Asked before and refused: nothing shows, so Settings.
      await t.runAsync(() async {
        await t.tap(find.byKey(const ValueKey('perm-mic')));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await t.pumpAndSettle();
      expect(settings, 1);

      // Off, or allowed: Settings (only the phone can change it).
      await t.runAsync(() async {
        await t.tap(find.byKey(const ValueKey('perm-loc')));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await t.tap(find.byKey(const ValueKey('perm-switch-camera')));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await t.pumpAndSettle();
      expect(settings, 3);
      expect(asked, 2, reason: 'the "off" one is never asked');
    });
  });
}
