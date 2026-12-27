// The rules of the jetpack shooter: soldiers, guns, modes. No drawing here.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'core.dart';
import 'jetpack_maps.dart';

const jetModes = ['Free for all', 'Team battle', 'Capture the flag', 'King of the hill', 'Gun game', 'Last one standing'];
const jetModeHelp = [
  'First to 15 kills',
  'Two teams, first to 25 kills',
  'Bring their flag home 3 times',
  'Hold the zone for 60 seconds',
  'Each kill gives the next gun',
  'Three lives each, no coming back',
];
const jetMinutes = [3, 5, 10, 15];
const jetLevels = ['Easy', 'Medium', 'Hard', 'Super hard'];
/// How much of a bot's damage lands on a person at each level.
const jetBotBite = [0.45, 0.7, 1.0, 1.0];
const jetMax = 6;

/// The choices made before a match.
class JetOptions {
  final int mode, map, minutes, bots, level;
  /// Team modes: false mixes people and bots, true is people against bots.
  final bool versusBots;
  const JetOptions({this.mode = 0, this.map = -1, this.minutes = 5, this.bots = 0, this.level = 1, this.versusBots = false});

  factory JetOptions.from(Map<String, dynamic> o) {
    int pick(String k, int d, int lo, int hi) => clampI(asInt(o[k], d), lo, hi);
    final min = asInt(o['mn'], 5);
    return JetOptions(
      mode: pick('md', 0, 0, jetModes.length - 1),
      map: pick('mp', -1, -1, jetMaps.length - 1),
      minutes: jetMinutes.contains(min) ? min : 5,
      bots: pick('bt', 0, 0, jetMax - 1),
      level: pick('lv', 1, 0, 3),
      versusBots: o['sd'] == 1,
    );
  }

  Map<String, int> toMap() => {'md': mode, 'mp': map, 'mn': minutes, 'bt': bots, 'lv': level, 'sd': versusBots ? 1 : 0};

  JetOptions copy({int? mode, int? map, int? minutes, int? bots, int? level, bool? versusBots}) =>
      JetOptions(mode: mode ?? this.mode, map: map ?? this.map, minutes: minutes ?? this.minutes, bots: bots ?? this.bots, level: level ?? this.level, versusBots: versusBots ?? this.versusBots);
}

class Gun {
  final String name;
  final double rate, speed, damage, spread, life;
  final int pellets, ammo, kind; // kind: 0 bullet, 1 rocket, 2 flame, 3 beam, 4 lobbed
  const Gun(this.name, this.rate, this.speed, this.damage, this.spread, this.pellets, this.ammo, {this.kind = 0, this.life = 1.4});
}

const guns = [
  Gun('Pistol', 3.2, 2.4, 14, 0.02, 1, -1),
  Gun('Rifle', 7, 2.8, 11, 0.035, 1, 90),
  Gun('SMG', 11, 2.4, 7, 0.09, 1, 150, life: 0.7),
  Gun('Shotgun', 1.3, 2.3, 10, 0.22, 7, 20, life: 0.34),
  Gun('Sniper', 0.85, 5.2, 80, 0, 1, 10),
  Gun('Minigun', 15, 2.8, 7, 0.11, 1, 220),
  Gun('Rocket', 0.9, 1.8, 75, 0, 1, 8, kind: 1, life: 2.5),
  Gun('Launcher', 1.3, 1.6, 75, 0.02, 1, 10, kind: 4, life: 1.3),
  Gun('Railgun', 0.8, 0, 60, 0, 1, 8, kind: 3),
  Gun('Flamer', 18, 1.15, 4, 0.17, 1, 180, kind: 2, life: 0.36),
];

/// Gun game works up this list; a kill with the last one wins.
const gunLadder = [1, 2, 3, 5, 4, 9, 7, 6, 8, 0];

