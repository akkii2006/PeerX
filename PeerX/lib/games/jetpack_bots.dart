// The soldiers the phone plays itself: where to go, how to get there around
// walls, and when to shoot.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'jetpack_core.dart';

const _cell = 0.09;

class _Mind {
  double think = 0, seen = 0, wobble = 0, rewobble = 0, stuck = 0, hop = 0, side = 1;
  int foe = -1;
  bool resting = false;
  Offset? goal, last;
  List<int>? field; // steps to the goal from every square
}

class JetBots {
  final JetWorld w;
  late final int cols = (w.map.w / _cell).ceil(), rows = (w.map.h / _cell).ceil();
  late final List<bool> open = [for (var y = 0; y < rows; y++) for (var x = 0; x < cols; x++) _clear((x + 0.5) * _cell, (y + 0.5) * _cell)];
  bool _clear(double x, double y) => w.fits(x, y) && w.fits(x - 0.028, y) && w.fits(x + 0.028, y);
  final _minds = <int, _Mind>{};
  JetBots(this.w);

  int _at(Offset p) => (p.dy / _cell).floor().clamp(0, rows - 1) * cols + (p.dx / _cell).floor().clamp(0, cols - 1);
  Offset _centre(int i) => Offset((i % cols + 0.5) * _cell, (i ~/ cols + 0.5) * _cell);

  Iterable<int> _next(int i) sync* {
    final x = i % cols, y = i ~/ cols;
    if (x > 0) yield i - 1;
    if (x < cols - 1) yield i + 1;
    if (y > 0) yield i - cols;
    if (y < rows - 1) yield i + cols;
  }

  /// The nearest open square to [p] (a goal can sit against a wall).
  int _openAt(Offset p) {
    final at = _at(p);
    if (open[at]) return at;
    var best = at;
    var far = 9.0;
    for (var dy = -2; dy <= 2; dy++) {
      for (var dx = -2; dx <= 2; dx++) {
        final x = at % cols + dx, y = at ~/ cols + dy;
        if (x < 0 || y < 0 || x >= cols || y >= rows || !open[y * cols + x]) continue;
        final d = (_centre(y * cols + x) - p).distance;
        if (d < far) {
          far = d;
          best = y * cols + x;
        }
      }
    }
    return best;
  }

  List<int> _spread(int from) {
    final steps = List<int>.filled(cols * rows, -1);
    steps[from] = 0;
    final queue = [from];
    for (var head = 0; head < queue.length; head++) {
      final i = queue[head];
      for (final n in _next(i)) {
        if (steps[n] >= 0 || !open[n]) continue;
        steps[n] = steps[i] + 1;
        queue.add(n);
      }
    }
    return steps;
  }

  /// Where bot [p] is heading now.
  Offset _goal(int p, int foe) {
    final m = w.men[p];
    final here = Offset(m.x, m.y);
    Offset? nearest(bool Function(Item) ok, [double within = 99]) {
      Offset? best;
      var far = within;
      for (final it in w.items) {
        if (it.back > 0 || !ok(it)) continue;
        final d = (it.at - here).distance;
        if (d < far) {
          far = d;
          best = it.at;
        }
      }
      return best;
    }

    if (w.levelOf(p) == 3 && m.armor <= 0 && w.mode < 2) {
      final a = nearest((i) => i.kind == 1 || i.kind == 3, 0.9);
      if (a != null) return a;
    }
    if (m.hp < (w.levelOf(p) == 3 ? 55 : 40)) {
      final h = nearest((i) => i.kind == 0, 2.2);
      if (h != null) return h;
    }
    if (w.mode == 2) {
      final mine = w.teamOf(p), theirs = 1 - mine;
      if (w.flags[theirs][2] == p) return w.map.bases[mine];
      final ours = w.flags[mine];
      // Some go for theirs, some chase whoever has ours.
      if (ours[2] >= 0 || (Offset(ours[0], ours[1]) - w.map.bases[mine]).distance > 0.05) {
        if (p % 2 == 0) return Offset(ours[0], ours[1]);
      }
      return Offset(w.flags[theirs][0], w.flags[theirs][1]);
    }
    if (w.mode == 3) return w.map.hills[w.zone];
    if (m.main < 0 && w.mode != 4 && (w.levelOf(p) > 0 || w.clock % 9 < 3)) {
      final g = nearest((i) => i.kind == 4, w.levelOf(p) == 3 ? 2.2 : 1.4);
      if (g != null) return g;
    }
    return foe >= 0 ? Offset(w.men[foe].x, w.men[foe].y) : w.map.spawns[(p + (w.clock ~/ 6)) % w.map.spawns.length];
  }

