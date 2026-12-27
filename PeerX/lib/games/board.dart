import 'package:flutter/material.dart';
import 'core.dart';
import 'icons.dart';
import 'widgets.dart';

// ── Tic-tac-toe and Connect Four: get a line ─────────────────────────────────

class LineGame extends GameState {
  final int w, h, need;
  final bool drop; // pieces fall to the bottom (Connect Four)
  late final cells = List<int>.filled(w * h, -1);
  int turn = 0;
  List<int>? _winners;
  List<int> line = const [];
  LineGame(this.w, this.h, this.need, {this.drop = false});
  LineGame copy() => LineGame(w, h, need, drop: drop)
    ..cells.setAll(0, cells)
    ..turn = turn
    .._winners = _winners;

  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => p == turn;

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    var x = asInt(m['x']), y = asInt(m['y'], 0);
    if (drop) {
      if (x < 0 || x >= w) return false;
      y = h - 1;
      while (y >= 0 && cells[y * w + x] >= 0) {
        y--;
      }
    }
    if (x < 0 || x >= w || y < 0 || y >= h || cells[y * w + x] >= 0) return false;
    cells[y * w + x] = p;
    for (final (dx, dy) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
      final run = [y * w + x];
      for (final s in const [1, -1]) {
        for (var i = 1; i < need; i++) {
          final nx = x + dx * s * i, ny = y + dy * s * i;
          if (nx < 0 || ny < 0 || nx >= w || ny >= h || cells[ny * w + nx] != p) break;
          run.add(ny * w + nx);
        }
      }
      if (run.length >= need) {
        line = run;
        _winners = [p];
        return true;
      }
    }
    if (!cells.contains(-1)) _winners = [];
    turn = 1 - turn;
    return true;
  }
}

Widget lineView(GameCtx<GameState> c) {
  final g = c.state as LineGame;
  return GameFrame(
    status: turnLine(c, g.turn),
    aspect: g.w / g.h,
    board: PaintBoard(
      onTap: (at) {
        if (c.myTurn) c.move({'x': (at.dx * g.w).floor(), 'y': (at.dy * g.h).floor()});
      },
      paint: (canvas, size) {
        final s = size.width / g.w;
        canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(s * 0.2)), Paint()..color = g.drop ? const Color(0xFF1E4FBF) : const Color(0xFF1C1C22));
        for (var y = 0; y < g.h; y++) {
          for (var x = 0; x < g.w; x++) {
            final at = Offset((x + 0.5) * s, (y + 0.5) * s), v = g.cells[y * g.w + x];
            if (g.drop) {
              canvas.drawCircle(at, s * 0.4, Paint()..color = const Color(0xFF0B1B45));
              if (v >= 0) drawPiece(canvas, at, s * 0.4, v == 0 ? const Color(0xFFFF453A) : const Color(0xFFFFD60A));
            } else {
              canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: s * 0.92, height: s * 0.92), Radius.circular(s * 0.14)), Paint()..color = const Color(0xFF2A2A33));
              final mark = Paint()
                ..style = PaintingStyle.stroke
                ..strokeCap = StrokeCap.round
                ..strokeWidth = s * 0.09
                ..color = v >= 0 ? playerColors[v] : Colors.transparent;
              if (v == 0) {
                canvas.drawLine(at - Offset(s * 0.2, s * 0.2), at + Offset(s * 0.2, s * 0.2), mark);
                canvas.drawLine(at + Offset(-s * 0.2, s * 0.2), at + Offset(s * 0.2, -s * 0.2), mark);
              } else if (v == 1) {
                canvas.drawCircle(at, s * 0.23, mark);
              }
            }
            if (g.line.contains(y * g.w + x)) {
              canvas.drawCircle(at, s * 0.44, Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = s * 0.07
                ..color = Colors.white);
            }
          }
        }
      },
    ),
  );
}

// ── Reversi ─────────────────────────────────────────────────────────────────

class Reversi extends GameState {
  final cells = List<int>.filled(64, -1);
  int turn = 0;
  List<int>? _winners;
  int last = -1;
  Reversi() {
    cells[27] = cells[36] = 1;
    cells[28] = cells[35] = 0;
  }
  Reversi copy() => Reversi()
    ..cells.setAll(0, cells)
    ..turn = turn
    .._winners = _winners;
  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => p == turn;

