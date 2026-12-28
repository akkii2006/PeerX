// What each phone does for its seat (and the starter's phone for the bots):
// its part of the fair deal, its keys, showing at the end, and the bots'
// decisions. Pure functions here; poker_driver.dart runs them.

import 'dart:math' as math;
import 'poker.dart';
import 'poker_crypto.dart';
import 'poker_eval.dart';

/// The cards [seat] holds, if it can open them (everyone else's keys are in).
List<int>? holeCards(Poker g, int seat, HandSecrets? mine) {
  if (mine == null || g.deck.length != 52) return null;
  final pos = g.holePos(seat);
  if (pos.length != 2) return null;
  final out = <int>[];
  for (final p in pos) {
    final ks = g.keys[p];
    final others = [for (final s in g.inHand) if (s != seat) ks?[s]];
    if (others.any((k) => k == null)) return null;
    final c = openCard(g.deck[p], [...others.cast<String>(), mine.cards[p]]);
    if (c == null) return null;
    out.add(c);
  }
  return out;
}

/// The deal moves [seat] owes right now (cheap ones; shuffles are done apart).
Map<String, dynamic>? owedKeys(Poker g, int seat, HandSecrets mine) {
  if (!g.inHand.contains(seat) || g.phase.index < Phase.play.index || g.phase == Phase.over) return null;
  final ky = <String, String>{};
  // Everyone else's cards.
  for (final s in g.inHand) {
    if (s == seat) continue;
    for (final p in g.holePos(s)) {
      if (g.keys[p]?[seat] == null) ky['$p'] = mine.cards[p];
    }
  }
  // The table's, once they're due.
  if (g.phase == Phase.reveal) {
    for (var st = 1; st <= g.street; st++) {
      for (final p in g.streetPos(st)) {
        if (g.keys[p]?[seat] == null) ky['$p'] = mine.cards[p];
      }
    }
  }
  if (ky.isEmpty) return null;
  return {'k': 'keys', 'h': g.hand, 'ky': ky};
}

/// At the showdown: show (or muck, if it can't win and that's allowed).
Map<String, dynamic>? owedShow(Poker g, int seat, HandSecrets mine, List<int>? hole) {
  if (g.phase != Phase.showdown || g.showOrder.length <= g.showTurn || g.showOrder[g.showTurn] != seat) return null;
  if (hole != null && g.allIn.isEmpty && g.shown.isNotEmpty) {
    final best = g.shown.entries.where((e) => e.value.length == 2).map((e) => bestHand([...e.value, ...g.board]).score).fold(0, math.max);
    if (bestHand([...hole, ...g.board]).score < best) return {'k': 'muck', 'h': g.hand};
  }
  final pos = g.holePos(seat);
  return {'k': 'show', 'h': g.hand, 'ky': {for (final p in pos) '$p': mine.cards[p]}};
}

/// After the hand: every key, so every phone can check the deal.
Map<String, dynamic>? owedReveal(Poker g, int seat, HandSecrets mine) {
  if (g.phase != Phase.end || !g.inHand.contains(seat) || g.revealed.containsKey(seat) || g.voided) return null;
  return {'k': 'rev', 'h': g.hand, 'g': mine.global, 'c': mine.cards};
}

// ── Bots ───────────────────────────────────────────────────────────────────

/// How likely [hole] is to win against [opponents] random hands, by trying it [tries] times.
double equity(List<int> hole, List<int> board, int opponents, int tries, math.Random r) {
  if (opponents <= 0) return 1;
  final used = {...hole, ...board};
  final rest = [for (var c = 0; c < 52; c++) if (!used.contains(c)) c];
  var wins = 0.0;
  for (var t = 0; t < tries; t++) {
    rest.shuffle(r);
    var i = 0;
    final b = [...board];
    final opp = <List<int>>[];
    for (var o = 0; o < opponents; o++) {
      opp.add([rest[i++], rest[i++]]);
    }
    while (b.length < 5) {
      b.add(rest[i++]);
    }
    final mine = bestHand([...hole, ...b]).score;
    var best = true, tie = 0;
    for (final h in opp) {
      final v = bestHand([...h, ...b]).score;
      if (v > mine) {
        best = false;
        break;
      }
      if (v == mine) tie++;
    }
    if (best) wins += 1 / (tie + 1);
  }
  return wins / tries;
}

