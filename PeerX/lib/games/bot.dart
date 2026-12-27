// The computer opponent for the board games: it looks a few moves ahead.
import 'dart:math';
import 'board.dart';
import 'chess.dart';
import 'core.dart';

/// The computer's move for the side to play in [state], or null if it has none.
/// Plain data in and out, so it can run off the screen's thread.
Map<String, dynamic>? botMove(GameState state, {required bool hard, int? seed, int millis = 1500}) {
  final r = Random(seed);
  final moves = _moves(state);
  if (moves.isEmpty || state.winners != null) return null;
  if (moves.length == 1) return moves.first;
  final me = _turn(state);
  moves.shuffle(r);

  // Easy looks one move ahead and often doesn't bother.
  if (!hard) {
    if (r.nextDouble() < 0.3) return moves[r.nextInt(moves.length)];
    var best = moves.first;
    var bestScore = -1 << 30;
    for (final m in moves) {
      final s = _after(state, m);
      if (s == null) continue;
      final v = _turn(s) == me ? _value(s, me) : _value(s, me);
      final noisy = v + r.nextInt(60);
      if (noisy > bestScore) {
        bestScore = noisy;
        best = m;
      }
    }
    return best;
  }

  final clock = Stopwatch()..start();
  var best = moves.first;
  final deepest = switch (state) { LineGame g => g.w == 3 ? 9 : 8, Reversi() => 6, Checkers() => 8, _ => 5 };
  for (var depth = 1; depth <= deepest; depth++) {
    var alpha = -(1 << 30);
    var chosen = best;
    var finished = true;
    // The best from the last, shallower look goes first: more gets skipped.
    for (final m in [best, ...moves.where((x) => !identical(x, best))]) {
      final s = _after(state, m);
      if (s == null) continue;
      final v = _search(s, depth - 1, alpha, 1 << 30, me, clock, millis);
      if (v == null) {
        finished = false;
        break;
      }
      if (v > alpha) {
        alpha = v;
        chosen = m;
      }
    }
    // A half-finished look is still useful: its first move was the old best.
    best = chosen;
    if (!finished || alpha >= _win || clock.elapsedMilliseconds > millis) break;
  }
  return best;
}

const _win = 1000000;

int? _search(GameState s, int depth, int alpha, int beta, int me, Stopwatch clock, int millis) {
  if (s.winners != null) {
    if (s.winners!.isEmpty) return 0;
    // Sooner wins and later losses are better.
    return s.winners!.contains(me) ? _win + depth : -_win - depth;
  }
  var moves = const <Map<String, dynamic>>[];
  int? standing;
  if (depth <= 0) {
    // Chess: don't stop in the middle of an exchange.
    if (s is! Chess || depth <= -3) return _value(s, me);
    standing = _value(s, me);
    moves = [for (final m in _moves(s)) if (s.b[m['t'] as int] != '.') m];
    if (moves.isEmpty) return standing;
  } else {
    moves = _moves(s);
  }
  if (clock.elapsedMilliseconds > millis) return null;
  final mine = _turn(s) == me;
  var a = alpha, b = beta;
  if (standing != null) {
    // Either side may stop capturing here.
    if (mine && standing > a) a = standing;
    if (!mine && standing < b) b = standing;
    if (a >= b) return mine ? a : b;
  }
  for (final m in moves) {
    final next = _after(s, m);
    if (next == null) continue;
    final v = _search(next, depth - 1, a, b, me, clock, millis);
    if (v == null) return null;
    if (mine) {
      if (v > a) a = v;
    } else {
      if (v < b) b = v;
    }
    if (a >= b) break;
  }
  return mine ? a : b;
}

int _turn(GameState s) => switch (s) { LineGame g => g.turn, Reversi g => g.turn, Checkers g => g.turn, Chess g => g.turn, _ => 0 };

