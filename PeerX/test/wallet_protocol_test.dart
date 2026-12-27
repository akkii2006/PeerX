import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/messages/reply.dart';
import 'package:peerx/core/relay/control_messages.dart';
import 'package:peerx/core/wallet/pay_protocol.dart';
import 'package:peerx/core/wallet/rates.dart';

void main() {
  final card = PayCard(
    kind: PayKind.request,
    coin: Coin.btc,
    amount: BigInt.from(150000),
    address: 'bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu',
    real: false,
    note: 'Lunch',
  );

  test('a payment card round-trips', () {
    final back = parsePay(payMessage(card))!;
    expect(back.kind, PayKind.request);
    expect(back.coin, Coin.btc);
    expect(back.amount, BigInt.from(150000));
    expect(back.address, card.address);
    expect(back.real, false);
    expect(back.note, 'Lunch');
    expect(back.status, PayStatus.open);
    final paid = parsePay(payMessage(card.copyWith(status: PayStatus.sent, tx: 'abc')))!;
    expect(paid.status, PayStatus.sent);
    expect(paid.tx, 'abc');
  });

  test('bad cards are ignored', () {
    expect(parsePay('hello'), isNull);
    expect(parsePay('${payPrefix}not json'), isNull);
    expect(parsePay('${payPrefix}{"k":"request","c":"btc","a":"0","ad":"x","r":false}'), isNull); // zero amount
    expect(parsePay('${payPrefix}{"k":"request","c":"doge","a":"5","ad":"x","r":false}'), isNull);
  });

  test('chat previews describe the card', () {
    expect(messagePreview(payMessage(card)), 'Payment request (Bitcoin)');
  });

  test('wallet notes round-trip', () {
    const info = WalletInfo(on: true, real: false, btc: 'tb1qabc', eth: '0x9858EfFD232B4033E47d90003D41EC34EcaEda94');
    final back = parseWallet(walletSignal(info))!;
    expect(back.on, true);
    expect(back.real, false);
    expect(back.addressFor(Coin.btc), 'tb1qabc');
    expect(back.addressFor(Coin.eth), '0x9858EfFD232B4033E47d90003D41EC34EcaEda94');
    expect(parseWallet('${controlPrefix}wallet:garbage'), isNull);
    expect(const WalletInfo(on: false, real: false).any, false);
  });

  test('answers to a request round-trip and reject junk', () {
    final s = payAnswerSignal('req1', PayStatus.sent, tx: 'deadbeef');
    final a = parsePayAnswer(s)!;
    expect(a.requestId, 'req1');
    expect(a.status, PayStatus.sent);
    expect(a.tx, 'deadbeef');
    expect(parsePayAnswer(payAnswerSignal('req1', PayStatus.declined))!.status, PayStatus.declined);
    // A payer can't mark something "done"; only the network check does that.
    expect(parsePayAnswer('${controlPrefix}payans:{"m":"x","s":"done"}'), isNull);
    expect(parsePayAnswer('${controlPrefix}payans:{"m":"","s":"sent"}'), isNull);
  });
}
