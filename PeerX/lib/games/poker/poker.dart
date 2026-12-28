// PeerX Poker: No-Limit Texas Hold'em, 2 to 8 seats, people and bots.
//
// Every phone builds the same table from the same moves. Cards come from the
// fair deal (poker_crypto.dart): the moves carry locked cards and keys, never
// a card in the clear until it's meant to be seen.
//
// Moves (all carry 'k', most 'h' the hand number, bot moves 's' the seat):
//   hand  {h,t}        the starter's phone starts a hand (t: its clock, for the blinds)
//   shuf  {h,d}        a phone's lock and shuffle of the deck, in seat order
//   lock  {h,d}        a phone's swap to a key per card, in seat order
//   keys  {h,k}        keys for cards that someone else (or the table) may see
//   act   {h,a,to}     fold / check / call / raise (to: the bet this street) / allin
//   to    {h,s}        a seat's time ran out (check if it can, else fold)
//   stall {h}          the deal got stuck (someone vanished): the hand is called off
//   show  {h,k}        a player's own keys at the showdown (or after winning)
//   muck  {h}          not showing
//   rev   {h,g,c}      all of a phone's keys after the hand (so the deal can be checked)
//   cheat {h}          a phone found the deal didn't add up: checked here, and if so called off
//   sit {s,out} leave {s} rebuy {s} end {} emo {s,e} snap {v}

import 'dart:math' as math;
import '../core.dart';
import 'poker_crypto.dart';
import 'poker_eval.dart';

class PokerOptions {
  final int chips, sb, bb, riseMinutes, timer, rebuys, bots, botLevel;
  const PokerOptions({this.chips = 1000, this.sb = 10, this.bb = 20, this.riseMinutes = 15, this.timer = 30, this.rebuys = 0, this.bots = 0, this.botLevel = 2});
  factory PokerOptions.from(Map<String, dynamic> o) {
    int i(String k, int d, int lo, int hi) {
      final v = o[k];
      return v is num ? v.toInt().clamp(lo, hi) : d;
    }

    final bb = i('bb', 20, 2, 1000000);
    return PokerOptions(
      chips: i('ch', 1000, 100, 100000000),
      sb: i('sb', bb ~/ 2, 1, bb),
      bb: bb,
      riseMinutes: i('rm', 15, 0, 120),
      timer: i('tm', 30, 0, 300),
      rebuys: i('rb', 0, -1, 99),
      bots: i('bt', 0, 0, 7),
      botLevel: i('bl', 2, 1, 3),
    );
  }
  Map<String, dynamic> toJson() => {'ch': chips, 'sb': sb, 'bb': bb, 'rm': riseMinutes, 'tm': timer, 'rb': rebuys, 'bt': bots, 'bl': botLevel};
}

class Seat {
  final bool bot;
  int chips;
  bool left = false, sitOut = false, wantsRebuy = false;
  int rebuys = 0;
  Seat(this.bot, this.chips);
  Map<String, dynamic> toJson() => {'b': bot, 'c': chips, 'l': left, 'o': sitOut, 'w': wantsRebuy, 'r': rebuys};
  factory Seat.fromJson(Map j) => Seat(j['b'] == true, (j['c'] as num).toInt())
    ..left = j['l'] == true
    ..sitOut = j['o'] == true
    ..wantsRebuy = j['w'] == true
    ..rebuys = (j['r'] as num?)?.toInt() ?? 0;
}

/// One hand, as it was, for the history sheet.
class HandRecord {
  final int h;
  final List<int> board;
  final List<(int seat, int won, String hand)> winners;
  final Map<int, List<int>> shown;
  const HandRecord(this.h, this.board, this.winners, this.shown);
  Map<String, dynamic> toJson() => {'h': h, 'b': board, 'w': [for (final w in winners) [w.$1, w.$2, w.$3]], 's': {for (final e in shown.entries) '${e.key}': e.value}};
  factory HandRecord.fromJson(Map j) => HandRecord(
        (j['h'] as num).toInt(),
        [for (final c in j['b'] as List) (c as num).toInt()],
        [for (final w in j['w'] as List) ((w[0] as num).toInt(), (w[1] as num).toInt(), '${w[2]}')],
        {for (final e in (j['s'] as Map).entries) int.parse('${e.key}'): [for (final c in e.value as List) (c as num).toInt()]},
      );
}

