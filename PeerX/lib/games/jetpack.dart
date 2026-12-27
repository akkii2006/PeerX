// The jetpack shooter on screen: the game the others watch, and how it looks.
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'core.dart';
import 'jetpack_bots.dart';
import 'jetpack_core.dart';
import 'jetpack_maps.dart';
import 'netcode.dart';
import 'rt.dart';
import 'widgets.dart';

/// A spark, puff of smoke, shell or number floating up. Only for the eyes.
class _Bit {
  double x, y, vx, vy, life;
  final double max, size, gravity;
  final Color color;
  final String text;
  final bool grow;
  _Bit(this.x, this.y, this.vx, this.vy, this.life, this.size, this.color, {this.gravity = 0, this.text = '', this.grow = false}) : max = life;
}

/// Soldiers with jetpacks: two sticks, grenades, ten guns, bots and six ways
/// to play, for up to six.
class Jetpack extends RtSim {
  static const view = 1.55;
  final JetWorld w;
  late final JetBots _bots = JetBots(w);
  final int me0;

  Jetpack(int players, int seed, [Map<String, dynamic> options = const {}])
      : w = JetWorld(players, seed, JetOptions.from(options)),
        me0 = players,
        super(math.min(jetMax, players + JetOptions.from(options).bots), seed);

  @override
  String get controls => 'sticks';
  @override
  List<(String, IconData)> get buttons => const [('b', CupertinoIcons.flame_fill), ('w', CupertinoIcons.arrow_2_circlepath)];
  @override
  double get aspect => 0.76;
  @override
  String botName(int p) => 'Bot ${p - w.humans + 1}';

  @override
  List<int>? get winners => w.winners;
  @override
  set winners(List<int>? v) => w.winners = v;

  @override
  void input(int p, Map<String, dynamic> i) {
    if (p < 0 || p >= w.humans || p >= w.total) return;
    final m = w.men[p];
    m.mx = asNum(i['mx']).clamp(-1.0, 1.0);
    m.my = asNum(i['my']).clamp(-1.0, 1.0);
    m.ax = asNum(i['ax']).clamp(-1.0, 1.0);
    m.ay = asNum(i['ay']).clamp(-1.0, 1.0);
    m.bomb = i['b'] == 1;
    m.swap = i['w'] == 1;
  }

  @override
  void step(double dt) {
    for (var p = w.humans; p < w.total; p++) {
      _bots.drive(p, dt);
    }
    w.step(dt);
  }

  // ── Telling the others ──────────────────────────────────────────────────

  static double _r(double v) => (v * 1000).round() / 1000;

  @override
  Map<String, dynamic> snap() => {
        'm': [
          for (final m in w.men)
            [_r(m.x), _r(m.y), _r(m.aim), m.hp.ceil(), m.armor.ceil(), _r(m.fuel), m.main, m.ammo, m.bombs, m.kills, _r(m.dead), m.jet ? 1 : 0, _r(m.vx), _r(m.vy), m.speedT.ceil(), m.powerT.ceil(), m.safe > 0 ? 1 : 0, m.lives, m.level, m.usingMain ? 1 : 0, m.out ? 1 : 0, m.deaths, m.ground ? 1 : 0]
        ],
        'b': [for (final b in w.bullets) [_r(b[0]), _r(b[1]), _r(b[2]), _r(b[3]), b[7].toInt()]],
        'g': [for (final g in w.grenades) [_r(g[0]), _r(g[1]), _r(g[2]), _r(g[3])]],
        'i': [for (final it in w.items) [it.back > 0 ? 0 : 1, it.kind, it.weapon]],
        'e': [for (final e in w.events) [e[0], e[1], _r(e[2].toDouble()), _r(e[3].toDouble()), e[4], e[5]]],
        'f': [for (final f in w.feed) [f[0], f[1], f[2]]],
        'ts': [w.teamScore[0].floor(), w.teamScore[1].floor()],
        'fl': [for (final f in w.flags) [_r(f[0]), _r(f[1]), f[2].toInt()]],
        'z': w.zone,
        't': _r(w.clock),
      };

  @override
  void load(Map<String, dynamic> s) {
    final list = s['m'] as List;
    for (var p = 0; p < w.total && p < list.length; p++) {
      final v = [for (final x in list[p] as List) asNum(x)];
      w.men[p]
        ..x = v[0]
        ..y = v[1]
        ..aim = v[2]
        ..hp = v[3]
        ..armor = v[4]
        ..fuel = v[5]
        ..main = v[6].toInt().clamp(-1, guns.length - 1)
        ..ammo = v[7].toInt()
        ..bombs = v[8].toInt()
        ..kills = v[9].toInt()
        ..dead = v[10]
        ..jet = v[11] == 1
        ..vx = v[12]
        ..vy = v[13]
        ..speedT = v[14]
        ..powerT = v[15]
        ..safe = v[16]
        ..lives = v[17].toInt()
        ..level = v[18].toInt()
        ..usingMain = v[19] == 1
        ..out = v[20] == 1
        ..deaths = v[21].toInt()
        ..ground = v[22] == 1;
    }
    List<List<double>> rows(dynamic l) => [for (final r in l as List) [for (final x in r as List) asNum(x)]];
    w.bullets
      ..clear()
      ..addAll([for (final b in rows(s['b'])) [b[0], b[1], b[2], b[3], 0, 1, 0, b[4], 0]]);
    w.grenades
      ..clear()
      ..addAll(rows(s['g']));
    final used = s['i'] as List;
    for (var i = 0; i < w.items.length && i < used.length; i++) {
      final v = used[i] as List;
      w.items[i]
        ..back = asInt(v[0]) == 1 ? 0 : 1
        ..kind = asInt(v[1], 0)
        ..weapon = asInt(v[2], 1).clamp(0, guns.length - 1);
    }
    w.events
      ..clear()
      ..addAll([for (final e in s['e'] as List) [for (final x in e as List) asNum(x), 0]]);
    w.feed
      ..clear()
      ..addAll([for (final f in s['f'] as List) [for (final x in f as List) asNum(x), 0]]);
    final ts = s['ts'] as List;
    w.teamScore[0] = asNum(ts[0]);
    w.teamScore[1] = asNum(ts[1]);
    final fl = s['fl'] as List;
    for (var i = 0; i < w.flags.length && i < fl.length; i++) {
      final v = fl[i] as List;
      w.flags[i]
        ..[0] = asNum(v[0])
        ..[1] = asNum(v[1])
        ..[2] = asNum(v[2], -1);
    }
    w.zone = asInt(s['z'], 0).clamp(0, w.map.hills.length - 1);
    w.clock = asNum(s['t']);
  }