class Soldier {
  double x = 0, y = 0, vx = 0, vy = 0, aim = 0, hp = 100, armor = 0, fuel = 1, dead = 0, speedT = 0, powerT = 0, safe = 0;
  int main = -1, ammo = 0, bombs = 3, kills = 0, deaths = 0, lives = 3, level = 0;
  bool usingMain = false, jet = false, ground = false, out = false;
  double cool = 0, bombCool = 0, swapCool = 0, meleeCool = 0;
  double mx = 0, my = 0, ax = 0, ay = 0;
  bool bomb = false, swap = false;
  int get gun => usingMain && main >= 0 ? main : 0;
}

class Item {
  final Offset at;
  int kind; // 0 health, 1 armour, 2 speed, 3 double damage, 4 gun
  int weapon;
  double back = 0;
  Item(this.at, this.kind, this.weapon);
}

/// Something that just happened, for sparks, sounds and the buzz of the phone.
/// Types: 0 shot, 1 hit, 2 blast, 3 death, 4 pickup, 5 beam, 6 news, 7 swipe.
typedef Ev = List<num>;

class JetWorld {
  static const size = 0.045;
  final int humans, seed;
  final JetOptions options;
  late final int total;
  late final int mapIndex;
  late final JetMap map;
  final men = <Soldier>[];
  final bullets = <List<double>>[]; // x, y, vx, vy, owner, life, damage, kind, gun
  final grenades = <List<double>>[]; // x, y, vx, vy, owner, fuse, damage, radius
  final items = <Item>[];
  final events = <Ev>[]; // id, type, x, y, a, b, when
  final feed = <List<num>>[]; // killer, victim, gun, when
  final teamScore = [0.0, 0.0];
  /// Each flag: where it is, who carries it (-1 nobody), how long it has lain.
  final flags = <List<double>>[];
  int zone = 0;
  double clock = 0;
  List<int>? winners;
  int _event = 0;
  late final Rng rng;
  /// A different level for some bots (tests set this to race levels).
  final levels = <int, int>{};
  int levelOf(int p) => levels[p] ?? options.level;

  JetWorld(this.humans, this.seed, this.options) {
    total = math.min(jetMax, humans + options.bots);
    rng = Rng(seed + 99);
    mapIndex = options.map >= 0 ? options.map : Rng(seed).next(jetMaps.length);
    map = jetMaps[mapIndex];
    for (var p = 0; p < total; p++) {
      men.add(Soldier());
    }
    for (var p = 0; p < total; p++) {
      _spawn(p, first: true);
    }
    for (var i = 0; i < map.items.length; i++) {
      final kind = const [4, 0, 4, 1, 4, 2, 4, 0, 4, 3, 4, 1][i % 12];
      items.add(Item(map.items[i], mode == 4 && kind == 4 ? 0 : kind, 1 + Rng(seed + i * 17).next(guns.length - 1)));
    }
    if (mode == 2) {
      for (final b in map.bases) {
        flags.add([b.dx, b.dy, -1, 0]);
      }
    }
  }

  int get mode => options.mode;
  bool get teams => mode == 1 || mode == 2 || mode == 3;
  int teamOf(int p) => !teams ? p : (options.versusBots && humans < total ? (p < humans ? 0 : 1) : p % 2);
  bool enemies(int a, int b) => a != b && (!teams || teamOf(a) != teamOf(b));
  bool alive(int p) => !men[p].out && men[p].dead <= 0;

  bool solid(double x, double y) => x < 0 || x > map.w || y > map.h || y < 0 || map.ground.any((g) => g.contains(Offset(x, y)));
  bool fits(double x, double y) => !solid(x - size * 0.5, y - size) && !solid(x + size * 0.5, y - size) && !solid(x - size * 0.5, y + size) && !solid(x + size * 0.5, y + size) && !solid(x, y);

  bool sees(Offset a, Offset b) {
    final d = (b - a).distance;
    for (var s = 0.04; s < d; s += 0.04) {
      final p = a + (b - a) * (s / d);
      if (solid(p.dx, p.dy)) return false;
    }
    return true;
  }

  void event(int type, double x, double y, [num a = 0, num b = 0]) {
    events.add([++_event, type, x, y, a, b, clock]);
    if (events.length > 48) events.removeAt(0);
  }