enum Phase { waiting, shuffle, lock, play, reveal, showdown, end, over }

class Poker extends GameState {
  final int humans;
  final int seed;
  PokerOptions opt = const PokerOptions();
  List<Seat> seats = [];

  Poker(this.humans, this.seed) {
    configure(const {}); // the defaults until the starter's choices are known
  }

  /// The starter's choices (once, before any move).
  void configure(Map<String, dynamic> options) {
    opt = PokerOptions.from(options);
    final bots = math.min(opt.bots, 8 - humans).clamp(0, 7);
    seats = [for (var i = 0; i < humans + bots; i++) Seat(i >= humans, opt.chips)];
    if (seats.length < 2) seats.add(Seat(true, opt.chips));
  }

  @override
  bool get ordered => false;

  // ── The hand ─────────────────────────────────────────────────────────────

  int hand = 0, t0 = 0, handAt = 0;
  int dealer = -1;
  Phase phase = Phase.waiting;
  List<int> inHand = []; // seats dealt in, from left of the dealer
  int sbSeat = -1, bbSeat = -1;
  int sb = 0, bb = 0;
  int street = 0; // 0 pre-flop, 1 flop, 2 turn, 3 river
  final Map<int, int> committed = {}; // this street
  final Map<int, int> total = {}; // this hand
  final Set<int> folded = {}, allIn = {};
  final Map<int, int> actedAt = {}; // the full bet a seat last acted at
  int currentBet = 0, lastRaise = 0, fullBet = 0;
  int toAct = -1, lastAggressor = -1;
  List<int> board = [];
  /// Last action of each seat this street, for the table ("Check", "Raise 80").
  final Map<int, String> said = {};

  // The deal.
  List<String> deck = [];
  int cryptoTurn = 0;
  final List<List<String>> shuffles = [], locks = [];
  final Map<int, Map<int, String>> keys = {}; // position -> seat -> key
  final Map<int, HandSecrets> revealed = {};
  bool checked = false;

  // Showdown.
  List<int> showOrder = [];
  int showTurn = 0;
  final Map<int, List<int>> shown = {};
  final Set<int> mucked = {};
  /// Result of the last hand.
  List<(int seat, int won, String hand)> lastWinners = [];
  /// Won without a showdown: the winner may show a card or two.
  int wonBy = -1;
  final List<HandRecord> history = [];
  Map<int, int> startChips = {};
  bool voided = false;

  // Reactions: (seat, emoji, count) — only the newest per seat matters.
  final Map<int, (String, int)> emoji = {};
  int _emojiSeq = 0;

  int get players => seats.length;
  bool isBot(int s) => s >= 0 && s < seats.length && seats[s].bot;
  int get blindLevel => opt.riseMinutes <= 0 || t0 == 0 ? 0 : ((handAt - t0) ~/ (opt.riseMinutes * 60000)).clamp(0, 20);

  /// Card positions: seat i of [inHand] gets 2i and 2i+1; the table 2n…2n+4.
  List<int> holePos(int seat) {
    final i = inHand.indexOf(seat);
    return i < 0 ? const [] : [2 * i, 2 * i + 1];
  }

  int get boardBase => 2 * inHand.length;
  List<int> streetPos(int st) => switch (st) {
        1 => [boardBase, boardBase + 1, boardBase + 2],
        2 => [boardBase + 3],
        3 => [boardBase + 4],
        _ => const [],
      };

  bool live(int s) => inHand.contains(s) && !folded.contains(s);
  Iterable<int> get liveSeats => inHand.where(live);
  bool canBet(int s) => live(s) && !allIn.contains(s);

  int get pot => total.values.fold(0, (a, b) => a + b);

  @override
  List<int>? get winners {
    if (phase != Phase.over) return null;
    final top = seats.map((s) => s.chips).fold(0, math.max);
    return [for (var i = 0; i < seats.length; i++) if (seats[i].chips == top && top > 0) i];
  }

  @override
  bool canMove(int p) => phase == Phase.play && toAct == p;

  /// Seats that may still play another hand.
  List<int> get eligible => [for (var i = 0; i < seats.length; i++) if (!seats[i].left && !seats[i].sitOut && seats[i].chips > 0) i];

