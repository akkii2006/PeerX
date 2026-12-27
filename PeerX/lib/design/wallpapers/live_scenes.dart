import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Live scenes, all drawn in code (no image files), driven by one clock.
CustomPainter livePainter(String id, ValueListenable<double> clock, Color accent) {
  switch (id) {
    case 'aquarium':  return AquariumPainter(clock);
    case 'jellyfish': return JellyfishPainter(clock);
    case 'galaxy':    return GalaxyPainter(clock);
    case 'aurora':    return AuroraPainter(clock);
    case 'rain':      return RainPainter(clock);
    case 'fireflies': return FirefliesPainter(clock);
    case 'snow':      return SnowPainter(clock);
    case 'matrix':    return MatrixPainter(clock);
    case 'sunset':    return SunsetPainter(clock);
    case 'lava':      return LavaPainter(clock);
    case 'bokeh':     return BokehPainter(clock, accent);
    default:          return extraPainter(id, clock) ?? AquariumPainter(clock);
  }
}

abstract class _Scene extends CustomPainter {
  final ValueListenable<double> clock;
  _Scene(this.clock) : super(repaint: clock);
  double get t => clock.value;

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;

  static double wrap(double v, double max) => ((v % max) + max) % max;

  void sky(Canvas c, Size s, List<Color> colors, [List<double>? stops]) {
    c.drawRect(
      Offset.zero & s,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
          stops: stops,
        ).createShader(Offset.zero & s),
    );
  }
}

// ── Aquarium ────────────────────────────────────────────────────────────────

class _Fish {
  final double y, speed, size, phase, offset;
  final int dir;
  final Color body, fin;
  _Fish(this.y, this.speed, this.size, this.phase, this.offset, this.dir, this.body, this.fin);
}

class AquariumPainter extends _Scene {
  AquariumPainter(super.clock) {
    final r = math.Random(7);
    const bodies = [
      Color(0xFFFF8A3D), Color(0xFFFFC93C), Color(0xFF4FC3F7), Color(0xFFFF5C8A),
      Color(0xFF7BE0AD), Color(0xFFB388FF), Color(0xFFFFE066),
    ];
    for (var i = 0; i < 11; i++) {
      final b = bodies[r.nextInt(bodies.length)];
      fish.add(_Fish(
        0.12 + r.nextDouble() * 0.66,
        18 + r.nextDouble() * 42,
        9 + r.nextDouble() * 15,
        r.nextDouble() * 6.28,
        r.nextDouble() * 1000,
        r.nextBool() ? 1 : -1,
        b,
        Color.lerp(b, Colors.white, 0.35)!,
      ));
    }
    for (var i = 0; i < 26; i++) {
      bubbles.add([r.nextDouble(), r.nextDouble(), 14 + r.nextDouble() * 30, 1.5 + r.nextDouble() * 3.5, r.nextDouble() * 6.28]);
    }
    for (var i = 0; i < 9; i++) {
      weeds.add([(i + 0.3 + r.nextDouble() * 0.4) / 9, 70 + r.nextDouble() * 110, r.nextDouble() * 6.28]);
    }
  }
  final fish = <_Fish>[];
  final bubbles = <List<double>>[];
  final weeds = <List<double>>[];

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF0A5C80), Color(0xFF07445F), Color(0xFF042A3E)], const [0, 0.5, 1]);

    // Light rays from the surface
    for (var i = 0; i < 6; i++) {
      final x0 = s.width * (i + 0.5) / 6 + math.sin(t * 0.25 + i) * 30;
      final w = 36 + 22 * math.sin(t * 0.3 + i * 1.7);
      final path = Path()
        ..moveTo(x0 - w, 0)
        ..lineTo(x0 + w, 0)
        ..lineTo(x0 + w * 3.2 + math.sin(t * 0.2 + i) * 40, s.height * 0.9)
        ..lineTo(x0 - w * 1.2, s.height * 0.9)
        ..close();
      c.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white.withOpacity(0.11), Colors.white.withOpacity(0)],
          ).createShader(Offset.zero & s),
      );
    }

    // Sand and seaweed
    final sandY = s.height - 46;
    c.drawRect(
      Rect.fromLTWH(0, sandY, s.width, 46),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF9B8556), Color(0xFF6D5C3A)],
        ).createShader(Rect.fromLTWH(0, sandY, s.width, 46)),
    );
    for (final w in weeds) {
      final x = w[0] * s.width, h = w[1];
      final p = Path()..moveTo(x, sandY + 6);
      const seg = 6;
      for (var i = 1; i <= seg; i++) {
        final f = i / seg;
        p.lineTo(x + math.sin(t * 1.1 + w[2] + f * 2.6) * 14 * f, sandY + 6 - h * f);
      }
      c.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF2FA36B).withOpacity(0.85),
      );
    }

    // Fish
    for (final f in fish) {
      final span = s.width + f.size * 10;
      final x = _Scene.wrap(f.offset + t * f.speed * f.dir, span) - f.size * 5;
      final y = f.y * (s.height - 120) + math.sin(t * 1.2 + f.phase) * 14;
      _drawFish(c, Offset(x, y), f);
    }

    // Bubbles
    for (final b in bubbles) {
      final y = s.height - _Scene.wrap(b[1] * s.height + t * b[2], s.height + 40) + 20;
      final x = b[0] * s.width + math.sin(t * 1.4 + b[4]) * 10;
      c.drawCircle(
        Offset(x, y),
        b[3],
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white.withOpacity(0.45),
      );
      c.drawCircle(Offset(x - b[3] * 0.3, y - b[3] * 0.3), b[3] * 0.25,
          Paint()..color = Colors.white.withOpacity(0.5));
    }
  }

  void _drawFish(Canvas c, Offset p, _Fish f) {
    c.save();
    c.translate(p.dx, p.dy);
    c.scale(f.dir.toDouble(), 1);
    final sz = f.size;
    final wag = math.sin(t * 7 + f.phase) * 0.35;

    // tail
    c.save();
    c.translate(-sz * 1.5, 0);
    c.rotate(wag);
    final tail = Path()
      ..moveTo(sz * 0.4, 0)
      ..lineTo(-sz * 0.9, -sz * 0.75)
      ..quadraticBezierTo(-sz * 0.5, 0, -sz * 0.9, sz * 0.75)
      ..close();
    c.drawPath(tail, Paint()..color = f.fin);
    c.restore();

    // top fin
    final fin = Path()
      ..moveTo(-sz * 0.6, -sz * 0.55)
      ..quadraticBezierTo(0, -sz * 1.35, sz * 0.6, -sz * 0.55)
      ..close();
    c.drawPath(fin, Paint()..color = f.fin);

    // body
    final body = Rect.fromCenter(center: Offset.zero, width: sz * 3.2, height: sz * 1.5);
    c.drawOval(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(f.body, Colors.white, 0.25)!, f.body, Color.lerp(f.body, Colors.black, 0.25)!],
        ).createShader(body),
    );
    // stripe
    c.drawOval(
      Rect.fromCenter(center: Offset(-sz * 0.2, 0), width: sz * 0.5, height: sz * 1.4),
      Paint()..color = Colors.white.withOpacity(0.22),
    );
    // eye
    c.drawCircle(Offset(sz * 0.9, -sz * 0.15), sz * 0.22, Paint()..color = Colors.white);
    c.drawCircle(Offset(sz * 0.97, -sz * 0.15), sz * 0.11, Paint()..color = Colors.black);
    c.restore();
  }
}