List<Map<String, dynamic>> _moves(GameState s) {
  switch (s) {
    case LineGame g:
      if (g.drop) {
        // Middle columns first: they are usually best.
        final cols = List.generate(g.w, (i) => i)..sort((a, b) => (a - g.w ~/ 2).abs().compareTo((b - g.w ~/ 2).abs()));
        return [for (final x in cols) if (g.cells[x] < 0) {'x': x, 'y': 0}];
      }
      return [for (var i = 0; i < g.cells.length; i++) if (g.cells[i] < 0) {'x': i % g.w, 'y': i ~/ g.w}];
    case Reversi g:
      return [for (var i = 0; i < 64; i++) if (g.flips(i, g.turn).isNotEmpty) {'a': i}];
    case Checkers g:
      return [for (final path in g.moves(g.turn)) {'path': path}];
    case Chess g:
      final list = g.legal();
      // Captures first.
      list.sort((a, b) => (_piece[g.b[b.to].toLowerCase()] ?? 0).compareTo(_piece[g.b[a.to].toLowerCase()] ?? 0));
      return [for (final m in list) {'f': m.from, 't': m.to, if (m.promo.isNotEmpty) 'q': m.promo}];
    default:
      return [];
  }
}

GameState? _after(GameState s, Map<String, dynamic> m) {
  final GameState c = switch (s) { LineGame g => g.copy(), Reversi g => g.copy(), Checkers g => g.copy(), Chess g => g.copy(), _ => s };
  return !identical(c, s) && c.apply(_turn(c), m) ? c : null;
}

const _piece = {'p': 100, 'n': 320, 'b': 330, 'r': 500, 'q': 900, 'k': 0};

/// How good the position is for [me].
int _value(GameState s, int me) {
  if (s.winners != null) return s.winners!.isEmpty ? 0 : (s.winners!.contains(me) ? _win : -_win);
  switch (s) {
    case LineGame g:
      // Every window that could still become a line counts for its owner.
      var score = 0;
      for (var y = 0; y < g.h; y++) {
        for (var x = 0; x < g.w; x++) {
          for (final (dx, dy) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
            final ex = x + dx * (g.need - 1), ey = y + dy * (g.need - 1);
            if (ex < 0 || ey < 0 || ex >= g.w || ey >= g.h) continue;
            var a = 0, b = 0;
            for (var i = 0; i < g.need; i++) {
              final v = g.cells[(y + dy * i) * g.w + x + dx * i];
              if (v == me) a++;
              if (v == 1 - me) b++;
            }
            if (b == 0 && a > 0) score += a * a * a;
            if (a == 0 && b > 0) score -= b * b * b;
          }
        }
      }
      return score;
    case Reversi g:
      var score = 0;
      for (var i = 0; i < 64; i++) {
        final v = g.cells[i];
        if (v < 0) continue;
        final x = i % 8, y = i ~/ 8;
        final ex = x == 0 || x == 7, ey = y == 0 || y == 7;
        final nx = x == 1 || x == 6, ny = y == 1 || y == 6;
        final worth = ex && ey ? 120 : (nx && ny ? -30 : (ex || ey ? (nx || ny ? -5 : 15) : 2));
        score += v == me ? worth : -worth;
      }
      var mobility = 0;
      for (var i = 0; i < 64; i++) {
        if (g.flips(i, me).isNotEmpty) mobility++;
        if (g.flips(i, 1 - me).isNotEmpty) mobility--;
      }
      return score + mobility * 6;
    case Checkers g:
      var score = 0;
      for (var i = 0; i < 64; i++) {
        final v = g.cells[i];
        if (v == 0) continue;
        final king = v == 2 || v == 4;
        final forward = v == 1 ? 7 - i ~/ 8 : i ~/ 8;
        final worth = king ? 180 : 100 + forward * 4;
        score += Checkers.owner(v) == me ? worth : -worth;
      }
      return score;
    case Chess g:
      var score = 0;
      for (var i = 0; i < 64; i++) {
        final c = g.b[i];
        if (c == '.') continue;
        final kind = c.toLowerCase(), side = Chess.side(c);
        final x = i % 8, y = i ~/ 8;
        final centre = 6 - (x - 3.5).abs().floor() - (y - 3.5).abs().floor(); // 0 at corners, 6 in the middle
        var worth = _piece[kind]!;
        if (kind == 'n' || kind == 'b') worth += centre * 6;
        if (kind == 'p') worth += (side == 0 ? 6 - y : y - 1) * 7 + (x >= 2 && x <= 5 ? centre * 2 : 0);
        if (kind == 'k') worth -= centre * 8;
        score += side == me ? worth : -worth;
      }
      return score;
    default:
      return 0;
  }
}
