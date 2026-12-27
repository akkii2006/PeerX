import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/relay/control_messages.dart';
import 'package:peerx/core/pay/pay_protocol.dart';

void main() {
  profilePayTests();
  paidNoticeTests();
  idTests();
  test('rupees groups the Indian way', () {
    expect(rupees(100), '₹1');
    expect(rupees(12345), '₹123.45');
    expect(rupees(123456700), '₹12,34,567');
    expect(rupees(10000000), '₹1,00,000');
  });
  test('parseRupees', () {
    expect(parseRupees('1,200.5'), 120050);
    expect(parseRupees('abc'), isNull);
    expect(parseRupees('1.234'), isNull);
  });
  test('card round trips and rejects bad ones', () {
    const c = PpCard(paise: 25000, payeeName: 'A', payId: 'a.b@bank', note: 'dinner');
    final back = parsePp(ppMessage(c))!;
    expect(back.paise, 25000);
    expect(back.payId, 'a.b@bank');
    expect(parsePp(ppMessage(const PpCard(paise: 50, payeeName: 'A', payId: 'a@bank'))), isNull);
    expect(parsePp(ppMessage(const PpCard(paise: 500, payeeName: 'A', payId: 'bad id'))), isNull);
  });
  test('answers', () {
    final s = ppAnswerSignal('m1', PpStatus.paid, ref: '123456789012');
    final a = parsePpAnswer(s)!;
    expect(a.status, PpStatus.paid);
    expect(a.ref, '123456789012');
    expect(parsePpAnswer('hello'), isNull);
  });
}

void idTests() {
  test('payment id note', () {
    final n = parsePpId(ppIdSignal('ab@bank', 'A'))!;
    expect(n.id, 'ab@bank');
    expect(parsePpId(ppIdSignal('', 'A'))!.id, '');
    expect(parsePpId(ppIdSignal('bad id', 'A')), isNull);
    final c = parsePp(ppMessage(const PpCard(paise: 500, payeeName: 'A', payId: 'ab@bank', pay: true, status: PpStatus.paid)))!;
    expect(c.pay, true);
  });
}

void paidNoticeTests() {
  test('a payment made elsewhere can have no payment ID, a request cannot', () {
    final pay = parsePp(ppMessage(const PpCard(paise: 5000, payeeName: 'A', payId: '', pay: true, status: PpStatus.paid, splitConv: 'g#c')));
    expect(pay, isNotNull);
    expect(pay!.splitConv, 'g#c');
    expect(parsePp(ppMessage(const PpCard(paise: 5000, payeeName: 'A', payId: ''))), isNull);
  });
}

void profilePayTests() {
  test('payment details ride in the profile note', () {
    final note = profileSignal(version: 5, mood: '', pay: {'id': 'ab@bank', 'n': 'A'});
    final p = parseProfilePay(note)!;
    expect(p.id, 'ab@bank');
    expect(p.off, false);
    expect(parseProfile(note), isNotNull); // the profile itself still reads
    expect(parseProfilePay(profileSignal(version: 5, mood: '', pay: {'id': '', 'n': 'A', 'off': true}))!.off, true);
    expect(parseProfilePay(profileSignal(version: 5, mood: '')), isNull);
  });
}
