import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:peerx/core/lock/app_lock.dart';
import 'package:peerx/core/settings/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await SettingsService().init();
  });

  test('off until set up', () {
    expect(AppLock.instance.enabled, false);
    expect(AppLock.instance.locked, false);
  });

  test('the right PIN opens, a wrong one does not', () async {
    final l = AppLock.instance;
    await l.enable('123456');
    expect(l.enabled, true);
    expect(await l.tryPin('123456'), PinResult.ok);
    expect(await l.tryPin('654321'), PinResult.wrong);
    expect(await l.tryPin('123456'), PinResult.ok);
  });

  test('five wrong tries make the person wait, even for the right PIN', () async {
    final l = AppLock.instance;
    await l.enable('123456');
    for (var i = 0; i < 5; i++) {
      expect(await l.tryPin('000000'), PinResult.wrong);
    }
    expect(await l.waitLeft(), isNotNull);
    expect(await l.tryPin('123456'), PinResult.waiting);
  });

  test('a right PIN clears the count of wrong tries', () async {
    final l = AppLock.instance;
    await l.enable('123456');
    for (var i = 0; i < 4; i++) {
      await l.tryPin('000000');
    }
    expect(await l.tryPin('123456'), PinResult.ok);
    for (var i = 0; i < 4; i++) {
      expect(await l.tryPin('000000'), PinResult.wrong);
    }
    expect(await l.waitLeft(), isNull); // only 4 since the last good one
  });

  test('changing the PIN replaces the old one', () async {
    final l = AppLock.instance;
    await l.enable('123456');
    await l.changePin('111222');
    expect(await l.tryPin('123456'), PinResult.wrong);
    expect(await l.tryPin('111222'), PinResult.ok);
  });

  test('turning the lock off forgets the PIN', () async {
    final l = AppLock.instance;
    await l.enable('123456');
    await l.disable();
    expect(l.enabled, false);
    expect(l.locked, false);
    // With nothing set, no one is ever locked out.
    expect(await l.tryPin('999999'), PinResult.ok);
  });

  test('the PIN is not stored as typed', () async {
    final l = AppLock.instance;
    await l.enable('123456');
    const s = FlutterSecureStorage();
    final all = await s.readAll();
    expect(all.values.any((v) => v.contains('123456')), false);
    expect(all['applock_hash'], isNotNull);
    expect(all['applock_salt'], isNotNull);
  });
}