  void _spawn(int p, {bool first = false}) {
    final m = men[p];
    // Teams start on their own side; others as far from trouble as can be.
    final choices = [for (var i = 0; i < map.spawns.length; i++) if (!teams || i % 2 == teamOf(p)) map.spawns[i]];
    var best = choices[first ? (teams ? p ~/ 2 : p) % choices.length : 0];
    if (!first) {
      var far = -1.0;
      for (final s in choices) {
        var near = 99.0;
        for (var o = 0; o < total; o++) {
          if (o != p && enemies(o, p) && alive(o)) near = math.min(near, (Offset(men[o].x, men[o].y) - s).distance);
        }
        final score = near + rng.unit() * 0.3;
        if (score > far) {
          far = score;
          best = s;
        }
      }
    }
    m
      ..x = best.dx
      ..y = best.dy
      ..vx = 0
      ..vy = 0
      ..hp = 100
      ..armor = 0
      ..fuel = 1
      ..bombs = 3
      ..speedT = 0
      ..powerT = 0
      ..safe = 1.5
      ..dead = 0
      ..aim = best.dx < map.w / 2 ? 0 : math.pi;
    if (mode == 4) {
      _ladder(m);
    } else {
      m
        ..main = -1
        ..ammo = 0
        ..usingMain = false;
    }
  }

  void _ladder(Soldier m) {
    final g = gunLadder[math.min(m.level, gunLadder.length - 1)];
    m
      ..main = g
      ..ammo = -1
      ..usingMain = true;
  }

  void hurt(int p, double damage, int by, int gun) {
    final m = men[p];
    if (!alive(p) || winners != null || m.safe > 0) return;
    if (by != p && men[by].powerT > 0) damage *= 1.6;
    // Gentler bots hit people more softly.
    if (by >= humans && p < humans) damage *= jetBotBite[levelOf(by)];
    if (m.armor > 0) {
      final soak = math.min(m.armor, damage * 0.6);
      m.armor -= soak;
      damage -= soak;
    }
    m.hp -= damage;
    event(1, m.x, m.y, damage.round(), p);
    if (m.hp > 0) return;
    m
      ..hp = 0
      ..dead = 3
      ..deaths += 1;
    event(3, m.x, m.y, p, by);
    feed.add([by, p, gun, clock]);
    if (feed.length > 4) feed.removeAt(0);
    for (var f = 0; f < flags.length; f++) {
      if (flags[f][2] == p) {
        flags[f]
          ..[0] = m.x
          ..[1] = m.y
          ..[2] = -1
          ..[3] = 0;
      }
    }
    if (by != p && enemies(by, p)) {
      final k = men[by];
      k.kills++;
      if (mode == 1) teamScore[teamOf(by)] += 1;
      if (mode == 4 && gun == gunLadder[math.min(k.level, gunLadder.length - 1)]) {
        k.level++;
        if (k.level >= gunLadder.length) {
          winners = [by];
        } else {
          _ladder(k);
          event(6, k.x, k.y, 3, by);
        }
      }
    } else if (by == p) {
      m.kills = math.max(0, m.kills - 1);
    }
    if (mode == 5) {
      m.lives--;
      if (m.lives <= 0) m.out = true;
    }
  }

  void explode(double x, double y, int by, double damage, double radius, int gun) {
    event(2, x, y, radius, by);
    for (var p = 0; p < total; p++) {
      if (!alive(p) || (p != by && !enemies(by, p))) continue;
      final m = men[p];
      final d = (Offset(m.x, m.y) - Offset(x, y)).distance;
      if (d >= radius) continue;
      final push = (1 - d / radius);
      if (d > 0.001) {
        m.vx += (m.x - x) / d * push * 1.1;
        m.vy += (m.y - y) / d * push * 1.1;
      }
      hurt(p, (damage * push + 15) * (p == by ? 0.5 : 1), by, gun);
    }
  }

