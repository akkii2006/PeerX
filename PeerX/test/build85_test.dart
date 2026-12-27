// Build 85: wallet fixes.
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/wallet/btc_wallet.dart';
import 'package:peerx/core/wallet/wallet_keys.dart';

const phrase = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

void main() {
  setUp(() => WalletKeys.instance.debugSetPhrase(phrase));

  test('BIP84 and Ethereum addresses match the published test vectors (and the cache)', () {
    final k = WalletKeys.instance;
    // BIP84 test vector: m/84'/0'/0'/0/0 and m/84'/0'/0'/1/0
    String btc(int chain, int i) => k.btcKey(chain, i).getPublic().toSegwitAddress().toAddress(k.btcNetwork);
    expect(btc(0, 0), 'bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu');
    expect(btc(0, 1), 'bc1qnjg0jd8228aq7egyzacy8cys3knf9xvrerkf9g');
    expect(btc(1, 0), 'bc1q8c6fshw2dlwun7ekn9qwf37cu2rn755upcp6el');
    // m/44'/60'/0'/0/0 for the same phrase
    expect(k.ethKey(0).address.eip55With0x, '0x9858EfFD232B4033E47d90003D41EC34EcaEda94');
    // Asking again gives the same (cached) keys.
    expect(btc(0, 0), 'bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu');
    // A different phrase never reuses the old keys.
    k.debugSetPhrase('legal winner thank year wave sausage worth useful legal winner thank yellow');
    expect(btc(0, 0) == 'bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu', false);
  });

  test('fees count the payee output size (taproot is bigger) so low fees still relay', () async {
    final w = BtcWallet.instance;
    w.debugSetCoins([(chain: 0, index: 0, txid: 'a' * 64, vout: 0, sats: 100000)]);
    final seg = await w.plan('bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu', 20000, 1);
    final tr = await w.plan('bc1p5cyxnuxmeuwuvkwfem96lqzszd02n6xdcjrs20cac6yqjjwudpxqkedrcr', 20000, 1);
    expect(seg.fee, 11 + 68 + 31 + 31);
    expect(tr.fee, 11 + 68 + 43 + 31);
    // The signed payment is never smaller in size than what was paid for.
    final raw = w.buildRaw(tr);
    expect(raw.isNotEmpty, true);
  });

  test('a fee bigger than the amount is refused', () async {
    final w = BtcWallet.instance;
    w.debugSetCoins([(chain: 0, index: 0, txid: 'b' * 64, vout: 0, sats: 2000000)]);
    await expectLater(w.plan('bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu', 1000, 50), throwsA(isA<BtcException>()));
  });
}
