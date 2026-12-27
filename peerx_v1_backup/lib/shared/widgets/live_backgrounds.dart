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
    default:          return AquariumPainter(clock);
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