  bool get rebuyOpen => opt.rebuys != 0 && blindLevel < 2;
  bool canRebuy(int s) => rebuyOpen && seats[s].chips == 0 && !seats[s].left && (opt.rebuys < 0 || seats[s].rebuys < opt.rebuys);

  /// Whether the next hand may start (the starter's phone asks).
  bool get readyForHand => (phase == Phase.waiting || phase == Phase.end) && eligibleNext.length >= 2;
  List<int> get eligibleNext => [for (var i = 0; i < seats.length; i++) if (!seats[i].left && !seats[i].sitOut && (seats[i].chips > 0 || seats[i].wantsRebuy)) i];

  /// No one left to play with: the game is over.
  bool get finished => (phase == Phase.waiting || phase == Phase.end) && eligibleNext.length < 2 && ![for (var i = 0; i < seats.length; i++) i].any((i) => !seats[i].left && canRebuy(i) && !seats[i].sitOut);

  // ── Moves ────────────────────────────────────────────────────────────────

  @override
  bool apply(int p, Map<String, dynamic> m) {
    final k = m['k'];
    if (k == 'snap') {
      restore(Map<String, dynamic>.from(m['v'] as Map));
      return true;
    }
    if (phase == Phase.over) return k == 'emo' || k == 'rev';
    // Who it's for: a bot's seat (moved by the starter's phone), or the mover's own.
    final s = m['s'] is num ? (m['s'] as num).toInt() : p;
    if (s != p && !(p == 0 && isBot(s)) && !(k == 'to' && p == 0)) return false;
    final h = m['h'] is num ? (m['h'] as num).toInt() : -1;
    // An old hand's late moves change nothing (and are let go).
    if (h >= 0 && h < hand) return true;
    switch (k) {
      case 'hand':
        return p == 0 && h == hand + 1 && _startHand((m['t'] as num?)?.toInt() ?? 0);
      case 'shuf':
        return h == hand && phase == Phase.shuffle && _crypto(s, m['d'], shuffle: true);
      case 'lock':
        return h == hand && phase == Phase.lock && _crypto(s, m['d'], shuffle: false);
      case 'keys':
        return h == hand && _keys(s, m['k2'] ?? m['ky']);
      case 'act':
        return h == hand && phase == Phase.play && toAct == s && _act(s, '${m['a']}', (m['to'] as num?)?.toInt() ?? 0);
      case 'to':
        if (h != hand) return false;
        final who = (m['s'] as num?)?.toInt() ?? -1;
        if (phase != Phase.play || toAct != who) return true;
        return _act(who, committed[who] == currentBet ? 'check' : 'fold', 0);
      case 'stall':
        if (p != 0 || h != hand || !(phase == Phase.shuffle || phase == Phase.lock || phase == Phase.reveal || phase == Phase.showdown)) return true;
        _void(stuck: true);
        return true;
      case 'show':
        return h == hand && _show(s, m['ky']);
      case 'muck':
        return h == hand && phase == Phase.showdown && showOrder.length > showTurn && showOrder[showTurn] == s && allIn.isEmpty && _muck(s);
      case 'rev':
        if (h != hand || !inHand.contains(s)) return true;
        revealed[s] = HandSecrets('${m['g']}', [for (final c in m['c'] as List) '$c']);
        return true;
      case 'cheat':
        if (h != hand || checked) return true;
        checked = true;
        if (revealed.length == inHand.length && shuffles.length == inHand.length && locks.length == inHand.length) {
          final ok = checkDeal(shuffles, locks, [for (final s2 in inHand) revealed[s2]!]);
          if (!ok) _void(stuck: false);
        }
        return true;
      case 'sit':
        seats[s].sitOut = m['out'] == true;
        return true;
      case 'leave':
        if (live(s) && phase.index >= Phase.play.index && phase.index <= Phase.showdown.index) {
          if (phase == Phase.play && toAct == s) {
            _act(s, 'fold', 0);
          } else {
            folded.add(s);
            _afterFold();
          }
        }
        seats[s].left = true;
        _checkOver();
        return true;
      case 'rebuy':
        if (!canRebuy(s)) return false;
        seats[s].wantsRebuy = true;
        return true;
      case 'end':
        if (p != 0) return false;
        if (phase.index >= Phase.shuffle.index && phase.index <= Phase.showdown.index) _void(stuck: false);
        phase = Phase.over;
        return true;
      case 'emo':
        final e = '${m['e']}';
        if (e.isEmpty || e.length > 16) return false;
        emoji[s] = (e, ++_emojiSeq);
        return true;
    }
    return false;
  }