/// Before the flop, a quick strength for two cards (0..1).
double startStrength(List<int> hole) {
  final a = rankOf(hole[0]), b = rankOf(hole[1]);
  final hi = math.max(a, b), lo = math.min(a, b);
  var s = (hi + lo) / 24.0 * 0.6;
  if (a == b) s = 0.5 + a / 24.0;
  if (suitOf(hole[0]) == suitOf(hole[1])) s += 0.06;
  if (hi - lo == 1) s += 0.04;
  return s.clamp(0.0, 1.0);
}

/// A bot's decision: {'a': fold|check|call|raise|allin, 'to': n}. Always a legal one.
Map<String, dynamic> botDecision(Poker g, int seat, List<int> hole, int level, math.Random r) {
  final d = _decide(g, seat, hole, level, r);
  final have = g.committed[seat] ?? 0;
  final chips = g.seats[seat].chips;
  final toCall = math.max(0, g.currentBet - have);
  final canRaise = !g.actedAt.containsKey(seat) || g.fullBet > (g.actedAt[seat] ?? 0);
  final raising = d['a'] == 'raise' || (d['a'] == 'allin' && have + chips > g.currentBet);
  if (raising && !canRaise) return toCall == 0 ? {'a': 'check'} : (toCall >= chips ? {'a': 'allin'} : {'a': 'call'});
  return d;
}

Map<String, dynamic> _decide(Poker g, int seat, List<int> hole, int level, math.Random r) {
  final chips = g.seats[seat].chips;
  final have = g.committed[seat] ?? 0;
  final toCall = math.max(0, g.currentBet - have);
  final pot = g.pot;
  final opponents = g.liveSeats.where((s) => s != seat).length;
  final tries = level == 1 ? 0 : (level == 2 ? 120 : 260);
  final eq = tries == 0 || g.board.isEmpty && level < 3
      ? startStrength(hole) * (opponents > 2 ? 0.8 : 1.0)
      : equity(hole, g.board, opponents, tries, r);
  final odds = toCall == 0 ? 0.0 : toCall / (pot + toCall);
  final canRaise = !g.actedAt.containsKey(seat) || g.fullBet > (g.actedAt[seat] ?? 0);
  final minTo = g.currentBet + g.lastRaise;

  Map<String, dynamic> raiseTo(double fraction) {
    var to = g.currentBet + ((pot + toCall) * fraction).round();
    to = math.max(to, minTo);
    // Round to the big blind.
    to = (to / g.bb).round() * g.bb;
    to = math.max(to, minTo);
    if (to >= have + chips) return {'a': 'allin'};
    return {'a': 'raise', 'to': to};
  }

  final call = toCall == 0 ? {'a': 'check'} : (toCall >= chips ? {'a': 'allin'} : {'a': 'call'});
  final fold = toCall == 0 ? {'a': 'check'} : {'a': 'fold'};

  switch (level) {
    case 1: // Easy: loose, rarely bluffs.
      if (eq > 0.7 && canRaise && r.nextDouble() < 0.5) return raiseTo(0.5);
      if (toCall == 0) return {'a': 'check'};
      if (eq > 0.25 || r.nextDouble() < 0.35 || odds < 0.2) return call;
      return fold;
    case 2: // Normal: chances against the price, sensible sizes, some bluffs.
      if (canRaise && eq > 0.72) return raiseTo(r.nextDouble() < 0.5 ? 0.6 : 0.8);
      if (canRaise && toCall == 0 && g.street > 0 && r.nextDouble() < 0.12) return raiseTo(0.5); // a bluff
      if (eq >= odds + 0.04) return call;
      return fold;
    default: // Hard: position, stack depth, mixed sizes, adapts to the table.
      final late = g.inHand.indexOf(seat) >= g.inHand.length - 2;
      final spr = pot == 0 ? 10.0 : chips / pot;
      final aggressive = g.said.values.where((x) => x.startsWith('Raise') || x.startsWith('Bet')).length;
      var e = eq + (late ? 0.04 : -0.02) - (aggressive > 1 ? 0.05 : 0);
      if (spr < 1.5 && e > 0.5) return {'a': 'allin'};
      if (canRaise && e > 0.66) {
        final sizes = [0.5, 0.66, 0.75, 1.0];
        return raiseTo(sizes[r.nextInt(sizes.length)]);
      }
      if (canRaise && toCall == 0 && late && r.nextDouble() < 0.18) return raiseTo(0.45);
      if (canRaise && toCall > 0 && e > 0.5 && r.nextDouble() < 0.15) return raiseTo(0.75); // check-raise / re-raise
      if (e >= odds + 0.02) return call;
      return fold;
  }
}