  List<int> flips(int at, int p) {
    if (at < 0 || at >= 64 || cells[at] >= 0) return const [];
    final out = <int>[];
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        if (dx == 0 && dy == 0) continue;
        final run = <int>[];
        var x = at % 8 + dx, y = at ~/ 8 + dy;
        while (x >= 0 && y >= 0 && x < 8 && y < 8 && cells[y * 8 + x] == 1 - p) {
          run.add(y * 8 + x);
          x += dx;
          y += dy;
        }
        if (run.isNotEmpty && x >= 0 && y >= 0 && x < 8 && y < 8 && cells[y * 8 + x] == p) out.addAll(run);
      }
    }
    return out;
  }

  bool _any(int p) => List.generate(64, (i) => i).any((i) => flips(i, p).isNotEmpty);
  int count(int p) => cells.where((c) => c == p).length;

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    final at = asInt(m['a']);
    final f = flips(at, p);
    if (f.isEmpty) return false;
    cells[at] = p;
    for (final i in f) {
      cells[i] = p;
    }
    last = at;
    if (_any(1 - p)) {
      turn = 1 - p; // else the same player goes again
    } else if (!_any(p)) {
      final a = count(0), b = count(1);
      _winners = a == b ? [] : [a > b ? 0 : 1];
    }
    return true;
  }
}

Widget reversiView(GameCtx<GameState> c) {
  final g = c.state as Reversi;
  return GameFrame(
    status: '${turnLine(c, g.turn)}\nBlack ${g.count(0)}   White ${g.count(1)}',
    board: PaintBoard(
      onTap: (at) {
        if (c.myTurn) c.move({'a': (at.dy * 8).floor() * 8 + (at.dx * 8).floor()});
      },
      paint: (canvas, size) {
        final s = size.width / 8;
        canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF167A45));
        final grid = Paint()..color = Colors.black38;
        for (var i = 0; i <= 8; i++) {
          canvas.drawLine(Offset(i * s, 0), Offset(i * s, size.height), grid);
          canvas.drawLine(Offset(0, i * s), Offset(size.width, i * s), grid);
        }
        for (var i = 0; i < 64; i++) {
          final at = Offset((i % 8 + 0.5) * s, (i ~/ 8 + 0.5) * s);
          if (g.cells[i] >= 0) {
            drawPiece(canvas, at, s * 0.4, g.cells[i] == 0 ? const Color(0xFF111114) : const Color(0xFFF2F2F7));
          } else if (c.myTurn && g.flips(i, c.me).isNotEmpty) {
            canvas.drawCircle(at, s * 0.12, Paint()..color = Colors.white38);
          }
          if (i == g.last) canvas.drawCircle(at, s * 0.08, Paint()..color = const Color(0xFFFF453A));
        }
      },
    ),
  );
}

// ── Checkers ────────────────────────────────────────────────────────────────

class Checkers extends GameState {
  // 0 empty; player 0: 1 man, 2 king; player 1: 3 man, 4 king. Player 0 moves up.
  final cells = List<int>.filled(64, 0);
  int turn = 0, _quiet = 0;
  List<int>? _winners;
  List<int> last = const [];
  Checkers() {
    for (var i = 0; i < 64; i++) {
      if ((i % 8 + i ~/ 8).isOdd) {
        if (i ~/ 8 < 3) cells[i] = 3;
        if (i ~/ 8 > 4) cells[i] = 1;
      }
    }
  }
  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => p == turn;
  Checkers copy() => Checkers()
    ..cells.setAll(0, cells)
    ..turn = turn
    .._quiet = _quiet
    .._winners = _winners;

  static int owner(int v) => v == 0 ? -1 : (v <= 2 ? 0 : 1);

  List<(int, int)> _dirs(int v) => [
        if (v == 1 || v == 2 || v == 4) ...[(-1, -1), (1, -1)],
        if (v == 3 || v == 4 || v == 2) ...[(-1, 1), (1, 1)],
      ];

  /// Single steps or single jumps from [from] for the piece [v] on [board].
  Iterable<({int to, int taken})> _from(List<int> board, int from, int v, bool jumps) sync* {
    for (final (dx, dy) in _dirs(v)) {
      var x = from % 8 + dx, y = from ~/ 8 + dy;
      if (x < 0 || y < 0 || x > 7 || y > 7) continue;
      final at = y * 8 + x;
      if (!jumps) {
        if (board[at] == 0) yield (to: at, taken: -1);
        continue;
      }
      if (board[at] == 0 || owner(board[at]) == owner(v)) continue;
      x += dx;
      y += dy;
      if (x < 0 || y < 0 || x > 7 || y > 7 || board[y * 8 + x] != 0) continue;
      yield (to: y * 8 + x, taken: at);
    }
  }

