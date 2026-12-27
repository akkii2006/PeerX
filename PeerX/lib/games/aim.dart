import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'core.dart';
import 'widgets.dart';

// ── Discs on a table (carrom and pool) ───────────────────────────────────────
// Only adding, multiplying and square roots are used, which every phone works
// out identically, so a shot sent as two numbers ends the same way everywhere.

class Disc {
  double x, y, vx = 0, vy = 0;
  final double r, m;
  final int kind;
  bool on = true;
  Disc(this.x, this.y, this.r, this.m, this.kind);
}

/// Runs the table until everything stops. Returns what was pocketed, in order,
/// and collects positions for the replay into [frames].
List<Disc> roll(List<Disc> discs, double w, double h, List<(double, double)> pockets, double pocketR, double friction, List<List<double>> frames) {
  const dt = 1 / 240;
  final sunk = <Disc>[];
  for (var step = 0; step < 4000; step++) {
    var moving = false;
    for (final d in discs) {
      if (!d.on) continue;
      final speed = math.sqrt(d.vx * d.vx + d.vy * d.vy);
      if (speed < 6) {
        d.vx = d.vy = 0;
        continue;
      }
      moving = true;
      final slow = math.max(0.0, speed - (friction + speed * 0.35) * dt) / speed;
      d.vx *= slow;
      d.vy *= slow;
      d.x += d.vx * dt;
      d.y += d.vy * dt;
      for (final (px, py) in pockets) {
        final dx = d.x - px, dy = d.y - py;
        if (dx * dx + dy * dy < pocketR * pocketR) {
          d.on = false;
          d.vx = d.vy = 0;
          sunk.add(d);
          break;
        }
      }
      if (!d.on) continue;
      if (d.x < d.r) {
        d.x = d.r;
        d.vx = d.vx.abs() * 0.85;
      }
      if (d.x > w - d.r) {
        d.x = w - d.r;
        d.vx = -d.vx.abs() * 0.85;
      }
      if (d.y < d.r) {
        d.y = d.r;
        d.vy = d.vy.abs() * 0.85;
      }
      if (d.y > h - d.r) {
        d.y = h - d.r;
        d.vy = -d.vy.abs() * 0.85;
      }
    }
    for (var i = 0; i < discs.length; i++) {
      final a = discs[i];
      if (!a.on) continue;
      for (var j = i + 1; j < discs.length; j++) {
        final b = discs[j];
        if (!b.on) continue;
        final dx = b.x - a.x, dy = b.y - a.y, min = a.r + b.r, d2 = dx * dx + dy * dy;
        if (d2 >= min * min || d2 == 0) continue;
        final d = math.sqrt(d2), nx = dx / d, ny = dy / d;
        final push = (min - d), total = a.m + b.m;
        a.x -= nx * push * b.m / total;
        a.y -= ny * push * b.m / total;
        b.x += nx * push * a.m / total;
        b.y += ny * push * a.m / total;
        final closing = (a.vx - b.vx) * nx + (a.vy - b.vy) * ny;
        if (closing <= 0) continue;
        final impulse = 1.94 * closing / total;
        a.vx -= impulse * b.m * nx;
        a.vy -= impulse * b.m * ny;
        b.vx += impulse * a.m * nx;
        b.vy += impulse * a.m * ny;
      }
    }
    if (step % 4 == 0) frames.add([for (final d in discs) ...[d.on ? d.x : -999, d.on ? d.y : -999]]);
    if (!moving) break;
  }
  for (final d in discs) {
    d.vx = d.vy = 0;
  }
  frames.add([for (final d in discs) ...[d.on ? d.x : -999, d.on ? d.y : -999]]);
  return sunk;
}

abstract class TableGame extends GameState {
  double get w;
  double get h;
  final discs = <Disc>[];
  int turn = 0, shots = 0;
  List<List<double>> frames = const []; // the last shot, for replay
  List<int>? _winners;
  String note = '';

  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => p == turn;