// ── Jellyfish ───────────────────────────────────────────────────────────────

class JellyfishPainter extends _Scene {
  JellyfishPainter(super.clock) {
    final r = math.Random(21);
    const cols = [Color(0xFFFF7BD1), Color(0xFF7BE0FF), Color(0xFFB794FF), Color(0xFF7BFFC8)];
    for (var i = 0; i < 7; i++) {
      jellies.add([
        r.nextDouble(), r.nextDouble(), 26 + r.nextDouble() * 34,
        r.nextDouble() * 6.28, 8 + r.nextDouble() * 14, i.toDouble(),
      ]);
      colors.add(cols[i % cols.length]);
    }
  }
  final jellies = <List<double>>[];
  final colors = <Color>[];

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF050B2A), Color(0xFF0B1B4D), Color(0xFF14083A)]);
    for (var i = 0; i < jellies.length; i++) {
      final j = jellies[i];
      final size = j[2];
      final x = j[0] * s.width + math.sin(t * 0.4 + j[3]) * 30;
      final y = s.height - _Scene.wrap(j[1] * (s.height + 200) + t * j[4], s.height + 200) + 60;
      final pulse = 1 + math.sin(t * 2 + j[3]) * 0.1;
      final col = colors[i];

      // glow
      c.drawCircle(
        Offset(x, y),
        size * 2.2,
        Paint()
          ..shader = RadialGradient(colors: [col.withOpacity(0.28), col.withOpacity(0)])
              .createShader(Rect.fromCircle(center: Offset(x, y), radius: size * 2.2)),
      );
      // tentacles
      final tp = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = col.withOpacity(0.55);
      for (var k = -3; k <= 3; k++) {
        final p = Path()..moveTo(x + k * size * 0.26, y + size * 0.1);
        for (var q = 1; q <= 6; q++) {
          p.lineTo(
            x + k * size * 0.26 + math.sin(t * 2 + q * 0.8 + k + j[3]) * 6,
            y + size * 0.1 + q * size * 0.32,
          );
        }
        c.drawPath(p, tp);
      }
      // bell
      final bell = Path()
        ..moveTo(x - size * pulse, y + size * 0.1)
        ..quadraticBezierTo(x - size * pulse, y - size * 1.05, x, y - size * 1.05)
        ..quadraticBezierTo(x + size * pulse, y - size * 1.05, x + size * pulse, y + size * 0.1)
        ..quadraticBezierTo(x, y + size * 0.3, x - size * pulse, y + size * 0.1)
        ..close();
      c.drawPath(
        bell,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0, -0.4),
            colors: [Colors.white.withOpacity(0.55), col.withOpacity(0.55), col.withOpacity(0.2)],
          ).createShader(Rect.fromCircle(center: Offset(x, y - size * 0.4), radius: size * 1.2)),
      );
    }
  }
}

// ── Galaxy ──────────────────────────────────────────────────────────────────

class GalaxyPainter extends _Scene {
  GalaxyPainter(super.clock) {
    final r = math.Random(3);
    for (var i = 0; i < 140; i++) {
      stars.add([r.nextDouble(), r.nextDouble(), 0.4 + r.nextDouble() * 1.6, r.nextDouble() * 6.28, 0.2 + r.nextDouble() * 1.5]);
    }
  }
  final stars = <List<double>>[];

  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF03030C));
    void nebula(Offset o, double r, Color col) {
      c.drawCircle(
        o,
        r,
        Paint()
          ..shader = RadialGradient(colors: [col.withOpacity(0.32), col.withOpacity(0)])
              .createShader(Rect.fromCircle(center: o, radius: r)),
      );
    }
    nebula(Offset(s.width * (0.25 + 0.04 * math.sin(t * 0.07)), s.height * 0.25), s.width * 0.9, const Color(0xFF5B21B6));
    nebula(Offset(s.width * 0.85, s.height * (0.6 + 0.03 * math.cos(t * 0.06))), s.width * 0.9, const Color(0xFF1D4ED8));
    nebula(Offset(s.width * 0.3, s.height * 0.92), s.width * 0.8, const Color(0xFFBE185D));

    for (final st in stars) {
      final x = _Scene.wrap(st[0] * s.width + t * st[4] * 3, s.width);
      final y = st[1] * s.height;
      final tw = 0.55 + 0.45 * math.sin(t * (1 + st[4]) + st[3]);
      c.drawCircle(Offset(x, y), st[2], Paint()..color = Colors.white.withOpacity(tw));
      if (st[2] > 1.5) {
        c.drawCircle(Offset(x, y), st[2] * 3, Paint()..color = Colors.white.withOpacity(0.08 * tw));
      }
    }

    // A shooting star every few seconds
    final cycle = _Scene.wrap(t, 7.0);
    if (cycle < 0.9) {
      final f = cycle / 0.9;
      final seed = (t / 7).floor();
      final sx = s.width * (0.2 + 0.6 * ((seed * 37) % 10) / 10);
      final sy = s.height * (0.05 + 0.3 * ((seed * 17) % 10) / 10);
      final head = Offset(sx + f * 220, sy + f * 120);
      final tail = Offset(head.dx - 90, head.dy - 49);
      c.drawLine(
        tail, head,
        Paint()
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(colors: [Colors.white.withOpacity(0), Colors.white.withOpacity(1 - f)])
              .createShader(Rect.fromPoints(tail, head)),
      );
    }
  }
}

// ── Aurora ──────────────────────────────────────────────────────────────────

class AuroraPainter extends _Scene {
  AuroraPainter(super.clock) {
    final r = math.Random(5);
    for (var i = 0; i < 70; i++) {
      stars.add([r.nextDouble(), r.nextDouble() * 0.7, 0.4 + r.nextDouble() * 1.1, r.nextDouble() * 6.28]);
    }
  }
  final stars = <List<double>>[];

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF020712), Color(0xFF06142B), Color(0xFF0A1F2E)]);
    for (final st in stars) {
      c.drawCircle(
        Offset(st[0] * s.width, st[1] * s.height),
        st[2],
        Paint()..color = Colors.white.withOpacity(0.35 + 0.35 * math.sin(t * 1.2 + st[3])),
      );
    }
    const ribbons = [
      [Color(0xFF22D3A0), Color(0xFF2563EB)],
      [Color(0xFF34D399), Color(0xFF9333EA)],
      [Color(0xFF2DD4BF), Color(0xFFEC4899)],
    ];
    for (var r = 0; r < ribbons.length; r++) {
      final base = s.height * (0.22 + r * 0.13);
      final top = <Offset>[];
      for (var x = 0.0; x <= s.width + 16; x += 16) {
        final y = base +
            math.sin(x * 0.011 + t * 0.35 + r * 2) * 34 +
            math.sin(x * 0.027 - t * 0.5 + r) * 16;
        top.add(Offset(x, y));
      }
      final path = Path()..moveTo(top.first.dx, top.first.dy);
      for (final p in top) {
        path.lineTo(p.dx, p.dy);
      }
      final h = 150 + 40 * math.sin(t * 0.3 + r);
      for (final p in top.reversed) {
        path.lineTo(p.dx, p.dy + h * (0.7 + 0.3 * math.sin(p.dx * 0.02 + t * 0.6)));
      }
      path.close();
      c.drawPath(
        path,
        Paint()
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22)
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [ribbons[r][0].withOpacity(0.55), ribbons[r][1].withOpacity(0.0)],
          ).createShader(Rect.fromLTWH(0, base - 60, s.width, h + 120)),
      );
    }
  }
}

