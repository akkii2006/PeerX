import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:peerx/core/identity/add_link.dart';
import 'package:peerx/core/relay/control_messages.dart';
import 'package:peerx/core/server/server_registry.dart';
import 'package:peerx/core/settings/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    ServerRegistry.instance.load();
  });

  test('starts with the Default Server on', () {
    final e = ServerRegistry.instance.entries;
    expect(e.length, 1);
    expect(e.first.name, 'Default Server');
    expect(e.first.enabled, true);
    expect(ServerRegistry.instance.forInvite(), isEmpty);
  });

  test('the Default Server can be switched off but never removed', () async {
    final r = ServerRegistry.instance;
    expect(await r.add('wss://mine.example.com', 'Mine'), isNull);
    expect(await r.remove(kDefaultServerUrl), false);
    expect(await r.setEnabled(kDefaultServerUrl, false), true);
    expect(r.byUrl(kDefaultServerUrl)!.enabled, false);
    expect(r.enabledUrls, ['wss://mine.example.com']);
  });

  test('the last server on cannot be switched off', () async {
    final r = ServerRegistry.instance;
    expect(await r.setEnabled(kDefaultServerUrl, false), false);
    expect(r.enabledUrls, [kDefaultServerUrl]);
  });

  test('removing the only enabled own server turns the default back on', () async {
    final r = ServerRegistry.instance;
    await r.add('wss://mine.example.com', 'Mine');
    await r.setEnabled(kDefaultServerUrl, false);
    expect(await r.remove('wss://mine.example.com'), true);
    expect(r.enabledUrls, [kDefaultServerUrl]);
  });

  test('addresses are checked and tidied; duplicates refused', () async {
    final r = ServerRegistry.instance;
    expect(await r.add('http://nope', ''), isNotNull);
    expect(await r.add('wss://Mine.Example.com/', 'x'), isNull);
    expect(await r.add('wss://mine.example.com', 'y'), isNotNull);
    expect(ServerRegistry.normalize('wss://a.b:8443'), 'wss://a.b:8443');
    expect(ServerRegistry.normalize('ws://a.b'), isNull);
    // https:// is the same server as wss://, and a bare host works too.
    expect(ServerRegistry.normalize('https://Relay.Example.com/'), 'wss://relay.example.com');
    expect(ServerRegistry.normalize('https://relay.example.com:8443'), 'wss://relay.example.com:8443');
    expect(ServerRegistry.normalize('relay.example.com'), 'wss://relay.example.com');
    expect(ServerRegistry.normalize('http://relay.example.com'), isNull);
    expect(ServerRegistry.normalize('hello'), isNull);
    expect(ServerRegistry.normalize('wss://my-lan-server'), 'wss://my-lan-server');
    expect(ServerRegistry.normalize('two words.com'), isNull);
  });

  test('priority follows the list order', () async {
    final r = ServerRegistry.instance;
    await r.add('wss://a.example.com', 'A');
    await r.move(1, 0);
    expect(r.priorityOf('wss://a.example.com'), 0);
    expect(r.priorityOf(kDefaultServerUrl), 1);
  });

  test('a contact\'s servers are cleaned and stored', () async {
    final c = ContactServers.instance;
    expect(await c.set('abc', ['wss://x.example.com', 'http://bad', 'wss://x.example.com']), true);
    expect(c.of('abc'), ['wss://x.example.com']);
    expect(await c.set('abc', ['http://bad']), false);
  });

  test('invite links carry the servers and old links still parse', () {
    final link = buildAddLink('a' * 32, 'Sam', servers: ['wss://x.example.com', 'wss://y.example.com']);
    final t = parseAddLink(link)!;
    expect(t.deviceId, 'a' * 32);
    expect(t.servers, ['wss://x.example.com', 'wss://y.example.com']);
    final plain = parseAddLink(buildAddLink('b' * 32, 'Sam'))!;
    expect(plain.servers, isEmpty);
  });

  test('the servers note round-trips and rejects junk', () {
    final note = serversSignal(['wss://x.example.com']);
    expect(parseServers(note), ['wss://x.example.com']);
    expect(parseServers('${controlPrefix}servers:not json'), isNull);
    expect(parseServers('hello'), isNull);
  });
}