  bool _startHand(int t) {
    if (!(phase == Phase.waiting || phase == Phase.end)) return false;
    // Rebuys taken now.
    for (final st in seats) {
      if (st.wantsRebuy && st.chips == 0) {
        st.chips = opt.chips;
        st.rebuys++;
      }
      st.wantsRebuy = false;
    }
    final can = eligible;
    if (can.length < 2) {
      phase = Phase.over;
      return true;
    }
    hand++;
    handAt = t;
    if (t0 == 0) t0 = t;
    // The button moves to the next seat that plays.
    var d = dealer;
    for (var i = 0; i < seats.length; i++) {
      d = (d + 1) % seats.length;
      if (can.contains(d)) break;
    }
    dealer = d;
    inHand = [for (var i = 1; i <= seats.length; i++) (dealer + i) % seats.length].where(can.contains).toList();
    committed.clear();
    total.clear();
    folded.clear();
    allIn.clear();
    actedAt.clear();
    said.clear();
    board = [];
    shown.clear();
    mucked.clear();
    keys.clear();
    revealed.clear();
    shuffles.clear();
    locks.clear();
    checked = false;
    voided = false;
    wonBy = -1;
    lastWinners = [];
    startChips = {for (final s in inHand) s: seats[s].chips};
    final lv = blindLevel;
    sb = opt.sb << lv;
    bb = opt.bb << lv;
    // Two players: the button is the small blind.
    if (inHand.length == 2) {
      sbSeat = dealer;
      bbSeat = inHand.firstWhere((x) => x != dealer);
    } else {
      sbSeat = inHand[0];
      bbSeat = inHand[1];
    }
    street = 0;
    _post(sbSeat, sb);
    _post(bbSeat, bb);
    currentBet = bb;
    lastRaise = bb;
    fullBet = bb;
    lastAggressor = bbSeat;
    deck = plainDeck();
    cryptoTurn = 0;
    phase = Phase.shuffle;
    return true;
  }

  void _post(int s, int amount) {
    final a = math.min(amount, seats[s].chips);
    seats[s].chips -= a;
    committed[s] = (committed[s] ?? 0) + a;
    total[s] = (total[s] ?? 0) + a;
    if (seats[s].chips == 0) allIn.add(s);
  }

  /// Whose turn it is in the deal (the seat that must shuffle or swap next).
  int get cryptoSeat => (phase == Phase.shuffle || phase == Phase.lock) && cryptoTurn < inHand.length ? inHand[cryptoTurn] : -1;

  bool _crypto(int s, Object? d, {required bool shuffle}) {
    if (cryptoSeat != s || d is! List || d.length != 52) return false;
    final out = [for (final c in d) '$c'];
    if (out.toSet().length != 52) return false;
    deck = out;
    (shuffle ? shuffles : locks).add(out);
    cryptoTurn++;
    if (cryptoTurn >= inHand.length) {
      cryptoTurn = 0;
      if (shuffle) {
        phase = Phase.lock;
      } else {
        phase = Phase.play;
        _firstToAct();
      }
    }
    return true;
  }

  /// Positions [s] may send keys for now: other players' cards, and the table's once it's shown.
  bool _mayKey(int s, int pos) {
    if (!inHand.contains(s) || pos < 0 || pos >= 52) return false;
    if (pos < boardBase) return !holePos(s).contains(pos);
    final st = pos < boardBase + 3 ? 1 : (pos == boardBase + 3 ? 2 : 3);
    return phase == Phase.reveal && st <= street || (phase.index > Phase.reveal.index && st <= street);
  }

  bool _keys(int s, Object? ky) {
    if (ky is! Map || phase.index < Phase.play.index) return false;
    final want = <int, String>{};
    for (final e in ky.entries) {
      final pos = int.tryParse('${e.key}') ?? -1;
      if (!_mayKey(s, pos)) return false;
      want[pos] = '${e.value}';
    }
    for (final e in want.entries) {
      (keys[e.key] ??= {})[s] = e.value;
    }
    if (phase == Phase.reveal) _tryReveal();
    return true;
  }

