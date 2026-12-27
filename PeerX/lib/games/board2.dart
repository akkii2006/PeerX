import 'package:flutter/material.dart';
import 'core.dart';
import 'icons.dart';
import 'widgets.dart';

int _die(int seed, int n) => Rng(seed * 31 + n * 7919).next(6) + 1;

// ── Snakes and Ladders ──────────────────────────────────────────────────────

class Snakes extends GameState {
  static const jumps = {4: 14, 9: 31, 21: 42, 28: 84, 36: 44, 51: 67, 71: 91, 80: 100, 16: 6, 47: 26, 49: 11, 56: 53, 62: 19, 64: 60, 87: 24, 93: 73, 95: 75, 98: 78};
  final int players, seed;
  late final pos = List<int>.filled(players, 0);
  int turn = 0, turns = 0, lastRoll = 0, lastPlayer = -1;
  List<int>? _winners;
  Snakes(this.players, this.seed);
  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => p == turn;

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    final d = _die(seed, turns++);
    lastRoll = d;
    lastPlayer = p;
    var to = pos[p] + d;
    if (to > 100) to = pos[p]; // the last square needs the exact number
    pos[p] = jumps[to] ?? to;
    if (pos[p] == 100) {
      _winners = [p];
    } else if (d != 6) {
      turn = (turn + 1) % players;
    }
    return true;
  }
}

Widget snakesView(GameCtx<GameState> c) {
  final g = c.state as Snakes;
  Offset cell(int n, double s) {
    final i = n - 1, row = i ~/ 10, col = row.isEven ? i % 10 : 9 - i % 10;
    return Offset((col + 0.5) * s, (9 - row + 0.5) * s);
  }

  return GameFrame(
    status: '${turnLine(c, g.turn)}${g.lastRoll > 0 ? '\n${c.name(g.lastPlayer)} rolled ${g.lastRoll}' : ''}',
    below: gameButton('Roll the dice', c.myTurn ? () => c.move({}) : null),
    board: PaintBoard(paint: (canvas, size) {
      final s = size.width / 10;
      for (var n = 1; n <= 100; n++) {
        final at = cell(n, s);
        canvas.drawRect(Rect.fromCenter(center: at, width: s, height: s), Paint()..color = [const Color(0xFFFFF3C4), const Color(0xFFBDE0FE), const Color(0xFFFFC8DD), const Color(0xFFCDEAC0)][n % 4]);
        drawText(canvas, '$n', at - Offset(s * 0.2, s * 0.28), s * 0.22, color: Colors.black54);
      }
      for (final e in Snakes.jumps.entries) {
        final a = cell(e.key, s), b = cell(e.value, s);
        if (e.value > e.key) {
          final n = Offset(-(b - a).dy, (b - a).dx) / (b - a).distance * s * 0.16;
          final wood = Paint()
            ..color = const Color(0xCC8B5A2B)
            ..strokeWidth = s * 0.07;
          canvas.drawLine(a + n, b + n, wood);
          canvas.drawLine(a - n, b - n, wood);
          final rungs = ((b - a).distance / (s * 0.35)).floor();
          for (var i = 1; i < rungs; i++) {
            final at = Offset.lerp(a, b, i / rungs)!;
            canvas.drawLine(at + n, at - n, wood);
          }
        } else {
          final mid = Offset.lerp(a, b, 0.5)! + Offset(-(b - a).dy, (b - a).dx) * 0.22;
          canvas.drawPath(
              Path()
                ..moveTo(a.dx, a.dy)
                ..quadraticBezierTo(mid.dx, mid.dy, b.dx, b.dy),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = s * 0.2
                ..strokeCap = StrokeCap.round
                ..color = const Color(0xCC2D9B4E));
          canvas.drawCircle(a, s * 0.18, Paint()..color = const Color(0xFF1F7A3A));
          canvas.drawCircle(a - Offset(s * 0.06, s * 0.03), s * 0.035, Paint()..color = Colors.white);
          canvas.drawCircle(a + Offset(s * 0.06, -s * 0.03), s * 0.035, Paint()..color = Colors.white);
        }
      }
      for (var p = 0; p < g.players; p++) {
        final at = g.pos[p] == 0 ? Offset((p + 0.5) * s * 0.6, size.height - s * 0.15) : cell(g.pos[p], s) + Offset((p % 2 - 0.5) * s * 0.3, (p ~/ 2 - 0.3) * s * 0.3);
        drawPiece(canvas, at, s * 0.22, playerColors[p]);
      }
    }),
  );
}

