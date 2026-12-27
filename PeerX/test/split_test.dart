import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/split/split_math.dart';
import 'package:peerx/core/split/split_store.dart';

void main() {
  taxTests();
  test('equal split adds up', () {
    final r = splitEqual(10000, ['a', 'b', 'c']);
    expect(r.values.fold<int>(0, (a, b) => a + b), 10000);
    expect(r.values.toSet(), {3334, 3333});
  });
  test('percent and shares add up', () {
    expect(splitPercent(999, {'a': 3333, 'b': 3333, 'c': 3334}).values.fold<int>(0, (a, b) => a + b), 999);
    final s = splitShares(1000, {'a': 1, 'b': 2});
    expect(s['a']! + s['b']!, 1000);
    expect(s['b'], greaterThan(s['a']!));
  });
  test('simplify settles everyone with few payments', () {
    final d = simplify({'a': 5000, 'b': -2000, 'c': -3000});
    expect(d.length, 2);
    final net = <String, int>{'a': 5000, 'b': -2000, 'c': -3000};
    for (final x in d) {
      net[x.from] = net[x.from]! + x.paise;
      net[x.to] = net[x.to]! - x.paise;
    }
    expect(net.values.every((v) => v == 0), true);
  });
  test('ledger: newest edit wins, delete sticks, settlement counts', () {
    final l = Ledger();
    Expense e(int v, int total, {bool del = false, int ts = 1}) => Expense(id: 'e', ver: v, del: del, title: 't', cat: 'food', by: 'a', total: total, ts: ts, paidBy: 'a', shares: {'a': total ~/ 2, 'b': total - total ~/ 2});
    l.putExpense(e(1, 1000));
    l.putExpense(e(2, 2000));
    expect(l.putExpense(e(1, 500)), false);
    expect(l.net()['a'], 1000);
    l.putSettlement(const Settlement(id: 's', from: 'b', to: 'a', paise: 1000, ts: 1));
    expect(l.net().isEmpty, true);
    l.putExpense(e(3, 2000, del: true));
    expect(l.liveExpenses(), isEmpty);
  });
  test('bad expenses rejected', () {
    expect(Expense.from({'i': 'x', 'v': 1, 't': 't', 'a': 1000, 'ts': 1, 'p': 'a', 'sh': {'a': 1}}), isNull);
  });
}

void taxTests() {
  test('tax and discount', () {
    expect(afterTaxAndDiscount(10000, taxBp: 1800), 11800);
    expect(afterTaxAndDiscount(10000, discBp: 1000), 9000);
    expect(afterTaxAndDiscount(10000, taxBp: 500, discBp: 1000), 9450);
    expect(parsePercent('18'), 1800);
    expect(parsePercent('12.5'), 1250);
    expect(parsePercent(''), 0);
    expect(parsePercent('101'), isNull);
    expect(percentText(1250), '12.5');
  });
  test('expense keeps bill, tax and how it was split', () {
    final e = Expense(id: 'e', ver: 1, del: false, title: 't', cat: 'food', by: 'a', total: 11800, ts: 1, paidBy: 'a',
        shares: distribute(11800, {'a': 3000, 'b': 7000}), sub: 10000, taxBp: 1800, how: 'exact', inputs: {'a': 3000, 'b': 7000});
    final back = Expense.from(e.toJson())!;
    expect(back.subtotal, 10000);
    expect(back.taxBp, 1800);
    expect(back.inputs['b'], 7000);
    expect(back.shares['a']! + back.shares['b']!, 11800);
  });
}