  @override
  Map<String, dynamic> blend(Map<String, dynamic> a, Map<String, dynamic> b, double t) {
    final out = blendJson(a, b, t) as Map<String, dynamic>;
    // Bullets come and go too quickly to match up: keep one picture's and fly them on.
    out['b'] = a['b'];
    out['g'] = a['g'];
    out['e'] = b['e'];
    out['f'] = b['f'];
    return out;
  }

  @override
  void drift(double seconds) {
    for (final b in w.bullets) {
      b[0] += b[2] * seconds;
      b[1] += b[3] * seconds;
    }
    for (final g in w.grenades) {
      g[0] += g[2] * seconds;
      g[1] += g[3] * seconds;
    }
  }

  Soldier? _mine;
  @override
  void predict(int me, Map<String, dynamic> i, double dt) {
    if (me < 0 || me >= w.humans || me >= w.total) return;
    final host = w.men[me];
    var at = _mine;
    if (at == null || !w.alive(me) || (Offset(at.x, at.y) - Offset(host.x, host.y)).distance > 0.25) {
      at = _mine = Soldier()
        ..x = host.x
        ..y = host.y
        ..vx = host.vx
        ..vy = host.vy;
    }
    if (!w.alive(me)) return;
    at
      ..mx = asNum(i['mx']).clamp(-1.0, 1.0)
      ..my = asNum(i['my']).clamp(-1.0, 1.0)
      ..fuel = host.fuel
      ..speedT = host.speedT;
    w.move(at, dt);
    // Drawn back to where the host has me, gently.
    at.x += (host.x - at.x) * 0.07;
    at.y += (host.y - at.y) * 0.07;
    host
      ..x = at.x
      ..y = at.y
      ..jet = at.jet
      ..ground = at.ground;
    final ax = asNum(i['ax']), ay = asNum(i['ay']);
    if (math.sqrt(ax * ax + ay * ay) > 0.3) host.aim = math.atan2(ay, ax);
  }

  // ── Effects ─────────────────────────────────────────────────────────────

  final _bits = <_Bit>[];
  final _recoil = <int, double>{};
  final _swipe = <int, double>{};
  final _beams = <(Offset, Offset, double)>[];
  double _shake = 0, _flash = 0, _newsT = 0;
  String _news = '';
  int _seen = 0, _lastBuzz = 0;
  final _fx = math.Random();

  void _bit(double x, double y, double vx, double vy, double life, double size, Color color, {double gravity = 0, String text = '', bool grow = false}) {
    if (_bits.length > 260) _bits.removeAt(0);
    _bits.add(_Bit(x, y, vx, vy, life, size, color, gravity: gravity, text: text, grow: grow));
  }

  double _any(double r) => (_fx.nextDouble() - 0.5) * 2 * r;