// ── Ludo ────────────────────────────────────────────────────────────────────

/// The 52 squares of the loop, as cells of a 15×15 board, from red's start.
final ludoTrack = <(int, int)>[
  for (var x = 1; x <= 5; x++) (x, 6),
  for (var y = 5; y >= 0; y--) (6, y),
  (7, 0), (8, 0),
  for (var y = 1; y <= 5; y++) (8, y),
  for (var x = 9; x <= 14; x++) (x, 6),
  (14, 7), (14, 8),
  for (var x = 13; x >= 9; x--) (x, 8),
  for (var y = 9; y <= 14; y++) (8, y),
  (7, 14), (6, 14),
  for (var y = 13; y >= 9; y--) (6, y),
  for (var x = 5; x >= 0; x--) (x, 8),
  (0, 7), (0, 6),
];

class Ludo extends GameState {
  final int players, seed;
  /// Per token: -1 in the yard, 0..50 round the loop, 51..55 home stretch, 56 in.
  late final tokens = List.generate(players, (_) => List<int>.filled(4, -1));
  int turn = 0, turns = 0, lastRoll = 0, lastPlayer = -1;
  List<int>? _winners;
  Ludo(this.players, this.seed);
  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => p == turn;

  /// Which corner a player has (two players sit opposite each other).
  int corner(int p) => players == 2 ? p * 2 : p;
  int square(int p, int rel) => (corner(p) * 13 + rel) % 52;

  /// The number about to be played: seen before choosing a token.
  int get roll => _die(seed, turns);

  List<int> options(int p) => [
        for (var t = 0; t < 4; t++)
          if ((tokens[p][t] == -1 && roll == 6) || (tokens[p][t] >= 0 && tokens[p][t] < 56 && tokens[p][t] + roll <= 56)) t,
      ];

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    final opts = options(p);
    final t = asInt(m['t']);
    final d = roll;
    if (opts.isEmpty ? t != -1 : !opts.contains(t)) return false;
    turns++;
    lastRoll = d;
    lastPlayer = p;
    var again = d == 6;
    if (t >= 0) {
      final to = tokens[p][t] < 0 ? 0 : tokens[p][t] + d;
      tokens[p][t] = to;
      if (to <= 50) {
        final at = square(p, to);
        // Start squares and the star squares are safe.
        if (at % 13 != 0 && at % 13 != 8) {
          for (var o = 0; o < players; o++) {
            if (o == p) continue;
            for (var k = 0; k < 4; k++) {
              if (tokens[o][k] >= 0 && tokens[o][k] <= 50 && square(o, tokens[o][k]) == at) {
                tokens[o][k] = -1;
                again = true;
              }
            }
          }
        }
      }
      if (to == 56) again = true;
      if (tokens[p].every((x) => x == 56)) {
        _winners = [p];
        return true;
      }
    }
    if (!again) turn = (turn + 1) % players;
    return true;
  }

  /// Where a token is drawn, in board cells.
  Offset spot(int p, int t) {
    final k = corner(p), at = tokens[p][t];
    if (at < 0) {
      const yards = [(1.9, 1.9), (10.9, 1.9), (10.9, 10.9), (1.9, 10.9)];
      return Offset(yards[k].$1 + (t % 2) * 2.2, yards[k].$2 + (t ~/ 2) * 2.2);
    }
    if (at <= 50) {
      final c = ludoTrack[square(p, at)];
      return Offset(c.$1 + 0.5, c.$2 + 0.5);
    }
    if (at == 56) return const [Offset(6.6, 7.5), Offset(7.5, 6.6), Offset(8.4, 7.5), Offset(7.5, 8.4)][k];
    final i = at - 51;
    return [Offset(1.5 + i, 7.5), Offset(7.5, 1.5 + i), Offset(13.5 - i, 7.5), Offset(7.5, 13.5 - i)][k];
  }
}

