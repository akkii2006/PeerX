import 'dart:io';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'core.dart';
import 'icons.dart';
import 'netcode.dart';
import 'widgets.dart';

/// A real-time game. The host's phone runs it; the others send what their
/// thumbs are doing and draw what the host says is happening.
abstract class RtSim {
  final int players, seed;
  RtSim(this.players, this.seed);

  /// What kind of controls: drag | sticks | tap | drive.
  String get controls;
  double get aspect => 0.62;
  List<int>? winners;

  void input(int p, Map<String, dynamic> i);
  void step(double dt);
  Map<String, dynamic> snap();
  void load(Map<String, dynamic> s);
  void paint(Canvas canvas, Size size, int me);
  String status(int me, String Function(int) name);

  // ── For the phones that only watch the host's game ──

  /// What to draw between two of the host's pictures.
  Map<String, dynamic> blend(Map<String, dynamic> a, Map<String, dynamic> b, double t) => blendJson(a, b, t) as Map<String, dynamic>;

  /// Moves things that fly on by [seconds] from where the picture had them.
  void drift(double seconds) {}

  /// Moves my own piece the moment my finger does, over the host's picture.
  void predict(int me, Map<String, dynamic> input, double dt) {}

  /// Extra buttons between the sticks: what each sends, and its icon.
  List<(String, IconData)> get buttons => const [];

  /// How hard the phone should buzz now: 0 not at all, 1 light, 2 heavy.
  int feel(int me) => 0;

  /// Players the game plays itself, added after the people.
  String botName(int p) => 'Bot';
}

double _r(double v) => (v * 1000).round() / 1000;
List<double> _nums(dynamic l) => [for (final v in l as List) asNum(v)];

// ── Air hockey ──────────────────────────────────────────────────────────────

class AirHockey extends RtSim {
  static const h = 1.6, pr = 0.09, br = 0.05, goal = 0.36;
  final pad = [
    [0.5, 1.4],
    [0.5, 0.2],
  ];
  final target = [
    [0.5, 1.4],
    [0.5, 0.2],
  ];
  final padV = [
    [0.0, 0.0],
    [0.0, 0.0],
  ];
  var ball = [0.5, 0.8, 0.0, 0.0];
  final score = [0, 0];
  AirHockey(super.players, super.seed) {
    _serve(0);
  }
  @override
  String get controls => 'drag';

  void _serve(int to) => ball = [0.5, to == 0 ? 1.05 : 0.55, 0.0, 0.0];

  /// Drag positions arrive as fractions of the player's own view.
  @override
  void input(int p, Map<String, dynamic> i) {
    if (p > 1) return;
    var x = asNum(i['x'], 0.5).clamp(0.0, 1.0), y = asNum(i['y'], 0.8).clamp(0.0, 1.0);
    if (p == 1) {
      x = 1 - x;
      y = 1 - y;
    }
    target[p] = [x.clamp(pr, 1 - pr), p == 0 ? (y * h).clamp(h / 2 + pr, h - pr) : (y * h).clamp(pr, h / 2 - pr)];
  }

  @override
  void step(double dt) {
    if (winners != null) return;
    for (var p = 0; p < 2; p++) {
      var dx = target[p][0] - pad[p][0], dy = target[p][1] - pad[p][1];
      final d = math.sqrt(dx * dx + dy * dy), max = 3.2 * dt;
      if (d > max) {
        dx *= max / d;
        dy *= max / d;
      }
      pad[p][0] += dx;
      pad[p][1] += dy;
      padV[p] = [dx / dt, dy / dt];
    }
    ball[0] += ball[2] * dt;
    ball[1] += ball[3] * dt;
    ball[2] *= 1 - 0.25 * dt;
    ball[3] *= 1 - 0.25 * dt;
    for (var p = 0; p < 2; p++) {
      final dx = ball[0] - pad[p][0], dy = ball[1] - pad[p][1], d = math.sqrt(dx * dx + dy * dy);
      if (d >= pr + br || d == 0) continue;
      final nx = dx / d, ny = dy / d;
      ball[0] = pad[p][0] + nx * (pr + br);
      ball[1] = pad[p][1] + ny * (pr + br);
      final closing = (ball[2] - padV[p][0]) * nx + (ball[3] - padV[p][1]) * ny;
      if (closing < 0) {
        ball[2] -= 1.8 * closing * nx;
        ball[3] -= 1.8 * closing * ny;
      }
    }
    final speed = math.sqrt(ball[2] * ball[2] + ball[3] * ball[3]);
    if (speed > 2.8) {
      ball[2] *= 2.8 / speed;
      ball[3] *= 2.8 / speed;
    }
    if (ball[0] < br) {
      ball[0] = br;
      ball[2] = ball[2].abs();
    }
    if (ball[0] > 1 - br) {
      ball[0] = 1 - br;
      ball[2] = -ball[2].abs();
    }
    final inMouth = (ball[0] - 0.5).abs() < goal / 2;
    if (ball[1] < br && !inMouth) {
      ball[1] = br;
      ball[3] = ball[3].abs();
    }
    if (ball[1] > h - br && !inMouth) {
      ball[1] = h - br;
      ball[3] = -ball[3].abs();
    }
    if (ball[1] < -br) _point(0);
    if (ball[1] > h + br) _point(1);
  }

  void _point(int p) {
    score[p]++;
    _serve(1 - p);
    if (score[p] >= 7) winners = [p];
  }

  List<double>? _mine;
  @override
  void predict(int me, Map<String, dynamic> i, double dt) {
    if (me < 0 || me > 1) return;
    final at = _mine ??= [...pad[me]];
    if (i['x'] != null) {
      input(me, i);
      var dx = target[me][0] - at[0], dy = target[me][1] - at[1];
      final d = math.sqrt(dx * dx + dy * dy), max = 3.2 * dt;
      if (d > max) {
        dx *= max / d;
        dy *= max / d;
      }
      at[0] += dx;
      at[1] += dy;
    }
    pad[me] = [...at];
  }

