import 'package:flutter/material.dart';
import 'core.dart';
import 'icons.dart';
import 'widgets.dart';
import 'banks.dart';

// ── Word guess: everyone hunts the same five letters ─────────────────────────

class WordGuess extends GameState {
  static const tries = 6;
  final int players;
  final String word;
  late final guesses = List.generate(players, (_) => <String>[]);
  List<int>? _winners;
  WordGuess(this.players, int seed) : word = answers[Rng(seed).next(answers.length)];

  @override
  bool get ordered => false;
  @override
  List<int>? get winners => _winners;
  bool found(int p) => guesses[p].contains(word);
  bool finished(int p) => found(p) || guesses[p].length >= tries;
  @override
  bool canMove(int p) => _winners == null && !finished(p);

  /// 2 right place, 1 elsewhere, 0 not in the word.
  List<int> marks(String g) {
    final out = List<int>.filled(5, 0);
    final left = <String, int>{};
    for (var i = 0; i < 5; i++) {
      if (g[i] == word[i]) {
        out[i] = 2;
      } else {
        left[word[i]] = (left[word[i]] ?? 0) + 1;
      }
    }
    for (var i = 0; i < 5; i++) {
      if (out[i] == 0 && (left[g[i]] ?? 0) > 0) {
        out[i] = 1;
        left[g[i]] = left[g[i]]! - 1;
      }
    }
    return out;
  }

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p < 0 || p >= players || finished(p)) return false;
    final w = '${m['w']}';
    if (asInt(m['k']) != guesses[p].length || !isWord(w)) return false;
    guesses[p].add(w);
    if (List.generate(players, finished).every((f) => f)) {
      final who = [for (var k = 0; k < players; k++) if (found(k)) k];
      if (who.isEmpty) {
        _winners = [];
      } else {
        final best = who.map((k) => guesses[k].length).reduce((a, b) => a < b ? a : b);
        _winners = [for (final k in who) if (guesses[k].length == best) k];
      }
    }
    return true;
  }
}

class WordView extends StatefulWidget {
  final GameCtx<GameState> c;
  const WordView(this.c, {super.key});
  @override
  State<WordView> createState() => _WordViewState();
}

class _WordViewState extends State<WordView> {
  String _typed = '';
  bool _unknown = false; // the last try wasn't a word

  @override
  Widget build(BuildContext context) {
    final c = widget.c, g = c.state as WordGuess;
    final me = c.me < 0 ? 0 : c.me;
    final mine = g.guesses[me];
    const tone = [Color(0xFF3A3A42), Color(0xFFC9A227), Color(0xFF2E9E57)];
    final keys = <String, int>{};
    for (final w in mine) {
      final m = g.marks(w);
      for (var i = 0; i < 5; i++) {
        if (m[i] > (keys[w[i]] ?? -1)) keys[w[i]] = m[i];
      }
    }
    Widget cell(String l, Color color) => Container(width: 48, height: 48, margin: const EdgeInsets.all(3), alignment: Alignment.center, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white24)), child: Text(l, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)));
    Widget key(String label, VoidCallback tap, {Color color = const Color(0xFF55555F), int flex = 2}) => Expanded(
          flex: flex,
          child: GestureDetector(
            onTap: tap,
            child: Container(height: 44, margin: const EdgeInsets.all(2), alignment: Alignment.center, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)), child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
          ),
        );
    void type(String l) {
      if (c.myTurn && _typed.length < 5) setState(() {
            _typed += l;
            _unknown = false;
          });
    }

    return Column(children: [
      Padding(padding: const EdgeInsets.all(8), child: Text(g.winners != null ? '${turnLine(c, -1)} · ${g.word}' : (g.finished(me) ? 'Waiting for the others' : (_unknown ? 'Not a word' : 'Find the word')), style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800))),
      Text([for (var p = 0; p < g.players; p++) if (p != me) '${c.name(p)}: ${g.found(p) ? 'got it in ${g.guesses[p].length}' : '${g.guesses[p].length}/6'}'].join('   '), style: const TextStyle(color: Colors.white60)),
      Expanded(
        child: Center(
          child: FittedBox(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var r = 0; r < WordGuess.tries; r++)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < 5; i++)
                    r < mine.length ? cell(mine[r][i], tone[g.marks(mine[r])[i]]) : cell(r == mine.length && i < _typed.length ? _typed[i] : '', Colors.transparent),
                ]),
            ]),
          ),
        ),
      ),
      if (c.myTurn)
        Padding(
          padding: const EdgeInsets.all(4),
          child: Column(children: [
            for (final (row, i) in const [('QWERTYUIOP', 0), ('ASDFGHJKL', 1), ('ZXCVBNM', 2)])
              Row(children: [
                if (i == 2)
                  key('OK', () {
                    if (_typed.length != 5) return;
                    if (!isWord(_typed)) {
                      setState(() => _unknown = true);
                      return;
                    }
                    c.move({'w': _typed, 'k': mine.length});
                    setState(() => _typed = '');
                  }, color: const Color(0xFF2E9E57), flex: 3),
                for (final l in row.split('')) key(l, () => type(l), color: keys[l] == null ? const Color(0xFF55555F) : (keys[l] == 0 ? const Color(0xFF26262C) : tone[keys[l]!])),
                if (i == 2) key('DEL', () => setState(() {
                      _typed = _typed.isEmpty ? '' : _typed.substring(0, _typed.length - 1);
                      _unknown = false;
                    }), flex: 3),
              ]),
          ]),
        ),
    ]);
  }
}