  /// Where the striker or cue ball would be for this move.
  (double, double) from(int p, Map<String, dynamic> m);
  Color colorOf(int kind);
}

class Carrom extends TableGame {
  static const striker = 3, queen = 2; // 0 white, 1 black
  final int players;
  final score = [0, 0];
  Carrom(this.players) {
    discs.add(Disc(500, 500, 22, 1, queen));
    for (var i = 0; i < 6; i++) {
      final a = i * math.pi / 3;
      discs.add(Disc(500 + math.cos(a) * 45, 500 + math.sin(a) * 45, 22, 1, i % 2));
    }
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6;
      discs.add(Disc(500 + math.cos(a) * 89, 500 + math.sin(a) * 89, 22, 1, (i + 1) % 2));
    }
  }
  @override
  double get w => 1000;
  @override
  double get h => 1000;
  int team(int p) => p % 2;
  int left(int t) => discs.where((d) => d.kind == t && d.on).length;

  @override
  (double, double) from(int p, Map<String, dynamic> m) => (asNum(m['x'], 500).clamp(230.0, 770.0), team(p) == 0 ? 850.0 : 150.0);
  @override
  Color colorOf(int kind) => const [Color(0xFFF1E3C6), Color(0xFF26201C), Color(0xFFD7302A), Color(0xFF3B82F6)][kind];

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    var vx = asNum(m['vx']), vy = asNum(m['vy']);
    final v = math.sqrt(vx * vx + vy * vy);
    if (v < 20) return false;
    if (v > 2600) {
      vx *= 2600 / v;
      vy *= 2600 / v;
    }
    final (sx, sy) = from(p, m);
    final s = Disc(sx, sy, 30, 1.7, striker)
      ..vx = vx
      ..vy = vy;
    final table = [...discs, s];
    final out = <List<double>>[];
    final sunk = roll(table, w, h, const [(30, 30), (970, 30), (30, 970), (970, 970)], 46, 420, out);
    frames = out;
    shots++;
    final t = team(p);
    var again = false;
    note = '';
    for (final d in sunk) {
      if (d.kind == t) again = true;
      if (d.kind == queen) {
        score[t] += 3;
        again = true;
        note = 'Queen!';
      }
    }
    if (sunk.contains(s)) {
      // Foul: one of their pocketed coins goes back.
      final back = discs.where((d) => d.kind == t && !d.on).firstOrNull;
      if (back != null) {
        back
          ..on = true
          ..x = 500
          ..y = 500;
      }
      again = false;
      note = 'Foul';
    }
    if (players == 1) {
      // On my own: clear the whole table.
      if (left(0) == 0 && left(1) == 0) _winners = [0];
      return true;
    }
    for (var k = 0; k < 2; k++) {
      if (left(k) == 0) {
        _winners = [for (var q = 0; q < players; q++) if (team(q) == k) q];
      }
    }
    if (!again) turn = (turn + 1) % players;
    return true;
  }
}

class Pool extends TableGame {
  static const cue = 16;
  /// Which group each player has: -1 open, 0 solids, 1 stripes.
  final group = [-1, -1];
  final bool alone;
  Pool(int seed, {this.alone = false}) {
    discs.add(Disc(250, 250, 14, 1, cue));
    final order = Rng(seed).shuffled([1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 14, 15])..insert(4, 8);
    var k = 0;
    for (var row = 0; row < 5; row++) {
      for (var i = 0; i <= row; i++) {
        discs.add(Disc(700 + row * 24.4, 250 + (i - row / 2) * 28.4, 14, 1, order[k++]));
      }
    }
  }
  @override
  double get w => 1000;
  @override
  double get h => 500;
  static int groupOf(int kind) => kind >= 1 && kind <= 7 ? 0 : (kind >= 9 && kind <= 15 ? 1 : -1);
  int left(int g) => discs.where((d) => d.on && groupOf(d.kind) == g).length;