// ── Rain ────────────────────────────────────────────────────────────────────

class RainPainter extends _Scene {
  RainPainter(super.clock) {
    final r = math.Random(11);
    for (var i = 0; i < 130; i++) {
      drops.add([r.nextDouble(), r.nextDouble(), 380 + r.nextDouble() * 420, 10 + r.nextDouble() * 18, 0.15 + r.nextDouble() * 0.3]);
    }
  }
  final drops = <List<double>>[];

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF0D1520), Color(0xFF16222F), Color(0xFF0A1118)]);
    final paint = Paint()
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    for (final d in drops) {
      final y = _Scene.wrap(d[1] * s.height + t * d[2], s.height + 40) - 20;
      final x = _Scene.wrap(d[0] * s.width - t * d[2] * 0.18, s.width + 40) - 20;
      paint.color = const Color(0xFFB8D4EA).withOpacity(d[4]);
      c.drawLine(Offset(x, y), Offset(x - d[3] * 0.18, y + d[3]), paint);
    }
    // Lightning now and then
    final cyc = _Scene.wrap(t, 11.0);
    if (cyc < 0.35) {
      final flash = (cyc < 0.1 ? cyc / 0.1 : (0.35 - cyc) / 0.25).clamp(0.0, 1.0);
      c.drawRect(Offset.zero & s, Paint()..color = Colors.white.withOpacity(0.16 * flash));
    }
  }
}

// ── Fireflies ───────────────────────────────────────────────────────────────

class FirefliesPainter extends _Scene {
  FirefliesPainter(super.clock) {
    final r = math.Random(17);
    for (var i = 0; i < 38; i++) {
      flies.add([r.nextDouble(), r.nextDouble(), r.nextDouble() * 6.28, 0.2 + r.nextDouble() * 0.5, 2 + r.nextDouble() * 3]);
    }
    for (var i = 0; i < 12; i++) {
      trees.add([i / 11, 90 + r.nextDouble() * 140, 40 + r.nextDouble() * 40]);
    }
  }
  final flies = <List<double>>[];
  final trees = <List<double>>[];

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF040D0A), Color(0xFF0A1A12), Color(0xFF0F2A1A)]);
    final ground = Paint()..color = const Color(0xFF040A07);
    for (final tr in trees) {
      final x = tr[0] * s.width, h = tr[1], w = tr[2];
      final p = Path()
        ..moveTo(x - w, s.height)
        ..lineTo(x, s.height - h)
        ..lineTo(x + w, s.height)
        ..close();
      c.drawPath(p, ground);
    }
    c.drawRect(Rect.fromLTWH(0, s.height - 24, s.width, 24), ground);

    for (final f in flies) {
      final x = f[0] * s.width + math.sin(t * f[3] + f[2]) * 60 + math.sin(t * 0.7 * f[3] + f[2] * 2) * 24;
      final y = f[1] * s.height + math.cos(t * f[3] * 0.8 + f[2]) * 50;
      final glow = (0.5 + 0.5 * math.sin(t * 1.6 + f[2] * 3)).clamp(0.0, 1.0);
      c.drawCircle(
        Offset(x, y),
        f[4] * 6,
        Paint()
          ..shader = RadialGradient(colors: [
            const Color(0xFFD9F99D).withOpacity(0.55 * glow),
            const Color(0xFFD9F99D).withOpacity(0),
          ]).createShader(Rect.fromCircle(center: Offset(x, y), radius: f[4] * 6)),
      );
      c.drawCircle(Offset(x, y), f[4] * 0.45, Paint()..color = Colors.white.withOpacity(0.5 + 0.5 * glow));
    }
  }
}

// ── Snow ────────────────────────────────────────────────────────────────────

class SnowPainter extends _Scene {
  SnowPainter(super.clock) {
    final r = math.Random(23);
    for (var i = 0; i < 100; i++) {
      flakes.add([r.nextDouble(), r.nextDouble(), 14 + r.nextDouble() * 40, 1 + r.nextDouble() * 2.6, r.nextDouble() * 6.28]);
    }
  }
  final flakes = <List<double>>[];

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF0B1630), Color(0xFF16284A), Color(0xFF223A63)]);
    for (final f in flakes) {
      final y = _Scene.wrap(f[1] * s.height + t * f[2], s.height + 20) - 10;
      final x = f[0] * s.width + math.sin(t * 0.8 + f[4]) * 18;
      c.drawCircle(Offset(x, y), f[3], Paint()..color = Colors.white.withOpacity(0.35 + f[3] * 0.18));
    }
    final hills = Path()
      ..moveTo(0, s.height)
      ..lineTo(0, s.height - 60)
      ..quadraticBezierTo(s.width * 0.25, s.height - 110, s.width * 0.5, s.height - 62)
      ..quadraticBezierTo(s.width * 0.78, s.height - 20, s.width, s.height - 80)
      ..lineTo(s.width, s.height)
      ..close();
    c.drawPath(hills, Paint()..color = const Color(0xFFE6EEF9).withOpacity(0.9));
  }
}

// ── Code rain ───────────────────────────────────────────────────────────────

class MatrixPainter extends _Scene {
  MatrixPainter(super.clock) {
    const chars = '0123456789ABCDEFGHJKLMNPQRSTUVWXYZ#\$%&*+=<>';
    for (final ch in chars.split('')) {
      glyphs.add(TextPainter(
        text: TextSpan(text: ch, style: const TextStyle(fontSize: 15, color: Color(0xFF33FF77), fontFamily: 'monospace')),
        textDirection: TextDirection.ltr,
      )..layout());
    }
  }
  final glyphs = <TextPainter>[];
  static const _cell = 17.0;
  static const _trail = 15;

  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF010603));
    final cols = (s.width / _cell).ceil();
    final rows = (s.height / _cell).ceil();
    for (var col = 0; col < cols; col++) {
      final speed = 6 + ((col * 37) % 9) * 1.6;
      final head = _Scene.wrap(t * speed + col * 13.0, rows + _trail + 8.0) - _trail;
      for (var k = 0; k < _trail; k++) {
        final row = head.floor() - k;
        if (row < 0 || row >= rows) continue;
        final g = glyphs[((row * 7 + col * 13 + (t * 3).floor() * (k == 0 ? 1 : 0)) % glyphs.length).abs()];
        final a = (1 - k / _trail);
        final opacity = k == 0 ? 1.0 : a * 0.7;
        c.saveLayer(
          Rect.fromLTWH(col * _cell, row * _cell, _cell, _cell + 2),
          Paint()..color = Colors.white.withOpacity(opacity),
        );
        g.paint(c, Offset(col * _cell + 2, row * _cell));
        c.restore();
      }
    }
  }
}

