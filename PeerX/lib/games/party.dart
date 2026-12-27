import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'core.dart';
import 'widgets.dart';
import 'quiz_data.dart';

// ── Draw and guess ──────────────────────────────────────────────────────────

/// Everyone draws once. Whoever names it gets points, and so does the artist.
class DrawGuess extends GameState {
  final int players, seed;
  late final List<String> words = Rng(seed).shuffled(drawWords);
  int round = 0;
  final strokes = <int, Map<int, List<int>>>{}; // round -> stroke number -> points, 0..1000
  final guessed = <int, Set<int>>{}; // round -> who named it
  final said = <int, List<(int, String)>>{};
  late final score = List<int>.filled(players, 0);
  List<int>? _winners;
  DrawGuess(this.players, this.seed);

  int artist(int r) => r % players;
  String word(int r) => words[r % words.length];

  @override
  bool get ordered => false;
  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => _winners == null && (p == artist(round) || !(guessed[round]?.contains(p) ?? false));

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (p < 0 || p >= players) return false;
    final r = asInt(m['r']);
    if (r < 0 || r >= players || r > round) return false;
    if (m.containsKey('s')) {
      if (p != artist(r)) return false;
      final pts = (m['s'] as List).map((e) => clampI(asInt(e, 0), 0, 1000)).toList();
      if (pts.length > 1200 || pts.length.isOdd) return false;
      final k = asInt(m['k']);
      (strokes[r] ??= {})[k] = pts;
      return true;
    }
    if (m.containsKey('g')) {
      var t = '${m['g']}'.trim().toLowerCase();
      if (t.isEmpty || p == artist(r)) return false;
      if (t.length > 30) t = t.substring(0, 30);
      final right = t == word(r);
      // A right answer counts whenever it arrives, so every phone agrees.
      if (right && (guessed[r] ??= {}).add(p)) {
        score[p] += 10;
        score[artist(r)] += 5;
        if (_winners != null) _finish();
      }
      (said[r] ??= []).add((p, right ? '' : t));
      return true;
    }
    if (m.containsKey('next')) {
      if (p != artist(r) || r != round || _winners != null) return false;
      if (round + 1 >= players) {
        _finish();
      } else {
        round++;
      }
      return true;
    }
    return false;
  }

  void _finish() {
    final best = score.reduce((a, b) => a > b ? a : b);
    final top = [for (var k = 0; k < players; k++) if (score[k] == best) k];
    _winners = best == 0 || top.length == players ? [] : top;
  }
}

class DrawView extends StatefulWidget {
  final GameCtx<GameState> c;
  const DrawView(this.c, {super.key});
  @override
  State<DrawView> createState() => _DrawViewState();
}

class _DrawViewState extends State<DrawView> {
  final _guess = TextEditingController();
  final _line = <int>[];

