import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/wallet/eth_wallet.dart';
import 'package:peerx/core/wallet/pay_uri.dart';
import 'package:peerx/core/wallet/rates.dart';

void main() {
  test('Ether amounts convert both ways', () {
    expect(EthWallet.fromEth('0.05'), BigInt.parse('50000000000000000'));
    expect(EthWallet.fromEth('1,5'), BigInt.parse('1500000000000000000'));
    expect(EthWallet.fromEth('abc'), isNull);
    expect(EthWallet.fromEth('1.0000000000000000001'), isNull);
    expect(EthWallet.toEth(BigInt.parse('50000000000000000')), '0.05');
    expect(EthWallet.toEth(BigInt.from(10).pow(18)), '1');
    expect(Rates.btc(150000), '0.0015');
    expect(Rates.btc(100000000), '1');
  });

  test('Ethereum addresses are checked', () {
    expect(EthWallet.isAddress('0x9858EfFD232B4033E47d90003D41EC34EcaEda94'), true);
    expect(EthWallet.isAddress('0x9858effd232b4033e47d90003d41ec34ecaeda94'), true);
    expect(EthWallet.isAddress('0x9858EfFD232B4033E47d90003D41EC34EcaEdA94'), false); // wrong checksum
    expect(EthWallet.isAddress('0x1234'), false);
  });

  test('payment QR codes are read', () {
    final b = parsePayTarget('bitcoin:bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu?amount=0.001&label=Lunch')!;
    expect(b.coin, Coin.btc);
    expect(b.address, 'bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu');
    expect(b.amount, BigInt.from(100000));
    final e = parsePayTarget('ethereum:0x9858EfFD232B4033E47d90003D41EC34EcaEda94@1?value=50000000000000000')!;
    expect(e.coin, Coin.eth);
    expect(e.amount, BigInt.parse('50000000000000000'));
    expect(parsePayTarget('0x9858EfFD232B4033E47d90003D41EC34EcaEda94')!.coin, Coin.eth);
    expect(parsePayTarget('bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu')!.coin, Coin.btc);
    expect(parsePayTarget('https://example.com'), isNull);
    expect(parsePayTarget('hello'), isNull);
  });

  test('links round-trip', () {
    final u = bitcoinUri('bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu', sats: BigInt.from(150000));
    expect(u, 'bitcoin:bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu?amount=0.0015');
    expect(parsePayTarget(u)!.amount, BigInt.from(150000));
    final e = ethereumUri('0x9858EfFD232B4033E47d90003D41EC34EcaEda94', wei: BigInt.from(5));
    expect(parsePayTarget(e)!.amount, BigInt.from(5));
    // A link for another network is refused, never paid on Ethereum.
    expect(parsePayTarget(ethereumUri('0x9858EfFD232B4033E47d90003D41EC34EcaEda94', wei: BigInt.from(5), chainId: 11155111)), isNull);
    expect(parsePayTarget('ethereum:0x9858EfFD232B4033E47d90003D41EC34EcaEda94@1?value=2.5e18')!.amount, BigInt.parse('2500000000000000000'));
    // Exact amounts, no rounding.
    expect(parsePayTarget('bitcoin:bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu?amount=0.29')!.amount, BigInt.from(29000000));
    expect(parsePayTarget('bitcoin:bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu?amount=0.123456789')!.amount, isNull);
  });
}