  /// One soldier's movement, from what the left stick is doing.
  void move(Soldier m, double dt) {
    final top = m.speedT > 0 ? 0.92 : 0.64;
    m.vx += (m.mx * top - m.vx) * math.min(1, dt * 9);
    m.jet = m.my < -0.35 && m.fuel > 0;
    if (m.jet) {
      m.vy -= 4.6 * dt;
      m.fuel = math.max(0, m.fuel - dt * 0.4);
    } else {
      m.fuel = math.min(1, m.fuel + dt * (m.ground ? 0.85 : 0.28));
    }
    m.vy = (m.vy + (m.my > 0.6 && !m.ground ? 3.4 : 2.1) * dt).clamp(-0.9, 1.7);
    final nx = m.x + m.vx * dt;
    if (fits(nx, m.y)) m.x = nx;
    final ny = m.y + m.vy * dt;
    m.ground = false;
    if (fits(m.x, ny)) {
      m.y = ny;
    } else {
      m.ground = m.vy > 0;
      m.vy = 0;
    }
  }

  void _fire(int p) {
    final m = men[p];
    final g = guns[m.gun];
    m
      ..cool = 1 / g.rate
      ..safe = 0;
    final mx = m.x + math.cos(m.aim) * size * 1.7, my = m.y + math.sin(m.aim) * size * 1.7;
    event(0, mx, my, (m.aim * 1000).round() / 1000, p * 100 + m.gun);
    if (g.kind == 3) {
      // A beam: instant, through everyone, stopped by walls.
      var x = m.x, y = m.y;
      final dx = math.cos(m.aim) * 0.02, dy = math.sin(m.aim) * 0.02;
      final hit = <int>{};
      for (var i = 0; i < 200; i++) {
        x += dx;
        y += dy;
        if (solid(x, y)) break;
        for (var o = 0; o < total; o++) {
          if (enemies(p, o) && alive(o) && (x - men[o].x).abs() < size * 0.8 && (y - men[o].y).abs() < size * 1.2 && hit.add(o)) hurt(o, g.damage, p, m.gun);
        }
      }
      event(5, mx, my, (x * 1000).round() / 1000, (y * 1000).round() / 1000);
    } else if (g.kind == 4) {
      grenades.add([mx, my, math.cos(m.aim) * g.speed + m.vx * 0.5, math.sin(m.aim) * g.speed - 0.15, p.toDouble(), g.life, g.damage, 0.3]);
    } else {
      for (var k = 0; k < g.pellets; k++) {
        final a = m.aim + (rng.unit() - 0.5) * g.spread * 2;
        final speed = g.speed * (g.pellets > 1 || g.kind == 2 ? 0.85 + rng.unit() * 0.3 : 1);
        bullets.add([mx, my, math.cos(a) * speed, math.sin(a) * speed, p.toDouble(), g.life, g.damage, g.kind.toDouble(), m.gun.toDouble()]);
      }
      if (bullets.length > 90) bullets.removeRange(0, bullets.length - 90);
    }
    if (m.usingMain && m.ammo > 0 && --m.ammo == 0) {
      m
        ..main = -1
        ..usingMain = false;
    }
  }

  /// Whether picking [it] up would do [p] any good.
  bool wants(int p, Item it) {
    final m = men[p];
    return switch (it.kind) {
      0 => m.hp < 100 || m.bombs < 3,
      1 => m.armor < 50,
      4 => mode != 4 && (m.main != it.weapon || m.ammo < guns[it.weapon].ammo),
      _ => true,
    };
  }