  @override
  void dispose() {
    _guess.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c, g = c.state as DrawGuess;
    final r = g.round, drawing = c.me == g.artist(r) && g.winners == null;
    final got = g.guessed[r]?.contains(c.me) ?? false;
    final lines = [...?g.strokes[r]?.entries.toList()?..sort((a, b) => a.key.compareTo(b.key))];
    final chat = g.said[r] ?? const <(int, String)>[];
    return Column(children: [
      Padding(padding: const EdgeInsets.all(8), child: Text(g.winners != null ? turnLine(c, -1) : (drawing ? 'Draw: ${g.word(r)}' : (got ? 'You got it: ${g.word(r)}' : '${c.name(g.artist(r))} is drawing (${g.word(r).length} letters)')), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800))),
      Wrap(spacing: 12, alignment: WrapAlignment.center, children: [for (var p = 0; p < g.players; p++) Text('${c.name(p)} ${g.score[p]}${(g.guessed[r]?.contains(p) ?? false) ? ' ✓' : ''}', style: TextStyle(color: playerColors[p % playerColors.length], fontWeight: FontWeight.w800))]),
      Expanded(
        child: Center(
          child: AspectRatio(
            aspectRatio: 1,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: LayoutBuilder(builder: (context, box) {
                void point(Offset o) {
                  if (_line.length < 1000) setState(() => _line.addAll([(o.dx / box.maxWidth * 1000).round().clamp(0, 1000), (o.dy / box.maxHeight * 1000).round().clamp(0, 1000)]));
                }

                return GestureDetector(
                  onPanStart: drawing ? (d) => point(d.localPosition) : null,
                  onPanUpdate: drawing ? (d) => point(d.localPosition) : null,
                  onPanEnd: drawing
                      ? (_) {
                          if (_line.length >= 4) c.move({'r': r, 'k': g.strokes[r]?.length ?? 0, 's': [..._line]});
                          setState(_line.clear);
                        }
                      : null,
                  child: Container(
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                    clipBehavior: Clip.antiAlias,
                    child: PaintBoard(paint: (canvas, size) {
                      final pen = Paint()
                        ..style = PaintingStyle.stroke
                        ..strokeWidth = 4
                        ..strokeCap = StrokeCap.round
                        ..strokeJoin = StrokeJoin.round
                        ..color = Colors.black;
                      for (final l in [...lines.map((e) => e.value), _line]) {
                        if (l.length < 4) continue;
                        final path = Path()..moveTo(l[0] / 1000 * size.width, l[1] / 1000 * size.height);
                        for (var i = 2; i < l.length; i += 2) {
                          path.lineTo(l[i] / 1000 * size.width, l[i + 1] / 1000 * size.height);
                        }
                        canvas.drawPath(path, pen);
                      }
                    }),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
      SizedBox(
        height: 40,
        child: ListView(reverse: true, padding: const EdgeInsets.symmetric(horizontal: 14), children: [
          for (final s in chat.reversed.take(12)) Text(s.$2.isEmpty ? '${c.name(s.$1)} got it!' : '${c.name(s.$1)}: ${s.$2}', style: TextStyle(color: s.$2.isEmpty ? const Color(0xFF30D158) : Colors.white70)),
        ]),
      ),
      if (drawing)
        Padding(padding: const EdgeInsets.all(8), child: gameButton('Next round', () => c.move({'r': r, 'next': 1})))
      else if (g.winners == null && !got && c.me >= 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: TextField(
            controller: _guess,
            style: const TextStyle(color: Colors.white),
            textInputAction: TextInputAction.send,
            onSubmitted: (v) {
              if (v.trim().isEmpty) return;
              c.move({'r': r, 'g': v.trim()});
              _guess.clear();
            },
            decoration: InputDecoration(hintText: 'Your guess', hintStyle: const TextStyle(color: Colors.white38), filled: true, fillColor: const Color(0xFF1C1C22), border: OutlineInputBorder(borderRadius: BorderRadius.circular(100), borderSide: BorderSide.none)),
          ),
        ),
    ]);
  }
}

// ── Last card ───────────────────────────────────────────────────────────────

/// Match the colour or the face; first to play their last card wins.
/// A card is colour*20 + face: faces 0-9, 10 skip, 11 reverse, 12 draw two.
/// 80 is a wild, 81 a wild draw four.
class LastCard extends GameState {
  final int players, seed;
  late List<int> deck;
  late final hands = List.generate(players, (_) => <int>[]);
  late int top, colour;
  int turn = 0, dir = 1, _shuffles = 0;
  final _thrown = <int>[];
  List<int>? _winners;
  LastCard(this.players, this.seed) {
    deck = Rng(seed).shuffled([
      for (var c = 0; c < 4; c++) ...[c * 20, for (var f = 1; f <= 12; f++) ...[c * 20 + f, c * 20 + f]],
      for (var i = 0; i < 4; i++) ...[80, 81],
    ]);
    for (final h in hands) {
      _give(h, 7);
    }
    final first = deck.indexWhere((c) => c < 80 && c % 20 < 10);
    top = deck.removeAt(first);
    colour = top ~/ 20;
  }

  void _give(List<int> hand, int n) {
    for (var i = 0; i < n; i++) {
      if (deck.isEmpty) {
        if (_thrown.isEmpty) return;
        deck = Rng(seed + ++_shuffles).shuffled(_thrown);
        _thrown.clear();
      }
      hand.add(deck.removeLast());
    }
  }

  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => p == turn;
  bool playable(int card) => card >= 80 || card ~/ 20 == colour || (top < 80 && card % 20 == top % 20);
  int _next(int from, [int by = 1]) => (from + dir * by) % players;

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    if (m['draw'] == 1) {
      _give(hands[p], 1);
      turn = _next(p);
      return true;
    }
    final i = asInt(m['c']);
    if (i < 0 || i >= hands[p].length || !playable(hands[p][i])) return false;
    final card = hands[p][i];
    final chosen = asInt(m['col']);
    if (card >= 80 && (chosen < 0 || chosen > 3)) return false;
    hands[p].removeAt(i);
    _thrown.add(top);
    top = card;
    colour = card >= 80 ? chosen : card ~/ 20;
    if (hands[p].isEmpty) {
      _winners = [p];
      return true;
    }
    final face = card >= 80 ? -1 : card % 20;
    var step = 1;
    if (face == 10) step = 2;
    if (face == 11) {
      dir = -dir;
      if (players == 2) step = 2;
    }
    if (face == 12 || card == 81) {
      _give(hands[_next(p)], face == 12 ? 2 : 4);
      step = 2;
    }
    turn = _next(p, step);
    return true;
  }
}

const _tones = [Color(0xFFE5484D), Color(0xFFF5B400), Color(0xFF30A46C), Color(0xFF3B82F6)];
String _face(int c) => c == 80 ? '★' : (c == 81 ? '+4' : const ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '⊘', '⇄', '+2'][c % 20]);

class LastCardView extends StatelessWidget {
  final GameCtx<GameState> c;
  const LastCardView(this.c, {super.key});

  Widget _card(int card, {VoidCallback? tap, double w = 56, bool dim = false, int? colour}) => GestureDetector(
        onTap: tap,
        child: Opacity(
          opacity: dim ? 0.45 : 1,
          child: Container(
            width: w,
            height: w * 1.5,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: card >= 80 ? (colour == null ? const Color(0xFF17171B) : _tones[colour]) : _tones[card ~/ 20], borderRadius: BorderRadius.circular(w * 0.18), border: Border.all(color: Colors.white, width: 2.5)),
            child: Text(_face(card), style: TextStyle(color: Colors.white, fontSize: w * 0.42, fontWeight: FontWeight.w900)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final g = c.state as LastCard;
    final me = c.me < 0 ? 0 : c.me;
    final hand = [for (var i = 0; i < g.hands[me].length; i++) i]..sort((a, b) => g.hands[me][a].compareTo(g.hands[me][b]));
    Future<void> play(int i) async {
      final card = g.hands[me][i];
      if (!c.myTurn || !g.playable(card)) return;
      if (card < 80) return c.move({'c': i});
      final col = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Pick a colour'),
          content: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            for (var k = 0; k < 4; k++) GestureDetector(onTap: () => Navigator.pop(ctx, k), child: CircleAvatar(radius: 24, backgroundColor: _tones[k])),
          ]),
        ),
      );
      if (col != null) c.move({'c': i, 'col': col});
    }

    return Column(children: [
      Padding(padding: const EdgeInsets.all(8), child: Text(turnLine(c, g.turn), style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800))),
      Wrap(spacing: 14, alignment: WrapAlignment.center, children: [for (var p = 0; p < g.players; p++) if (p != me) Text('${c.name(p)}: ${g.hands[p].length} card${g.hands[p].length == 1 ? '' : 's'}', style: TextStyle(color: playerColors[p], fontWeight: FontWeight.w800))]),
      Expanded(
        child: Center(
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _card(g.top, w: 90, colour: g.top >= 80 ? g.colour : null),
            const SizedBox(width: 22),
            gameButton('Draw', c.myTurn ? () => c.move({'draw': 1}) : null),
          ]),
        ),
      ),
      Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('Your cards (${hand.length})', style: const TextStyle(color: Colors.white60))),
      SizedBox(
        height: 100,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
          for (final i in hand) _card(g.hands[me][i], tap: () => play(i), dim: c.myTurn && !g.playable(g.hands[me][i])),
        ]),
      ),
      const SizedBox(height: 10),
    ]);
  }
}

