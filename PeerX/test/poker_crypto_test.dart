import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/games/poker/poker_crypto.dart';
import 'package:peerx/games/poker/poker_eval.dart';

int c(String s) {
  final r = rankChars.indexOf(s.substring(0, s.length - 1));
  final u = suitChars.indexOf(s.substring(s.length - 1));
  return r * 4 + u;
}

void main() {
  test('three phones: each sees only its own cards; the deal checks out; a swap is caught', () {
    final sw = Stopwatch()..start();
    final keys = [HandSecrets.fresh(), HandSecrets.fresh(), HandSecrets.fresh()];
    var deck = plainDeck();
    final shuffles = <List<String>>[];
    for (final k in keys) {
      deck = shuffleStep(deck, k.global);
      shuffles.add(deck);
    }
    final locks = <List<String>>[];
    for (final k in keys) {
      deck = lockStep(deck, k.global, k.cards);
      locks.add(deck);
    }
    // Card 0 is phone 0's: the others' keys alone don't open it.
    expect(openCard(deck[0], [keys[1].cards[0], keys[2].cards[0]]), isNull);
    final seen = <int>{};
    for (var j = 0; j < 52; j++) {
      final card = openCard(deck[j], [for (final k in keys) k.cards[j]]);
      expect(card, isNotNull);
      seen.add(card!);
    }
    expect(seen.length, 52, reason: 'every card once');
    expect(checkDeal(shuffles, locks, keys), isTrue);
    final bad = [...locks[2]];
    final t = bad[3];
    bad[3] = bad[4];
    bad[4] = t;
    expect(checkDeal(shuffles, [locks[0], locks[1], bad], keys), isFalse);
    // ignore: avoid_print
    print('3-phone deal + check: ${sw.elapsedMilliseconds} ms');
  });

  test('hands rank right', () {
    HandValue h(String s) => bestHand(s.split(' ').map(c).toList());
    expect(h('A♠ K♠ Q♠ J♠ 10♠ 2♥ 3♦').name, 'Royal Flush');
    expect(h('A♠ 2♥ 3♦ 4♣ 5♠ 9♥ K♦').name, 'Straight');
    expect(h('A♠ 2♥ 3♦ 4♣ 5♠ 9♥ K♦').ranks.first, 3, reason: 'the wheel is five high');
    expect(h('K♠ K♥ K♦ 4♣ 4♠ 9♥ 2♦').name, 'Kings full of Fours');
    expect(h('2♠ 2♥ 7♦ 7♣ 9♠ 9♥ A♦').kind, HandKind.twoPair);
    expect(h('2♠ 2♥ 7♦ 7♣ 9♠ 9♥ A♦').ranks, [7, 5, 12], reason: 'best two pairs and the ace');
    expect(h('A♠ A♥ K♦ Q♣ 9♠ 4♥ 2♦').compareTo(h('A♣ A♦ K♥ Q♠ 8♠ 4♦ 2♣')) > 0, isTrue, reason: 'kicker');
    expect(h('A♠ A♥ K♦ Q♣ 9♠ 4♥ 2♦').compareTo(h('A♣ A♦ K♥ Q♠ 9♣ 3♦ 2♣')), 0, reason: 'split');
    expect(h('2♥ 3♥ 4♥ 5♥ 6♥ A♠ A♦').name, 'Straight Flush');
    expect(h('9♥ 3♥ 4♥ J♥ 6♥ A♠ A♦').kind, HandKind.flush);
  });
}