  @override
  Map<String, dynamic> snap() => {'b': ball.map(_r).toList(), 'a': pad[0].map(_r).toList(), 'c': pad[1].map(_r).toList(), 's': score};
  @override
  void load(Map<String, dynamic> s) {
    ball = _nums(s['b']);
    pad[0] = _nums(s['a']);
    pad[1] = _nums(s['c']);
    score.setAll(0, (s['s'] as List).map((e) => asInt(e, 0)));
  }

  @override
  String status(int me, String Function(int) name) => '${name(0)} ${score[0]}  :  ${score[1]} ${name(1)}';

  @override
  void paint(Canvas canvas, Size size, int me) {
    final w = size.width;
    if (me == 1) {
      canvas.translate(size.width, size.height);
      canvas.rotate(math.pi);
    }
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(w * 0.06)), Paint()..color = const Color(0xFF0D1B2E));
    final neon = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = const Color(0xFF39C6FF);
    canvas.drawLine(Offset(0, size.height / 2), Offset(w, size.height / 2), neon);
    canvas.drawCircle(Offset(w / 2, size.height / 2), w * 0.17, neon);
    for (final y in [0.0, size.height]) {
      canvas.drawLine(Offset((0.5 - goal / 2) * w, y), Offset((0.5 + goal / 2) * w, y), Paint()
        ..strokeWidth = 14
        ..color = const Color(0xFFFF375F));
    }
    for (var p = 0; p < 2; p++) {
      drawPiece(canvas, Offset(pad[p][0] * w, pad[p][1] * w), pr * w, playerColors[p]);
    }
    drawPiece(canvas, Offset(ball[0] * w, ball[1] * w), br * w, const Color(0xFFF2F2F7));
  }
}

// ── Table tennis ────────────────────────────────────────────────────────────

class TableTennis extends RtSim {
  static const h = 1.6, half = 0.13, br = 0.025;
  final padX = [0.5, 0.5];
  final want = [0.5, 0.5];
  var ball = [0.5, 0.8, 0.0, 0.0];
  final score = [0, 0];
  double wait = 1;
  int server = 0, rallies = 0;
  TableTennis(super.players, super.seed) {
    _serve();
  }
  @override
  String get controls => 'drag';

  void _serve() {
    ball = [0.5, 0.8, 0.0, 0.0];
    wait = 1.1;
    rallies = 0;
  }

  @override
  void input(int p, Map<String, dynamic> i) {
    if (p > 1) return;
    final x = asNum(i['x'], 0.5).clamp(0.0, 1.0);
    want[p] = (p == 1 ? 1 - x : x).clamp(half, 1 - half);
  }

  @override
  void step(double dt) {
    if (winners != null) return;
    for (var p = 0; p < 2; p++) {
      padX[p] += (want[p] - padX[p]).clamp(-3.0 * dt, 3.0 * dt);
    }
    if (wait > 0) {
      wait -= dt;
      if (wait <= 0) {
        final r = Rng(seed + score[0] * 31 + score[1] * 97);
        ball[2] = (r.unit() - 0.5) * 0.7;
        ball[3] = server == 0 ? 0.85 : -0.85;
      }
      return;
    }
    final before = ball[1];
    ball[0] += ball[2] * dt;
    ball[1] += ball[3] * dt;
    if (ball[0] < br) ball[2] = ball[2].abs();
    if (ball[0] > 1 - br) ball[2] = -ball[2].abs();
    for (var p = 0; p < 2; p++) {
      final line = p == 0 ? h - 0.09 : 0.09;
      final crossed = p == 0 ? before <= line && ball[1] >= line : before >= line && ball[1] <= line;
      final off = ball[0] - padX[p];
      if (!crossed || off.abs() > half + br) continue;
      rallies++;
      final speed = math.min(2.4, 0.9 + rallies * 0.08);
      ball[1] = line;
      ball[3] = p == 0 ? -speed : speed;
      ball[2] = off / half * 0.75 * speed;
    }
    if (ball[1] < -0.05) _point(0);
    if (ball[1] > h + 0.05) _point(1);
  }

  void _point(int p) {
    score[p]++;
    server = 1 - p;
    _serve();
    if (score[p] >= 7) winners = [p];
  }

  double? _mine;
  @override
  void predict(int me, Map<String, dynamic> i, double dt) {
    if (me < 0 || me > 1) return;
    var at = _mine ?? padX[me];
    if (i['x'] != null) {
      input(me, i);
      at += (want[me] - at).clamp(-3.0 * dt, 3.0 * dt);
    }
    padX[me] = _mine = at;
  }

  @override
  Map<String, dynamic> snap() => {'b': ball.map(_r).toList(), 'p': padX.map(_r).toList(), 's': score};
  @override
  void load(Map<String, dynamic> s) {
    ball = _nums(s['b']);
    padX.setAll(0, _nums(s['p']));
    score.setAll(0, (s['s'] as List).map((e) => asInt(e, 0)));
  }

  @override
  String status(int me, String Function(int) name) => '${name(0)} ${score[0]}  :  ${score[1]} ${name(1)}';