// ── Mafia ───────────────────────────────────────────────────────────────────

/// Nights: the mafia choose someone, the doctor protects, the detective checks.
/// Days: everyone alive votes someone out. The host's phone closes each phase.
class Mafia extends GameState {
  static const villager = 0, mafia = 1, doctor = 2, detective = 3;
  static const roleNames = ['Villager', 'Mafia', 'Doctor', 'Detective'];
  final int players;
  late final List<int> role;
  late final alive = List<bool>.filled(players, true);
  int phase = 0; // even: night, odd: day
  final picks = <int, int>{}; // this phase: who chose whom
  String news = 'Night falls. Check your role.';
  final checks = <int, bool>{}; // what the detective has learned
  List<int>? _winners;
  Mafia(this.players, int seed) {
    final n = players >= 8 ? 3 : (players >= 6 ? 2 : 1);
    final order = Rng(seed).shuffled(List.generate(players, (i) => i));
    role = List.filled(players, villager);
    for (var i = 0; i < n; i++) {
      role[order[i]] = mafia;
    }
    role[order[n]] = doctor;
    role[order[n + 1]] = detective;
  }

  bool get night => phase.isEven;
  bool acts(int p) => alive[p] && (!night || role[p] != villager);
  bool get allIn => [for (var p = 0; p < players; p++) if (acts(p)) p].every(picks.containsKey);

  @override
  bool get ordered => false;
  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => _winners == null && acts(p) && !picks.containsKey(p);

