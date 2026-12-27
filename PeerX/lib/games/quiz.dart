import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'core.dart';
import 'widgets.dart';
import 'banks.dart';
import 'quiz_data.dart';

/// Country outlines (Natural Earth, public domain), loaded once.
class Countries {
  static List<({String name, String continent, List<List<int>> shape})> all = const [];

  static Future<void> load([AssetBundle? bundle]) async {
    if (all.isNotEmpty) return;
    use(await (bundle ?? rootBundle).loadString('assets/games/countries.json'));
  }

  static void use(String json) {
    all = [
      for (final e in jsonDecode(json) as List)
        (name: e['n'] as String, continent: e['c'] as String, shape: [for (final r in e['s'] as List) (r as List).cast<int>()]),
    ];
  }
}

class Question {
  final String ask, big;
  final int shape; // a country to draw, or -1
  final List<String> options;
  final int right;
  const Question(this.ask, this.options, this.right, {this.big = '', this.shape = -1});
}

/// Ten questions, everyone answers each. The host's phone closes a round once
/// all answers are in (or skips whoever isn't there), so every phone counts
/// the same answers.
class Quiz extends GameState {
  static const rounds = 10;
  final String kind; // country | city | flag | trivia
  final int players, seed;
  late final List<Question> questions = _make();
  final answers = List.generate(rounds, (_) => <int, int>{});
  late final score = List<int>.filled(players, 0);
  int round = 0;
  List<int>? _winners;
  /// Trivia's topic, or -1 for a mix. Set before the first question is read.
  int topic = -1;
  Quiz(this.kind, this.players, this.seed);

  @override
  bool get ordered => false;
  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => _winners == null && !answers[round].containsKey(p);
  bool get allIn => _winners == null && answers[round].length == players;

  List<Question> _make() {
    final r = Rng(seed);
    List<Question> pick<T>(List<T> items, Question Function(T item, List<T> others) make) {
      final order = r.shuffled(items);
      return [for (var i = 0; i < rounds; i++) make(order[i % order.length], order)];
    }

    (List<String>, int) options(String right, List<String> wrong) {
      final four = r.shuffled([right, ...r.shuffled(wrong.where((w) => w != right).toSet()).take(3)]);
      return (four, four.indexOf(right));
    }

    switch (kind) {
      case 'flag':
        return pick(flags, (f, all) {
          final o = options(f.$2, [for (final x in all) x.$2]);
          return Question('Whose flag is this?', o.$1, o.$2, big: f.$1);
        });
      case 'city':
        return pick(cityClues, (c, all) {
          final o = options(c.$1, [for (final x in all) x.$1]);
          return Question(c.$2, o.$1, o.$2);
        });
      case 'country':
        final list = Countries.all;
        if (list.isEmpty) return List.filled(rounds, const Question('The map is loading', ['...'], 0));
        return pick(List.generate(list.length, (i) => i), (i, all) {
          // Wrong answers from the same part of the world first.
          final near = [for (final x in list) if (x.continent == list[i].continent) x.name];
          final o = options(list[i].name, near.length >= 4 ? near : [for (final x in list) x.name]);
          return Question('Which country is this?', o.$1, o.$2, shape: i);
        });
      default:
        return pick(triviaFor(topic), (t, all) {
          final o = options(t.$2, t.$3);
          return Question(t.$1, o.$1, o.$2);
        });
    }
  }

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p < 0 || p >= players) return false;
    if (m.containsKey('end')) {
      // Only the host closes a round; [had] says whose answers count.
      if (p != 0 || asInt(m['end']) != round) return false;
      final had = (m['had'] as List).map((e) => asInt(e)).toSet();
      if (had.any((x) => !answers[round].containsKey(x))) return false; // still on its way
      for (final x in had) {
        if (answers[round][x] == questions[round].right) score[x] += 10;
      }
      round++;
      if (round >= rounds) {
        round = rounds - 1;
        final best = score.reduce((a, b) => a > b ? a : b);
        final top = [for (var k = 0; k < players; k++) if (score[k] == best) k];
        _winners = best == 0 || (top.length == players && players > 1) ? [] : top;
      }
      return true;
    }
    final r = asInt(m['r']), c = asInt(m['c']);
    if (r != round || c < 0 || c >= questions[r].options.length || answers[r].containsKey(p)) return false;
    answers[r][p] = c;
    return true;
  }
}

