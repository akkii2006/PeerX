import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/games/poker/poker.dart';
import 'package:peerx/games/poker/poker_crypto.dart';
import 'package:peerx/games/poker/poker_play.dart';

/// A table where every seat's phone is simulated: the deal, keys, bots' play.
class Table {
  final Poker g;
  final Map<(int, int), HandSecrets> secrets = {};
  final math.Random r;
  int t = 1000000;
  int moves = 0;
  final List<String> log = [];
  Table(int seats, {Map<String, dynamic> options = const {}, int seed = 1}) : g = Poker(1, 7), r = math.Random(seed) {
    g.configure({'bt': seats - 1, 'ch': 1000, 'bb': 20, 'sb': 10, 'rm': 0, ...options});
  }

  HandSecrets sec(int s) => secrets.putIfAbsent((g.hand, s), HandSecrets.fresh);

  bool move(int s, Map<String, dynamic> m) {
    final p = g.isBot(s) ? 0 : s;
    final ok = g.apply(p, {...m, if (g.isBot(s)) 's': s});
    if (ok) moves++;
    return ok;
  }

  /// One step: whatever some seat owes now. False when nothing is left to do.
  bool step({Map<String, dynamic> Function(int seat, List<int> hole)? decide}) {
    if (g.phase == Phase.over) return false;
    if (g.readyForHand && (g.phase == Phase.waiting || g.revealedAll)) {
      t += 60000;
      return move(0, {'k': 'hand', 'h': g.hand + 1, 't': t});
    }
    final c = g.cryptoSeat;
    if (c >= 0) {
      final d = g.phase == Phase.shuffle ? shuffleStep(g.deck, sec(c).global) : lockStep(g.deck, sec(c).global, sec(c).cards);
      return move(c, {'k': g.phase == Phase.shuffle ? 'shuf' : 'lock', 'h': g.hand, 'd': d});
    }
    for (final s in [...g.inHand]..shuffle(r)) {
      final k = owedKeys(g, s, sec(s));
      if (k != null) return move(s, k);
    }
    if (g.phase == Phase.play && g.toAct >= 0) {
      final s = g.toAct;
      final hole = holeCards(g, s, sec(s));
      if (hole == null) fail('seat $s has no cards to play with');
      final d = decide?.call(s, hole) ?? botDecision(g, s, hole, 1 + r.nextInt(3), r);
      final ok = move(s, {'k': 'act', 'h': g.hand, ...d});
      if (!ok) fail('a bot made an illegal move: $d (bet ${g.currentBet}, mine ${g.committed[s]}, chips ${g.seats[s].chips})');
      return true;
    }
    if (g.phase == Phase.showdown) {
      final s = g.showOrder[g.showTurn];
      final m = owedShow(g, s, sec(s), holeCards(g, s, sec(s)));
      return move(s, m!);
    }
    if (g.phase == Phase.end) {
      for (final s in g.inHand) {
        final m = owedReveal(g, s, sec(s));
        if (m != null) return move(s, m);
      }
    }
    return false;
  }

  int get chipsTotal => g.seats.fold(0, (a, s) => a + s.chips) + (g.phase.index >= Phase.shuffle.index && g.phase.index <= Phase.showdown.index ? g.pot : 0);
}

extension on Poker {
  bool get revealedAll => inHand.every(revealed.containsKey) || voided;
}