  /// The table's new cards, once every phone has sent its key for them.
  void _tryReveal() {
    final pos = streetPos(street);
    if (!pos.every((x) => (keys[x]?.length ?? 0) >= inHand.length)) return;
    for (final x in pos) {
      final c = openCard(deck[x], keys[x]!.values);
      if (c == null) {
        _void(stuck: false);
        return;
      }
      board.add(c);
    }
    _afterReveal();
  }

  void _afterReveal() {
    // Betting, if two or more can still bet; else straight on (all-in).
    if (liveSeats.where((s) => !allIn.contains(s)).length >= 2) {
      phase = Phase.play;
      _firstToAct();
    } else if (street < 3) {
      street++;
      phase = Phase.reveal;
      _tryReveal();
    } else {
      _toShowdown();
    }
  }

  void _firstToAct() {
    said.clear();
    if (street == 0) {
      // Left of the big blind (two players: the button, who is the small blind).
      toAct = inHand.length == 2 ? sbSeat : _nextCanBet(bbSeat);
    } else {
      committed.clear();
      currentBet = 0;
      lastRaise = bb;
      fullBet = 0;
      actedAt.clear();
      toAct = inHand.length == 2 ? bbSeat : _nextCanBet(dealer);
      if (inHand.length == 2 && !canBet(toAct)) toAct = _nextCanBet(toAct);
    }
    if (toAct < 0 || !canBet(toAct)) _roundDone();
  }

  int _nextCanBet(int from) {
    for (var i = 1; i <= seats.length; i++) {
      final x = (from + i) % seats.length;
      if (canBet(x)) return x;
    }
    return -1;
  }

  bool _act(int s, String a, int to) {
    final st = seats[s];
    final have = committed[s] ?? 0;
    final need = currentBet - have;
    void put(int amount) {
      final x = math.min(amount, st.chips);
      st.chips -= x;
      committed[s] = have + x;
      total[s] = (total[s] ?? 0) + x;
      if (st.chips == 0) allIn.add(s);
    }

    switch (a) {
      case 'fold':
        folded.add(s);
        said[s] = 'Fold';
      case 'check':
        if (need > 0) return false;
        said[s] = 'Check';
      case 'call':
        if (need <= 0) return false;
        put(need);
        said[s] = allIn.contains(s) ? 'All-in' : 'Call ${committed[s]}';
      case 'raise':
      case 'allin':
        final maxTo = have + st.chips;
        final target = a == 'allin' ? maxTo : to;
        if (st.chips <= 0) return false;
        // All-in for no more than a call: it's a call.
        if (target <= currentBet) {
          if (a != 'allin') return false;
          put(target - have);
          said[s] = 'All-in';
          break;
        }
        if (target > maxTo) return false;
        // Only someone who hasn't acted since the last full raise may raise
        // (a short all-in doesn't reopen the betting).
        if (actedAt.containsKey(s) && fullBet <= actedAt[s]!) return false;
        final raiseBy = target - currentBet;
        final full = raiseBy >= lastRaise;
        if (!full && target != maxTo) return false; // too small, unless it's everything
        final before = currentBet;
        put(target - have);
        if (full) {
          lastRaise = raiseBy;
          fullBet = target;
        }
        currentBet = target;
        lastAggressor = s;
        said[s] = allIn.contains(s) ? 'All-in' : (before == 0 ? 'Bet $target' : 'Raise $target');
      default:
        return false;
    }
    actedAt[s] = fullBet;
    if (a == 'fold') {
      _afterFold();
      return true;
    }
    _next(s);
    return true;
  }

  void _afterFold() {
    final left = liveSeats.toList();
    if (left.length == 1) {
      _award(left);
      return;
    }
    if (phase == Phase.play && folded.contains(toAct)) _next(toAct);
  }