class _ShapePainter extends CustomPainter {
  final List<List<int>> rings;
  _ShapePainter(this.rings);
  @override
  void paint(Canvas canvas, Size size) {
    var w = 1, h = 1;
    for (final r in rings) {
      for (var i = 0; i < r.length; i += 2) {
        if (r[i] > w) w = r[i];
        if (r[i + 1] > h) h = r[i + 1];
      }
    }
    final s = (size.width / w < size.height / h ? size.width / w : size.height / h) * 0.94;
    canvas.translate((size.width - w * s) / 2, (size.height - h * s) / 2);
    final path = Path();
    for (final r in rings) {
      for (var i = 0; i < r.length; i += 2) {
        i == 0 ? path.moveTo(r[i] * s, r[i + 1] * s) : path.lineTo(r[i] * s, r[i + 1] * s);
      }
      path.close();
    }
    canvas.drawPath(path, Paint()..color = const Color(0xFF30D158));
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.white);
  }

  @override
  bool shouldRepaint(_ShapePainter old) => old.rings != rings;
}

Widget quizView(GameCtx<GameState> c) => _QuizView(c);

/// How long each question stays open.
const quizSeconds = 20;

class _QuizView extends StatefulWidget {
  final GameCtx<GameState> c;
  const _QuizView(this.c);
  @override
  State<_QuizView> createState() => _QuizViewState();
}

class _QuizViewState extends State<_QuizView> {
  Timer? _timer;
  int _round = -1, _left = quizSeconds;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final c = widget.c, g = c.state as Quiz;
      // The clock waits while anyone is missing.
      if (!mounted || !c.running || !c.clock || g.winners != null) return;
      setState(() {
        if (_left > 0) _left--;
      });
      // The host's phone closes the question when time is up.
      if (_left == 0 && c.me == 0) c.move({'end': g.round, 'had': g.answers[g.round].keys.toList()});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c, g = c.state as Quiz;
    if (_round != g.round) {
      _round = g.round;
      _left = quizSeconds;
    }
    return _quizBody(c, g, _left);
  }
}

Widget _quizBody(GameCtx<GameState> c, Quiz g, int left) {
  if (g.kind == 'country' && Countries.all.isEmpty) return const Center(child: CircularProgressIndicator());
  // The host's phone closes the round as soon as every answer is in.
  if (c.me == 0 && g.allIn) {
    final r = g.round;
    WidgetsBinding.instance.addPostFrameCallback((_) => c.move({'end': r, 'had': g.answers[r].keys.toList()}));
  }
  final over = g.winners != null;
  final q = g.questions[g.round];
  final mine = g.answers[g.round][c.me];
  final last = g.round > 0 && !over ? g.questions[g.round - 1] : null;
  return Column(children: [
    Padding(padding: const EdgeInsets.all(8), child: Text(over ? turnLine(c, -1) : 'Question ${g.round + 1} of ${Quiz.rounds}  ·  ${left}s', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800))),
    Wrap(spacing: 14, alignment: WrapAlignment.center, children: [for (var p = 0; p < g.players; p++) Text('${c.name(p)} ${g.score[p]}${!over && g.answers[g.round].containsKey(p) ? ' ✓' : ''}', style: TextStyle(color: playerColors[p % playerColors.length], fontWeight: FontWeight.w800))]),
    if (last != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Last answer: ${last.options[last.right]}', style: const TextStyle(color: Colors.white54))),
    Expanded(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            if (q.shape >= 0) SizedBox(height: 220, width: double.infinity, child: CustomPaint(painter: _ShapePainter(Countries.all[q.shape].shape))),
            if (q.big.isNotEmpty) Text(q.big, style: const TextStyle(fontSize: 96)),
            const SizedBox(height: 14),
            Text(q.ask, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w700)),
            const SizedBox(height: 18),
            for (var i = 0; i < q.options.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: c.myTurn ? () => c.move({'r': g.round, 'c': i}) : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF26262E),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: over && i == q.right ? const Color(0xFF1F7A3A) : (mine == i ? const Color(0xFF3A5BD9) : const Color(0xFF1C1C22)),
                      disabledForegroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    child: Text(q.options[i], textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            if (mine != null && !over && g.players > 1) const Text('Waiting for the others', style: TextStyle(color: Colors.white54)),
                      ]),
        ),
      ),
    ),
  ]);
}