// ── Memory match ────────────────────────────────────────────────────────────

class Memory extends GameState {
  final int players;
  late final List<int> cards; // which symbol each card carries
  final taken = <int>{};
  late final score = List<int>.filled(players, 0);
  int turn = 0;
  List<int> last = const [];
  List<int>? _winners;
  Memory(this.players, int seed) {
    final r = Rng(seed);
    final pick = r.shuffled(List.generate(symbolCount, (i) => i)).take(10);
    cards = r.shuffled([...pick, ...pick]);
  }
  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => p == turn;

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    final a = asInt(m['a']), b = asInt(m['b']);
    if (a == b || a < 0 || b < 0 || a >= cards.length || b >= cards.length || taken.contains(a) || taken.contains(b)) return false;
    last = [a, b];
    if (cards[a] == cards[b]) {
      taken.addAll(last);
      score[p]++;
      if (taken.length == cards.length) {
        final best = score.reduce((x, y) => x > y ? x : y);
        final top = [for (var k = 0; k < players; k++) if (score[k] == best) k];
        _winners = top.length == players ? [] : top;
      }
    } else {
      turn = (turn + 1) % players;
    }
    return true;
  }
}

class MemoryView extends StatefulWidget {
  final GameCtx<GameState> c;
  const MemoryView(this.c, {super.key});
  @override
  State<MemoryView> createState() => _MemoryViewState();
}

class _MemoryViewState extends State<MemoryView> {
  int? _first;

  @override
  Widget build(BuildContext context) {
    final c = widget.c, g = c.state as Memory;
    if (!c.myTurn) _first = null;
    return GameFrame(
      status: turnLine(c, g.turn),
      aspect: 4 / 5,
      below: Wrap(spacing: 14, alignment: WrapAlignment.center, children: [for (var p = 0; p < g.players; p++) Text('${c.name(p)} ${g.score[p]}', style: TextStyle(color: playerColors[p], fontWeight: FontWeight.w800))]),
      board: PaintBoard(
        onTap: (at) {
          if (!c.myTurn) return;
          final i = (at.dy * 5).floor() * 4 + (at.dx * 4).floor();
          if (i >= g.cards.length || g.taken.contains(i) || i == _first) return;
          if (_first == null) {
            setState(() => _first = i);
          } else {
            final a = _first!;
            setState(() => _first = null);
            c.move({'a': a, 'b': i});
          }
        },
        paint: (canvas, size) {
          final w = size.width / 4, h = size.height / 5;
          for (var i = 0; i < g.cards.length; i++) {
            final r = Rect.fromLTWH((i % 4) * w + 4, (i ~/ 4) * h + 4, w - 8, h - 8);
            // The last pair stays up until the next pick, so it can be remembered.
            final up = g.taken.contains(i) || i == _first || (_first == null && g.last.contains(i));
            canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(12)), Paint()..color = up ? (g.taken.contains(i) ? const Color(0xFF1F5C36) : const Color(0xFFF2F2F7)) : const Color(0xFF4B3FB8));
            if (up) {
              paintSymbol(canvas, g.cards[i], r.center, w * 0.22, g.taken.contains(i) ? Colors.white70 : symbolColor(g.cards[i]));
            } else {
              canvas.drawCircle(r.center, w * 0.07, Paint()..color = Colors.white38);
            }
          }
        },
      ),
    );
  }
}