Widget ludoView(GameCtx<GameState> c) {
  final g = c.state as Ludo;
  final opts = c.myTurn ? g.options(c.me) : const <int>[];
  return GameFrame(
    status: '${turnLine(c, g.turn)}${g.winners == null ? '\nDice: ${g.roll}' : ''}',
    below: c.myTurn && opts.isEmpty ? gameButton('No move, pass', () => c.move({'t': -1})) : Text(opts.isEmpty ? '' : 'Tap a token', style: const TextStyle(color: Colors.white60)),
    board: PaintBoard(
      onTap: (at) {
        if (opts.isEmpty) return;
        final cell = Offset(at.dx * 15, at.dy * 15);
        var best = opts.first;
        for (final t in opts) {
          if ((g.spot(c.me, t) - cell).distance < (g.spot(c.me, best) - cell).distance) best = t;
        }
        if ((g.spot(c.me, best) - cell).distance < 1.3) c.move({'t': best});
      },
      paint: (canvas, size) {
        final s = size.width / 15;
        Rect box(num x, num y, [num w = 1, num h = 1]) => Rect.fromLTWH(x * s, y * s, w * s, h * s);
        const tones = [Color(0xFFE5484D), Color(0xFF30A46C), Color(0xFFF5C518), Color(0xFF3B82F6)];
        canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFF7F3EA));
        for (final (k, x, y) in const [(0, 0, 0), (1, 9, 0), (2, 9, 9), (3, 0, 9)]) {
          canvas.drawRect(box(x, y, 6, 6), Paint()..color = tones[k]);
          canvas.drawRRect(RRect.fromRectAndRadius(box(x + 0.8, y + 0.8, 4.4, 4.4), Radius.circular(s)), Paint()..color = Colors.white);
        }
        final line = Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.black26;
        for (var i = 0; i < 52; i++) {
          final r = box(ludoTrack[i].$1, ludoTrack[i].$2);
          if (i % 13 == 0) canvas.drawRect(r, Paint()..color = tones[i ~/ 13].withValues(alpha: 0.75));
          canvas.drawRect(r, line);
          if (i % 13 == 8) paintSymbol(canvas, 0, r.center, s * 0.34, Colors.black38);
        }
        for (var i = 0; i < 5; i++) {
          for (final (k, x, y) in [(0, 1 + i, 7), (1, 7, 1 + i), (2, 13 - i, 7), (3, 7, 13 - i)]) {
            canvas.drawRect(box(x, y), Paint()..color = tones[k]);
            canvas.drawRect(box(x, y), line);
          }
        }
        canvas.drawRect(box(6, 6, 3, 3), Paint()..color = const Color(0xFF26262C));
        paintSymbol(canvas, 0, Offset(7.5 * s, 7.5 * s), s * 0.9, const Color(0xFFF5C518));
        for (var p = 0; p < g.players; p++) {
          for (var t = 0; t < 4; t++) {
            final at = g.spot(p, t) * s;
            final can = p == c.me && opts.contains(t);
            if (can) canvas.drawCircle(at, s * 0.62, Paint()..color = Colors.black45);
            drawPiece(canvas, at, s * (can ? 0.46 : 0.38), tones[g.corner(p)]);
          }
        }
      },
    ),
  );
}

// ── Battleship ──────────────────────────────────────────────────────────────

class Battleship extends GameState {
  static const sizes = [5, 4, 3, 3, 2];
  late final List<List<List<int>>> fleets;
  final shots = [<int>{}, <int>{}]; // fired by each player
  int turn = 0;
  List<int>? _winners;
  int lastShot = -1;
  bool lastHit = false;