  void _respot(Disc white) {
    var x = 250.0;
    while (discs.any((d) => d != white && d.on && (d.x - x) * (d.x - x) + (d.y - 250) * (d.y - 250) < 30 * 30)) {
      x -= 32;
    }
    white
      ..on = true
      ..x = x
      ..y = 250;
  }

  @override
  (double, double) from(int p, Map<String, dynamic> m) => (discs.first.x, discs.first.y);
  @override
  Color colorOf(int kind) {
    if (kind == cue) return Colors.white;
    if (kind == 8) return const Color(0xFF17171B);
    const c = [Color(0xFFF5C518), Color(0xFF2563EB), Color(0xFFE5484D), Color(0xFF7C3AED), Color(0xFFF97316), Color(0xFF16A34A), Color(0xFF9F1239)];
    return c[(kind - 1) % 8 % 7];
  }

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    var vx = asNum(m['vx']), vy = asNum(m['vy']);
    final v = math.sqrt(vx * vx + vy * vy);
    if (v < 20) return false;
    if (v > 2400) {
      vx *= 2400 / v;
      vy *= 2400 / v;
    }
    final white = discs.first;
    white
      ..vx = vx
      ..vy = vy;
    final mine = group[p];
    final cleared = mine >= 0 && left(mine) == 0;
    final out = <List<double>>[];
    final sunk = roll(discs, w, h, const [(8, 8), (500, 0), (992, 8), (8, 492), (500, 500), (992, 492)], 30, 260, out);
    frames = out;
    shots++;
    note = '';
    final scratch = sunk.contains(white);
    if (alone) {
      // On my own: the other balls first, the black last.
      final others = discs.any((d) => d.on && groupOf(d.kind) >= 0);
      if (sunk.any((d) => d.kind == 8)) {
        _winners = !others && !scratch ? [0] : [];
        return true;
      }
      if (scratch) _respot(white);
      note = scratch ? 'Scratch' : '';
      return true;
    }
    if (sunk.any((d) => d.kind == 8)) {
      _winners = [cleared && !scratch ? p : 1 - p];
      return true;
    }
    var again = false;
    for (final d in sunk) {
      final g = groupOf(d.kind);
      if (g < 0) continue;
      if (group[p] < 0) {
        group[p] = g;
        group[1 - p] = 1 - g;
      }
      if (g == group[p]) again = true;
    }
    if (scratch) {
      _respot(white);
      again = false;
      note = 'Scratch';
    }
    if (!again) turn = 1 - p;
    return true;
  }
}

/// Carrom and pool: slide the striker, then pull back anywhere and let go.
class TableView extends StatefulWidget {
  final GameCtx<GameState> c;
  const TableView(this.c, {super.key});
  @override
  State<TableView> createState() => _TableViewState();
}

