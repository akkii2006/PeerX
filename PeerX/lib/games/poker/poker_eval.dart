// Poker hands: cards, the best five of seven, and what to call them.

/// A card as 0..51: rank = c ~/ 4 (0 is a two, 12 an ace), suit = c % 4.
int rankOf(int c) => c ~/ 4;
int suitOf(int c) => c % 4;

const rankChars = ['2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K', 'A'];
const suitChars = ['♠', '♥', '♦', '♣'];
bool isRed(int c) => suitOf(c) == 1 || suitOf(c) == 2;
String cardText(int c) => '${rankChars[rankOf(c)]}${suitChars[suitOf(c)]}';

const _rankNames = ['Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten', 'Jack', 'Queen', 'King', 'Ace'];
const _rankPlural = ['Twos', 'Threes', 'Fours', 'Fives', 'Sixes', 'Sevens', 'Eights', 'Nines', 'Tens', 'Jacks', 'Queens', 'Kings', 'Aces'];

/// Hand categories, weakest first.
enum HandKind { high, pair, twoPair, trips, straight, flush, fullHouse, quads, straightFlush }

/// How strong a hand is: a bigger score wins; equal scores split.
class HandValue implements Comparable<HandValue> {
  final HandKind kind;
  /// Ranks that decide ties, most important first.
  final List<int> ranks;
  /// The five cards that make it.
  final List<int> cards;
  const HandValue(this.kind, this.ranks, this.cards);

  int get score {
    var s = kind.index;
    for (var i = 0; i < 5; i++) {
      s = s * 13 + (i < ranks.length ? ranks[i] : 0);
    }
    return s;
  }

  @override
  int compareTo(HandValue o) => score.compareTo(o.score);

  String get name => switch (kind) {
        HandKind.straightFlush => ranks[0] == 12 ? 'Royal Flush' : 'Straight Flush',
        HandKind.quads => 'Four ${_rankPlural[ranks[0]]}',
        HandKind.fullHouse => '${_rankPlural[ranks[0]]} full of ${_rankPlural[ranks[1]]}',
        HandKind.flush => 'Flush',
        HandKind.straight => 'Straight',
        HandKind.trips => 'Three ${_rankPlural[ranks[0]]}',
        HandKind.twoPair => 'Two Pair',
        HandKind.pair => 'Pair of ${_rankPlural[ranks[0]]}',
        HandKind.high => '${_rankNames[ranks[0]]} High',
      };

  /// "a Flush", "Two Pair", "a Pair of Kings": for "wins with …".
  String get withName => switch (kind) {
        HandKind.twoPair || HandKind.quads || HandKind.trips => name,
        HandKind.fullHouse => 'a Full House',
        _ => 'a $name',
      };
}

/// The best five-card hand in [cards] (five to seven of them).
HandValue bestHand(List<int> cards) {
  final n = cards.length;
  if (n <= 5) return _five(cards);
  HandValue? best;
  // Every way of choosing five.
  for (var a = 0; a < n - 4; a++) {
    for (var b = a + 1; b < n - 3; b++) {
      for (var c = b + 1; c < n - 2; c++) {
        for (var d = c + 1; d < n - 1; d++) {
          for (var e = d + 1; e < n; e++) {
            final v = _five([cards[a], cards[b], cards[c], cards[d], cards[e]]);
            if (best == null || v.score > best.score) best = v;
          }
        }
      }
    }
  }
  return best!;
}

HandValue _five(List<int> c) {
  final ranks = c.map(rankOf).toList()..sort((a, b) => b.compareTo(a));
  final flush = c.length == 5 && c.every((x) => suitOf(x) == suitOf(c[0]));
  final distinct = ranks.toSet().toList()..sort((a, b) => b.compareTo(a));
  int? straightTop;
  if (distinct.length == 5) {
    if (distinct[0] - distinct[4] == 4) straightTop = distinct[0];
    // The wheel: A-2-3-4-5, five high.
    if (distinct[0] == 12 && distinct[1] == 3 && distinct[4] == 0) straightTop = 3;
  }
  if (straightTop != null && flush) return HandValue(HandKind.straightFlush, [straightTop], c);
  final counts = <int, int>{};
  for (final r in ranks) {
    counts[r] = (counts[r] ?? 0) + 1;
  }
  // By count, then rank.
  final groups = counts.entries.toList()..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : b.key.compareTo(a.key));
  final order = [for (final g in groups) g.key];
  if (groups[0].value == 4) return HandValue(HandKind.quads, order, c);
  if (groups[0].value == 3 && groups.length > 1 && groups[1].value == 2) return HandValue(HandKind.fullHouse, order, c);
  if (flush) return HandValue(HandKind.flush, ranks, c);
  if (straightTop != null) return HandValue(HandKind.straight, [straightTop], c);
  if (groups[0].value == 3) return HandValue(HandKind.trips, order, c);
  if (groups[0].value == 2 && groups.length > 1 && groups[1].value == 2) return HandValue(HandKind.twoPair, order, c);
  if (groups[0].value == 2) return HandValue(HandKind.pair, order, c);
  return HandValue(HandKind.high, ranks, c);
}

/// What [hole] makes with the [board] so far, in words (for the player's own line).
String handLine(List<int> hole, List<int> board) {
  if (hole.length < 2) return '';
  if (board.isEmpty) {
    final a = rankOf(hole[0]), b = rankOf(hole[1]);
    if (a == b) return 'Pair of ${_rankPlural[a]}';
    final hi = a > b ? a : b, lo = a > b ? b : a;
    return '${rankChars[hi]}-${rankChars[lo]}${suitOf(hole[0]) == suitOf(hole[1]) ? ' suited' : ''}';
  }
  final v = bestHand([...hole, ...board]);
  var line = v.name;
  // A draw, when that's all there is.
  if (board.length < 5 && v.kind.index < HandKind.straight.index) {
    final all = [...hole, ...board];
    final bySuit = <int, int>{};
    for (final c in all) {
      bySuit[suitOf(c)] = (bySuit[suitOf(c)] ?? 0) + 1;
    }
    if (bySuit.values.any((n) => n == 4)) line = '$line, flush draw';
  }
  return line;
}