  int _most(Iterable<int> votes) {
    final count = <int, int>{};
    for (final v in votes) {
      count[v] = (count[v] ?? 0) + 1;
    }
    if (count.isEmpty) return -1;
    final best = count.values.reduce((a, b) => a > b ? a : b);
    final top = [for (final e in count.entries) if (e.value == best) e.key];
    return top.length == 1 ? top.first : -1;
  }

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p < 0 || p >= players || asInt(m['ph']) != phase) return false;
    if (m.containsKey('had')) {
      if (p != 0) return false;
      final had = (m['had'] as List).map((e) => asInt(e)).toSet();
      if (had.any((x) => !picks.containsKey(x))) return false;
      _close({for (final x in had) x: picks[x]!});
      return true;
    }
    final t = asInt(m['t']);
    if (!acts(p) || picks.containsKey(p) || t < 0 || t >= players || !alive[t]) return false;
    picks[p] = t;
    return true;
  }

  void _close(Map<int, int> got) {
    if (night) {
      final victim = _most([for (final e in got.entries) if (role[e.key] == mafia) e.value]);
      final saved = [for (final e in got.entries) if (role[e.key] == doctor) e.value].firstOrNull;
      for (final e in got.entries) {
        if (role[e.key] == detective) checks[e.value] = role[e.value] == mafia;
      }
      if (victim >= 0 && victim != saved) {
        alive[victim] = false;
        news = 'died:$victim';
      } else {
        news = 'No one died in the night.';
      }
    } else {
      final out = _most(got.values);
      if (out >= 0) {
        alive[out] = false;
        news = 'out:$out';
      } else {
        news = 'The vote was split. No one leaves.';
      }
    }
    picks.clear();
    phase++;
    final bad = [for (var i = 0; i < players; i++) if (role[i] == mafia) i];
    final liveBad = bad.where((i) => alive[i]).length, liveGood = alive.where((a) => a).length - liveBad;
    if (liveBad == 0) {
      _winners = [for (var i = 0; i < players; i++) if (role[i] != mafia) i];
    } else if (liveBad >= liveGood) {
      _winners = bad;
    }
  }
}

Widget mafiaView(GameCtx<GameState> c) {
  final g = c.state as Mafia;
  final me = c.me;
  if (me == 0 && g.winners == null && g.allIn) {
    final ph = g.phase;
    WidgetsBinding.instance.addPostFrameCallback((_) => c.move({'ph': ph, 'had': g.picks.keys.toList()}));
  }
  final mine = me >= 0 ? g.role[me] : Mafia.villager;
  var news = g.news;
  if (news.startsWith('died:')) news = '${c.name(int.parse(news.substring(5)))} died in the night.';
  if (news.startsWith('out:')) {
    final who = int.parse(news.substring(4));
    news = '${c.name(who)} was voted out. They were ${Mafia.roleNames[g.role[who]]}.';
  }
  return Column(children: [
    Padding(padding: const EdgeInsets.all(10), child: Text(g.winners != null ? turnLine(c, -1) : (g.night ? 'Night ${g.phase ~/ 2 + 1}' : 'Day ${g.phase ~/ 2 + 1}: who goes?'), style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800))),
    Text(news, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
    const SizedBox(height: 6),
    if (me >= 0) Text('You are: ${Mafia.roleNames[mine]}${g.alive[me] ? '' : ' (out)'}', style: const TextStyle(color: Color(0xFFFFD60A), fontWeight: FontWeight.w800)),
    Expanded(
      child: ListView(padding: const EdgeInsets.all(12), children: [
        for (var p = 0; p < g.players; p++)
          Card(
            color: g.picks[me] == p ? const Color(0xFF3A5BD9) : const Color(0xFF1C1C22),
            child: ListTile(
              enabled: c.myTurn && g.alive[p],
              onTap: () => c.move({'ph': g.phase, 't': p}),
              leading: Icon(g.alive[p] ? CupertinoIcons.person_fill : CupertinoIcons.xmark_circle_fill, color: g.alive[p] ? playerColors[p % playerColors.length] : Colors.white24),
              title: Text(c.name(p), style: TextStyle(color: g.alive[p] ? Colors.white : Colors.white38, fontWeight: FontWeight.w700)),
              subtitle: (g.winners != null || (mine == Mafia.mafia && g.role[p] == Mafia.mafia && p != me))
                  ? Text(Mafia.roleNames[g.role[p]], style: const TextStyle(color: Color(0xFFFF453A)))
                  : (mine == Mafia.detective && g.checks.containsKey(p) ? Text(g.checks[p]! ? 'Mafia!' : 'Not mafia', style: const TextStyle(color: Color(0xFFFFD60A))) : null),
              trailing: !g.night && g.winners == null && g.picks.containsValue(p) ? Text('${g.picks.values.where((v) => v == p).length}', style: const TextStyle(color: Colors.white, fontSize: 18)) : null,
            ),
          ),
        if (me == 0 && g.winners == null && !g.allIn) TextButton(onPressed: () => c.move({'ph': g.phase, 'had': g.picks.keys.toList()}), child: const Text('Move on without the rest')),
      ]),
    ),
  ]);
}
