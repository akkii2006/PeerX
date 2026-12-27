import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/pay/pay_alerts.dart';
import 'package:peerx/core/pay/pay_protocol.dart';
import 'package:peerx/core/relay/control_messages.dart';
import 'package:peerx/core/split/split_store.dart';

void main() {
  test('PeerX Pay is gone: its answers from older apps never alert', () {
    final s = ppAnswerSignal('m', PpStatus.declined, paise: 50000);
    expect(wantsAlert(s), false);
    expect(controlAlert(s), isNull);
  });
  test('split notes alert only when marked', () {
    final quiet = '${controlPrefix}sx:${jsonEncode({'k': 'x', 'e': {'t': 'Dinner', 'a': 120000}})}';
    final loud = '${controlPrefix}sx:${jsonEncode({'k': 'x', 'e': {'t': 'Dinner', 'a': 120000}, 'g': 'G', 'nt': true})}';
    expect(wantsAlert(quiet), false);
    expect(wantsAlert(loud), true);
    expect(controlAlert(loud)!.body, 'PeerX Split: added "Dinner" ₹1,200');
    expect(controlAlert(loud)!.groupId, 'G');
  });
  test('nudge', () {
    final s = '${controlPrefix}sxn:${jsonEncode({'a': 25000, 'w': 'Goa trip'})}';
    expect(controlAlert(s)!.body, 'Nudge: you owe ₹250 for Goa trip');
  });
  test('typing and other notes never alert', () {
    expect(wantsAlert('${controlPrefix}typing'), false);
  });
  test('chapters keep their own balances', () {
    final l = Ledger();
    l.putChapter(const Chapter(id: 'c1', name: 'Goa', ver: 1, ts: 1));
    Expense e(String id, String ch) => Expense(id: id, ver: 1, del: false, title: 't', cat: 'food', by: 'a', total: 1000, ts: 1, paidBy: 'a', shares: const {'a': 500, 'b': 500}, ch: ch);
    l.putExpense(e('x1', 'c1'));
    l.putExpense(e('x2', ''));
    expect(l.net(chapter: 'c1')['b'], -500);
    expect(l.net()['b'], -1000);
    expect(Chapter.from(l.chapters['c1']!.toJson())!.name, 'Goa');
    expect(Expense.from(l.expenses['x1']!.toJson())!.ch, 'c1');
  });
}