  @override
  void paint(Canvas canvas, Size size, int me) {
    final w = size.width;
    if (me == 1) {
      canvas.translate(size.width, size.height);
      canvas.rotate(math.pi);
    }
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)), Paint()..color = const Color(0xFF14674B));
    final white = Paint()
      ..strokeWidth = 3
      ..color = Colors.white70;
    canvas.drawLine(Offset(w / 2, 0), Offset(w / 2, size.height), white..strokeWidth = 1.5);
    canvas.drawLine(Offset(0, size.height / 2), Offset(w, size.height / 2), white..strokeWidth = 5);
    for (var p = 0; p < 2; p++) {
      final y = (p == 0 ? h - 0.07 : 0.07) * w;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(padX[p] * w, y), width: half * 2 * w, height: w * 0.045), const Radius.circular(20)), Paint()..color = playerColors[p]);
    }
    drawPiece(canvas, Offset(ball[0] * w, ball[1] * w), br * w * 1.3, const Color(0xFFFFF4D6));
  }
}

// ── Tank battle ─────────────────────────────────────────────────────────────

class TankBattle extends RtSim {
  static const h = 1.6, tr = 0.04, goalKills = 5;
  final List<List<double>> pos = []; // x, y, body angle, gun angle
  final List<List<double>> mv = [];
  final List<List<double>> gun = [];
  final hp = <int>[], kills = <int>[];
  final cool = <double>[], dead = <double>[];
  final shots = <List<double>>[]; // x, y, vx, vy, owner, life, bounced
  late final List<Rect> walls;
  double clock = 0;

  static const _spawns = [(0.12, 1.45), (0.88, 0.15), (0.88, 1.45), (0.12, 0.15)];

  TankBattle(super.players, super.seed) {
    final r = Rng(seed);
    walls = [
      const Rect.fromLTWH(0.38, 0.76, 0.24, 0.08),
      for (var i = 0; i < 3; i++) ...() {
        final x = 0.08 + r.unit() * 0.64, y = 0.32 + r.unit() * 0.34, across = r.next(2) == 0;
        final w = across ? 0.22 : 0.06, hh = across ? 0.06 : 0.22;
        return [Rect.fromLTWH(x, y, w, hh), Rect.fromLTWH(1 - x - w, h - y - hh, w, hh)];
      }(),
    ];
    for (var p = 0; p < players; p++) {
      pos.add([_spawns[p].$1, _spawns[p].$2, -math.pi / 2, -math.pi / 2]);
      mv.add([0, 0]);
      gun.add([0, 0]);
      hp.add(3);
      kills.add(0);
      cool.add(0);
      dead.add(0);
    }
  }
  @override
  String get controls => 'sticks';

  @override
  void input(int p, Map<String, dynamic> i) {
    if (p < 0 || p >= players) return;
    mv[p] = [asNum(i['mx']).clamp(-1.0, 1.0), asNum(i['my']).clamp(-1.0, 1.0)];
    gun[p] = [asNum(i['ax']).clamp(-1.0, 1.0), asNum(i['ay']).clamp(-1.0, 1.0)];
  }

  bool _blocked(double x, double y, double r) => x < r || y < r || x > 1 - r || y > h - r || walls.any((w) => x > w.left - r && x < w.right + r && y > w.top - r && y < w.bottom + r);

  @override
  void step(double dt) {
    if (winners != null) return;
    clock += dt;
    for (var p = 0; p < players; p++) {
      final t = pos[p];
      cool[p] -= dt;
      if (dead[p] > 0) {
        dead[p] -= dt;
        if (dead[p] <= 0) {
          final s = _spawns[(p + (clock * 10).floor()) % 4];
          t[0] = s.$1;
          t[1] = s.$2;
          hp[p] = 3;
        }
        continue;
      }
      final (mx, my) = (mv[p][0], mv[p][1]);
      final m = math.sqrt(mx * mx + my * my);
      if (m > 0.15) {
        t[2] = math.atan2(my, mx);
        final nx = t[0] + mx * 0.32 * dt, ny = t[1] + my * 0.32 * dt;
        if (!_blocked(nx, t[1], tr)) t[0] = nx;
        if (!_blocked(t[0], ny, tr)) t[1] = ny;
      }
      final (ax, ay) = (gun[p][0], gun[p][1]);
      if (math.sqrt(ax * ax + ay * ay) > 0.45) {
        t[3] = math.atan2(ay, ax);
        if (cool[p] <= 0) {
          cool[p] = 0.7;
          shots.add([t[0] + math.cos(t[3]) * 0.06, t[1] + math.sin(t[3]) * 0.06, math.cos(t[3]) * 0.9, math.sin(t[3]) * 0.9, p.toDouble(), 2.2, 0]);
        }
      }
    }
    for (final s in List.of(shots)) {
      s[5] -= dt;
      var nx = s[0] + s[2] * dt, ny = s[1] + s[3] * dt;
      if (_blocked(nx, ny, 0.01)) {
        // One bounce, then gone.
        if (s[6] > 0) {
          shots.remove(s);
          continue;
        }
        s[6] = 1;
        if (_blocked(nx, s[1], 0.01)) s[2] = -s[2];
        if (_blocked(s[0], ny, 0.01)) s[3] = -s[3];
        nx = s[0] + s[2] * dt;
        ny = s[1] + s[3] * dt;
      }
      s[0] = nx;
      s[1] = ny;
      for (var p = 0; p < players; p++) {
        if (dead[p] > 0) continue;
        final dx = pos[p][0] - nx, dy = pos[p][1] - ny;
        final own = s[4].toInt() == p;
        if (dx * dx + dy * dy > tr * tr || (own && s[5] > 2.0)) continue;
        shots.remove(s);
        hp[p]--;
        if (hp[p] <= 0) {
          dead[p] = 2;
          final by = s[4].toInt();
          if (by != p) kills[by]++;
          if (by != p && kills[by] >= goalKills) winners = [by];
        }
        break;
      }
      if (s[5] <= 0) shots.remove(s);
    }
  }