  /// Turns what just happened into things to see, and a buzz for [me].
  @override
  int feel(int me) {
    const dt = 1 / 60;
    var buzz = 0;
    for (final e in w.events) {
      final id = e[0].toInt();
      if (id <= _seen) continue;
      _seen = id;
      final x = e[2].toDouble(), y = e[3].toDouble(), a = e[4], b = e[5];
      switch (e[1].toInt()) {
        case 0:
          final p = b.toInt() ~/ 100, gun = b.toInt() % 100;
          _recoil[p] = 1;
          final angle = a.toDouble();
          if (gun != 9) {
            _bit(x, y, math.cos(angle) * 0.1, math.sin(angle) * 0.1, 0.06, gun == 4 || gun == 6 ? 0.04 : 0.024, const Color(0xFFFFE8A0));
            // The empty case drops out.
            if (gun != 6 && gun != 8) _bit(x - math.cos(angle) * 0.07, y - 0.01, -math.cos(angle) * 0.2 + _any(0.1), -0.35 + _any(0.1), 0.5, 0.006, const Color(0xFFD9A441), gravity: 2.2);
          }
          if (p == me && (gun == 3 || gun == 4 || gun == 6)) {
            _shake = math.max(_shake, 0.25);
            buzz = math.max(buzz, 1);
          }
        case 1:
          for (var i = 0; i < 6; i++) {
            _bit(x + _any(0.02), y + _any(0.03), _any(0.45), _any(0.45) - 0.1, 0.3, 0.008, playerColors[b.toInt() % playerColors.length], gravity: 1.6);
          }
          _bit(x + _any(0.03), y - 0.08, _any(0.05), -0.22, 0.6, 0.038, b.toInt() == me ? const Color(0xFFFF6B60) : Colors.white, text: '${a.toInt()}');
          if (b.toInt() == me) {
            _flash = 1;
            buzz = math.max(buzz, 1);
          }
        case 2:
          final radius = a.toDouble();
          for (var i = 0; i < 26; i++) {
            final dir = _fx.nextDouble() * math.pi * 2, speed = 0.2 + _fx.nextDouble() * 1.1;
            _bit(x, y, math.cos(dir) * speed, math.sin(dir) * speed, 0.25 + _fx.nextDouble() * 0.35, 0.012, i.isEven ? const Color(0xFFFFD60A) : const Color(0xFFFF7A2F), gravity: 0.9);
          }
          for (var i = 0; i < 10; i++) {
            _bit(x + _any(radius * 0.4), y + _any(radius * 0.4), _any(0.12), -0.12 - _fx.nextDouble() * 0.15, 0.9, 0.035, const Color(0x88555055), grow: true);
          }
          _bit(x, y, 0, 0, 0.22, radius, const Color(0xCCFFF2C0), grow: true);
          if (me >= 0 && me < w.total) {
            final d = (Offset(w.men[me].x, w.men[me].y) - Offset(x, y)).distance;
            if (d < 1) {
              _shake = math.max(_shake, 1 - d);
              buzz = math.max(buzz, d < radius ? 2 : 1);
            }
          }
        case 3:
          final victim = a.toInt(), killer = b.toInt();
          // The pieces of the kit fly apart.
          for (var i = 0; i < 14; i++) {
            _bit(x, y, _any(0.8), _any(0.7) - 0.4, 0.8 + _fx.nextDouble() * 0.4, i < 3 ? 0.022 : 0.011, i < 7 ? playerColors[victim % playerColors.length] : const Color(0xFF3A3D44), gravity: 2.1);
          }
          if (victim == me) buzz = 2;
          if (killer == me && victim != me) {
            _news = 'Got one';
            _newsT = 1.4;
            buzz = math.max(buzz, 1);
          }
        case 4:
          for (var i = 0; i < 12; i++) {
            _bit(x + _any(0.05), y, _any(0.12), -0.15 - _fx.nextDouble() * 0.25, 0.5, 0.008, const Color(0xFFFFF2A8));
          }
          if (b.toInt() ~/ 100 == me) {
            _news = switch (a.toInt()) { 0 => 'Health', 1 => 'Armour', 2 => 'Speed boost', 3 => 'Double damage', _ => guns[(b.toInt() % 100).clamp(0, guns.length - 1)].name };
            _newsT = 1.4;
            buzz = math.max(buzz, 1);
          }
        case 5:
          _beams.add((Offset(x, y), Offset(a.toDouble(), b.toDouble()), 0.22));
        case 6:
          final p = b.toInt();
          _news = switch (a.toInt()) { 1 => p == me ? 'You have their flag' : 'Flag taken', 2 => 'Flag captured', 3 => p == me ? 'Next gun' : '', 4 => 'Flag returned', _ => 'The hill moved' };
          _newsT = _news.isEmpty ? 0 : 2;
        case 7:
          _swipe[b.toInt()] = 1;
      }
    }
    // Smoke from jets and rockets, fire from the flamer.
    for (final m in w.men) {
      if (m.jet && m.dead <= 0 && !m.out) {
        final back = math.cos(m.aim) >= 0 ? -1 : 1;
        _bit(m.x + back * 0.034 + _any(0.006), m.y + 0.04, _any(0.05), 0.35 + _any(0.1), 0.28, 0.011, _fx.nextBool() ? const Color(0xAAFF9F0A) : const Color(0x66CFCFD4), grow: true);
      }
    }
    for (final b in w.bullets) {
      if (b[7] == 1) _bit(b[0], b[1], _any(0.03), _any(0.03), 0.35, 0.012, const Color(0x77B8B8C0), grow: true);
    }
    for (var i = _bits.length - 1; i >= 0; i--) {
      final s = _bits[i];
      s.life -= dt;
      if (s.life <= 0) {
        _bits.removeAt(i);
        continue;
      }
      s.vy += s.gravity * dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
    }
    for (final m in [_recoil, _swipe]) {
      for (final k in m.keys.toList()) {
        m[k] = m[k]! - dt * 7;
        if (m[k]! <= 0) m.remove(k);
      }
    }
    for (var i = _beams.length - 1; i >= 0; i--) {
      final left = _beams[i].$3 - dt;
      left <= 0 ? _beams.removeAt(i) : _beams[i] = (_beams[i].$1, _beams[i].$2, left);
    }
    _shake = math.max(0, _shake - dt * 2.6);
    _flash = math.max(0, _flash - dt * 2.5);
    _newsT = math.max(0, _newsT - dt);
    // Not a constant rattle.
    _lastBuzz++;
    if (buzz > 0 && (_lastBuzz > 8 || buzz > 1)) {
      _lastBuzz = 0;
      return buzz;
    }
    return 0;
  }