  void step(double dt) {
    if (winners != null) return;
    clock += dt;
    for (var p = 0; p < total; p++) {
      final m = men[p];
      if (m.out) continue;
      if (m.dead > 0) {
        m.dead -= dt;
        if (m.dead <= 0) _spawn(p);
        continue;
      }
      move(m, dt);
      m.cool -= dt;
      m.bombCool -= dt;
      m.swapCool -= dt;
      m.meleeCool -= dt;
      m.speedT = math.max(0, m.speedT - dt);
      m.powerT = math.max(0, m.powerT - dt);
      m.safe = math.max(0, m.safe - dt);
      final push = math.sqrt(m.ax * m.ax + m.ay * m.ay);
      if (push > 0.3) {
        m.aim = math.atan2(m.ay, m.ax);
      } else if (m.mx.abs() > 0.2) {
        m.aim = m.mx > 0 ? 0 : math.pi;
      }
      if (m.swap && m.swapCool <= 0 && m.main >= 0 && mode != 4) {
        m.swapCool = 0.45;
        m.usingMain = !m.usingMain;
        m.cool = 0.15;
      }
      // Right up against someone, a swipe.
      if (m.meleeCool <= 0) {
        for (var o = 0; o < total; o++) {
          if (enemies(p, o) && alive(o) && men[o].safe <= 0 && (Offset(men[o].x, men[o].y) - Offset(m.x, m.y)).distance < size * 2) {
            m.meleeCool = 0.8;
            event(7, m.x, m.y, m.aim, p);
            hurt(o, 45, p, mode == 4 ? -1 : 0);
            break;
          }
        }
      }
      if (push > 0.6 && m.cool <= 0) _fire(p);
      if (m.bomb && m.bombs > 0 && m.bombCool <= 0) {
        m.bombCool = 0.9;
        m.bombs--;
        m.safe = 0;
        grenades.add([m.x, m.y - size, math.cos(m.aim) * 1.4 + m.vx * 0.6, math.sin(m.aim) * 1.4 - 0.35, p.toDouble(), 1.5, 105, 0.34]);
      }
      for (final it in items) {
        if (it.back > 0 || (it.at - Offset(m.x, m.y)).distance > size * 2.2 || !wants(p, it)) continue;
        switch (it.kind) {
          case 0:
            m.hp = math.min(100, m.hp + 50);
            m.bombs = 3;
          case 1:
            m.armor = 75;
          case 2:
            m.speedT = 9;
          case 3:
            m.powerT = 9;
          default:
            m
              ..main = it.weapon
              ..ammo = guns[it.weapon].ammo
              ..usingMain = true;
        }
        event(4, it.at.dx, it.at.dy, it.kind, p * 100 + it.weapon);
        it.back = it.kind == 3 ? 22 : (it.kind == 4 ? 11 : 9);
      }
    }

    for (final it in items) {
      if (it.back > 0) {
        it.back -= dt;
        // A gun comes back as a different one.
        if (it.back <= 0 && it.kind == 4) it.weapon = 1 + rng.next(guns.length - 1);
      }
    }

    for (var i = bullets.length - 1; i >= 0; i--) {
      final b = bullets[i];
      b[5] -= dt;
      final kind = b[7].toInt(), by = b[4].toInt();
      var gone = b[5] <= 0;
      // Small steps, so a fast bullet can't pass through anything.
      for (var k = 0; k < 5 && !gone; k++) {
        b[0] += b[2] * dt / 5;
        b[1] += b[3] * dt / 5;
        if (solid(b[0], b[1])) {
          gone = true;
          break;
        }
        for (var p = 0; p < total; p++) {
          if (!enemies(by, p) || !alive(p)) continue;
          if ((b[0] - men[p].x).abs() < size * 0.8 && (b[1] - men[p].y).abs() < size * 1.2) {
            if (kind != 1) hurt(p, b[6], by, b[8].toInt());
            gone = true;
            break;
          }
        }
      }
      if (gone && i < bullets.length) {
        bullets.removeAt(i);
        if (kind == 1) explode(b[0] - b[2] * dt / 5, b[1] - b[3] * dt / 5, by, b[6], 0.34, b[8].toInt());
      }
    }

    for (var i = grenades.length - 1; i >= 0; i--) {
      final g = grenades[i];
      g[5] -= dt;
      g[3] += 2.1 * dt;
      if (solid(g[0] + g[2] * dt, g[1])) g[2] = -g[2] * 0.55;
      if (solid(g[0], g[1] + g[3] * dt)) {
        g[3] = -g[3] * 0.45;
        g[2] *= 0.8;
      }
      if (!solid(g[0] + g[2] * dt, g[1])) g[0] += g[2] * dt;
      if (!solid(g[0], g[1] + g[3] * dt)) g[1] += g[3] * dt;
      var touched = false;
      for (var p = 0; p < total; p++) {
        if (enemies(g[4].toInt(), p) && alive(p) && (Offset(men[p].x, men[p].y) - Offset(g[0], g[1])).distance < size) touched = true;
      }
      if (g[5] <= 0 || touched) {
        grenades.removeAt(i);
        explode(g[0], g[1], g[4].toInt(), g[6], g[7], g[7] > 0.31 ? -1 : 7);
      }
    }

    events.removeWhere((e) => clock - e[6] > 0.5);
    feed.removeWhere((f) => clock - f[3] > 4);
    _modeStep(dt);
    _finishCheck();
  }