  void _next(int from) {
    // Done when every seat that can bet has acted at this bet and matched it.
    final open = liveSeats.where((x) => !allIn.contains(x)).toList();
    final done = open.every((x) => actedAt.containsKey(x) && (committed[x] ?? 0) == currentBet && actedAt[x]! >= fullBet);
    if (done || open.isEmpty || (open.length == 1 && (committed[open.first] ?? 0) >= currentBet && actedAt.containsKey(open.first))) {
      _roundDone();
      return;
    }
    var n = from;
    for (var i = 0; i < seats.length; i++) {
      n = (n + 1) % seats.length;
      if (!canBet(n)) continue;
      // Someone who's matched and can't be reopened has nothing to do.
      if (actedAt.containsKey(n) && (committed[n] ?? 0) == currentBet && actedAt[n]! >= fullBet) continue;
      toAct = n;
      return;
    }
    _roundDone();
  }

  void _roundDone() {
    toAct = -1;
    _returnUncalled();
    if (liveSeats.length == 1) {
      _award(liveSeats.toList());
      return;
    }
    if (street >= 3) {
      _toShowdown();
      return;
    }
    street++;
    phase = Phase.reveal;
    _tryReveal();
  }

  /// A bet nobody matched goes back to whoever made it.
  void _returnUncalled() {
    final c = [for (final s in inHand) (s, total[s] ?? 0)]..sort((a, b) => b.$2.compareTo(a.$2));
    if (c.length < 2) return;
    final extra = c[0].$2 - c[1].$2;
    if (extra > 0) {
      final s = c[0].$1;
      total[s] = c[0].$2 - extra;
      committed[s] = math.max(0, (committed[s] ?? 0) - extra);
      seats[s].chips += extra;
      allIn.remove(s);
    }
  }

  void _toShowdown() {
    phase = Phase.showdown;
    toAct = -1;
    // The last to bet or raise shows first, then around the table.
    final start = live(lastAggressor) && street > 0 && said.containsKey(lastAggressor) ? lastAggressor : -1;
    final order = <int>[];
    if (start >= 0) order.add(start);
    for (final s in inHand) {
      if (live(s) && !order.contains(s)) order.add(s);
    }
    showOrder = order;
    showTurn = 0;
  }

  bool _show(int s, Object? ky) {
    if (ky is! Map) return false;
    final mine = holePos(s);
    final ks = <int, String>{};
    for (final e in ky.entries) {
      final pos = int.tryParse('${e.key}') ?? -1;
      if (!mine.contains(pos)) return false;
      ks[pos] = '${e.value}';
    }
    // After winning without a showdown: any of the two, by choice.
    if (phase == Phase.end && wonBy == s) {
      final cards = <int>[];
      for (final e in ks.entries) {
        final c = _open(e.key, e.value);
        if (c == null) return false;
        cards.add(c);
      }
      shown[s] = cards;
      return true;
    }
    if (phase != Phase.showdown || showOrder.length <= showTurn || showOrder[showTurn] != s || ks.length != 2) return false;
    final cards = <int>[];
    for (final e in ks.entries) {
      final c = _open(e.key, e.value);
      if (c == null) return false;
      cards.add(c);
    }
    shown[s] = cards;
    showTurn++;
    if (showTurn >= showOrder.length) _settle();
    return true;
  }

  int? _open(int pos, String ownKey) {
    final ks = keys[pos];
    if (ks == null) return null;
    final others = [for (final s in inHand) if (!holePos(s).contains(pos)) ks[s]];
    if (others.any((x) => x == null)) return null;
    return openCard(deck[pos], [...others.cast<String>(), ownKey]);
  }

  bool _muck(int s) {
    mucked.add(s);
    showTurn++;
    if (showTurn >= showOrder.length) _settle();
    return true;
  }