  Battleship(int seed) {
    fleets = List.generate(2, (p) {
      final r = Rng(seed * 17 + p * 991 + 5);
      final used = <int>{}, ships = <List<int>>[];
      for (final len in sizes) {
        while (true) {
          final across = r.next(2) == 0;
          final x = r.next(across ? 11 - len : 10), y = r.next(across ? 10 : 11 - len);
          final cells = [for (var i = 0; i < len; i++) (y + (across ? 0 : i)) * 10 + x + (across ? i : 0)];
          if (cells.any(used.contains)) continue;
          used.addAll(cells);
          ships.add(cells);
          break;
        }
      }
      return ships;
    });
  }

  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => p == turn;
  bool occupied(int p, int cell) => fleets[p].any((s) => s.contains(cell));
  int sunk(int by) => fleets[1 - by].where((s) => s.every(shots[by].contains)).length;

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    final x = asInt(m['x']);
    if (x < 0 || x >= 100 || shots[p].contains(x)) return false;
    shots[p].add(x);
    lastShot = x;
    lastHit = occupied(1 - p, x);
    if (sunk(p) == sizes.length) {
      _winners = [p];
    } else {
      turn = 1 - p;
    }
    return true;
  }
}

Widget battleshipView(GameCtx<GameState> c) {
  final g = c.state as Battleship;
  final me = c.me < 0 ? 0 : c.me;
  Widget sea(int shooter, {required bool mine, void Function(Offset)? onTap}) => PaintBoard(
        onTap: onTap,
        paint: (canvas, size) {
          final s = size.width / 10, owner = 1 - shooter;
          canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0E3A5F));
          final grid = Paint()..color = Colors.white12;
          for (var i = 0; i <= 10; i++) {
            canvas.drawLine(Offset(i * s, 0), Offset(i * s, size.height), grid);
            canvas.drawLine(Offset(0, i * s), Offset(size.width, i * s), grid);
          }
          for (final ship in g.fleets[owner]) {
            final down = ship.every(g.shots[shooter].contains);
            if (!mine && !down && g.winners == null) continue;
            for (final cell in ship) {
              canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH((cell % 10) * s + 2, (cell ~/ 10) * s + 2, s - 4, s - 4), Radius.circular(s * 0.3)), Paint()..color = down ? const Color(0xFF6B2B2B) : const Color(0xFF8A99A8));
            }
          }
          for (final cell in g.shots[shooter]) {
            final at = Offset((cell % 10 + 0.5) * s, (cell ~/ 10 + 0.5) * s);
            if (g.occupied(owner, cell)) {
              canvas.drawCircle(at, s * 0.32, Paint()..color = const Color(0xFFFF453A));
              canvas.drawCircle(at, s * 0.16, Paint()..color = const Color(0xFFFFD60A));
            } else {
              canvas.drawCircle(at, s * 0.14, Paint()..color = Colors.white70);
            }
          }
        },
      );
  return Column(children: [
    Padding(padding: const EdgeInsets.all(8), child: Text('${turnLine(c, g.turn)}${g.lastShot >= 0 ? (g.lastHit ? ' · Hit!' : ' · Miss') : ''}', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800))),
    Text('Their sea · sunk ${g.sunk(me)}/5', style: const TextStyle(color: Colors.white60)),
    Expanded(
      flex: 3,
      child: Center(
        child: AspectRatio(
          aspectRatio: 1,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: sea(me, mine: false, onTap: c.myTurn ? (at) => c.move({'x': (at.dy * 10).floor() * 10 + (at.dx * 10).floor()}) : null),
          ),
        ),
      ),
    ),
    Text('Your ships · lost ${g.sunk(1 - me)}/5', style: const TextStyle(color: Colors.white60)),
    Expanded(flex: 2, child: Center(child: AspectRatio(aspectRatio: 1, child: Padding(padding: const EdgeInsets.all(6), child: sea(1 - me, mine: true))))),
  ]);
}
