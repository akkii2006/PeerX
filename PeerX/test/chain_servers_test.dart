import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/core/wallet/chain_servers.dart';
import 'package:peerx/core/wallet/rates.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final reg = ChainServers.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    reg.load();
  });

  test('each wallet starts with good public servers', () {
    expect(reg.list(Coin.btc, true).length, greaterThanOrEqualTo(4));
    expect(reg.list(Coin.eth, true).length, greaterThanOrEqualTo(4));
    expect(reg.count, 3);
    expect(reg.auto, true);
  });

  test('the number used at once is limited to what was chosen', () async {
    expect(reg.active(Coin.btc, true).length, 3);
    await reg.setCount(1);
    expect(reg.active(Coin.btc, true).length, 1);
    await reg.setCount(9);
    expect(reg.count, 5);
  });

  test('the fastest working servers come first', () {
    final urls = reg.list(Coin.btc, true).map((s) => s.url).toList();
    reg.report(Coin.btc, true, urls[0], true, 900);
    reg.report(Coin.btc, true, urls[1], true, 100);
    reg.report(Coin.btc, true, urls[2], true, 400);
    final a = reg.active(Coin.btc, true, limit: 3).map((s) => s.url).toList();
    expect(a, [urls[1], urls[2], urls[0]]);
  });

  test('a server that fails three times in a row is skipped', () {
    final first = reg.list(Coin.eth, true).first.url;
    for (var i = 0; i < 3; i++) {
      reg.report(Coin.eth, true, first, false, 0);
    }
    expect(reg.list(Coin.eth, true).first.broken, true);
    expect(reg.active(Coin.eth, true).map((s) => s.url), isNot(contains(first)));
    // One good answer brings it back.
    reg.report(Coin.eth, true, first, true, 200);
    expect(reg.list(Coin.eth, true).first.broken, false);
  });

  test('switched-off servers are not used', () async {
    final l = reg.list(Coin.btc, true);
    await reg.setEnabled(Coin.btc, true, l[0].url, false);
    expect(reg.active(Coin.btc, true, limit: 9).map((s) => s.url), isNot(contains(l[0].url)));
    for (final x in l) {
      await reg.setEnabled(Coin.btc, true, x.url, false);
    }
    expect(reg.active(Coin.btc, true), isEmpty); // nothing switched on
  });

  test('only your own servers can be removed', () async {
    expect(await reg.remove(Coin.btc, true, reg.list(Coin.btc, true).first.url), false);
  });
}