  /// The pots, main and side, to the best hands among those who showed.
  void _settle() {
    final contenders = [for (final s in showOrder) if (shown[s]?.length == 2) s];
    final values = {for (final s in contenders) s: bestHand([...shown[s]!, ...board])};
    final won = <int, int>{};
    final levels = {for (final s in inHand) total[s] ?? 0}.where((x) => x > 0).toList()..sort();
    var prev = 0;
    for (final lv in levels) {
      var amount = 0;
      for (final s in inHand) {
        amount += math.max(0, math.min(total[s] ?? 0, lv) - prev);
      }
      final eligibleHere = [for (final s in contenders) if ((total[s] ?? 0) >= lv) s];
      prev = lv;
      if (amount == 0) continue;
      if (eligibleHere.isEmpty) {
        // Nobody showed who reached this pot (everyone else mucked): the last live seat takes it.
        final fallback = liveSeats.where((s) => (total[s] ?? 0) >= lv).toList();
        if (fallback.isNotEmpty) won[fallback.first] = (won[fallback.first] ?? 0) + amount;
        continue;
      }
      final best = eligibleHere.map((s) => values[s]!.score).reduce(math.max);
      final w = [for (final s in eligibleHere) if (values[s]!.score == best) s];
      final share = amount ~/ w.length;
      var odd = amount - share * w.length;
      // The odd chip(s): first winners left of the button.
      final byPos = [for (var i = 1; i <= seats.length; i++) (dealer + i) % seats.length].where(w.contains).toList();
      for (final s in byPos) {
        won[s] = (won[s] ?? 0) + share + (odd > 0 ? 1 : 0);
        if (odd > 0) odd--;
      }
    }
    for (final e in won.entries) {
      seats[e.key].chips += e.value;
    }
    lastWinners = [for (final e in won.entries) (e.key, e.value, values[e.key]?.withName ?? '')];
    _record();
    phase = Phase.end;
    _checkOver();
  }

  void _award(List<int> who) {
    _returnUncalled();
    final s = who.first;
    final amount = pot;
    seats[s].chips += amount;
    lastWinners = [(s, amount, '')];
    wonBy = s;
    toAct = -1;
    _record();
    phase = Phase.end;
    _checkOver();
  }

  void _record() {
    history.insert(0, HandRecord(hand, [...board], lastWinners, {for (final e in shown.entries) e.key: e.value}));
    if (history.length > 30) history.removeLast();
  }

  /// The hand is called off: everyone gets back what they had when it began.
  void _void({required bool stuck}) {
    for (final e in startChips.entries) {
      seats[e.key].chips = e.value;
    }
    // Whoever held it up sits out (they can come back).
    if (stuck) {
      final s = phase == Phase.shuffle || phase == Phase.lock
          ? cryptoSeat
          : (phase == Phase.reveal
              ? inHand.firstWhere((x) => streetPos(street).any((p) => keys[p]?[x] == null), orElse: () => -1)
              : (showOrder.length > showTurn ? showOrder[showTurn] : -1));
      if (s >= 0) seats[s].sitOut = true;
    }
    voided = true;
    toAct = -1;
    lastWinners = [];
    phase = Phase.end;
  }

  void _checkOver() {
    if (finished) phase = Phase.over;
  }

  // ── Keeping it small ─────────────────────────────────────────────────────

  /// Between hands, the table can be written down whole and the moves let go.
  bool get compactable => phase == Phase.end || phase == Phase.waiting;

  Map<String, dynamic> snapshot() => {
        'o': opt.toJson(),
        'st': [for (final s in seats) s.toJson()],
        'h': hand,
        't0': t0,
        'ha': handAt,
        'd': dealer,
        'ph': phase.name,
        'hi': [for (final r in history) r.toJson()],
        'lw': [for (final w in lastWinners) [w.$1, w.$2, w.$3]],
        'wb': wonBy,
        'b': board,
        'sh': {for (final e in shown.entries) '${e.key}': e.value},
        'v': voided,
      };

  void restore(Map<String, dynamic> j) {
    opt = PokerOptions.from(Map<String, dynamic>.from(j['o'] as Map));
    seats = [for (final s in j['st'] as List) Seat.fromJson(s as Map)];
    hand = (j['h'] as num).toInt();
    t0 = (j['t0'] as num).toInt();
    handAt = (j['ha'] as num).toInt();
    dealer = (j['d'] as num).toInt();
    phase = Phase.values.byName('${j['ph']}');
    history
      ..clear()
      ..addAll([for (final r in j['hi'] as List) HandRecord.fromJson(r as Map)]);
    lastWinners = [for (final w in j['lw'] as List) ((w[0] as num).toInt(), (w[1] as num).toInt(), '${w[2]}')];
    wonBy = (j['wb'] as num).toInt();
    board = [for (final c in j['b'] as List) (c as num).toInt()];
    shown
      ..clear()
      ..addAll({for (final e in (j['sh'] as Map).entries) int.parse('${e.key}'): [for (final c in e.value as List) (c as num).toInt()]});
    voided = j['v'] == true;
    inHand = [];
    toAct = -1;
  }
}