  /// Sets what bot [p]'s thumbs are doing.
  void drive(int p, double dt) {
    final m = w.men[p];
    final mind = _minds[p] ??= _Mind()..think = p * 0.07;
    if (!w.alive(p)) {
      mind
        ..goal = null
        ..field = null
        ..seen = 0;
      m
        ..mx = 0
        ..my = 0
        ..ax = 0
        ..ay = 0
        ..bomb = false
        ..swap = false;
      return;
    }
    final here = Offset(m.x, m.y);

    // Who to fight: the nearest, preferring one in view.
    var foe = -1;
    var score = 99.0;
    var visible = false;
    for (var o = 0; o < w.total; o++) {
      if (!w.enemies(p, o) || !w.alive(o)) continue;
      final at = Offset(w.men[o].x, w.men[o].y);
      final d = (at - here).distance;
      if (d > 2.4) {
        if (score > d + 3) {
          score = d + 3;
          foe = o;
          visible = false;
        }
        continue;
      }
      final sees = w.sees(here, at);
      // Super hard finishes off whoever is weakest.
      final s = sees ? d - (w.levelOf(p) == 3 ? (100 - w.men[o].hp) * 0.007 : 0) : d + 3;
      if (s < score) {
        score = s;
        foe = o;
        visible = sees;
      }
    }
    if (foe != mind.foe || !visible) mind.seen = 0;
    mind.foe = foe;
    if (visible) mind.seen += dt;

    final level = w.levelOf(p);
    final gun = guns[m.gun];
    final reach = gun.kind == 2 ? 0.42 : (gun.name == 'Shotgun' ? 0.65 : (gun.name == 'Sniper' || gun.kind == 3 ? 2.2 : 1.3));

    mind.think -= dt;
    if (mind.think <= 0 || mind.field == null) {
      mind.think = w.levelOf(p) == 3 ? 0.2 : 0.4;
      var goal = _goal(p, foe);
      // In a good spot to shoot from: move about instead of charging in.
      final d = foe < 0 ? 9.0 : (Offset(w.men[foe].x, w.men[foe].y) - here).distance;
      if (visible && d < reach * (level == 3 ? 0.45 : 0.6) && (w.mode < 2 || w.mode > 3)) goal = here + Offset((w.rng.unit() - 0.5) * 0.6, (w.rng.unit() - (level == 3 ? 0.85 : 0.65)) * (level == 3 ? 0.7 : 0.4));
      goal = Offset(goal.dx.clamp(0.1, w.map.w - 0.1), goal.dy.clamp(0.1, w.map.h - 0.1));
      mind.goal = goal;
      mind.field = _spread(_openAt(goal));
      // Hardly any nearer to anywhere after a while: try something else.
      mind.stuck += 0.4;
      if (mind.stuck > 2.4) {
        if (mind.last != null && (mind.last! - here).distance < 0.12 && (goal - here).distance > 0.25 && !visible) {
          mind.hop = 0.5;
          mind.side = w.rng.next(2) == 0 ? -1 : 1;
        }
        mind.last = here;
        mind.stuck = 0;
      }
    }

    // Follow the squares downhill, aiming a couple ahead.
    final field = mind.field!;
    var at = _openAt(here);
    for (var k = 0; k < 2; k++) {
      var best = at;
      for (final n in _next(at)) {
        if (field[n] >= 0 && (field[best] < 0 || field[n] < field[best])) best = n;
      }
      at = best;
    }
    final to = field[at] <= 1 ? mind.goal! : _centre(at);
    m.mx = ((to.dx - m.x) * 14).clamp(-1.0, 1.0);
    if (m.fuel < 0.08) mind.resting = true;
    if (m.fuel > 0.55) mind.resting = false;
    final climb = to.dy < m.y - 0.035 || (m.vy > 0.45 && to.dy < m.y + 0.1);
    m.my = climb && !mind.resting ? -1 : (to.dy > m.y + 0.3 ? 0.8 : 0);
    if (mind.hop > 0) {
      mind.hop -= dt;
      m.my = -1;
      m.mx = mind.side;
    }

    // Shooting. Each level: how long before it reacts, how wide it misses, and
    // how much of the time it has the trigger down.
    mind.rewobble -= dt;
    if (mind.rewobble <= 0) {
      mind.rewobble = 0.25;
      mind.wobble = (w.rng.unit() - 0.5) * 2 * const [0.6, 0.24, 0.07, 0.012][level];
    }
    m.ax = 0;
    m.ay = 0;
    m.bomb = false;
    m.swap = false;
    if (foe >= 0 && visible && (level < 3 || w.men[foe].safe <= 0) && mind.seen > const [1.25, 0.55, 0.18, 0.03][level]) {
      final o = w.men[foe];
      var target = Offset(o.x, o.y);
      final d = (target - here).distance;
      if (level >= 2 && gun.speed > 0) target += Offset(o.vx, o.vy) * (d / gun.speed) * (level == 3 ? 1.0 : 0.7);
      if (gun.kind == 4) target += Offset(0, -d * d * 0.35);
      if (d < reach * 1.15) {
        final a = math.atan2(target.dy - here.dy, target.dx - here.dx) + mind.wobble;
        // The gentler ones keep letting go.
        if ((w.clock * 0.9 + p * 0.37) % 1 < const [0.3, 0.65, 1.0, 1.0][level]) {
          m.ax = math.cos(a);
          m.ay = math.sin(a);
        }
      }
      if (level >= 2 && d > 0.3 && d < 0.8 && w.rng.next(1000) < (level == 3 ? 10 : 5)) m.bomb = true;
    }

    // Super hard gets out of the way of what is coming.
    if (level == 3) {
      for (final b in w.bullets) {
        if (!w.enemies(p, b[4].toInt())) continue;
        final dx = m.x - b[0], dy = m.y - b[1];
        if (dx * dx + dy * dy > 0.16 || dx * b[2] + dy * b[3] <= 0) continue;
        // Will it pass close by?
        final speed2 = b[2] * b[2] + b[3] * b[3];
        if (speed2 == 0) continue;
        final t = (dx * b[2] + dy * b[3]) / speed2;
        if ((dy - b[3] * t).abs() < 0.09 && (dx - b[2] * t).abs() < 0.09) {
          if (m.fuel > 0.15) m.my = -1;
          m.mx = b[1] > m.y ? m.mx : (dx >= 0 ? 1 : -1);
          break;
        }
      }
    }
  }
}