// ── Sunset waves ────────────────────────────────────────────────────────────

class SunsetPainter extends _Scene {
  SunsetPainter(super.clock);

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF2A1250), Color(0xFFB83B73), Color(0xFFF5864A), Color(0xFFFFC76B)], const [0, 0.38, 0.62, 0.72]);
    final horizon = s.height * 0.68;
    final sun = Offset(s.width * 0.5, horizon - 20 + math.sin(t * 0.15) * 4);
    c.drawCircle(
      sun, 130,
      Paint()
        ..shader = RadialGradient(colors: [const Color(0xFFFFE9A8).withOpacity(0.6), const Color(0xFFFFE9A8).withOpacity(0)])
            .createShader(Rect.fromCircle(center: sun, radius: 130)),
    );
    c.drawCircle(sun, 46, Paint()..color = const Color(0xFFFFF1C2));

    const layers = [
      [Color(0xFF8A2F6B), 0.0, 14.0, 0.9],
      [Color(0xFF5C2A7A), 40.0, 18.0, 1.15],
      [Color(0xFF3A2A7F), 90.0, 22.0, 1.4],
      [Color(0xFF1F2766), 150.0, 26.0, 1.7],
    ];
    for (var i = 0; i < layers.length; i++) {
      final l = layers[i];
      final y0 = horizon + (l[1] as double);
      final amp = l[2] as double;
      final sp = l[3] as double;
      final p = Path()..moveTo(0, s.height);
      p.lineTo(0, y0);
      for (var x = 0.0; x <= s.width + 10; x += 10) {
        p.lineTo(x, y0 + math.sin(x * 0.018 + t * sp + i) * amp * 0.45 + math.sin(x * 0.007 - t * sp * 0.6) * amp * 0.5);
      }
      p.lineTo(s.width, s.height);
      p.close();
      c.drawPath(p, Paint()..color = (l[0] as Color).withOpacity(0.94));
    }
  }
}

// ── Lava lamp ───────────────────────────────────────────────────────────────

class LavaPainter extends _Scene {
  LavaPainter(super.clock) {
    final r = math.Random(9);
    for (var i = 0; i < 8; i++) {
      blobs.add([r.nextDouble(), 40 + r.nextDouble() * 50, 0.07 + r.nextDouble() * 0.1, r.nextDouble() * 6.28]);
    }
  }
  final blobs = <List<double>>[];

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF2A0A3A), Color(0xFF5A1230), Color(0xFF7A1D0E)]);
    final cols = const [Color(0xFFFF6B3D), Color(0xFFFF3D81), Color(0xFFFFB347)];
    for (var i = 0; i < blobs.length; i++) {
      final b = blobs[i];
      final x = s.width * (0.15 + 0.7 * b[0]) + math.sin(t * 0.3 + b[3]) * 34;
      final y = s.height * (0.5 + 0.55 * math.sin(t * b[2] + b[3]));
      final r = b[1] * (1 + 0.12 * math.sin(t * 0.9 + b[3]));
      c.drawCircle(
        Offset(x, y), r,
        Paint()
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26)
          ..blendMode = BlendMode.plus
          ..color = cols[i % cols.length].withOpacity(0.55),
      );
    }
  }
}

// ── Bokeh ───────────────────────────────────────────────────────────────────

class BokehPainter extends _Scene {
  final Color accent;
  BokehPainter(super.clock, this.accent) {
    final r = math.Random(31);
    for (var i = 0; i < 26; i++) {
      orbs.add([r.nextDouble(), r.nextDouble(), 14 + r.nextDouble() * 46, r.nextDouble() * 6.28, 0.02 + r.nextDouble() * 0.05, r.nextDouble()]);
    }
  }
  final orbs = <List<double>>[];

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, [Color.lerp(accent, Colors.black, 0.9)!, Color.lerp(accent, Colors.black, 0.78)!]);
    for (final o in orbs) {
      final x = o[0] * s.width + math.sin(t * 0.25 + o[3]) * 34;
      final y = _Scene.wrap(o[1] * s.height - t * o[4] * s.height * 0.4, s.height + 80) - 40;
      final col = Color.lerp(accent, Colors.white, o[5] * 0.6)!;
      final a = 0.1 + 0.1 * math.sin(t * 0.8 + o[3]);
      c.drawCircle(Offset(x, y), o[2], Paint()..color = col.withOpacity(a));
      c.drawCircle(
        Offset(x, y), o[2],
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = col.withOpacity(a + 0.1),
      );
    }
  }
}

// ═══ More scenes, built from a few configurable painters ════════════════════

class _P {
  final List<Color> bg;
  final List<Color> colors;
  final int n;
  final double minS, maxS, minV, maxV, sway, dir, twinkle, angle;
  final String shape; // dot ring star leaf line heart
  final bool glow;
  const _P(this.bg, this.colors, this.n, this.shape,
      {this.minS = 2, this.maxS = 6, this.minV = 20, this.maxV = 60, this.sway = 20, this.dir = 1, this.twinkle = 0, this.angle = 0, this.glow = false});
}