  /// Every legal turn, as the squares visited. A jump must be taken, and
  /// carried on for as long as it can be.
  List<List<int>> moves(int p) {
    final jumps = <List<int>>[], steps = <List<int>>[];
    for (var i = 0; i < 64; i++) {
      final v = cells[i];
      if (owner(v) != p) continue;
      void chain(List<int> board, int at, int piece, List<int> path) {
        var more = false;
        for (final j in _from(board, at, piece, true)) {
          more = true;
          final next = [...board]
            ..[at] = 0
            ..[j.taken] = 0
            ..[j.to] = piece;
          final crowned = (piece == 1 && j.to < 8) || (piece == 3 && j.to >= 56);
          if (crowned) {
            jumps.add([...path, j.to]); // a new king stops there
          } else {
            chain(next, j.to, piece, [...path, j.to]);
          }
        }
        if (!more && path.length > 1) jumps.add(path);
      }

      chain([...cells], i, v, [i]);
      for (final s in _from(cells, i, v, false)) {
        steps.add([i, s.to]);
      }
    }
    return jumps.isNotEmpty ? jumps : steps;
  }

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    final path = (m['path'] as List).map((e) => asInt(e)).toList();
    if (!moves(p).any((x) => x.length == path.length && List.generate(x.length, (i) => x[i] == path[i]).every((e) => e))) return false;
    var v = cells[path.first];
    var took = false;
    cells[path.first] = 0;
    for (var i = 1; i < path.length; i++) {
      final a = path[i - 1], b = path[i];
      if ((a ~/ 8 - b ~/ 8).abs() == 2) {
        cells[(a + b) ~/ 2] = 0;
        took = true;
      }
    }
    final to = path.last;
    final crown = (v == 1 && to < 8) || (v == 3 && to >= 56);
    _quiet = took || v == 1 || v == 3 ? 0 : _quiet + 1;
    if (crown) v++;
    cells[to] = v;
    last = path;
    turn = 1 - p;
    if (moves(turn).isEmpty) {
      _winners = [p];
    } else if (_quiet >= 80) {
      _winners = [];
    }
    return true;
  }
}

class CheckersView extends StatefulWidget {
  final GameCtx<GameState> c;
  const CheckersView(this.c, {super.key});
  @override
  State<CheckersView> createState() => _CheckersViewState();
}

class _CheckersViewState extends State<CheckersView> {
  final _path = <int>[];

  void _tap(Offset at) {
    final c = widget.c, g = c.state as Checkers;
    if (!c.myTurn) return;
    var i = (at.dy * 8).floor() * 8 + (at.dx * 8).floor();
    if (c.me == 1) i = 63 - i; // my pieces are at the bottom
    final legal = g.moves(c.me);
    final path = [..._path, i];
    bool starts(List<int> m) => m.length >= path.length && List.generate(path.length, (k) => m[k] == path[k]).every((e) => e);
    setState(() {
      if (legal.any(starts)) {
        _path.add(i);
        if (legal.any((m) => m.length == _path.length && starts(m))) {
          c.move({'path': [..._path]});
          _path.clear();
        }
      } else {
        _path
          ..clear()
          ..addAll(legal.any((m) => m.first == i) ? [i] : []);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c, g = c.state as Checkers;
    final flip = c.me == 1;
    final legal = c.myTurn ? g.moves(c.me) : const <List<int>>[];
    return GameFrame(
      status: turnLine(c, g.turn),
      board: PaintBoard(
        onTap: _tap,
        paint: (canvas, size) {
          final s = size.width / 8;
          for (var k = 0; k < 64; k++) {
            final i = flip ? 63 - k : k;
            final r = Rect.fromLTWH((k % 8) * s, (k ~/ 8) * s, s, s);
            canvas.drawRect(r, Paint()..color = (k % 8 + k ~/ 8).isOdd ? const Color(0xFF8A5A33) : const Color(0xFFEBD3AE));
            if (g.last.contains(i)) canvas.drawRect(r, Paint()..color = const Color(0x55FFD60A));
            if (_path.contains(i)) canvas.drawRect(r, Paint()..color = const Color(0x8830D158));
            final next = legal.any((m) => m.length > _path.length && List.generate(_path.length, (n) => m[n] == _path[n]).every((e) => e) && m[_path.length] == i);
            if (_path.isNotEmpty && next) canvas.drawCircle(r.center, s * 0.16, Paint()..color = const Color(0xCC30D158));
            final v = g.cells[i];
            if (v != 0) {
              drawPiece(canvas, r.center, s * 0.4, v <= 2 ? const Color(0xFFD7302A) : const Color(0xFF17171B));
              if (v == 2 || v == 4) paintCrown(canvas, Rect.fromCenter(center: r.center, width: s * 0.44, height: s * 0.32), const Color(0xFFFFD60A));
            }
          }
        },
      ),
    );
  }
}

// ── Dots and Boxes ──────────────────────────────────────────────────────────

class Dots extends GameState {
  static const n = 5; // boxes along each side
  final int players;
  final h = List<bool>.filled(n * (n + 1), false), v = List<bool>.filled((n + 1) * n, false);
  final box = List<int>.filled(n * n, -1);
  int turn = 0;
  List<int>? _winners;
  Dots(this.players);
  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => p == turn;
  int score(int p) => box.where((b) => b == p).length;

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    final list = m['h'] == 1 ? h : v;
    final i = asInt(m['i']);
    if (i < 0 || i >= list.length || list[i]) return false;
    list[i] = true;
    var made = false;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (box[y * n + x] < 0 && h[y * n + x] && h[(y + 1) * n + x] && v[y * (n + 1) + x] && v[y * (n + 1) + x + 1]) {
          box[y * n + x] = p;
          made = true;
        }
      }
    }
    if (!box.contains(-1)) {
      final best = List.generate(players, score).reduce((a, b) => a > b ? a : b);
      final top = [for (var k = 0; k < players; k++) if (score(k) == best) k];
      _winners = top.length == players ? [] : top;
    } else if (!made) {
      turn = (turn + 1) % players;
    }
    return true;
  }
}

