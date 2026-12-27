import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/wallet/btc_proof.dart';

// A real mainnet transaction, its proof, and the block header, from block 974860.
const txid = 'c156fc8018a5fbe4c18ac1b6cdf452a90b36addeac71cda0ff0c80fb02fea698';
const merkle = [
  '7975be9d28cd99349ae357f7e5bc945740968c47898f65985bf180672f6e13ad',
  '0a99485a72263fe6a2cd6702adc0df39df48d7707118bc212dd6dc9009858f0b',
  '8befb72ee97413b565d2701a62de735352bfc0d888da3c40818741ab5f9cc58a',
  'ead85b137b8f18ac2051a2aae3b349add9d4b8b28866db71b5d49013d4a0698f',
  'e1942231d08a431db0b36600c6d6631e14924cd799650aa5b5f3ad98fee6c796',
  '0b4870a271cd1744fc1556ae18378bd6cc57434a39482328daec64fd0f3022a7',
  'dadf134e31ee18591895d252d2d08d1f6172b27cf529deb5fe4abce549ce3b3e',
  'baa002df333f6d5771db3e1462b2ae8d5ba3bcc9a9b78b35e17bdc602d210421',
  'a0225caa515256b3a8dde1e3f0f64428ccc624860b03679bd6a9adbbecf6100b',
  '8dcba47d2d4eca93679adaae9952f201f5e44037b682b0f70f9fd879cd31c91b',
  'eded9bc356e4840500e2f4212b36a9abd9251b6c1f43c3e76b1f5ab0dd90c39b',
];
const header = '00e01620d51d673159d5ace43571f9d1c3b14e7331b4c2869eba0000000000000000000074df7c9ca8413dd38f3a587c8b62d11eca02db3484028ee9b801cb4f302aee3c6345ee6aace501170d89010f';
const blockHash = '00000000000000000000ea1989e11a5a2640f84ca84546581ef21c5142655b0a';
const root = '3cee2a304fcb01b8e98e028434db02ca1ed1628b7c583a8fd33d41a89c7cdf74';

void main() {
  test('a real header parses and has real work', () {
    final h = BtcProof.parseHeader(header)!;
    expect(h.hash, blockHash);
    expect(h.merkleRoot, root);
    expect(BtcProof.hasWork(h.hash, h.bits), true);
    expect(BtcProof.hasWork('f' * 64, h.bits), false);
  });

  test('a payment is proven inside the block', () {
    expect(BtcProof.merkleRoot(txid, merkle, 3), root);
  });

  test('a wrong payment, position or path does not prove', () {
    expect(BtcProof.merkleRoot('${txid.substring(0, 63)}0', merkle, 3), isNot(root));
    expect(BtcProof.merkleRoot(txid, merkle, 2), isNot(root));
    expect(BtcProof.merkleRoot(txid, merkle.reversed.toList(), 3), isNot(root));
  });

  test('headers that are not headers are refused', () {
    expect(BtcProof.parseHeader('abcd'), isNull);
    expect(BtcProof.parseHeader('z' * 160), isNull);
  });

  test('difficulty sanity', () {
    final h = BtcProof.parseHeader(header)!;
    expect(BtcProof.similarDifficulty(h.bits, h.bits), true);
    expect(BtcProof.similarDifficulty(h.bits, 0x1d00ffff), false); // the minimum difficulty is far off
  });
}
