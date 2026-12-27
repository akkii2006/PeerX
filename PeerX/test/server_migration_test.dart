import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:peerx/core/server/server_keys.dart';
import 'package:peerx/core/server/server_migration.dart';
import 'package:peerx/core/server/server_registry.dart';
import 'package:peerx/core/settings/settings_service.dart';

// A real notice produced by the relay's own `migrate` command (src/migrate.ts),
// so this checks the relay and the app agree on the signature.
const _key = 'vRX9TR/asijRI5u5goOEkuKQI81w9cf/LI+APvO/7TI=';
const _payload =
    '{"v":1794060701,"m":"replace","u":"wss://new-relay.example.com","k":"$_key","s":"$_key"}';
const _sig =
    'BNvgjfoWu4HdZAELPN+uucUv3ZXE0tdfATjXxsSHzN3+2mY8YV7mSnCKbqz3lu2XlSfDVQ/TXQmHKO7lpMNQDw==';
const _link = 'wss://old-relay.example.com';
const _now = 1794060800;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    ServerKeys.instance.reset();
    ServerRegistry.instance.load();
  });

  group('signed move notices', () {
    test('a real notice from the relay verifies', () async {
      expect(await ServerMigration.verify(_payload, _sig, _key), true);
    });

    test('a changed notice does not verify', () async {
      final tampered = _payload.replaceFirst('new-relay', 'evil-relay');
      expect(await ServerMigration.verify(tampered, _sig, _key), false);
    });

    test('a notice signed by some other key does not verify', () async {
      const other = 'FcNeZFNZYFjVYP/giSG3M/Mz1sSXcGOt+eOYlXyZRGI=';
      expect(await ServerMigration.verify(_payload, _sig, other), false);
    });

    test('garbage never throws', () async {
      expect(await ServerMigration.verify('x', 'not base64!', _key), false);
      expect(await ServerMigration.verify(_payload, _sig, 'short'), false);
    });

    test('accepted only for a server whose key is remembered', () async {
      expect(await ServerMigration.check(_link, _payload, _sig, nowSeconds: _now), isNull);
      await ServerKeys.instance.observe(_link, _key);
      final n = await ServerMigration.check(_link, _payload, _sig, nowSeconds: _now);
      expect(n, isNotNull);
      expect(n!.mode, 'replace');
      expect(n.url, 'wss://new-relay.example.com');
      expect(n.newKey, _key);
    });

    test('refused when the server is not the one that signed it', () async {
      await ServerKeys.instance.observe(_link, 'FcNeZFNZYFjVYP/giSG3M/Mz1sSXcGOt+eOYlXyZRGI=');
      expect(await ServerMigration.check(_link, _payload, _sig, nowSeconds: _now), isNull);
    });

    test('an old or repeated notice is ignored', () async {
      await ServerKeys.instance.observe(_link, _key);
      await ServerKeys.instance.setVersion(_link, 1794060701);
      expect(await ServerMigration.check(_link, _payload, _sig, nowSeconds: _now), isNull);
    });

    test('a notice dated far in the future is ignored', () async {
      await ServerKeys.instance.observe(_link, _key);
      expect(await ServerMigration.check(_link, _payload, _sig, nowSeconds: 1000), isNull);
    });

    test('the first key seen is kept; a different one is flagged', () async {
      expect(await ServerKeys.instance.observe(_link, _key), true);
      expect(await ServerKeys.instance.observe(_link, _key), true);
      expect(await ServerKeys.instance.observe(_link, 'FcNeZFNZYFjVYP/giSG3M/Mz1sSXcGOt+eOYlXyZRGI='), false);
      expect(ServerKeys.instance.pinned(_link), _key);
    });

    test('bad modes and addresses are refused', () {
      expect(ServerMigration.parse('{"v":1,"m":"wipe","u":"wss://a.example.com","k":"x","s":"y"}'), isNull);
      expect(ServerMigration.parse('{"v":1,"m":"replace","u":"ws://a.example.com","k":"x","s":"y"}'), isNull);
      expect(ServerMigration.parse('not json'), isNull);
    });
  });

  group('moving the default server', () {
    const next = 'wss://new-relay.example.com';

    test('replacing makes the new address the default and keeps the old one for a while', () async {
      final r = ServerRegistry.instance;
      await r.replaceDefault(next);
      expect(r.defaultUrl, next);
      expect(r.entries.first.url, next);
      expect(r.entries.first.name, 'Default Server');
      expect(r.entries.first.isDefault, true);
      final old = r.byUrl(kDefaultServerUrl)!;
      expect(old.name, 'Previous server');
      expect(old.isDefault, false);
      expect(old.enabled, true);
      expect(r.isManaged(kDefaultServerUrl), true); // address not shown
      expect(r.movedOn, isNotNull);
    });

    test('an invite names the new default (older built-in defaults would not find it)', () async {
      final r = ServerRegistry.instance;
      await r.replaceDefault(next);
      await r.setEnabled(kDefaultServerUrl, false);
      expect(r.forInvite(), [next]);
    });

    test('the move survives a restart', () async {
      final r = ServerRegistry.instance;
      await r.replaceDefault(next);
      r.load();
      expect(r.defaultUrl, next);
      expect(r.entries.first.isDefault, true);
      expect(r.byUrl(kDefaultServerUrl)!.name, 'Previous server');
    });

    test('the old default goes after 30 days, but never the last server', () async {
      final r = ServerRegistry.instance;
      await r.replaceDefault(next);
      r.sweepRetired();
      expect(r.byUrl(kDefaultServerUrl), isNotNull); // too soon
      // Pretend the 30 days are up.
      final past = DateTime.now().millisecondsSinceEpoch - 1000;
      await SettingsService().putString('server_retire', '{"$kDefaultServerUrl":$past}');
      r.load();
      expect(r.byUrl(kDefaultServerUrl), isNull);
      expect(r.entries.length, 1);
      expect(r.entries.first.url, next);
    });

    test('a backup is added alongside, the default stays', () async {
      final r = ServerRegistry.instance;
      await r.addBackup(next);
      expect(r.defaultUrl, kDefaultServerUrl);
      expect(r.byUrl(next)!.name, 'Backup server');
      expect(r.enabledUrls, [kDefaultServerUrl, next]);
      await r.addBackup(next); // again: no duplicate
      expect(r.entries.length, 2);
    });

    test('replacing with an address already in the list does not duplicate it', () async {
      final r = ServerRegistry.instance;
      await r.add(next, 'Mine');
      await r.replaceDefault(next);
      expect(r.entries.where((e) => e.url == next).length, 1);
      expect(r.entries.first.name, 'Default Server');
    });

    test('a removed previous server is not brought back by the sweep', () async {
      final r = ServerRegistry.instance;
      await r.replaceDefault(next);
      expect(await r.remove(kDefaultServerUrl), true); // no longer the default, so it can go
      expect(r.byUrl(kDefaultServerUrl), isNull);
    });
  });
}