const _particles = <String, _P>{
  'embers': _P([Color(0xFF1A0505), Color(0xFF3A0F06), Color(0xFF6B1D08)], [Color(0xFFFF6B1A), Color(0xFFFFB03A), Color(0xFFFF3D00)], 70, 'dot', minS: 1.5, maxS: 5, minV: 30, maxV: 90, sway: 26, dir: -1, twinkle: 1, glow: true),
  'leaves': _P([Color(0xFF2B1608), Color(0xFF5A2E10), Color(0xFF8A4A18)], [Color(0xFFE0701C), Color(0xFFC2410C), Color(0xFFEAB308), Color(0xFF92400E)], 34, 'leaf', minS: 9, maxS: 18, minV: 30, maxV: 70, sway: 50),
  'sakura': _P([Color(0xFFFFE9F0), Color(0xFFFFCFE0), Color(0xFFF7A8C4)], [Color(0xFFFFFFFF), Color(0xFFFFB7D0), Color(0xFFFF8FB3)], 40, 'leaf', minS: 7, maxS: 14, minV: 25, maxV: 55, sway: 60),
  'confetti': _P([Color(0xFF0E1230), Color(0xFF1A1F4A), Color(0xFF2B2C66)], [Color(0xFFFF375F), Color(0xFFFFD60A), Color(0xFF30D158), Color(0xFF3D7BFF), Color(0xFFBF5AF2)], 60, 'leaf', minS: 5, maxS: 10, minV: 50, maxV: 130, sway: 30),
  'sparks': _P([Color(0xFF05060A), Color(0xFF0B0F1F), Color(0xFF111A33)], [Color(0xFFFFE066), Color(0xFFFFFFFF), Color(0xFF7DD3FC)], 90, 'line', minS: 1, maxS: 2.4, minV: 220, maxV: 420, sway: 0, dir: -1, angle: 0.25),
  'dandelion': _P([Color(0xFF9AD0F5), Color(0xFFC7E6FA), Color(0xFFEAF6FF)], [Color(0xFFFFFFFF)], 28, 'ring', minS: 4, maxS: 9, minV: 8, maxV: 22, sway: 40, dir: -0.5),
  'lanterns': _P([Color(0xFF080A24), Color(0xFF15184A), Color(0xFF2A1B52)], [Color(0xFFFFB347), Color(0xFFFF8A3D), Color(0xFFFFD27A)], 22, 'dot', minS: 10, maxS: 22, minV: 10, maxV: 28, sway: 24, dir: -1, glow: true),
  'hearts': _P([Color(0xFF2A0716), Color(0xFF5A0F2E), Color(0xFF8A1A47)], [Color(0xFFFF5C8A), Color(0xFFFF8FB3), Color(0xFFFFFFFF)], 26, 'heart', minS: 8, maxS: 20, minV: 20, maxV: 55, sway: 30, dir: -1),
  'neonrain': _P([Color(0xFF05010F), Color(0xFF12052B), Color(0xFF1F0B45)], [Color(0xFFFF2E93), Color(0xFF00E5FF), Color(0xFFB026FF)], 80, 'line', minS: 1.2, maxS: 2.6, minV: 380, maxV: 700, sway: 0, dir: 1, angle: -0.12, glow: true),
  'meteors': _P([Color(0xFF02030A), Color(0xFF080D24), Color(0xFF111B3F)], [Color(0xFFFFFFFF), Color(0xFFBBD7FF)], 18, 'line', minS: 1.4, maxS: 2.4, minV: 500, maxV: 900, sway: 0, dir: 1, angle: -0.6),
  'dust': _P([Color(0xFF1A1206), Color(0xFF33230C), Color(0xFF4F3714)], [Color(0xFFFFD27A), Color(0xFFFFE9B0), Color(0xFFFFB347)], 80, 'dot', minS: 1, maxS: 3.4, minV: 4, maxV: 16, sway: 30, dir: -0.4, twinkle: 1, glow: true),
  'plankton': _P([Color(0xFF021A22), Color(0xFF043442), Color(0xFF06566B)], [Color(0xFF7DF9C8), Color(0xFF5EEAD4), Color(0xFFB8FFEA)], 70, 'dot', minS: 1.2, maxS: 4, minV: 5, maxV: 18, sway: 36, dir: -0.3, twinkle: 1, glow: true),
  'ash': _P([Color(0xFF1B1B1F), Color(0xFF2B2B31), Color(0xFF3C3C45)], [Color(0xFFBEBEC8), Color(0xFF8E8E99), Color(0xFFE2E2EA)], 60, 'dot', minS: 1, maxS: 3.4, minV: 14, maxV: 40, sway: 30, dir: 1),
  'pollen': _P([Color(0xFF14301A), Color(0xFF24552A), Color(0xFF3F8A3A)], [Color(0xFFFFF176), Color(0xFFFFEE58)], 60, 'dot', minS: 1.2, maxS: 3.5, minV: 5, maxV: 16, sway: 34, dir: -0.3, twinkle: 1, glow: true),
  'blizzard': _P([Color(0xFF9FB8CC), Color(0xFFC7D6E3), Color(0xFFEDF3F8)], [Color(0xFFFFFFFF)], 130, 'line', minS: 1, maxS: 2, minV: 300, maxV: 600, sway: 0, dir: 1, angle: -0.7),
  'petalsrose': _P([Color(0xFF2B0A14), Color(0xFF5A1530), Color(0xFF8A1F47)], [Color(0xFFFF5C7C), Color(0xFFFF8FA3), Color(0xFFC9184A)], 36, 'leaf', minS: 8, maxS: 15, minV: 25, maxV: 60, sway: 60),
  'goldrain': _P([Color(0xFF0C0A04), Color(0xFF1C1608), Color(0xFF2E230C)], [Color(0xFFFFD166), Color(0xFFFFE9A8)], 70, 'line', minS: 1.1, maxS: 2.2, minV: 360, maxV: 640, sway: 0, dir: 1, angle: -0.08, glow: true),
  'emeraldrain': _P([Color(0xFF021A10), Color(0xFF053B25), Color(0xFF0B6B43)], [Color(0xFF34D399), Color(0xFF6EE7B7)], 70, 'line', minS: 1.1, maxS: 2.2, minV: 360, maxV: 640, sway: 0, dir: 1, angle: -0.08),
  'bluesparks': _P([Color(0xFF020817), Color(0xFF071536), Color(0xFF0B2559)], [Color(0xFF38BDF8), Color(0xFFFFFFFF), Color(0xFF818CF8)], 90, 'line', minS: 1, maxS: 2.4, minV: 220, maxV: 420, sway: 0, dir: -1, angle: 0.25),
  'pinkstars': _P([Color(0xFF1A0524), Color(0xFF3B0B52), Color(0xFF6A1B8A)], [Color(0xFFFF9EE5), Color(0xFFFFFFFF), Color(0xFFD8B4FE)], 130, 'star', minS: 1, maxS: 3.2, minV: 0, maxV: 2, sway: 0, dir: 0, twinkle: 1.8),
  'cosmicdust': _P([Color(0xFF030416), Color(0xFF0B0E33), Color(0xFF1B1C55)], [Color(0xFFFF7AB8), Color(0xFF7AD7FF), Color(0xFFFFE27A), Color(0xFFB794FF)], 110, 'dot', minS: 0.8, maxS: 2.6, minV: 3, maxV: 14, sway: 28, dir: -0.2, twinkle: 1, glow: true),
  'fireflies2': _P([Color(0xFF020A08), Color(0xFF06241A), Color(0xFF0B3D2B)], [Color(0xFFB9FF66), Color(0xFFFFF59D)], 26, 'dot', minS: 2.2, maxS: 5, minV: 6, maxV: 18, sway: 50, dir: -0.15, twinkle: 1.4, glow: true),
  'balloons': _P([Color(0xFFBFE6FF), Color(0xFFDDF1FF), Color(0xFFF4FAFF)], [Color(0xFFFF5C7C), Color(0xFFFFC857), Color(0xFF5CC8FF), Color(0xFFB794FF), Color(0xFF6EE7B7)], 18, 'dot', minS: 16, maxS: 30, minV: 14, maxV: 34, sway: 26, dir: -1),
  'bigflakes': _P([Color(0xFF0B1A33), Color(0xFF16305C), Color(0xFF244B88)], [Color(0xFFFFFFFF), Color(0xFFD6E8FF)], 26, 'ring', minS: 6, maxS: 14, minV: 14, maxV: 36, sway: 40),
  'autumnrain': _P([Color(0xFF1C0F05), Color(0xFF3A1E0B), Color(0xFF5C3010)], [Color(0xFFE76F51), Color(0xFFF4A261), Color(0xFFE9C46A)], 46, 'leaf', minS: 7, maxS: 13, minV: 90, maxV: 170, sway: 30),
  'neonhearts': _P([Color(0xFF05010A), Color(0xFF14031F), Color(0xFF22042F)], [Color(0xFFFF2E93), Color(0xFFFF77C8), Color(0xFFB026FF)], 24, 'heart', minS: 8, maxS: 18, minV: 20, maxV: 50, sway: 30, dir: -1, glow: true),
  'comets': _P([Color(0xFF02030D), Color(0xFF0A1030), Color(0xFF14204F)], [Color(0xFFFFE9A8), Color(0xFFFFFFFF), Color(0xFFA8D8FF)], 12, 'line', minS: 2, maxS: 3.4, minV: 380, maxV: 700, sway: 0, dir: 1, angle: -0.45, glow: true),
  'glitter': _P([Color(0xFF2A0B3A), Color(0xFF52147A), Color(0xFF8B2FC9)], [Color(0xFFFFFFFF), Color(0xFFFFD6FF), Color(0xFFFFF59D)], 120, 'star', minS: 0.8, maxS: 2.6, minV: 0, maxV: 2, sway: 0, dir: 0, twinkle: 2.4),
  'stars': _P([Color(0xFF01030D), Color(0xFF060C26), Color(0xFF0E1A44)], [Color(0xFFFFFFFF), Color(0xFFCFE0FF), Color(0xFFFFF1C2)], 150, 'star', minS: 1, maxS: 3.2, minV: 0, maxV: 2, sway: 0, dir: 0, twinkle: 1.6),
};