  @override
  Map<String, dynamic> blend(Map<String, dynamic> a, Map<String, dynamic> b, double t) => super.blend(a, b, t)..['s'] = a['s'];
  @override
  void drift(double seconds) {
    for (final s in shots) {
      s[0] += s[2] * seconds;
      s[1] += s[3] * seconds;
    }
  }

  List<double>? _mine; // x, y, body angle
  @override
  void predict(int me, Map<String, dynamic> i, double dt) {
    if (me < 0 || me >= players) return;
    final host = pos[me];
    var at = _mine;
    if (at == null || dead[me] > 0 || (Offset(at[0], at[1]) - Offset(host[0], host[1])).distance > 0.14) {
      at = _mine = [host[0], host[1], host[2]];
    }
    final mx = asNum(i['mx']).clamp(-1.0, 1.0), my = asNum(i['my']).clamp(-1.0, 1.0);
    if (dead[me] <= 0 && math.sqrt(mx * mx + my * my) > 0.15) {
      at[2] = math.atan2(my, mx);
      if (!_blocked(at[0] + mx * 0.32 * dt, at[1], tr)) at[0] += mx * 0.32 * dt;
      if (!_blocked(at[0], at[1] + my * 0.32 * dt, tr)) at[1] += my * 0.32 * dt;
    }
    at[0] += (host[0] - at[0]) * 0.06;
    at[1] += (host[1] - at[1]) * 0.06;
    final ax = asNum(i['ax']), ay = asNum(i['ay']);
    pos[me] = [at[0], at[1], at[2], math.sqrt(ax * ax + ay * ay) > 0.45 ? math.atan2(ay, ax) : host[3]];
  }

  @override
  Map<String, dynamic> snap() => {'p': [for (final t in pos) t.map(_r).toList()], 'h': hp, 'k': kills, 'd': dead.map(_r).toList(), 's': [for (final s in shots) s.map(_r).toList()]};
  @override
  void load(Map<String, dynamic> s) {
    final p = s['p'] as List;
    for (var i = 0; i < players && i < p.length; i++) {
      pos[i] = _nums(p[i]);
    }
    hp.setAll(0, (s['h'] as List).map((e) => asInt(e, 0)));
    kills.setAll(0, (s['k'] as List).map((e) => asInt(e, 0)));
    dead.setAll(0, _nums(s['d']));
    shots
      ..clear()
      ..addAll([for (final x in s['s'] as List) _nums(x)]);
  }

  @override
  String status(int me, String Function(int) name) => [for (var p = 0; p < players; p++) '${name(p)} ${kills[p]}'].join('   ');

  @override
  void paint(Canvas canvas, Size size, int me) {
    final w = size.width;
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)), Paint()..color = const Color(0xFF232B1F));
    for (final r in walls) {
      final rect = Rect.fromLTWH(r.left * w, r.top * w, r.width * w, r.height * w);
      canvas.drawRRect(RRect.fromRectAndRadius(rect.shift(const Offset(0, 4)), const Radius.circular(6)), Paint()..color = Colors.black45);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)), Paint()..color = const Color(0xFF8C7A55));
    }
    for (var p = 0; p < players; p++) {
      if (dead[p] > 0) {
        paintSymbol(canvas, 11, Offset(pos[p][0] * w, pos[p][1] * w), w * 0.05, const Color(0xFFFF9F0A));
        continue;
      }
      canvas.save();
      canvas.translate(pos[p][0] * w, pos[p][1] * w);
      canvas.save();
      canvas.rotate(pos[p][2]);
      final body = Rect.fromCenter(center: Offset.zero, width: tr * 2.2 * w, height: tr * 1.8 * w);
      canvas.drawRRect(RRect.fromRectAndRadius(body, const Radius.circular(5)), Paint()..color = Color.lerp(playerColors[p], Colors.black, 0.35)!);
      canvas.drawRRect(RRect.fromRectAndRadius(body.deflate(w * 0.008), const Radius.circular(4)), Paint()..color = playerColors[p]);
      canvas.restore();
      canvas.rotate(pos[p][3]);
      canvas.drawRect(Rect.fromLTWH(0, -w * 0.008, tr * 1.8 * w, w * 0.016), Paint()..color = const Color(0xFF111114));
      canvas.drawCircle(Offset.zero, tr * 0.6 * w, Paint()..color = Color.lerp(playerColors[p], Colors.white, p == me ? 0.45 : 0.1)!);
      canvas.restore();
      for (var i = 0; i < hp[p]; i++) {
        canvas.drawCircle(Offset((pos[p][0] - 0.025 + i * 0.025) * w, (pos[p][1] - tr - 0.022) * w), w * 0.008, Paint()..color = const Color(0xFF30D158));
      }
    }
    for (final s in shots) {
      canvas.drawCircle(Offset(s[0] * w, s[1] * w), w * 0.011, Paint()..color = const Color(0xFFFFD60A));
    }
  }
}

// ── Quick draw ──────────────────────────────────────────────────────────────

/// Wait for it, then tap. Each phone times its own reaction, so the
/// connection's delay doesn't decide who was quicker.
class QuickDraw extends RtSim {
  static const need = 5;
  final score = <int>[];
  final times = <int, int>{}; // this round: ms, or -1 for too soon
  String phase = 'wait'; // wait | draw | result
  double left = 0;
  int round = 0;
  String last = '';
  QuickDraw(super.players, super.seed) {
    score.addAll(List.filled(players, 0));
    _next();
  }
  @override
  String get controls => 'tap';

  void _next() {
    phase = 'wait';
    times.clear();
    left = 2 + Rng(seed + round * 53).unit() * 3.5;
  }

  @override
  void input(int p, Map<String, dynamic> i) {
    if (p < 0 || p >= players || phase == 'result' || asInt(i['r']) != round || times.containsKey(p)) return;
    final ms = asInt(i['ms']);
    times[p] = phase == 'wait' ? -1 : (ms < 80 ? -1 : ms);
  }