  @override
  String status(int me, String Function(int) name) {
    final left = math.max(0, w.options.minutes * 60 - w.clock).toInt();
    final time = '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}';
    final mine = me >= 0 && me < w.total ? w.teamOf(me) : 0;
    final score = switch (w.mode) {
      1 || 2 || 3 => 'Us ${w.teamScore[mine].floor()}  :  ${w.teamScore[1 - mine].floor()} Them',
      4 => me >= 0 && me < w.total ? 'Gun ${math.min(w.men[me].level + 1, gunLadder.length)} of ${gunLadder.length}' : 'Gun game',
      5 => 'Lives ${me >= 0 && me < w.total ? w.men[me].lives : 0}   Left ${w.men.where((m) => !m.out).length}',
      _ => () {
          final top = [for (var p = 0; p < w.total; p++) p]..sort((a, b) => w.men[b].kills.compareTo(w.men[a].kills));
          final shown = {...top.take(2), if (me >= 0 && me < w.total) me};
          return [for (final p in shown) '${name(p)} ${w.men[p].kills}'].join('   ');
        }(),
    };
    return '$score   ·   $time';
  }

  // ── Drawing ─────────────────────────────────────────────────────────────

  Color _colorOf(int p, int me) {
    if (!w.teams) return playerColors[p % playerColors.length];
    return w.teamOf(p) == 0 ? const Color(0xFF2F8CFF) : const Color(0xFFFF4B3E);
  }

  /// Who the camera follows: me, or a friend once I'm out.
  Soldier _follow(int me) {
    if (me >= 0 && me < w.total && !w.men[me].out) return w.men[me];
    for (var p = 0; p < w.total; p++) {
      if (w.alive(p)) return w.men[p];
    }
    return w.men.first;
  }