class ParticlePainter extends _Scene {
  final _P cfg;
  ParticlePainter(super.clock, this.cfg) {
    final r = math.Random(cfg.n * 7 + cfg.colors.length);
    for (var i = 0; i < cfg.n; i++) {
      items.add([
        r.nextDouble(), r.nextDouble(),
        cfg.minS + r.nextDouble() * (cfg.maxS - cfg.minS),
        cfg.minV + r.nextDouble() * (cfg.maxV - cfg.minV),
        r.nextDouble() * 6.28,
        r.nextInt(cfg.colors.length).toDouble(),
      ]);
    }
  }
  final items = <List<double>>[];

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, cfg.bg);
    final paint = Paint();
    for (final it in items) {
      final size = it[2], phase = it[4];
      final col = cfg.colors[it[5].toInt()];
      var x = it[0] * s.width + math.sin(t * 0.8 + phase) * cfg.sway + cfg.angle * t * it[3] * 0.4;
      var y = it[1] * s.height;
      if (cfg.dir != 0) {
        y = _Scene.wrap(y + cfg.dir * t * it[3], s.height + 80) - 40;
      }
      x = _Scene.wrap(x, s.width + 80) - 40;
      var a = 1.0;
      if (cfg.twinkle > 0) a = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * cfg.twinkle * 2 + phase));
      paint.color = col.withOpacity(a.clamp(0.0, 1.0));
      switch (cfg.shape) {
        case 'ring':
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2;
          c.drawCircle(Offset(x, y), size, paint);
          for (var k = 0; k < 6; k++) {
            final ang = k * 1.047 + t * 0.4;
            c.drawLine(Offset(x, y), Offset(x + math.cos(ang) * size * 1.6, y + math.sin(ang) * size * 1.6), paint..strokeWidth = 0.8);
          }
          paint.style = PaintingStyle.fill;
        case 'star':
          paint.style = PaintingStyle.fill;
          c.drawCircle(Offset(x, y), size * 0.5, paint);
          if (size > 2) {
            paint
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.8;
            c.drawLine(Offset(x - size * 2.2, y), Offset(x + size * 2.2, y), paint);
            c.drawLine(Offset(x, y - size * 2.2), Offset(x, y + size * 2.2), paint);
            paint.style = PaintingStyle.fill;
          }
        case 'leaf':
          c.save();
          c.translate(x, y);
          c.rotate(t * (0.6 + phase * 0.1) + phase);
          paint.style = PaintingStyle.fill;
          c.drawOval(Rect.fromCenter(center: Offset.zero, width: size * 1.7, height: size * (0.5 + 0.5 * math.cos(t * 2 + phase).abs())), paint);
          c.restore();
        case 'line':
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = size
            ..strokeCap = StrokeCap.round;
          final len = it[3] * 0.09;
          final dx = math.sin(cfg.angle) * len, dy = math.cos(cfg.angle) * len * (cfg.dir >= 0 ? 1 : -1);
          if (cfg.glow) {
            c.drawLine(Offset(x, y), Offset(x - dx, y - dy), Paint()..color = col.withOpacity(0.25)..strokeWidth = size * 4..strokeCap = StrokeCap.round..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
          }
          c.drawLine(Offset(x, y), Offset(x - dx, y - dy), paint);
          paint.style = PaintingStyle.fill;
        case 'heart':
          paint.style = PaintingStyle.fill;
          final p = Path()
            ..moveTo(x, y + size * 0.35)
            ..cubicTo(x - size, y - size * 0.4, x - size * 0.2, y - size, x, y - size * 0.35)
            ..cubicTo(x + size * 0.2, y - size, x + size, y - size * 0.4, x, y + size * 0.35);
          c.drawPath(p, paint);
        default:
          paint.style = PaintingStyle.fill;
          if (cfg.glow) {
            c.drawCircle(Offset(x, y), size * 3.2, Paint()..color = col.withOpacity(0.22 * a)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
          }
          c.drawCircle(Offset(x, y), size, paint);
      }
    }
  }
}

class _F {
  final List<Color> bg;
  final List<Color> waves;
  final double amp, speed, base;
  const _F(this.bg, this.waves, {this.amp = 30, this.speed = 0.6, this.base = 0.55});
}

const _flows = <String, _F>{
  'oceanday': _F([Color(0xFF8FD3FF), Color(0xFF3FA9F5), Color(0xFF0B6FD1)], [Color(0xFF52B8F8), Color(0xFF2A93E8), Color(0xFF1471C9), Color(0xFF0B58A5)], amp: 26, speed: 0.9),
  'dunes': _F([Color(0xFFFFD9A0), Color(0xFFF2A65A), Color(0xFFD9733A)], [Color(0xFFE8964D), Color(0xFFD27F3F), Color(0xFFB8672F), Color(0xFF9A5224)], amp: 46, speed: 0.15, base: 0.45),
  'sunrise': _F([Color(0xFF3A2A7A), Color(0xFFFF6B8A), Color(0xFFFFC27A)], [Color(0xFFE5557A), Color(0xFFB8407F), Color(0xFF7B2F85), Color(0xFF4A2477)], amp: 24, speed: 0.4),
  'deepblue': _F([Color(0xFF020B26), Color(0xFF05215C), Color(0xFF0A3A8F)], [Color(0xFF0A3F9E), Color(0xFF072F7C), Color(0xFF05215C), Color(0xFF031642)], amp: 34, speed: 0.5),
  'candy': _F([Color(0xFFFFB6D9), Color(0xFFB892FF), Color(0xFF7FD6FF)], [Color(0xFFFF8FC8), Color(0xFFC8A2FF), Color(0xFF8FDBFF), Color(0xFFB6F2D5)], amp: 30, speed: 0.7),
};