  @override
  void step(double dt) {
    if (winners != null) return;
    left -= dt;
    if (phase == 'wait' && left <= 0) {
      phase = 'draw';
      left = 3;
    } else if (phase == 'draw' && (left <= 0 || times.length == players)) {
      final good = times.entries.where((e) => e.value >= 0).toList()..sort((a, b) => a.value.compareTo(b.value));
      if (good.isNotEmpty) {
        score[good.first.key]++;
        last = '${good.first.key}:${good.first.value}';
        if (score[good.first.key] >= need) winners = [good.first.key];
      } else {
        last = '';
      }
      phase = 'result';
      left = 1.8;
    } else if (phase == 'result' && left <= 0) {
      round++;
      _next();
    }
  }

  @override
  Map<String, dynamic> snap() => {'ph': phase, 'r': round, 's': score, 'l': last, 't': times.map((k, v) => MapEntry('$k', v))};
  @override
  void load(Map<String, dynamic> s) {
    phase = '${s['ph']}';
    round = asInt(s['r'], 0);
    score.setAll(0, (s['s'] as List).map((e) => asInt(e, 0)));
    last = '${s['l']}';
    times
      ..clear()
      ..addAll((s['t'] as Map).map((k, v) => MapEntry(int.parse('$k'), asInt(v))));
  }

  @override
  String status(int me, String Function(int) name) => [for (var p = 0; p < players; p++) '${name(p)} ${score[p]}'].join('   ');

  @override
  void paint(Canvas canvas, Size size, int me) {
    final mine = times[me];
    final color = phase == 'draw' ? const Color(0xFFD7302A) : (phase == 'result' ? const Color(0xFF1C1C22) : const Color(0xFF6E5635));
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22)), Paint()..color = color);
    final c = size.center(Offset.zero);
    var text = phase == 'draw' ? 'DRAW!' : 'Wait for it...';
    if (phase == 'result') {
      text = last.isEmpty ? 'Nobody' : '${last.split(':').last} ms';
    }
    paintGame(canvas..save()..translate(c.dx - size.width * 0.14, c.dy - size.width * 0.38)..scale(size.width * 0.0028), phase == 'draw' ? 'quickdraw' : 'archery', const Color(0xFF6B5637));
    canvas.restore();
    drawText(canvas, text, c + Offset(0, size.width * 0.1), size.width * 0.12);
    if (mine != null) drawText(canvas, mine < 0 ? 'Too soon!' : '$mine ms', c + Offset(0, size.width * 0.3), size.width * 0.08, color: Colors.white70);
  }
}

// ── Racing ──────────────────────────────────────────────────────────────────

class Racing extends RtSim {
  static const laps = 3, road = 0.11, h = 1.5;
  late final List<Offset> track;
  final cars = <List<double>>[]; // x, y, angle, speed, next point, laps done
  final steer = <double>[], gas = <bool>[];
  final done = <int, double>{};
  double clock = -3; // countdown

  Racing(super.players, super.seed) {
    final r = Rng(seed);
    final wobble = [for (var i = 0; i < 8; i++) 0.8 + r.unit() * 0.35];
    track = [
      for (var i = 0; i < 64; i++)
        () {
          final a = i / 64 * math.pi * 2;
          final k = i / 8;
          final w = wobble[k.floor() % 8] + (wobble[(k.floor() + 1) % 8] - wobble[k.floor() % 8]) * (k - k.floor());
          return Offset(0.5 + math.cos(a) * 0.34 * w, h / 2 + math.sin(a) * 0.56 * w);
        }(),
    ];
    for (var p = 0; p < players; p++) {
      final start = track[0], next = track[1], dir = math.atan2(next.dy - start.dy, next.dx - start.dx);
      final side = Offset(-math.sin(dir), math.cos(dir)) * (p - (players - 1) / 2) * 0.045;
      cars.add([start.dx + side.dx, start.dy + side.dy, dir, 0, 1, 0]);
      steer.add(0);
      gas.add(false);
    }
  }
  @override
  String get controls => 'drive';
  @override
  double get aspect => 1 / h;

  @override
  void input(int p, Map<String, dynamic> i) {
    if (p < 0 || p >= players) return;
    steer[p] = asNum(i['s']).clamp(-1.0, 1.0);
    gas[p] = i['g'] == 1;
  }

  double _off(double x, double y) {
    var best = 9.0;
    for (var i = 0; i < track.length; i++) {
      final a = track[i], b = track[(i + 1) % track.length];
      final ab = b - a, ap = Offset(x, y) - a;
      final t = ((ap.dx * ab.dx + ap.dy * ab.dy) / (ab.dx * ab.dx + ab.dy * ab.dy)).clamp(0.0, 1.0);
      final d = (ap - ab * t).distance;
      if (d < best) best = d;
    }
    return best;
  }

  /// One car's movement: [c] starts x, y, angle, speed.
  void _drive(List<double> c, double turn, bool on, double dt) {
    final grass = _off(c[0], c[1]) > road / 2 + 0.008;
    final top = grass ? 0.14 : 0.46;
    if (on) {
      c[3] += (top - c[3]) * math.min(1, dt * (grass ? 3 : 1.4));
    } else {
      c[3] *= 1 - math.min(1, dt * 2.2);
    }
    c[2] += turn * 3.1 * dt * math.min(1, c[3] * 5);
    c[0] = (c[0] + math.cos(c[2]) * c[3] * dt).clamp(0.02, 0.98);
    c[1] = (c[1] + math.sin(c[2]) * c[3] * dt).clamp(0.02, h - 0.02);
  }