  @override
  void paint(Canvas canvas, Size screen, int me) {
    final map = w.map;
    final s = screen.width / view;
    final m = _follow(me);
    final viewH = screen.height / s;
    final cx = map.w <= view ? (map.w - view) / 2 : (m.x - view / 2).clamp(0.0, map.w - view);
    final cy = map.h <= viewH ? (map.h - viewH) / 2 : (m.y - viewH * 0.52).clamp(0.0, map.h - viewH);
    final shake = Offset(_any(1), _any(1)) * _shake * s * 0.02;
    Offset at(double x, double y) => Offset((x - cx) * s, (y - cy) * s) + shake;

    _sky(canvas, screen, map, s, cx, cy);

    for (final g in map.ground) {
      final r = Rect.fromPoints(at(g.left, g.top), at(g.right, g.bottom));
      if (!r.overlaps(Offset.zero & screen)) continue;
      canvas.drawRRect(RRect.fromRectAndRadius(r.shift(Offset(0, s * 0.012)), Radius.circular(s * 0.025)), Paint()..color = Colors.black38);
      canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(s * 0.025)), Paint()..color = map.rock);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(r.left, r.top, r.width, s * 0.022), Radius.circular(s * 0.01)), Paint()..color = map.turf);
      final stone = Paint()..color = Colors.black26;
      for (var x = r.left + s * 0.05; x < r.right - s * 0.03; x += s * 0.11) {
        canvas.drawCircle(Offset(x, r.top + math.min(r.height * 0.65, s * 0.048)), s * 0.009, stone);
      }
    }

    // The hill, and the flags' homes.
    if (w.mode == 3) {
      final here = <int>{for (var p = 0; p < w.total; p++) if (w.alive(p) && (Offset(w.men[p].x, w.men[p].y) - map.hills[w.zone]).distance < 0.3) w.teamOf(p)};
      final mine = me >= 0 && me < w.total ? w.teamOf(me) : 0;
      final color = here.length == 1 ? (here.first == mine ? const Color(0xFF30D158) : const Color(0xFFFF453A)) : (here.isEmpty ? Colors.white : const Color(0xFFFFD60A));
      final c = at(map.hills[w.zone].dx, map.hills[w.zone].dy);
      final pulse = 1 + math.sin(w.clock * 4) * 0.03;
      canvas.drawCircle(c, s * 0.3 * pulse, Paint()..color = color.withValues(alpha: 0.13));
      canvas.drawCircle(c, s * 0.3 * pulse, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = color.withValues(alpha: 0.8));
    }
    for (var f = 0; f < w.flags.length; f++) {
      final color = f == 0 ? const Color(0xFF2F8CFF) : const Color(0xFFFF4B3E);
      final home = at(map.bases[f].dx, map.bases[f].dy);
      canvas.drawOval(Rect.fromCenter(center: home + Offset(0, s * 0.05), width: s * 0.13, height: s * 0.03), Paint()..color = color.withValues(alpha: 0.55));
      final pos = at(w.flags[f][0], w.flags[f][1]) + Offset(0, w.flags[f][2] >= 0 ? -s * 0.05 : 0);
      canvas.drawLine(pos + Offset(0, s * 0.05), pos - Offset(0, s * 0.09), Paint()
        ..color = Colors.white
        ..strokeWidth = s * 0.008);
      final wave = math.sin(w.clock * 7 + f) * s * 0.012;
      canvas.drawPath(
          Path()
            ..moveTo(pos.dx, pos.dy - s * 0.09)
            ..quadraticBezierTo(pos.dx + s * 0.04, pos.dy - s * 0.09 + wave, pos.dx + s * 0.085, pos.dy - s * 0.075 + wave)
            ..lineTo(pos.dx, pos.dy - s * 0.035)
            ..close(),
          Paint()..color = color);
    }

    for (var i = 0; i < w.items.length; i++) {
      final it = w.items[i];
      if (it.back > 0) continue;
      final c = at(it.at.dx, it.at.dy + math.sin(w.clock * 3 + i) * 0.01);
      _item(canvas, c, s, it.kind, it.weapon);
    }

    for (var p = 0; p < w.total; p++) {
      final man = w.men[p];
      if (man.dead > 0 || man.out) continue;
      _soldier(canvas, at(man.x, man.y), s, p, man, me);
    }

    for (final b in w.bullets) {
      final end = at(b[0], b[1]);
      final kind = b[7].toInt();
      if (kind == 2) {
        canvas.drawCircle(end, s * (0.014 + _fx.nextDouble() * 0.014), Paint()..color = (_fx.nextBool() ? const Color(0xFFFF9F0A) : const Color(0xFFFF453A)).withValues(alpha: 0.75));
      } else if (kind == 1) {
        final a = math.atan2(b[3], b[2]);
        canvas.save();
        canvas.translate(end.dx, end.dy);
        canvas.rotate(a);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: s * 0.05, height: s * 0.022), Radius.circular(s * 0.011)), Paint()..color = const Color(0xFFE5484D));
        canvas.drawCircle(Offset(-s * 0.033, 0), s * 0.012, Paint()..color = const Color(0xFFFFD60A));
        canvas.restore();
      } else {
        final tail = end - Offset(b[2], b[3]) * s * 0.016;
        canvas.drawLine(tail, end, Paint()
          ..color = const Color(0x66FFE28A)
          ..strokeWidth = s * 0.012
          ..strokeCap = StrokeCap.round);
        canvas.drawLine(Offset.lerp(tail, end, 0.6)!, end, Paint()
          ..color = const Color(0xFFFFF6CF)
          ..strokeWidth = s * 0.008
          ..strokeCap = StrokeCap.round);
      }
    }
    for (final g in w.grenades) {
      final c = at(g[0], g[1]);
      canvas.drawCircle(c, s * 0.018, Paint()..color = const Color(0xFF2F4520));
      if ((w.clock * 8).floor().isEven) canvas.drawCircle(c, s * 0.007, Paint()..color = const Color(0xFFFF453A));
    }
    for (final (from, to, left) in _beams) {
      final k = left / 0.22;
      canvas.drawLine(at(from.dx, from.dy), at(to.dx, to.dy), Paint()
        ..color = const Color(0xFF64D2FF).withValues(alpha: 0.45 * k)
        ..strokeWidth = s * 0.05 * k
        ..strokeCap = StrokeCap.round);
      canvas.drawLine(at(from.dx, from.dy), at(to.dx, to.dy), Paint()
        ..color = Colors.white.withValues(alpha: k)
        ..strokeWidth = s * 0.01);
    }
    for (final b in _bits) {
      final k = (b.life / b.max).clamp(0.0, 1.0);
      final c = at(b.x, b.y);
      if (b.text.isNotEmpty) {
        drawText(canvas, b.text, c, b.size * s, color: b.color.withValues(alpha: math.min(1, k * 2)), weight: FontWeight.w900);
      } else {
        final r = b.size * s * (b.grow ? 1.6 - k : 0.4 + k * 0.6);
        canvas.drawCircle(c, r, Paint()..color = b.color.withValues(alpha: b.color.a * math.min(1, k * 1.6)));
      }
    }

    _hud(canvas, screen, me, at, s);
  }

  void _sky(Canvas canvas, Size screen, JetMap map, double s, double cx, double cy) {
    canvas.drawRect(Offset.zero & screen, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [map.skyTop, map.skyLow]).createShader(Offset.zero & screen));
    canvas.drawCircle(Offset(screen.width * 0.78 - cx * s * 0.05, screen.height * 0.18 - cy * s * 0.05), s * 0.11, Paint()..color = Colors.white.withValues(alpha: 0.14));
    // Two ridges that drift slower than the ground.
    for (final (depth, height, alpha) in const [(0.2, 0.75, 0.45), (0.42, 0.45, 0.85)]) {
      final path = Path()..moveTo(0, screen.height);
      for (var x = 0.0; x <= screen.width + 24; x += 24) {
        final u = x / s + cx * depth;
        path.lineTo(x, screen.height - (height + 0.14 * math.sin(u * 3.1 + depth * 9) + 0.08 * math.sin(u * 7.7)) * s + (map.h - cy - screen.height / s) * s * depth);
      }
      canvas.drawPath(path..lineTo(screen.width, screen.height), Paint()..color = map.far.withValues(alpha: alpha));
    }
  }

  void _item(Canvas canvas, Offset c, double s, int kind, int weapon) {
    final tone = const [Color(0xFF30D158), Color(0xFF64D2FF), Color(0xFFFFD60A), Color(0xFFBF5AF2), Color(0xFFFF9F0A)][kind.clamp(0, 4)];
    canvas.drawCircle(c, s * 0.052, Paint()..color = tone.withValues(alpha: 0.28));
    canvas.drawCircle(c, s * 0.052, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = tone);
    final white = Paint()..color = Colors.white;
    final u = s * 0.022;
    switch (kind) {
      case 0:
        canvas.drawRect(Rect.fromCenter(center: c, width: u * 0.7, height: u * 2), white);
        canvas.drawRect(Rect.fromCenter(center: c, width: u * 2, height: u * 0.7), white);
      case 1:
        canvas.drawPath(Path()..addPolygon([c + Offset(-u, -u), c + Offset(u, -u), c + Offset(u * 0.8, u * 0.4), c + Offset(0, u * 1.2), c + Offset(-u * 0.8, u * 0.4)], true), white);
      case 2:
        for (final dx in [-u * 0.55, u * 0.55]) {
          canvas.drawPath(Path()..addPolygon([c + Offset(dx - u * 0.5, -u * 0.8), c + Offset(dx + u * 0.5, 0), c + Offset(dx - u * 0.5, u * 0.8)], true), white);
        }
      case 3:
        drawText(canvas, '2x', c, u * 2, weight: FontWeight.w900);
      default:
        canvas.save();
        canvas.translate(c.dx - s * 0.035, c.dy);
        _gun(canvas, weapon, s * 0.05 * 0.72, Colors.white);
        canvas.restore();
    }
  }

  /// A gun pointing right from the grip, [u] being about half a soldier.
  void _gun(Canvas canvas, int gun, double u, Color dark) {
    final body = Paint()..color = dark;
    void box(double x, double y, double w, double h, [Paint? p]) => canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x * u, y * u, w * u, h * u), Radius.circular(u * 0.06)), p ?? body);
    Paint tint(int c) => Paint()..color = Color(c);
    switch (gun) {
      case 0:
        box(0.1, -0.14, 0.75, 0.24);
        box(0.2, 0.05, 0.22, 0.32);
      case 1:
        box(0, -0.16, 1.4, 0.26);
        box(1.4, -0.1, 0.45, 0.1);
        box(0.55, 0.08, 0.2, 0.42);
        box(-0.35, -0.1, 0.4, 0.3);
      case 2:
        box(0.05, -0.18, 0.95, 0.32);
        box(1.0, -0.08, 0.25, 0.1);
        box(0.4, 0.12, 0.18, 0.55);
      case 3:
        box(0, -0.14, 1.7, 0.16);
        box(0, 0.05, 1.5, 0.14);
        box(0.8, 0.06, 0.45, 0.2, tint(0xFF9A6A3A));
        box(-0.45, -0.08, 0.5, 0.3, tint(0xFF9A6A3A));
      case 4:
        box(0, -0.12, 1.6, 0.22);
        box(1.6, -0.07, 0.8, 0.09);
        box(0.45, -0.36, 0.7, 0.16);
        box(-0.4, -0.08, 0.45, 0.3);
      case 5:
        box(0, -0.3, 0.85, 0.6);
        for (var i = 0; i < 3; i++) {
          box(0.85, -0.25 + i * 0.2, 1.05, 0.09);
        }
        box(1.7, -0.3, 0.1, 0.6);
      case 6:
        box(-0.3, -0.3, 1.9, 0.48, tint(0xFF4E6B3A));
        box(1.6, -0.36, 0.16, 0.6);
        box(0.5, 0.18, 0.2, 0.35);
      case 7:
        box(0, -0.2, 1.1, 0.34);
        box(0.55, -0.26, 0.55, 0.52, tint(0xFF6C6F76));
        box(1.1, -0.2, 0.35, 0.3);
      case 8:
        box(0, -0.2, 1.3, 0.34);
        for (var i = 0; i < 3; i++) {
          box(0.5 + i * 0.35, -0.26, 0.12, 0.46, tint(0xFF64D2FF));
        }
        box(1.3, -0.09, 0.55, 0.12);
      default:
        box(0, -0.14, 1.2, 0.24);
        box(0.2, 0.1, 0.55, 0.4, tint(0xFFE5484D));
        box(1.2, -0.2, 0.3, 0.36, tint(0xFFFF9F0A));
    }
  }

  void _soldier(Canvas canvas, Offset o, double s, int p, Soldier man, int me) {
    final u = JetWorld.size * s;
    final right = math.cos(man.aim) >= 0;
    final face = right ? 1.0 : -1.0;
    final color = _colorOf(p, me);
    final running = man.ground && man.vx.abs() > 0.08;
    final phase = man.x * 62; // the legs go round with the ground covered
    final bob = running ? math.sin(phase * 2).abs() * u * 0.08 : (man.ground ? math.sin(w.clock * 2.4 + p) * u * 0.03 : 0.0);

    canvas.save();
    canvas.translate(o.dx, o.dy - bob);
    canvas.rotate((man.vx * 0.22).clamp(-0.22, 0.22));

    // The pack on the back, with its flame.
    final pack = Offset(-face * u * 0.72, -u * 0.08);
    if (man.jet) {
      final flick = 0.6 + _fx.nextDouble() * 0.6;
      for (final (wide, long, c) in const [(0.3, 1.25, 0xCCFF7A2F), (0.16, 0.8, 0xFFFFE28A)]) {
        canvas.drawPath(
            Path()
              ..moveTo(pack.dx - u * wide, pack.dy + u * 0.55)
              ..quadraticBezierTo(pack.dx, pack.dy + u * (0.55 + long * flick * 1.4), pack.dx + u * wide, pack.dy + u * 0.55)
              ..close(),
            Paint()..color = Color(c));
      }
    }
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: pack, width: u * 0.62, height: u * 1.15), Radius.circular(u * 0.22)), Paint()..color = const Color(0xFF767C87));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: pack - Offset(0, u * 0.3), width: u * 0.45, height: u * 0.16), Radius.circular(u * 0.08)), Paint()..color = color);

    // Legs with knees and boots.
    final leg = Paint()
      ..color = const Color(0xFF2C2F38)
      ..strokeWidth = u * 0.3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final side in [-1.0, 1.0]) {
      final hip = Offset(side * u * 0.2, u * 0.35);
      Offset foot, knee;
      if (running) {
        final a = phase + (side > 0 ? math.pi : 0);
        foot = Offset(side * u * 0.12 + math.sin(a) * u * 0.42, u * 0.98 - math.max(0.0, math.cos(a)) * u * 0.28);
        knee = Offset.lerp(hip, foot, 0.5)! + Offset(face * u * 0.14, 0);
      } else if (!man.ground) {
        foot = Offset(side * u * 0.2 - face * u * 0.12, u * 0.85);
        knee = Offset(side * u * 0.2 + face * u * 0.12, u * 0.62);
      } else {
        foot = Offset(side * u * 0.26, u * 0.98);
        knee = Offset(side * u * 0.25, u * 0.66);
      }
      canvas.drawPath(
          Path()
            ..moveTo(hip.dx, hip.dy)
            ..lineTo(knee.dx, knee.dy)
            ..lineTo(foot.dx, foot.dy),
          leg);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(foot.dx - u * 0.14 + face * u * 0.07, foot.dy - u * 0.08, u * 0.32, u * 0.18), Radius.circular(u * 0.07)), Paint()..color = const Color(0xFF15161A));
    }

    // Body, belt, head, helmet and visor.
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, u * 0.02), width: u * 1.1, height: u * 0.92), Radius.circular(u * 0.3)), Paint()..color = color);
    canvas.drawRect(Rect.fromCenter(center: Offset(0, u * 0.34), width: u * 1.08, height: u * 0.14), Paint()..color = const Color(0xFF2C2F38));
    if (man.armor > 0) canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, -u * 0.06), width: u * 0.78, height: u * 0.5), Radius.circular(u * 0.14)), Paint()..color = const Color(0xFF9FE4FF).withValues(alpha: 0.75));
    final head = Offset(face * u * 0.05, -u * 0.74);
    canvas.drawCircle(head, u * 0.5, Paint()..color = const Color(0xFFE8B68C));
    canvas.drawArc(Rect.fromCircle(center: head - Offset(0, u * 0.03), radius: u * 0.56), math.pi * 0.94, math.pi * 1.12, true, Paint()..color = Color.lerp(color, Colors.black, 0.4)!);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: head + Offset(face * u * 0.2, u * 0.02), width: u * 0.55, height: u * 0.22), Radius.circular(u * 0.1)), Paint()..color = const Color(0xFF17202B));
    canvas.drawCircle(head + Offset(face * u * 0.34, -u * 0.02), u * 0.05, Paint()..color = const Color(0xFF9FE4FF));

    // The gun and the arm holding it, kicked back when fired.
    canvas.save();
    canvas.translate(0, -u * 0.05);
    canvas.rotate(man.aim);
    if (!right) canvas.scale(1, -1);
    canvas.translate(u * 0.18 - (_recoil[p] ?? 0) * u * 0.3, u * 0.05);
    _gun(canvas, man.gun, u, const Color(0xFF15161A));
    canvas.drawCircle(Offset(u * 0.4, u * 0.1), u * 0.19, Paint()..color = const Color(0xFFE8B68C));
    canvas.restore();

    final swipe = _swipe[p];
    if (swipe != null) {
      canvas.drawArc(Rect.fromCircle(center: Offset.zero, radius: u * 1.9), man.aim - 1.1, 2.2 * (1 - swipe), false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.3
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: swipe));
    }
    canvas.restore();

    if (man.safe > 0) {
      canvas.drawCircle(o, u * 1.5, Paint()..color = const Color(0x3364D2FF));
    }
    if (man.speedT > 0 && running) {
      for (var i = 1; i <= 3; i++) {
        canvas.drawLine(o - Offset(man.vx.sign * u * (0.9 + i * 0.3), u * 0.4 - i * u * 0.35), o - Offset(man.vx.sign * u * (1.5 + i * 0.3), u * 0.4 - i * u * 0.35), Paint()
          ..color = const Color(0x99FFD60A)
          ..strokeWidth = 2);
      }
    }
    if (man.powerT > 0) {
      canvas.drawCircle(o, u * (1.35 + math.sin(w.clock * 10) * 0.08), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xCCBF5AF2));
    }

    final bar = Rect.fromLTWH(o.dx - u, o.dy - u * 1.9, u * 2, u * 0.2);
    canvas.drawRRect(RRect.fromRectAndRadius(bar, Radius.circular(u * 0.1)), Paint()..color = Colors.black54);
    final friend = me >= 0 && me < w.total && !w.enemies(me, p);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(bar.left, bar.top, bar.width * (man.hp / 100).clamp(0.0, 1.0), bar.height), Radius.circular(u * 0.1)), Paint()..color = friend || p == me ? const Color(0xFF30D158) : const Color(0xFFFF453A));
    if (man.armor > 0) canvas.drawRect(Rect.fromLTWH(bar.left, bar.top - u * 0.14, bar.width * (man.armor / 75).clamp(0.0, 1.0), u * 0.09), Paint()..color = const Color(0xFF64D2FF));
    if (p == me) {
      canvas.drawPath(Path()..addPolygon([Offset(o.dx - u * 0.3, o.dy - u * 2.45), Offset(o.dx + u * 0.3, o.dy - u * 2.45), Offset(o.dx, o.dy - u * 2.1)], true), Paint()..color = Colors.white);
    }
  }

  void _hud(Canvas canvas, Size screen, int me, Offset Function(double, double) at, double s) {
    final mine = me >= 0 && me < w.total ? w.men[me] : null;
    void bar(double y, double value, Color color) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(10, y, 110, 8), const Radius.circular(4)), Paint()..color = Colors.black54);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(10, y, 110 * value.clamp(0.0, 1.0), 8), const Radius.circular(4)), Paint()..color = color);
    }

    void left(String text, Offset where, double size, Color color) {
      final p = TextPainter(text: TextSpan(text: text, style: TextStyle(fontSize: size, color: color, fontWeight: FontWeight.w800, shadows: const [Shadow(blurRadius: 3)])), textDirection: TextDirection.ltr)..layout(maxWidth: screen.width - 20);
      p.paint(canvas, where);
    }

    if (mine != null) {
      bar(10, mine.hp / 100, const Color(0xFF30D158));
      if (mine.armor > 0) bar(21, mine.armor / 75, const Color(0xFF64D2FF));
      bar(mine.armor > 0 ? 32 : 21, mine.fuel, const Color(0xFFFF9F0A));
      final y = mine.armor > 0 ? 44.0 : 33.0;
      left('${guns[mine.gun].name}${mine.usingMain && mine.ammo >= 0 ? '  ${mine.ammo}' : ''}', Offset(10, y), 13, Colors.white);
      left('Grenades ${mine.bombs}', Offset(10, y + 17), 11, Colors.white70);
    }

    // The whole field, small, in the corner.
    final map = w.map;
    final mw = 96.0, mh = mw * map.h / map.w;
    final mini = Rect.fromLTWH(screen.width - mw - 8, 8, mw, mh);
    canvas.drawRRect(RRect.fromRectAndRadius(mini.inflate(3), const Radius.circular(6)), Paint()..color = Colors.black45);
    for (final g in map.ground) {
      canvas.drawRect(Rect.fromLTWH(mini.left + g.left / map.w * mw, mini.top + g.top / map.h * mh, g.width / map.w * mw, math.max(1.0, g.height / map.h * mh)), Paint()..color = Colors.white30);
    }
    Offset dot(double x, double y) => Offset(mini.left + x / map.w * mw, mini.top + y / map.h * mh);
    for (var f = 0; f < w.flags.length; f++) {
      canvas.drawRect(Rect.fromCenter(center: dot(w.flags[f][0], w.flags[f][1]), width: 5, height: 5), Paint()..color = f == 0 ? const Color(0xFF2F8CFF) : const Color(0xFFFF4B3E));
    }
    if (w.mode == 3) canvas.drawCircle(dot(map.hills[w.zone].dx, map.hills[w.zone].dy), 4, Paint()..color = const Color(0xFFFFD60A));
    for (var p = 0; p < w.total; p++) {
      if (w.alive(p)) canvas.drawCircle(dot(w.men[p].x, w.men[p].y), p == me ? 3 : 2.3, Paint()..color = p == me ? Colors.white : _colorOf(p, me));
    }
    left(map.name, Offset(mini.left, mini.bottom + 4), 10, Colors.white54);

    // Who got whom.
    var y = mini.bottom + 18;
    String who(int p) => p == me ? 'You' : (p >= w.humans ? botName(p) : 'P${p + 1}');
    for (final f in w.feed.reversed) {
      final killer = f[0].toInt(), victim = f[1].toInt(), gun = f[2].toInt();
      final text = killer == victim ? '${who(victim)} blew up' : '${who(killer)}  ${gun < 0 || gun >= guns.length ? 'Blast' : guns[gun].name}  ${who(victim)}';
      final p = TextPainter(text: TextSpan(text: text, style: TextStyle(fontSize: 10.5, color: killer == me ? const Color(0xFFFFD60A) : Colors.white, fontWeight: FontWeight.w700, shadows: const [Shadow(blurRadius: 3)])), textDirection: TextDirection.ltr)..layout();
      p.paint(canvas, Offset(screen.width - p.width - 8, y));
      y += 15;
    }

    // Arrows towards those off the screen.
    for (var p = 0; p < w.total; p++) {
      if (p == me || !w.alive(p)) continue;
      final o = at(w.men[p].x, w.men[p].y);
      if ((Offset.zero & screen).contains(o)) continue;
      final edge = Offset(o.dx.clamp(16.0, screen.width - 16), o.dy.clamp(16.0, screen.height - 16));
      final a = math.atan2(o.dy - edge.dy, o.dx - edge.dx);
      canvas.save();
      canvas.translate(edge.dx, edge.dy);
      canvas.rotate(a);
      canvas.drawPath(Path()..addPolygon(const [Offset(9, 0), Offset(-6, -7), Offset(-6, 7)], true), Paint()..color = _colorOf(p, me));
      canvas.restore();
    }

    if (_flash > 0 || (mine != null && w.alive(me) && mine.hp < 30)) {
      final strength = math.max(_flash * 0.5, mine != null && mine.hp < 30 ? 0.25 + math.sin(w.clock * 6) * 0.08 : 0.0);
      canvas.drawRect(Offset.zero & screen, Paint()..shader = RadialGradient(colors: [Colors.transparent, const Color(0xFFFF2D20).withValues(alpha: strength)], stops: const [0.55, 1]).createShader(Offset.zero & screen));
    }
    if (_newsT > 0) drawText(canvas, _news, Offset(screen.width / 2, screen.height * 0.2), 18, color: Colors.white.withValues(alpha: math.min(1, _newsT * 2)), weight: FontWeight.w900);
    if (mine != null && mine.out) {
      drawText(canvas, 'You are out', Offset(screen.width / 2, screen.height * 0.12), 18, color: Colors.white);
    } else if (mine != null && mine.dead > 0) {
      canvas.drawRect(Offset.zero & screen, Paint()..color = Colors.black38);
      drawText(canvas, 'Back in ${mine.dead.ceil()}', screen.center(Offset.zero), 30);
    }
  }
}