class _TableViewState extends State<TableView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((t) {
    final g = widget.c.state as TableGame;
    final i = (t.inMicroseconds / 16667).floor();
    if (i >= g.frames.length) {
      _ticker.stop();
      setState(() => _frame = -1);
      HapticFeedback.lightImpact();
    } else {
      setState(() => _frame = i);
    }
  });
  int _frame = -1, _shown = 0;
  Offset? _start, _now;
  double _slide = 500;

  @override
  void initState() {
    super.initState();
    _shown = (widget.c.state as TableGame).shots;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c, g = c.state as TableGame;
    if (g.shots != _shown) {
      _shown = g.shots;
      _ticker.stop();
      _frame = 0;
      _ticker.start();
    }
    final busy = _frame >= 0 && _frame < g.frames.length;
    final canShoot = c.myTurn && !busy;
    final carrom = g is Carrom ? g : null;
    final flip = carrom != null && c.me >= 0 && carrom.team(c.me) == 1; // my side is at the bottom
    Offset? aim;
    if (_start != null && _now != null) aim = _start! - _now!;
    final status = g.winners != null
        ? turnLine(c, g.turn)
        : '${turnLine(c, g.turn)}${g.note.isEmpty ? '' : ' · ${g.note}'}\n${carrom != null ? 'White ${carrom.left(0)}   Black ${carrom.left(1)}   You: ${c.me >= 0 ? (carrom.team(c.me) == 0 ? 'white' : 'black') : '-'}' : () {
            final pool = g as Pool;
            final mine = c.me >= 0 ? pool.group[c.me] : -1;
            return mine < 0 ? 'Table is open' : 'You: ${mine == 0 ? 'solids' : 'stripes'}';
          }()}';
    return GameFrame(
      status: status,
      aspect: g.w / g.h < 1.5 ? 1 : 0.5,
      below: carrom != null && canShoot
          ? Slider(value: _slide.clamp(230, 770), min: 230, max: 770, activeColor: const Color(0xFF30D158), onChanged: (v) => setState(() => _slide = v))
          : Text(canShoot ? 'Pull back and let go' : '', style: const TextStyle(color: Colors.white60)),
      board: LayoutBuilder(builder: (context, box) {
        // Pool is turned on its side so it fills an upright phone.
        final tall = g.w / g.h > 1.5;
        final s = box.maxWidth / (tall ? g.h : g.w);
        Offset toScreen(double x, double y) => tall ? Offset((g.h - y) * s, x * s) : (flip ? Offset((g.w - x) * s, (g.h - y) * s) : Offset(x * s, y * s));
        Offset toTable(Offset v) => tall ? Offset(v.dy, -v.dx) : (flip ? -v : v);
        return GestureDetector(
          onPanStart: canShoot ? (d) => setState(() => _start = _now = d.localPosition) : null,
          onPanUpdate: canShoot ? (d) => setState(() => _now = d.localPosition) : null,
          onPanEnd: canShoot
              ? (_) {
                  final a = _start == null ? null : _start! - _now!;
                  setState(() => _start = _now = null);
                  if (a == null || a.distance < 12) return;
                  final v = toTable(a) / s * 6.5;
                  HapticFeedback.mediumImpact();
                  c.move({'x': _slide, 'vx': v.dx, 'vy': v.dy});
                }
              : null,
          child: CustomPaint(
            size: Size.infinite,
            painter: _TablePainter((canvas, size) {
              final pool = g is Pool;
              canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(18)), Paint()..color = pool ? const Color(0xFF5B3A21) : const Color(0xFF6E4423));
              canvas.drawRect((Offset.zero & size).deflate(size.width * 0.015), Paint()..color = pool ? const Color(0xFF12734A) : const Color(0xFFE8C48A));
              if (!pool) {
                final line = Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1.5
                  ..color = const Color(0x99552A10);
                canvas.drawCircle(Offset(500 * s, 500 * s), 130 * s, line);
                for (final y in [150.0, 850.0]) {
                  canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(200 * s, (y - 32) * s, 800 * s, (y + 32) * s), Radius.circular(32 * s)), line);
                }
              }
              final pockets = pool ? const [(8.0, 8.0), (500.0, 0.0), (992.0, 8.0), (8.0, 492.0), (500.0, 500.0), (992.0, 492.0)] : const [(30.0, 30.0), (970.0, 30.0), (30.0, 970.0), (970.0, 970.0)];
              for (final (px, py) in pockets) {
                canvas.drawCircle(toScreen(px, py), (pool ? 28 : 46) * s, Paint()..color = const Color(0xFF0B0B0D));
              }
              for (var i = 0; i < g.discs.length + (carrom != null ? 1 : 0); i++) {
                final isStriker = i >= g.discs.length;
                double x, y;
                if (busy) {
                  final f = g.frames[_frame];
                  if (i * 2 + 1 >= f.length) continue;
                  x = f[i * 2];
                  y = f[i * 2 + 1];
                } else if (isStriker) {
                  if (!canShoot) continue;
                  (x, y) = g.from(c.me, {'x': _slide});
                } else {
                  if (!g.discs[i].on) continue;
                  x = g.discs[i].x;
                  y = g.discs[i].y;
                }
                if (x < -900) continue;
                final kind = isStriker ? Carrom.striker : g.discs[i].kind;
                final r = (isStriker ? 30.0 : g.discs[i].r) * s;
                drawPiece(canvas, toScreen(x, y), r, g.colorOf(kind));
                if (pool && kind >= 9 && kind <= 15) canvas.drawCircle(toScreen(x, y), r * 0.55, Paint()..color = Colors.white);
                if (pool && kind >= 1 && kind <= 15) drawText(canvas, '$kind', toScreen(x, y), r * 0.8, color: kind >= 9 ? Colors.black : Colors.white);
              }
              if (aim != null && canShoot) {
                final (x, y) = g.from(c.me, {'x': _slide});
                final at = toScreen(x, y);
                final power = math.min(aim.distance * 6.5 / s, 2500) / 2500;
                final dir = aim / aim.distance;
                canvas.drawLine(at, at + dir * (60 + power * 220), Paint()
                  ..color = Color.lerp(Colors.white, const Color(0xFFFF453A), power)!
                  ..strokeWidth = 3
                  ..strokeCap = StrokeCap.round);
              }
            }),
          ),
        );
      }),
    );
  }
}