  @override
  void step(double dt) {
    if (winners != null) return;
    clock += dt;
    if (clock < 0) return;
    for (var p = 0; p < players; p++) {
      if (done.containsKey(p)) continue;
      final c = cars[p];
      _drive(c, steer[p], gas[p], dt);
      final next = c[4].toInt();
      if ((Offset(c[0], c[1]) - track[next]).distance < road) {
        c[4] = ((next + 1) % track.length).toDouble();
        if (next == 0) c[5]++;
        if (c[5] >= laps) done[p] = clock;
      }
    }
    // Finished when someone is home and the rest had a moment, or all are.
    if (done.isNotEmpty && (done.length == players || clock - done.values.reduce(math.min) > 12)) {
      final best = done.values.reduce(math.min);
      winners = [for (final e in done.entries) if (e.value == best) e.key];
    }
  }

  List<double>? _mine; // x, y, angle, speed
  @override
  void predict(int me, Map<String, dynamic> i, double dt) {
    if (me < 0 || me >= cars.length || clock < 0 || done.containsKey(me)) return;
    final host = cars[me];
    var at = _mine;
    if (at == null || (Offset(at[0], at[1]) - Offset(host[0], host[1])).distance > 0.16) {
      at = _mine = [host[0], host[1], host[2], host[3]];
    }
    _drive(at, asNum(i['s']).clamp(-1.0, 1.0), i['g'] == 1, dt);
    var turn = (host[2] - at[2]) % (math.pi * 2);
    if (turn > math.pi) turn -= math.pi * 2;
    at[2] += turn * 0.05;
    at[0] += (host[0] - at[0]) * 0.05;
    at[1] += (host[1] - at[1]) * 0.05;
    cars[me] = [at[0], at[1], at[2], at[3], host[4], host[5]];
  }

  @override
  Map<String, dynamic> snap() => {'c': [for (final c in cars) c.map(_r).toList()], 't': _r(clock), 'd': done.map((k, v) => MapEntry('$k', _r(v)))};
  @override
  void load(Map<String, dynamic> s) {
    final c = s['c'] as List;
    for (var i = 0; i < players && i < c.length; i++) {
      cars[i] = _nums(c[i]);
    }
    clock = asNum(s['t']);
    done
      ..clear()
      ..addAll((s['d'] as Map).map((k, v) => MapEntry(int.parse('$k'), asNum(v))));
  }

  @override
  String status(int me, String Function(int) name) {
    if (clock < 0) return 'Ready... ${(-clock).ceil()}';
    final lap = me >= 0 && me < cars.length ? math.min(laps, cars[me][5].toInt() + 1) : 1;
    return 'Lap $lap/$laps · ${clock.toStringAsFixed(1)}s';
  }

  @override
  void paint(Canvas canvas, Size size, int me, {List<Offset> ghosts = const []}) {
    final w = size.width;
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)), Paint()..color = const Color(0xFF2F6B34));
    final path = Path()..addPolygon([for (final p in track) p * w], true);
    Paint stroke(Color c, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * w
      ..strokeJoin = StrokeJoin.round
      ..color = c;
    canvas.drawPath(path, stroke(Colors.white, road + 0.016));
    canvas.drawPath(path, stroke(const Color(0xFF3B3B42), road));
    canvas.drawPath(path, stroke(Colors.white24, 0.004));
    final a = track[0] * w, b = track[1] * w, n = Offset(-(b - a).dy, (b - a).dx) / (b - a).distance;
    canvas.drawLine(a + n * road * w / 2, a - n * road * w / 2, Paint()
      ..strokeWidth = w * 0.02
      ..color = Colors.white);
    for (final g in ghosts) {
      canvas.drawCircle(g * w, w * 0.02, Paint()..color = Colors.white54);
    }
    for (var p = 0; p < cars.length; p++) {
      final c = cars[p];
      canvas.save();
      canvas.translate(c[0] * w, c[1] * w);
      canvas.rotate(c[2]);
      final body = Rect.fromCenter(center: Offset.zero, width: w * 0.058, height: w * 0.033);
      for (final (dx, dy) in const [(-1, -1), (1, -1), (-1, 1), (1, 1)]) {
        canvas.drawRect(Rect.fromCenter(center: Offset(dx * w * 0.018, dy * w * 0.018), width: w * 0.017, height: w * 0.009), Paint()..color = Colors.black);
      }
      canvas.drawRRect(RRect.fromRectAndRadius(body, Radius.circular(w * 0.01)), Paint()..color = playerColors[p]);
      canvas.drawRect(Rect.fromCenter(center: Offset(w * 0.006, 0), width: w * 0.014, height: w * 0.022), Paint()..color = Colors.black54);
      if (p == me) canvas.drawRRect(RRect.fromRectAndRadius(body.inflate(2), Radius.circular(w * 0.012)), stroke(Colors.white, 0.005));
      canvas.restore();
    }
  }
}

// ── The controls and the screen ─────────────────────────────────────────────

/// A thumb stick that appears wherever the thumb lands in its area, kept clear
/// of the screen's edges (where Android takes touches for its back gesture).
class FloatStick extends StatefulWidget {
  final void Function(Offset v) onChange;
  final bool left;
  const FloatStick({super.key, required this.onChange, required this.left});
  @override
  State<FloatStick> createState() => _FloatStickState();
}

class _FloatStickState extends State<FloatStick> {
  static const radius = 52.0, inset = 64.0;
  Offset? _centre;
  Offset _v = Offset.zero;
  int? _finger;

  Offset _rest(Size s) => Offset(widget.left ? inset : s.width - inset, s.height / 2);

  void _move(Offset at) {
    var v = (at - _centre!) / radius;
    if (v.distance > 1) v = v / v.distance;
    setState(() => _v = v);
    widget.onChange(v);
  }