void main() {
  test('bots play whole games through the fair deal: no illegal move, no chip lost or made', () {
    for (final seats in [2, 3, 6, 8]) {
      final tb = Table(seats, seed: seats);
      final total = 1000 * seats;
      var hands = 0;
      var last = 0;
      while (tb.step()) {
        if (tb.g.hand != last) {
          last = tb.g.hand;
          hands++;
        }
        expect(tb.chipsTotal, total, reason: 'chips kept in hand ${tb.g.hand} ($seats seats, ${tb.g.phase})');
        if (hands > 60) break;
      }
      expect(hands, greaterThan(3), reason: '$seats seats');
      // The deal was honest every time.
      final g = tb.g;
      if (g.inHand.every(g.revealed.containsKey) && g.shuffles.length == g.inHand.length) {
        expect(checkDeal(g.shuffles, g.locks, [for (final s in g.inHand) g.revealed[s]!]), isTrue);
      }
    }
  });

  test('heads-up: the button posts the small blind and acts first before the flop, last after', () {
    final tb = Table(2);
    while (tb.g.phase != Phase.play) {
      tb.step();
    }
    final g = tb.g;
    expect(g.sbSeat, g.dealer);
    expect(g.toAct, g.dealer, reason: 'the button acts first pre-flop');
    tb.move(g.toAct, {'k': 'act', 'h': g.hand, 'a': 'call'});
    tb.move(g.toAct, {'k': 'act', 'h': g.hand, 'a': 'check'});
    while (g.phase == Phase.reveal) {
      tb.step();
    }
    expect(g.street, 1);
    expect(g.toAct, g.bbSeat, reason: 'the big blind acts first after the flop');
  });

  test('min-raise, and a short all-in does not reopen the betting', () {
    final tb = Table(3, options: {'ch': 1000});
    while (tb.g.phase != Phase.play) {
      tb.step();
    }
    final g = tb.g;
    // Make the big blind short: it has 30 left behind (after posting 20).
    final a = g.toAct; // left of the big blind (the button with three)
    expect(tb.move(a, {'k': 'act', 'h': g.hand, 'a': 'raise', 'to': 30}), isFalse, reason: 'raise to 30 is less than a full raise (to 40)');
    expect(tb.move(a, {'k': 'act', 'h': g.hand, 'a': 'raise', 'to': 60}), isTrue);
    final b = g.toAct; // small blind
    tb.move(b, {'k': 'act', 'h': g.hand, 'a': 'call'});
    final c = g.toAct; // big blind: set its stack so it can only go a little over
    g.seats[c].chips = 50; // 20 in + 50 = 70 total, a raise of only 10
    expect(tb.move(c, {'k': 'act', 'h': g.hand, 'a': 'allin'}), isTrue);
    // The first raiser already acted at 60: it may call 70 but not raise again.
    expect(g.toAct, a);
    expect(tb.move(a, {'k': 'act', 'h': g.hand, 'a': 'raise', 'to': 200}), isFalse);
    expect(tb.move(a, {'k': 'act', 'h': g.hand, 'a': 'call'}), isTrue);
  });

  test('side pots: a short all-in wins only what it covered', () {
    // Seat stacks 100 / 500 / 500, everyone all-in: the main pot is 300.
    var found = false;
    for (var seed = 0; seed < 40 && !found; seed++) {
      final tb = Table(3, seed: seed);
      while (tb.g.phase != Phase.play) {
        tb.step();
      }
      final g = tb.g;
      final short = g.inHand.firstWhere((s) => s != g.sbSeat && s != g.bbSeat);
      g.seats[short].chips = 100;
      final start = {for (final s in g.inHand) s: g.seats[s].chips + (g.committed[s] ?? 0)};
      final sum = start.values.reduce((a, b) => a + b);
      while (g.phase == Phase.play || g.phase == Phase.reveal || g.phase == Phase.showdown) {
        tb.step(decide: (s, h) => {'a': 'allin'});
      }
      final after = g.seats.fold(0, (a, s) => a + s.chips);
      expect(after, sum);
      if (g.lastWinners.any((w) => w.$1 == short)) {
        final won = g.lastWinners.firstWhere((w) => w.$1 == short).$2;
        expect(won, lessThanOrEqualTo(300), reason: 'covered only 100 from each');
        found = true;
      }
    }
    expect(found, isTrue);
  });

  test('a phone that tampers with the deal is caught and the hand is called off', () {
    final tb = Table(3);
    while (tb.g.phase != Phase.end) {
      tb.step();
    }
    final g = tb.g;
    final before = {for (final s in g.inHand) s: g.startChips[s]};
    // Swap two cards in the last lock as if a phone cheated.
    final bad = [...g.locks.last];
    final t = bad[0];
    bad[0] = bad[1];
    bad[1] = t;
    g.locks[g.locks.length - 1] = bad;
    while (tb.step()) {
      if (g.inHand.every(g.revealed.containsKey)) break;
    }
    expect(g.apply(1, {'k': 'cheat', 'h': g.hand}), isTrue);
    expect(g.voided, isTrue);
    for (final s in g.inHand) {
      expect(g.seats[s].chips, before[s]);
    }
  });

  test('a snapshot between hands rebuilds the same table', () {
    final tb = Table(4);
    while (tb.g.hand < 3 || tb.g.phase != Phase.end) {
      tb.step();
    }
    final copy = Poker(1, 7)..configure({'bt': 3});
    copy.apply(-1, {'k': 'snap', 'v': tb.g.snapshot()});
    expect([for (final s in copy.seats) s.chips], [for (final s in tb.g.seats) s.chips]);
    expect(copy.hand, tb.g.hand);
    expect(copy.history.length, tb.g.history.length);
  });
}