class _TablePainter extends CustomPainter {
  final void Function(Canvas, Size) fn;
  _TablePainter(this.fn);
  @override
  void paint(Canvas canvas, Size size) => fn(canvas, size);
  @override
  bool shouldRepaint(_TablePainter old) => true;
}

// ── Archery, darts and basketball: most points wins ─────────────────────────

/// One throw at a time, turn and turn about. The shooter's phone works out the
/// points and sends where it landed.
class ScoreThrows extends GameState {
  final String kind; // archery | darts | hoops
  final int players, seed;
  final int perTurn, total;
  late final points = List<int>.filled(players, 0);
  late final thrown = List<int>.filled(players, 0);
  final marks = <(int, double, double)>[]; // who, where (for drawing)
  int turn = 0, inTurn = 0, count = 0;
  List<int>? _winners;
  ScoreThrows(this.kind, this.players, this.seed)
      : perTurn = kind == 'darts' ? 3 : 1,
        total = kind == 'darts' ? 15 : (kind == 'archery' ? 6 : 10);

  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => p == turn;

  /// The wind on the next arrow (archery), or how far the hoop is (basketball).
  double get twist => Rng(seed + count * 131).unit() * 2 - 1;

  static int maxPoints(String kind) => kind == 'darts' ? 60 : (kind == 'archery' ? 10 : 1);

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    final s = asInt(m['s']);
    if (s < 0 || s > maxPoints(kind)) return false;
    points[p] += s;
    thrown[p]++;
    count++;
    marks.add((p, asNum(m['x']), asNum(m['y'])));
    if (marks.length > 24) marks.removeAt(0);
    inTurn++;
    if (inTurn >= perTurn || thrown[p] >= total) {
      inTurn = 0;
      turn = (turn + 1) % players;
    }
    if (thrown.every((t) => t >= total)) {
      final best = points.reduce((a, b) => a > b ? a : b);
      final top = [for (var k = 0; k < players; k++) if (points[k] == best) k];
      _winners = top.length == players ? [] : top;
    }
    return true;
  }
}

/// The points a dart scores at (x, y), in board radii from the middle.
int dartScore(double x, double y) {
  final d = math.sqrt(x * x + y * y);
  if (d < 0.05) return 50;
  if (d < 0.12) return 25;
  if (d > 1) return 0;
  const ring = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5];
  final a = (math.atan2(x, -y) + math.pi * 2 + math.pi / 20) % (math.pi * 2);
  final n = ring[(a / (math.pi / 10)).floor() % 20];
  if (d > 0.92) return n * 2;
  if (d > 0.55 && d < 0.63) return n * 3;
  return n;
}

class ThrowsView extends StatefulWidget {
  final GameCtx<GameState> c;
  const ThrowsView(this.c, {super.key});
  @override
  State<ThrowsView> createState() => _ThrowsViewState();
}