  void _up(PointerEvent e) {
    if (e.pointer != _finger) return;
    _finger = null;
    setState(() {
      _centre = null;
      _v = Offset.zero;
    });
    widget.onChange(Offset.zero);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_finger != null) return;
            _finger = e.pointer;
            final p = e.localPosition;
            _centre = Offset(p.dx.clamp(inset, math.max(inset, size.width - inset)), p.dy.clamp(radius * 0.6, math.max(radius * 0.6, size.height - radius * 0.6)));
            _move(p);
          },
          onPointerMove: (e) {
            if (e.pointer == _finger && _centre != null) _move(e.localPosition);
          },
          onPointerUp: _up,
          onPointerCancel: _up,
          child: CustomPaint(size: size, painter: _StickPainter(_centre ?? _rest(size), _v, _centre != null)),
        );
      });
}

class _StickPainter extends CustomPainter {
  final Offset centre, v;
  final bool held;
  _StickPainter(this.centre, this.v, this.held);
  @override
  void paint(Canvas canvas, Size size) {
    const r = _FloatStickState.radius;
    canvas.drawCircle(centre, r, Paint()..color = Colors.white.withValues(alpha: held ? 0.12 : 0.07));
    canvas.drawCircle(centre, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.white24);
    canvas.drawCircle(centre + v * r * 0.75, r * 0.4, Paint()..color = Colors.white.withValues(alpha: held ? 0.6 : 0.35));
  }

  @override
  bool shouldRepaint(_StickPainter old) => old.centre != centre || old.v != v || old.held != held;
}

/// A thumb stick. Reports -1..1 both ways; springs back when let go.
class Stick extends StatefulWidget {
  final void Function(Offset v) onChange;
  final double size;
  const Stick({super.key, required this.onChange, this.size = 120});
  @override
  State<Stick> createState() => _StickState();
}

class _StickState extends State<Stick> {
  Offset _v = Offset.zero;
  void _at(Offset local) {
    var v = (local - Offset(widget.size / 2, widget.size / 2)) / (widget.size / 2 * 0.75);
    if (v.distance > 1) v = v / v.distance;
    setState(() => _v = v);
    widget.onChange(v);
  }

  void _off() {
    setState(() => _v = Offset.zero);
    widget.onChange(Offset.zero);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (e) => _at(e.localPosition),
        onPointerMove: (e) => _at(e.localPosition),
        onPointerUp: (_) => _off(),
        onPointerCancel: (_) => _off(),
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white10, border: Border.all(color: Colors.white24)),
          child: Align(alignment: Alignment(_v.dx * 0.75, _v.dy * 0.75), child: Container(width: widget.size * 0.38, height: widget.size * 0.38, decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white54))),
        ),
      );
}

/// Runs a real-time game on screen: the host simulates and tells the others;
/// the others send their controls and show what comes back.
class RtView extends StatefulWidget {
  final RtCtx ctx;
  final RtSim Function(int players, int seed) make;
  const RtView({super.key, required this.ctx, required this.make});
  @override
  State<RtView> createState() => _RtViewState();
}

class _RtViewState extends State<RtView> with SingleTickerProviderStateMixin {
  late final RtSim sim = widget.make(widget.ctx.players, widget.ctx.seed);
  late final Ticker _ticker = createTicker(_tick);
  StreamSubscription<(int, Map<String, dynamic>)>? _sub;
  final _input = <String, dynamic>{};
  Duration _last = Duration.zero;
  double _acc = 0;
  int _frame = 0;
  bool _ended = false;
  bool _hold = false; // the host says wait
  final _smooth = Smoother();
  List<int>? _result; // as the host told it
  int _round = -1; // quick draw: which round's signal I have timed
  final _since = Stopwatch();
  int _lastTap = 0;
  final _pads = GlobalKey();
  static const _native = MethodChannel('peerx/share');

  /// Asks Android not to take swipes from the edges over the controls.
  void _guardEdges() {
    if (!Platform.isAndroid || !mounted) return;
    final box = _pads.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final ratio = MediaQuery.of(context).devicePixelRatio;
    final r = box.localToGlobal(Offset.zero) & box.size;
    final w = MediaQuery.of(context).size.width;
    final rects = [
      for (final x in [0.0, w - 100]) [x * ratio, r.top * ratio, (x + 100) * ratio, r.bottom * ratio],
    ];
    _native.invokeMethod('gestureExclusion', {'rects': rects}).catchError((_) => null);
  }

  RtCtx get ctx => widget.ctx;

  @override
  void initState() {
    super.initState();
    _sub = ctx.inbox.listen((m) {
      final (from, data) = m;
      try {
        if (ctx.host) {
          sim.input(from, data);
        } else if (from == 0) {
          _hold = data['hold'] == 1;
          if (sim.controls == 'tap') {
            // Nothing moves here, so the latest is what to show.
            if (asInt(data['~k'], 0) >= _lastTap || asInt(data['~k'], 0) < _lastTap - 300) {
              _lastTap = asInt(data['~k'], 0);
              sim.load(data);
            }
          } else {
            _smooth.push(data);
          }
          if (data['w'] != null) _result = (data['w'] as List).map((e) => asInt(e)).toList();
        }
      } catch (_) {}
    });
    _ticker.start();
    WidgetsBinding.instance.addPostFrameCallback((_) => _guardEdges());
  }