Widget dotsView(GameCtx<GameState> c) {
  final g = c.state as Dots;
  const n = Dots.n;
  return GameFrame(
    status: turnLine(c, g.turn),
    below: Wrap(spacing: 14, alignment: WrapAlignment.center, children: [for (var p = 0; p < g.players; p++) Text('${c.name(p)} ${g.score(p)}', style: TextStyle(color: playerColors[p], fontWeight: FontWeight.w800))]),
    board: PaintBoard(
      onTap: (at) {
        if (!c.myTurn) return;
        // The nearest line to the tap.
        final x = at.dx * (n + 0.4) - 0.2, y = at.dy * (n + 0.4) - 0.2;
        var best = 9.0, horiz = 1, index = -1;
        for (var row = 0; row <= n; row++) {
          for (var col = 0; col < n; col++) {
            final d = (x - col - 0.5).abs() + (y - row).abs();
            if (d < best) {
              best = d;
              horiz = 1;
              index = row * n + col;
            }
          }
        }
        for (var row = 0; row < n; row++) {
          for (var col = 0; col <= n; col++) {
            final d = (x - col).abs() + (y - row - 0.5).abs();
            if (d < best) {
              best = d;
              horiz = 0;
              index = row * (n + 1) + col;
            }
          }
        }
        if (best < 0.75) c.move({'h': horiz, 'i': index});
      },
      paint: (canvas, size) {
        final s = size.width / (n + 0.4);
        Offset dot(int x, int y) => Offset((x + 0.2) * s, (y + 0.2) * s);
        for (var y = 0; y < n; y++) {
          for (var x = 0; x < n; x++) {
            final b = g.box[y * n + x];
            if (b >= 0) {
              canvas.drawRect(Rect.fromPoints(dot(x, y), dot(x + 1, y + 1)), Paint()..color = playerColors[b].withValues(alpha: 0.55));
              drawText(canvas, c.name(b).characters.first, (dot(x, y) + dot(x + 1, y + 1)) / 2, s * 0.34);
            }
          }
        }
        Paint line(bool on) => Paint()
          ..strokeWidth = s * (on ? 0.11 : 0.05)
          ..strokeCap = StrokeCap.round
          ..color = on ? Colors.white : Colors.white24;
        for (var y = 0; y <= n; y++) {
          for (var x = 0; x < n; x++) {
            canvas.drawLine(dot(x, y), dot(x + 1, y), line(g.h[y * n + x]));
          }
        }
        for (var y = 0; y < n; y++) {
          for (var x = 0; x <= n; x++) {
            canvas.drawLine(dot(x, y), dot(x, y + 1), line(g.v[y * (n + 1) + x]));
          }
        }
        for (var y = 0; y <= n; y++) {
          for (var x = 0; x <= n; x++) {
            canvas.drawCircle(dot(x, y), s * 0.09, Paint()..color = Colors.white);
          }
        }
      },
    ),
  );
}