  void _modeStep(double dt) {
    if (mode == 2) {
      for (var f = 0; f < 2; f++) {
        final flag = flags[f], home = map.bases[f];
        final carrier = flag[2].toInt();
        final atHome = carrier < 0 && (Offset(flag[0], flag[1]) - home).distance < 0.02;
        if (carrier >= 0) {
          final m = men[carrier];
          flag[0] = m.x;
          flag[1] = m.y;
          final mine = teamOf(carrier), own = flags[mine];
          if (own[2] < 0 && (Offset(own[0], own[1]) - map.bases[mine]).distance < 0.02 && (Offset(m.x, m.y) - map.bases[mine]).distance < 0.14) {
            teamScore[mine] += 1;
            event(6, m.x, m.y, 2, carrier);
            flag
              ..[0] = home.dx
              ..[1] = home.dy
              ..[2] = -1;
          }
          continue;
        }
        if (!atHome) {
          flag[3] += dt;
          if (flag[3] > 12) {
            flag[0] = home.dx;
            flag[1] = home.dy;
          }
        }
        for (var p = 0; p < total; p++) {
          if (!alive(p) || (Offset(men[p].x, men[p].y) - Offset(flag[0], flag[1])).distance > size * 2.4) continue;
          if (teamOf(p) != f) {
            flag[2] = p.toDouble();
            event(6, flag[0], flag[1], 1, p);
            break;
          } else if (!atHome) {
            flag
              ..[0] = home.dx
              ..[1] = home.dy
              ..[3] = 0;
            event(6, home.dx, home.dy, 4, p);
          }
        }
      }
    }
    if (mode == 3) {
      final next = (clock ~/ 40) % map.hills.length;
      if (next != zone) {
        zone = next;
        event(6, map.hills[zone].dx, map.hills[zone].dy, 5, 0);
      }
      final here = <int>{for (var p = 0; p < total; p++) if (alive(p) && (Offset(men[p].x, men[p].y) - map.hills[zone]).distance < 0.3) teamOf(p)};
      if (here.length == 1) teamScore[here.first] += dt;
    }
  }

  int teamKills(int t) => [for (var p = 0; p < total; p++) if (teamOf(p) == t) men[p].kills].fold(0, (a, b) => a + b);
  List<int> _team(int t) => [for (var p = 0; p < total; p++) if (teamOf(p) == t) p];

  void _finishCheck() {
    if (winners != null) return;
    final timeUp = clock >= options.minutes * 60;
    switch (mode) {
      case 0:
        if (men.any((m) => m.kills >= 15) || timeUp) {
          final best = men.map((m) => m.kills).reduce(math.max);
          winners = best == 0 ? [] : [for (var p = 0; p < total; p++) if (men[p].kills == best) p];
        }
      case 1 || 2 || 3:
        final goal = mode == 1 ? 25 : (mode == 2 ? 3 : 60);
        if (teamScore[0] >= goal || teamScore[1] >= goal || timeUp) {
          winners = teamScore[0] == teamScore[1] ? [] : _team(teamScore[0] > teamScore[1] ? 0 : 1);
        }
      case 4:
        if (timeUp) {
          final best = men.map((m) => m.level).reduce(math.max);
          winners = best == 0 ? [] : [for (var p = 0; p < total; p++) if (men[p].level == best) p];
        }
      default:
        final left = [for (var p = 0; p < total; p++) if (!men[p].out) p];
        if (left.length <= 1 && total > 1) {
          winners = left;
        } else if (timeUp) {
          final best = left.map((p) => men[p].lives * 1000 + men[p].kills).reduce(math.max);
          winners = [for (final p in left) if (men[p].lives * 1000 + men[p].kills == best) p];
        }
    }
  }
}