  @override
  void dispose() {
    if (Platform.isAndroid) _native.invokeMethod('gestureExclusion', {'rects': const []}).catchError((_) => null);
    _sub?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    var dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (dt <= 0 || dt > 0.25) dt = 1 / 60;
    _acc += dt;
    if (ctx.host) sim.input(ctx.me, _input);
    final paused = ctx.connected?.call() == false;
    while (_acc >= 1 / 60) {
      _acc -= 1 / 60;
      _frame++;
      if (ctx.host ? paused : (paused || _hold)) {
        // Nothing moves; the others are told why.
        if (ctx.host && _frame % 15 == 0) ctx.send({...sim.snap(), '~k': _frame, 'hold': 1});
        continue;
      }
      if (ctx.host) {
        sim.step(1 / 60);
        if (_frame % 3 == 0) ctx.send({...sim.snap(), '~k': _frame, if (sim.winners != null) 'w': sim.winners});
      } else if (sim.controls != 'tap') {
        // Draw the host's game, a touch behind, with my own piece live.
        final at = _smooth.advance(1);
        if (at != null) {
          sim.load(sim.blend(at.a, at.b, at.t));
          sim.drift(at.age);
          sim.predict(ctx.me, _input, 1 / 60);
          sim.winners = _result;
        }
        if (_frame % 2 == 0) ctx.send(Map.of(_input));
      } else {
        sim.winners = _result;
      }
    }
    final buzz = sim.feel(ctx.me);
    if (buzz == 1) HapticFeedback.lightImpact();
    if (buzz > 1) HapticFeedback.heavyImpact();
    final s = sim;
    if (s is QuickDraw && s.phase == 'draw' && _round != s.round) {
      _round = s.round;
      _since
        ..reset()
        ..start();
      HapticFeedback.heavyImpact();
    }
    if (ctx.host && sim.winners != null && !_ended) {
      _ended = true;
      ctx.send({...sim.snap(), '~k': _frame + 1, 'w': sim.winners});
      ctx.finish(sim.winners!);
    }
    if (mounted) setState(() {});
  }

  void _tap() {
    final s = sim;
    if (s is! QuickDraw || s.phase == 'result' || s.times.containsKey(ctx.me)) return;
    final data = {'r': s.round, 'ms': s.phase == 'draw' && _round == s.round ? _since.elapsedMilliseconds : 0};
    if (ctx.host) return s.input(ctx.me, data);
    ctx.send(data);
    // The link may drop a message; the host takes only the first.
    for (final ms in const [120, 300]) {
      Timer(Duration(milliseconds: ms), () {
        if (mounted) ctx.send(data);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    String name(int p) => p == ctx.me ? 'You' : (p >= 0 && p < ctx.players ? ctx.names[p] : sim.botName(p));
    final w = sim.winners;
    final over = w == null ? null : (w.contains(ctx.me) ? 'You win!' : '${w.map(name).join(' and ')} won');
    return Column(children: [
      Padding(padding: const EdgeInsets.all(8), child: Text(over ?? sim.status(ctx.me, name), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800))),
      Expanded(
        child: Center(
          child: AspectRatio(
            aspectRatio: sim.aspect,
            child: LayoutBuilder(builder: (context, box) {
              void drag(Offset o) {
                _input['x'] = (o.dx / box.maxWidth).clamp(0.0, 1.0);
                _input['y'] = (o.dy / box.maxHeight).clamp(0.0, 1.0);
              }

              return Listener(
                onPointerDown: (e) => sim.controls == 'drag' ? drag(e.localPosition) : (sim.controls == 'tap' ? _tap() : null),
                onPointerMove: (e) => sim.controls == 'drag' ? drag(e.localPosition) : null,
                child: CustomPaint(size: Size.infinite, painter: _RtPainter(sim, ctx.me)),
              );
            }),
          ),
        ),
      ),
      if (sim.controls == 'sticks')
        SizedBox(
          key: _pads,
          height: 150,
          child: Row(children: [
            Expanded(
              child: FloatStick(
                  left: true,
                  onChange: (v) {
                    _input['mx'] = v.dx;
                    _input['my'] = v.dy;
                  }),
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [
              for (final (key, icon) in sim.buttons)
                Listener(
                  onPointerDown: (_) => _input[key] = 1,
                  onPointerUp: (_) => _input[key] = 0,
                  onPointerCancel: (_) => _input[key] = 0,
                  child: Container(width: 54, height: 54, margin: const EdgeInsets.all(3), alignment: Alignment.center, decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white12), child: Icon(icon, color: Colors.white, size: 24)),
                ),
            ]),
            Expanded(
              child: FloatStick(
                  left: false,
                  onChange: (v) {
                    _input['ax'] = v.dx;
                    _input['ay'] = v.dy;
                  }),
            ),
          ]),
        ),
      if (sim.controls == 'drive')
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          child: DriveControls(onSteer: (s) => _input['s'] = s, onGas: (g) => _input['g'] = g ? 1 : 0),
        ),
    ]);
  }
}

class DriveControls extends StatelessWidget {
  final void Function(double) onSteer;
  final void Function(bool) onGas;
  const DriveControls({super.key, required this.onSteer, required this.onGas});

  Widget _pad(IconData icon, VoidCallback down, VoidCallback up, {Color color = Colors.white12, double width = 76}) => Listener(
        onPointerDown: (_) => down(),
        onPointerUp: (_) => up(),
        onPointerCancel: (_) => up(),
        child: Container(width: width, height: 68, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)), child: Icon(icon, color: Colors.white, size: 34)),
      );

  @override
  Widget build(BuildContext context) => Row(children: [
        _pad(Icons.arrow_left_rounded, () => onSteer(-1), () => onSteer(0)),
        const SizedBox(width: 8),
        _pad(Icons.arrow_right_rounded, () => onSteer(1), () => onSteer(0)),
        const Spacer(),
        _pad(Icons.speed_rounded, () => onGas(true), () => onGas(false), color: const Color(0xFF1F7A3A), width: 110),
      ]);
}

class _RtPainter extends CustomPainter {
  final RtSim sim;
  final int me;
  _RtPainter(this.sim, this.me);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    sim.paint(canvas, size, me);
  }

  @override
  bool shouldRepaint(_RtPainter old) => true;
}
