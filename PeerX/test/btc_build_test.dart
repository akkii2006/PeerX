import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/blockchain_utils.dart' show BytesUtils;
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/wallet/btc_wallet.dart';
import 'package:peerx/core/wallet/wallet_keys.dart';

void main() {
  const abandon = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
  final txid = 'a' * 64;

  setUp(() {
    WalletKeys.instance.debugSetPhrase(abandon);
  });

  test('a payment is built and signed offline', () async {
    final w = BtcWallet.instance;
    w.debugSetCoins([(chain: 0, index: 0, txid: txid, vout: 0, sats: 100000)]);
    final to = w.state.value.receiveAddress.isEmpty ? 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4' : w.state.value.receiveAddress;
    final plan = await w.plan('bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4', 30000, 5);
    expect(plan.sats, 30000);
    expect(plan.fee, 5 * (11 + 68 + 62)); // one input, two outputs
    expect(plan.change, isNotNull);
    final raw = w.buildRaw(plan);
    expect(raw.length, greaterThan(200));
    expect(raw.startsWith('02000000'), true); // version 2
    // The transaction reads back with the amounts we asked for.
    final tx = BtcTransaction.deserialize(BytesUtils.fromHexString(raw));
    expect(tx.inputs.length, 1);
    expect(tx.outputs.length, 2);
    final amounts = tx.outputs.map((o) => o.amount.toInt()).toList()..sort();
    expect(amounts, [30000, 100000 - 30000 - plan.fee]);
    expect(to.isNotEmpty, true);
  });

  test('sending everything leaves no change', () async {
    final w = BtcWallet.instance;
    w.debugSetCoins([
      (chain: 0, index: 0, txid: txid, vout: 0, sats: 60000),
      (chain: 1, index: 0, txid: 'b' * 64, vout: 1, sats: 40000),
    ]);
    final plan = await w.plan('bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4', 0, 10, all: true);
    expect(plan.change, isNull);
    expect(plan.sats + plan.fee, 100000);
    final tx = BtcTransaction.deserialize(BytesUtils.fromHexString(w.buildRaw(plan)));
    expect(tx.inputs.length, 2);
    expect(tx.outputs.length, 1);
  });

  paperWalletTests();

  test('bad addresses and amounts are refused', () async {
    final w = BtcWallet.instance;
    w.debugSetCoins([(chain: 0, index: 0, txid: txid, vout: 0, sats: 100000)]);
    expect(() => w.plan('not-an-address', 1000, 5), throwsA(isA<BtcException>()));
    expect(() => w.plan('bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4', 100, 5), throwsA(isA<BtcException>())); // dust
    expect(() => w.plan('bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4', 200000, 5), throwsA(isA<BtcException>())); // too much
    // A test-network address is not valid here.
    expect(() => w.plan('tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx', 1000, 5), throwsA(isA<BtcException>()));
  });
}

void paperWalletTests() {
  test('a paper wallet key (old style address) signs a sweep', () {
    const net = BitcoinNetwork.testnet;
    final key = ECPrivate.fromHex('0000000000000000000000000000000000000000000000000000000000000001');
    final wif = key.toWif(network: net);
    final again = ECPrivate.fromWif(wif, netVersion: net.wifNetVer);
    expect(again.toHex(), key.toHex());
    // Both forms of the famous key "1" decode to the same private key.
    for (final w in ['KwDiBf89QgGbjEhKnhXJuH7LrciVrZi3qYjgd9M7rFU73sVHnoWn', '5HpHagT65TZzG1PH3CSu63k8DbpvD8s5ip4nEB3kEsreAnchuDf']) {
      expect(ECPrivate.fromWif(w, netVersion: BitcoinNetwork.mainnet.wifNetVer).toHex(), key.toHex());
    }
    for (final mode in [PublicKeyType.compressed, PublicKeyType.uncompressed]) {
      final pub = key.getPublic();
      final addr = pub.toAddress(mode: mode);
      final utxo = UtxoWithAddress(
        utxo: BitcoinUtxo(txHash: 'c' * 64, value: BigInt.from(50000), vout: 0, scriptType: P2pkhAddressType.p2pkh, blockHeight: 0),
        ownerDetails: UtxoAddressDetails(publicKey: pub.toHex(mode: mode), address: addr),
      );
      final dest = pub.toSegwitAddress();
      final builder = BitcoinTransactionBuilder(
        outPuts: [BitcoinOutput(address: dest, value: BigInt.from(48000))],
        fee: BigInt.from(2000),
        network: net,
        utxos: [utxo],
        enableRBF: true,
      );
      final tx = builder.buildTransaction((d, u, p, s) => key.signECDSA(d, sighash: s));
      final back = BtcTransaction.deserialize(BytesUtils.fromHexString(tx.serialize()));
      expect(back.inputs.length, 1);
      expect(back.outputs.single.amount.toInt(), 48000);
    }
  });
}
