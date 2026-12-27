import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:peerx/core/identity/identity_vault.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/core/wallet/btc_wallet.dart';
import 'package:peerx/core/wallet/eth_wallet.dart';
import 'package:peerx/core/wallet/pay_protocol.dart';
import 'package:peerx/core/wallet/transfer_qr.dart';
import 'package:peerx/core/wallet/wallet_keys.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const abandon = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    WalletKeys.instance.debugSetPhrase(abandon);
  });

  test('moving to a new phone: the code carries the wallet and the ID', () {
    final id = StoredIdentity(deviceId: 'a' * 32, publicKey: 'pub==', privateKey: 'priv==');
    final code = buildTransfer(phrase: abandon, identity: id);
    expect(code.startsWith(transferPrefix), true);
    final back = parseTransfer(code)!;
    expect(back.phrase, abandon);
    expect(back.identity.deviceId, 'a' * 32);
    expect(back.identity.publicKey, 'pub==');
    expect(back.identity.privateKey, 'priv==');
    // A code without a wallet still moves the ID.
    expect(parseTransfer(buildTransfer(identity: id))!.phrase, isNull);
    // QR codes stay small enough to scan.
    expect(code.length, lessThan(900));
  });

  test('the move code also carries the servers, and ignores bad ones', () {
    final id = StoredIdentity(deviceId: 'a' * 32, publicKey: 'pub==', privateKey: 'priv==');
    final back = parseTransfer(buildTransfer(identity: id, servers: ['wss://one.example.com', 'wss://two.example.com']))!;
    expect(back.servers, ['wss://one.example.com', 'wss://two.example.com']);
    expect(parseTransfer(buildTransfer(identity: id))!.servers, isEmpty);
  });

  test('move codes that are not move codes are refused', () {
    expect(parseTransfer('hello'), isNull);
    expect(parseTransfer('${transferPrefix}not-base64!!'), isNull);
    final short = StoredIdentity(deviceId: 'abc', publicKey: 'p', privateKey: 's');
    expect(parseTransfer(buildTransfer(identity: short)), isNull); // an ID must be 32 characters
  });

  test('more Ethereum addresses from the same phrase', () {
    final k = WalletKeys.instance;
    expect(k.ethKey(0).address.eip55Without0x.toLowerCase(), '9858effd232b4033e47d90003d41ec34ecaeda94');
    expect(k.ethKey(1).address.eip55With0x, isNot(k.ethKey(0).address.eip55With0x));
    expect(EthWallet.instance.addressAt(1), k.ethKey(1).address.eip55With0x);
    expect(EthWallet.instance.count, 1);
    expect(EthWallet.instance.owns(k.ethKey(0).address.eip55With0x), true);
    expect(EthWallet.instance.owns(k.ethKey(1).address.eip55With0x), false); // not made yet
  });

  test('more Bitcoin addresses from the same phrase', () async {
    final w = BtcWallet.instance;
    final l = w.receiveList();
    expect(l.length, 1);
    expect(l.first.address, 'bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu');
    await w.newAddress();
    final l2 = w.receiveList();
    expect(l2.length, 2);
    expect(l2[1].address, 'bc1qnjg0jd8228aq7egyzacy8cys3knf9xvrerkf9g');
    expect(w.selected, 1);
    expect(w.receiveAddress, 'bc1qnjg0jd8228aq7egyzacy8cys3knf9xvrerkf9g');
  });

  test('addresses can be deleted, but not the last one', () async {
    final w = BtcWallet.instance;
    await w.newAddress(); // now two: index 0 and 1, and 1 is in use
    expect(w.receiveList().length, 2);
    expect(await w.deleteAddress(1), isNull);
    expect(w.receiveList().map((a) => a.index), [0]);
    expect(w.selected, 0); // the one in use moved to what is left
    expect(await w.deleteAddress(0), isNotNull); // the last one stays
    await w.newAddress(); // a new one does not reuse the deleted number
    expect(w.receiveList().map((a) => a.index), [0, 2]);

    final e = EthWallet.instance;
    await e.newAddress();
    expect(e.visibleIndexes, [0, 1]);
    expect(await e.deleteAddress(0), isNull);
    expect(e.visibleIndexes, [1]);
    expect(e.selected, 1);
    expect(await e.deleteAddress(1), isNotNull);
  });

  test('token amounts show with their own decimals', () {
    expect(EthToken('0x1', 'USD Coin', 'USDC', 6, BigInt.from(12500000)).amount, '12.5');
    expect(EthToken('0x1', 'Tether', 'USDT', 6, BigInt.from(1)).amount, '0.000001');
    expect(EthToken('0x2', 'Dai', 'DAI', 18, BigInt.parse('2500000000000000000')).amount, '2.5');
    expect(EthToken('0x3', 'Odd', 'ODD', 0, BigInt.from(42)).amount, '42');
  });

  test('balance notes from older apps are still recognised (and ignored)', () {
    expect(parseBalance('\u0001peerx:bal:{"b":"5"}'), isNotNull);
    expect(parseBalance('hello'), isNull);
  });
}