class FlowPainter extends _Scene {
  final _F cfg;
  FlowPainter(super.clock, this.cfg);

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, cfg.bg);
    for (var i = 0; i < cfg.waves.length; i++) {
      final y0 = s.height * (cfg.base + i * 0.1);
      final p = Path()..moveTo(0, s.height)..lineTo(0, y0);
      for (var x = 0.0; x <= s.width + 8; x += 8) {
        p.lineTo(x, y0 + math.sin(x * 0.012 + t * cfg.speed * (1 + i * 0.3) + i * 1.7) * cfg.amp * (1 - i * 0.12) + math.sin(x * 0.005 - t * cfg.speed * 0.5 + i) * cfg.amp * 0.6);
      }
      p.lineTo(s.width, s.height);
      p.close();
      c.drawPath(p, Paint()..color = cfg.waves[i].withOpacity(0.9));
    }
  }
}

const _flowsMore = <String, _F>{
  'tropical': _F([Color(0xFF8EF0E0), Color(0xFF3FD0C0), Color(0xFF0E9FA8)], [Color(0xFF38C9B5), Color(0xFF14A9A0), Color(0xFF0B8590), Color(0xFF07606E)], amp: 28, speed: 0.8),
  'twilightsea': _F([Color(0xFF2A1B5C), Color(0xFF6B3FA0), Color(0xFFE88AA8)], [Color(0xFF8E4FA8), Color(0xFF5E3A9A), Color(0xFF3C2C84), Color(0xFF241A5C)], amp: 26, speed: 0.45),
  'arctic': _F([Color(0xFFE8F6FF), Color(0xFFBFE3F7), Color(0xFF8FCBEA)], [Color(0xFFA9D8F0), Color(0xFF7DBCE0), Color(0xFF559FCB), Color(0xFF3A82B3)], amp: 22, speed: 0.35),
  'roseTide': _F([Color(0xFFFFD1DC), Color(0xFFFF9EB8), Color(0xFFE5628F)], [Color(0xFFF07EA3), Color(0xFFD65C89), Color(0xFFB5436F), Color(0xFF8A2F55)], amp: 28, speed: 0.6),
  'forestmist': _F([Color(0xFFCFE8D5), Color(0xFF8CC7A0), Color(0xFF3F8A62)], [Color(0xFF5FAE80), Color(0xFF3F8A62), Color(0xFF2B6B4A), Color(0xFF194A33)], amp: 36, speed: 0.25, base: 0.5),
  'lavaflow': _F([Color(0xFF2A0707), Color(0xFF8A1F0E), Color(0xFFFF6A1A)], [Color(0xFFE5441A), Color(0xFFBB2A12), Color(0xFF8A1A0C), Color(0xFF5A0F08)], amp: 30, speed: 0.3, base: 0.5),
};

const _blobsMore = <String, List<Color>>{
  'blobsocean': [Color(0xFF031B34), Color(0xFF0A6FB5), Color(0xFF38BDF8), Color(0xFF0E7490)],
  'blobsgold': [Color(0xFF1C1405), Color(0xFFEAB308), Color(0xFFF59E0B), Color(0xFFFDE68A)],
  'blobsneon': [Color(0xFF05010F), Color(0xFFFF2E93), Color(0xFF00E5FF), Color(0xFFB026FF)],
  'blobsmono': [Color(0xFF0A0A0C), Color(0xFF3A3A44), Color(0xFF8A8A99), Color(0xFFE6E6EE)],
  'blobssakura': [Color(0xFFFFF0F5), Color(0xFFFFB7D0), Color(0xFFFFD6E6), Color(0xFFE9C9FF)],
};

const _blobs = <String, List<Color>>{
  'blobsdawn': [Color(0xFFFFE3B3), Color(0xFFFFB5C8), Color(0xFFB9C7FF), Color(0xFFFFF1D6)],
  'blobsmint': [Color(0xFF0B3D36), Color(0xFF14B8A6), Color(0xFF5EEAD4), Color(0xFF134E4A)],
  'blobsberry': [Color(0xFF2A0A3A), Color(0xFFC026D3), Color(0xFFFB7185), Color(0xFF6D28D9)],
  'blobsfire': [Color(0xFF2A0707), Color(0xFFEF4444), Color(0xFFF97316), Color(0xFFFACC15)],
};

class BlobsPainter extends _Scene {
  final List<Color> cols;
  BlobsPainter(super.clock, this.cols) {
    final r = math.Random(cols.first.value);
    for (var i = 0; i < 6; i++) {
      b.add([r.nextDouble(), r.nextDouble(), 0.12 + r.nextDouble() * 0.2, r.nextDouble() * 6.28, 0.1 + r.nextDouble() * 0.2, r.nextInt(cols.length).toDouble()]);
    }
  }
  final b = <List<double>>[];

  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = cols.first);
    for (final k in b) {
      final x = s.width * (0.5 + 0.45 * math.sin(t * k[4] + k[3]) * (0.4 + k[0]));
      final y = s.height * (0.5 + 0.45 * math.cos(t * k[4] * 0.8 + k[3]) * (0.4 + k[1]));
      c.drawCircle(
        Offset(x, y),
        s.width * (k[2] + 0.12),
        Paint()
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 70)
          ..color = cols[k[5].toInt()].withOpacity(0.6),
      );
    }
  }
}

class SynthwavePainter extends _Scene {
  SynthwavePainter(super.clock);

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF12013A), Color(0xFF4A0A6B), Color(0xFFFF2E93)], const [0, 0.55, 0.62]);
    final horizon = s.height * 0.6;
    c.drawCircle(Offset(s.width / 2, horizon - 40), 90, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE066), Color(0xFFFF2E93)]).createShader(Rect.fromCircle(center: Offset(s.width / 2, horizon - 40), radius: 90)));
    c.drawRect(Rect.fromLTWH(0, horizon, s.width, s.height - horizon), Paint()..color = const Color(0xFF0A0124));
    final line = Paint()..color = const Color(0xFFFF2E93).withOpacity(0.8)..strokeWidth = 1.4;
    for (var i = -12; i <= 12; i++) {
      c.drawLine(Offset(s.width / 2 + i * 8, horizon), Offset(s.width / 2 + i * s.width * 0.22, s.height), line);
    }
    final off = (t * 0.6) % 1;
    for (var k = 0; k < 14; k++) {
      final f = (k + off) / 14;
      final y = horizon + (s.height - horizon) * f * f;
      c.drawLine(Offset(0, y), Offset(s.width, y), line);
    }
  }
}