class _ThrowsViewState extends State<ThrowsView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((t) => setState(() => _t = t.inMicroseconds / 1e6));
  double _t = 0;
  Offset _aim = Offset.zero;
  Offset? _swipeFrom, _swipeTo;
  (Offset, Offset, double)? _flight; // basketball: start velocity and when
  String _last = '';

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  ScoreThrows get g => widget.c.state as ScoreThrows;

  /// The hand is never quite still.
  Offset get _sway => Offset(math.sin(_t * 2.7) + math.sin(_t * 4.3) * 0.5, math.cos(_t * 3.1) + math.sin(_t * 5.2) * 0.4) * (g.kind == 'darts' ? 0.075 : 0.06);

  void _send(int points, double x, double y) {
    HapticFeedback.mediumImpact();
    setState(() => _last = g.kind == 'hoops' ? (points > 0 ? 'Swish!' : 'Miss') : '+$points');
    widget.c.move({'s': points, 'x': x, 'y': y});
  }

  /// Basketball: from the bottom of the court, in court widths.
  Offset _ball(Offset v, double s) => Offset(0.5 + v.dx * s, 1.3 + v.dy * s + 1.4 * s * s);
  Offset get _hoop => Offset(0.5 + g.twist * 0.28, 0.42);

  @override
  Widget build(BuildContext context) {
    final c = widget.c, hoops = g.kind == 'hoops';
    final canThrow = c.myTurn && _flight == null;
    final wind = g.kind == 'archery' ? g.twist * 0.3 : 0.0;
    final flight = _flight;
    if (flight != null) {
      final s = (_t - flight.$3);
      final at = _ball(flight.$1, s);
      // Scored if it came down through the ring.
      if (s > 1.6 || at.dy > 1.5) {
        final v = flight.$1;
        var scored = false;
        var prev = _ball(v, 0);
        for (var i = 1; i <= 320; i++) {
          final p = _ball(v, i * 0.005);
          final h = _hoop;
          if (prev.dy < h.dy && p.dy >= h.dy && (p.dx - h.dx).abs() < 0.075) scored = true;
          prev = p;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_flight == null) return;
          _flight = null;
          _send(scored ? 1 : 0, v.dx, v.dy);
        });
      }
    }
    return GameFrame(
      status: '${turnLine(c, g.turn)}${_last.isEmpty ? '' : ' · $_last'}',
      aspect: hoops ? 0.72 : 1,
      below: Column(children: [
        Wrap(spacing: 14, alignment: WrapAlignment.center, children: [for (var p = 0; p < g.players; p++) Text('${c.name(p)} ${g.points[p]} (${g.total - g.thrown[p]} left)', style: TextStyle(color: playerColors[p], fontWeight: FontWeight.w800))]),
        const SizedBox(height: 6),
        Text(!canThrow ? '' : (hoops ? 'Swipe up to shoot' : (g.kind == 'archery' ? 'Drag to aim, let go to shoot · wind ${wind > 0 ? '→' : '←'} ${(wind.abs() * 30).round()}' : 'Drag to aim, let go to throw')), style: const TextStyle(color: Colors.white60)),
      ]),
      board: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        final mid = Offset(w / 2, box.maxHeight / 2), r = w * 0.45;
        return GestureDetector(
          onPanStart: canThrow
              ? (d) => setState(() {
                    _swipeFrom = _swipeTo = d.localPosition;
                    _aim = (d.localPosition - mid) / r - const Offset(0, 0.25);
                  })
              : null,
          onPanUpdate: canThrow
              ? (d) => setState(() {
                    _swipeTo = d.localPosition;
                    _aim += d.delta / r;
                  })
              : null,
          onPanEnd: canThrow
              ? (_) {
                  final from = _swipeFrom, to = _swipeTo;
                  _swipeFrom = _swipeTo = null;
                  if (from == null || to == null) return;
                  if (hoops) {
                    final v = (to - from) / w;
                    if (v.dy > -0.1) return;
                    setState(() => _flight = (Offset(v.dx * 1.1, math.max(-2.3, v.dy * 3.1)), v, _t)..$1);
                    _flight = (Offset(v.dx * 1.1, math.max(-2.3, v.dy * 3.1)), v, _t);
                    return;
                  }
                  final hit = _aim + _sway + Offset(wind, 0);
                  final d = hit.distance;
                  final points = g.kind == 'darts' ? dartScore(hit.dx, hit.dy) : (d > 1 ? 0 : 10 - (d * 10).floor().clamp(0, 9));
                  _send(points, hit.dx, hit.dy);
                }
              : null,
          child: CustomPaint(
            size: Size.infinite,
            painter: _TablePainter((canvas, size) {
              if (hoops) {
                canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(18)), Paint()..color = const Color(0xFF1B2A41));
                final h = _hoop * w;
                canvas.drawRect(Rect.fromCenter(center: h - Offset(0, w * 0.12), width: w * 0.3, height: w * 0.2), Paint()..color = Colors.white24);
                canvas.drawLine(h - Offset(w * 0.085, 0), h + Offset(w * 0.085, 0), Paint()
                  ..color = const Color(0xFFFF6B35)
                  ..strokeWidth = 6
                  ..strokeCap = StrokeCap.round);
                final net = Paint()..color = Colors.white38;
                for (var i = 0; i <= 4; i++) {
                  final x = -0.075 + i * 0.0375;
                  canvas.drawLine(h + Offset(x * w, 0), h + Offset(x * w * 0.5, w * 0.11), net);
                }
                final at = _flight == null ? Offset(0.5, 1.3) : _ball(_flight!.$1, _t - _flight!.$3);
                drawPiece(canvas, at * w, w * 0.06, const Color(0xFFE8702A));
                return;
              }
              final colors = g.kind == 'darts' ? const [Color(0xFF1A1A1E), Color(0xFFEDE6D6)] : const [Color(0xFFF2F2F7), Color(0xFF2B2B31), Color(0xFF3B9BE5), Color(0xFFE5484D), Color(0xFFF5C518)];
              if (g.kind == 'darts') {
                for (var i = 0; i < 20; i++) {
                  final a = i * math.pi / 10 - math.pi / 2 - math.pi / 20;
                  void wedge(double rr, Color color) => canvas.drawArc(Rect.fromCircle(center: mid, radius: rr), a, math.pi / 10, true, Paint()..color = color);
                  wedge(r, i.isEven ? const Color(0xFFD7302A) : const Color(0xFF1F9D55));
                  wedge(r * 0.92, colors[i % 2]);
                  wedge(r * 0.63, i.isEven ? const Color(0xFFD7302A) : const Color(0xFF1F9D55));
                  wedge(r * 0.55, colors[i % 2]);
                  const ring = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5];
                  drawText(canvas, '${ring[i]}', mid + Offset(math.cos(a + math.pi / 20), math.sin(a + math.pi / 20)) * r * 1.07, r * 0.085);
                }
                canvas.drawCircle(mid, r * 0.12, Paint()..color = const Color(0xFF1F9D55));
                canvas.drawCircle(mid, r * 0.05, Paint()..color = const Color(0xFFD7302A));
              } else {
                for (var i = 0; i < 10; i++) {
                  canvas.drawCircle(mid, r * (10 - i) / 10, Paint()..color = colors[i ~/ 2]);
                }
              }
              for (final (p, x, y) in g.marks) {
                drawPiece(canvas, mid + Offset(x, y) * r, 5, playerColors[p]);
              }
              if (_swipeFrom != null) {
                final at = mid + (_aim + _sway) * r;
                final cross = Paint()
                  ..color = Colors.white
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 2.5;
                canvas.drawCircle(at, 14, cross);
                canvas.drawLine(at - const Offset(22, 0), at + const Offset(22, 0), cross);
                canvas.drawLine(at - const Offset(0, 22), at + const Offset(0, 22), cross);
              }
            }),
          ),
        );
      }),
    );
  }
}