class SpiralPainter extends _Scene {
  SpiralPainter(super.clock) {
    final r = math.Random(5);
    for (var i = 0; i < 420; i++) {
      pts.add([r.nextDouble(), r.nextDouble() * 6.28, r.nextDouble()]);
    }
  }
  final pts = <List<double>>[];

  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF020309));
    final o = s.center(Offset.zero);
    c.drawCircle(o, s.width * 0.35, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFD9A0).withOpacity(0.5), const Color(0xFF6D28D9).withOpacity(0.0)]).createShader(Rect.fromCircle(center: o, radius: s.width * 0.35)));
    for (final p in pts) {
      final r = p[0] * s.width * 0.55;
      final a = p[1] + r * 0.018 + t * (0.25 - p[0] * 0.18);
      final arm = (p[2] * 2).floor();
      final ang = a + arm * 3.14159;
      final x = o.dx + math.cos(ang) * r, y = o.dy + math.sin(ang) * r * 0.75;
      c.drawCircle(Offset(x, y), 0.8 + (1 - p[0]) * 1.6, Paint()..color = Color.lerp(const Color(0xFFFFE9B0), const Color(0xFF7DA9FF), p[0])!.withOpacity(0.35 + 0.5 * (1 - p[0])));
    }
  }
}

class EqualizerPainter extends _Scene {
  EqualizerPainter(super.clock);

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF0B0F24), Color(0xFF111A3A), Color(0xFF1B1146)]);
    const n = 26;
    final w = s.width / n;
    for (var i = 0; i < n; i++) {
      final h = (0.25 + 0.75 * (0.5 + 0.5 * math.sin(t * (1.6 + (i % 5) * 0.4) + i * 0.7)).abs()) * s.height * 0.5;
      final rect = RRect.fromRectAndRadius(Rect.fromLTWH(i * w + w * 0.2, s.height - h, w * 0.6, h), Radius.circular(w * 0.3));
      c.drawRRect(rect, Paint()..shader = LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [const Color(0xFF3D7BFF).withOpacity(0.9), const Color(0xFFFF2E93).withOpacity(0.9)]).createShader(rect.outerRect));
    }
  }
}

class RingsPainter extends _Scene {
  RingsPainter(super.clock);

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF04122B), Color(0xFF0A2A5E), Color(0xFF0F4C99)]);
    for (var k = 0; k < 3; k++) {
      final o = Offset(s.width * (0.25 + 0.25 * k), s.height * (0.35 + 0.2 * ((k * 3) % 3) / 3));
      for (var i = 0; i < 6; i++) {
        final f = ((t * 0.18 + i / 6 + k * 0.31) % 1);
        c.drawCircle(o, f * s.width * 0.55, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = Colors.white.withOpacity((1 - f) * 0.4));
      }
    }
  }
}

class ScopePainter extends _Scene {
  ScopePainter(super.clock);

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF020B08), Color(0xFF04170F), Color(0xFF062A1B)]);
    for (var k = 0; k < 5; k++) {
      final p = Path();
      for (var x = 0.0; x <= s.width; x += 5) {
        final y = s.height * (0.3 + k * 0.1) + math.sin(x * (0.015 + k * 0.004) + t * (1.2 + k * 0.3)) * (24 + k * 6) * math.sin(x / s.width * 3.14159);
        x == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
      }
      c.drawPath(p, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0xFF34D399).withOpacity(0.35 + k * 0.12)..maskFilter = const MaskFilter.blur(BlurStyle.solid, 1.5));
    }
  }
}

class GridPainter extends _Scene {
  GridPainter(super.clock);

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF05060F), Color(0xFF0B1030), Color(0xFF111A4A)]);
    const step = 36.0;
    for (var x = 0.0; x <= s.width; x += step) {
      for (var y = 0.0; y <= s.height; y += step) {
        final d = math.sqrt(math.pow(x - s.width / 2, 2) + math.pow(y - s.height / 2, 2));
        final a = 0.5 + 0.5 * math.sin(d * 0.02 - t * 2);
        c.drawCircle(Offset(x, y), 1.2 + a * 1.8, Paint()..color = const Color(0xFF3D7BFF).withOpacity(0.15 + a * 0.6));
      }
    }
  }
}

/// Builds the painter for any scene id, including the configurable ones.
CustomPainter? extraPainter(String id, ValueListenable<double> clock) {
  final p = _particles[id];
  if (p != null) return ParticlePainter(clock, p);
  final f = _flows[id] ?? _flowsMore[id];
  if (f != null) return FlowPainter(clock, f);
  final b = _blobs[id] ?? _blobsMore[id];
  if (b != null) return BlobsPainter(clock, b);
  switch (id) {
    case 'synthwave': return SynthwavePainter(clock);
    case 'spiral':    return SpiralPainter(clock);
    case 'equalizer': return EqualizerPainter(clock);
    case 'rings':     return RingsPainter(clock);
    case 'scope':     return ScopePainter(clock);
    case 'grid':      return GridPainter(clock);
    case 'orbit':     return OrbitPainter(clock);
    case 'tunnel':    return TunnelPainter(clock);
  }
  return null;
}


class OrbitPainter extends _Scene {
  OrbitPainter(super.clock);

  @override
  void paint(Canvas c, Size s) {
    sky(c, s, const [Color(0xFF050818), Color(0xFF0B1230), Color(0xFF16205A)]);
    final o = s.center(Offset.zero);
    c.drawCircle(o, 16, Paint()..color = const Color(0xFFFFD27A));
    c.drawCircle(o, 40, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFD27A).withOpacity(0.4), const Color(0xFFFFD27A).withOpacity(0)]).createShader(Rect.fromCircle(center: o, radius: 40)));
    const cols = [Color(0xFF7DD3FC), Color(0xFFFF8FB3), Color(0xFFA7F3D0), Color(0xFFC4B5FD), Color(0xFFFDE68A)];
    for (var i = 0; i < 5; i++) {
      final r = 70.0 + i * 52;
      c.drawCircle(o, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 0.8..color = Colors.white.withOpacity(0.12));
      final a = t * (0.9 - i * 0.14) + i * 1.3;
      c.drawCircle(Offset(o.dx + math.cos(a) * r, o.dy + math.sin(a) * r), 5 + i * 0.8, Paint()..color = cols[i]);
    }
  }
}

class TunnelPainter extends _Scene {
  TunnelPainter(super.clock);

  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF020309));
    final o = s.center(Offset.zero);
    for (var i = 0; i < 14; i++) {
      final f = ((i / 14) + t * 0.12) % 1;
      final size = f * f * s.height * 1.1;
      c.save();
      c.translate(o.dx, o.dy);
      c.rotate(t * 0.15 + f * 1.2);
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: size * 0.7, height: size), Radius.circular(size * 0.12)),
        Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2 + f * 2..color = Color.lerp(const Color(0xFF3D7BFF), const Color(0xFFFF2E93), f)!.withOpacity(f * 0.9),
      );
      c.restore();
    }
  }
}
