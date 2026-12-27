import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Still wallpapers drawn in code: abstract art, minimal compositions,
/// landscapes, and cute emoji patterns. Nothing is downloaded or bundled.

class ArtSpec {
  final String id;
  final String name;
  final String kind;
  final int palette;
  const ArtSpec(this.id, this.name, this.kind, this.palette);
}

const _palettes = <(String, List<Color>)>[
  ('Sunset', [Color(0xFF2D1B4E), Color(0xFF8E3A6B), Color(0xFFF2735A), Color(0xFFFFC27A), Color(0xFFFFE9C7)]),
  ('Ocean', [Color(0xFF031B34), Color(0xFF0A4F82), Color(0xFF1B8FC0), Color(0xFF7FD3E8), Color(0xFFE3F8FF)]),
  ('Forest', [Color(0xFF07160F), Color(0xFF134A33), Color(0xFF2E8B57), Color(0xFF9BD08A), Color(0xFFEAF6D8)]),
  ('Desert', [Color(0xFF3A1F12), Color(0xFF9A4F2A), Color(0xFFE08A4C), Color(0xFFF3C58B), Color(0xFFFFF0D6)]),
  ('Candy', [Color(0xFF5B2A86), Color(0xFFD65DB1), Color(0xFFFF8FA3), Color(0xFFFFC8DD), Color(0xFFBDE0FE)]),
  ('Mono', [Color(0xFF0B0B0D), Color(0xFF2A2A30), Color(0xFF5A5A66), Color(0xFFA6A6B2), Color(0xFFF2F2F5)]),
  ('Peach', [Color(0xFFFFE5D9), Color(0xFFFFCAB1), Color(0xFFE5989B), Color(0xFFB5838D), Color(0xFF6D6875)]),
  ('Mint', [Color(0xFFE6FFF3), Color(0xFFB7F0D4), Color(0xFF6CCFA7), Color(0xFF2F9E7E), Color(0xFF134E4A)]),
  ('Midnight', [Color(0xFF05060F), Color(0xFF111A3B), Color(0xFF2A3A8A), Color(0xFF6A7BE0), Color(0xFFC7D2FF)]),
  ('Autumn', [Color(0xFF2B1608), Color(0xFF7A3B12), Color(0xFFC8641B), Color(0xFFE9A23B), Color(0xFFF7E1A8)]),
  ('Lavender', [Color(0xFF2B2150), Color(0xFF6C5CE7), Color(0xFFA29BFE), Color(0xFFD6CCFF), Color(0xFFF4F0FF)]),
  ('Coral', [Color(0xFF0F2A3A), Color(0xFF1F6F8B), Color(0xFFFF6F61), Color(0xFFFFB199), Color(0xFFFFF1EB)]),
];

const _kinds = <(String, String)>[
  ('circles', 'Circles'), ('arches', 'Arches'), ('stripes', 'Bands'), ('mountains', 'Mountains'),
  ('waves', 'Waves'), ('dots', 'Dots'), ('blocks', 'Blocks'), ('hills', 'Hills'),
  ('rays', 'Sunburst'), ('terrazzo', 'Terrazzo'), ('moon', 'Moonlight'),
];

/// 55 compositions: every kind in several palettes.
final List<ArtSpec> artSpecs = [
  for (var i = 0; i < 55; i++)
    ArtSpec(
      'art$i',
      '${_palettes[(i * 5 + i ~/ 11) % _palettes.length].$1} ${_kinds[i % _kinds.length].$2}',
      _kinds[i % _kinds.length].$1,
      (i * 5 + i ~/ 11) % _palettes.length,
    ),
];

ArtSpec? artSpecFor(String id) {
  for (final a in artSpecs) {
    if (a.id == id) return a;
  }
  return null;
}

class ArtPainter extends CustomPainter {
  final ArtSpec spec;
  ArtPainter(this.spec);

  List<Color> get pal => _palettes[spec.palette].$2;

  @override
  bool shouldRepaint(ArtPainter old) => old.spec.id != spec.id;

  @override
  void paint(Canvas c, Size s) {
    final r = math.Random(spec.id.hashCode);
    final p = pal;
    switch (spec.kind) {
      case 'circles':
        c.drawRect(Offset.zero & s, Paint()..color = p[0]);
        for (var i = 0; i < 9; i++) {
          c.drawCircle(Offset(r.nextDouble() * s.width, r.nextDouble() * s.height), 50 + r.nextDouble() * s.width * 0.35,
              Paint()..color = p[1 + r.nextInt(4)].withOpacity(0.55));
        }
      case 'arches':
        c.drawRect(Offset.zero & s, Paint()..color = p[4]);
        final cx = s.width * (0.3 + r.nextDouble() * 0.4);
        for (var i = 0; i < 6; i++) {
          final w = s.width * (1.1 - i * 0.17);
          c.drawArc(Rect.fromCenter(center: Offset(cx, s.height * 0.78), width: w, height: w * 1.5), math.pi, math.pi, true, Paint()..color = p[i % 4]);
        }
      case 'stripes':
        c.drawRect(Offset.zero & s, Paint()..color = p[0]);
        c.save();
        c.translate(s.width / 2, s.height / 2);
        c.rotate(-0.5);
        final bands = 7;
        for (var i = 0; i < bands; i++) {
          c.drawRect(Rect.fromLTWH(-s.height, -s.height + i * s.height * 2 / bands, s.height * 2, s.height * 2 / bands * (0.4 + r.nextDouble() * 0.6)), Paint()..color = p[1 + i % 4]);
        }
        c.restore();
      case 'mountains':
        c.drawRect(Offset.zero & s, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [p[0], p[2], p[3]]).createShader(Offset.zero & s));
        c.drawCircle(Offset(s.width * (0.3 + r.nextDouble() * 0.4), s.height * 0.32), s.width * 0.1, Paint()..color = p[4].withOpacity(0.9));
        for (var layer = 0; layer < 4; layer++) {
          final base = s.height * (0.5 + layer * 0.12);
          final path = Path()..moveTo(0, s.height)..lineTo(0, base);
          var x = 0.0;
          while (x < s.width) {
            x += 30 + r.nextDouble() * 70;
            path.lineTo(x, base - (r.nextDouble() * (90 - layer * 14)));
          }
          path..lineTo(s.width, s.height)..close();
          c.drawPath(path, Paint()..color = Color.lerp(p[1], p[0], layer / 3)!.withOpacity(0.95));
        }
      case 'waves':
        c.drawRect(Offset.zero & s, Paint()..color = p[0]);
        for (var i = 0; i < 8; i++) {
          final y0 = s.height * (0.18 + i * 0.11);
          final path = Path()..moveTo(0, s.height)..lineTo(0, y0);
          for (var x = 0.0; x <= s.width + 6; x += 6) {
            path.lineTo(x, y0 + math.sin(x * 0.012 + i * 1.3) * 22 + math.sin(x * 0.005 + i) * 14);
          }
          path..lineTo(s.width, s.height)..close();
          c.drawPath(path, Paint()..color = p[1 + i % 4].withOpacity(0.85));
        }
      case 'dots':
        c.drawRect(Offset.zero & s, Paint()..color = p[4]);
        const step = 34.0;
        for (var x = step / 2; x < s.width; x += step) {
          for (var y = step / 2; y < s.height; y += step) {
            final d = (y / s.height);
            c.drawCircle(Offset(x, y), 2 + d * 11, Paint()..color = p[1 + ((x ~/ step + y ~/ step) % 3)]);
          }
        }
      case 'blocks':
        c.drawRect(Offset.zero & s, Paint()..color = p[4]);
        for (var i = 0; i < 7; i++) {
          final col = Paint()..color = p[r.nextInt(4)];
          final w = 80 + r.nextDouble() * 160, h = 80 + r.nextDouble() * 220;
          final o = Offset(r.nextDouble() * (s.width - 60), r.nextDouble() * (s.height - 60));
          if (r.nextBool()) {
            c.drawRect(Rect.fromLTWH(o.dx, o.dy, w, h), col);
          } else {
            c.drawCircle(o, w * 0.5, col);
          }
        }
      case 'hills':
        c.drawRect(Offset.zero & s, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [p[4], p[3]]).createShader(Offset.zero & s));
        c.drawCircle(Offset(s.width * 0.72, s.height * 0.22), s.width * 0.12, Paint()..color = p[2].withOpacity(0.9));
        for (var layer = 0; layer < 4; layer++) {
          final y0 = s.height * (0.45 + layer * 0.14);
          final path = Path()..moveTo(0, s.height)..lineTo(0, y0);
          for (var x = 0.0; x <= s.width + 8; x += 8) {
            path.lineTo(x, y0 + math.sin(x * 0.006 + layer * 2 + r.nextDouble() * 0.1) * 46);
          }
          path..lineTo(s.width, s.height)..close();
          c.drawPath(path, Paint()..color = Color.lerp(p[2], p[0], layer / 3)!);
        }
      case 'rays':
        c.drawRect(Offset.zero & s, Paint()..color = p[0]);
        final o = Offset(s.width / 2, s.height * 0.62);
        const n = 18;
        for (var i = 0; i < n; i++) {
          final a0 = i * 2 * math.pi / n;
          c.drawPath(
            Path()..moveTo(o.dx, o.dy)..lineTo(o.dx + math.cos(a0) * s.height, o.dy + math.sin(a0) * s.height)..lineTo(o.dx + math.cos(a0 + math.pi / n) * s.height, o.dy + math.sin(a0 + math.pi / n) * s.height)..close(),
            Paint()..color = (i.isEven ? p[1] : p[2]).withOpacity(0.7),
          );
        }
        c.drawCircle(o, s.width * 0.14, Paint()..color = p[4]);
      case 'terrazzo':
        c.drawRect(Offset.zero & s, Paint()..color = p[4]);
        for (var i = 0; i < 70; i++) {
          c.save();
          c.translate(r.nextDouble() * s.width, r.nextDouble() * s.height);
          c.rotate(r.nextDouble() * math.pi);
          final w = 10 + r.nextDouble() * 34, h = 8 + r.nextDouble() * 22;
          c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w, height: h), Radius.circular(h * 0.5)), Paint()..color = p[r.nextInt(4)]);
          c.restore();
        }
      case 'moon':
      default:
        c.drawRect(Offset.zero & s, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [p[0], p[1], p[2]]).createShader(Offset.zero & s));
        for (var i = 0; i < 70; i++) {
          c.drawCircle(Offset(r.nextDouble() * s.width, r.nextDouble() * s.height * 0.7), 0.6 + r.nextDouble() * 1.4, Paint()..color = Colors.white.withOpacity(0.4 + r.nextDouble() * 0.5));
        }
        final m = Offset(s.width * 0.7, s.height * 0.22);
        c.drawCircle(m, s.width * 0.14, Paint()..color = p[4].withOpacity(0.18));
        c.drawCircle(m, s.width * 0.1, Paint()..color = p[4]);
        final path = Path()..moveTo(0, s.height)..lineTo(0, s.height * 0.8);
        for (var x = 0.0; x <= s.width + 8; x += 8) {
          path.lineTo(x, s.height * 0.8 + math.sin(x * 0.01) * 24);
        }
        path..lineTo(s.width, s.height)..close();
        c.drawPath(path, Paint()..color = Color.lerp(p[0], Colors.black, 0.6)!);
    }
  }
}

// ── Cute patterns ───────────────────────────────────────────────────────────

class CuteSpec {
  final String id;
  final String name;
  final List<String> emoji;
  final Color bg;
  const CuteSpec(this.id, this.name, this.emoji, this.bg);
}

const cuteSpecs = <CuteSpec>[
  CuteSpec('kitties', 'Kitties', ['\u{1F431}', '\u{1F43E}', '\u{1F41F}'], Color(0xFFFFF1C9)),
  CuteSpec('puppies', 'Puppies', ['\u{1F436}', '\u{1F9B4}', '\u{1F43E}'], Color(0xFFFFE3D1)),
  CuteSpec('bunnies', 'Bunnies', ['\u{1F430}', '\u{1F955}', '\u{1F338}'], Color(0xFFFFE0F0)),
  CuteSpec('pandas', 'Pandas', ['\u{1F43C}', '\u{1F38B}', '\u{1F33F}'], Color(0xFFE2F5E8)),
  CuteSpec('foxes', 'Foxes', ['\u{1F98A}', '\u{1F342}', '\u{1F330}'], Color(0xFFFFE6C7)),
  CuteSpec('frogs', 'Froggies', ['\u{1F438}', '\u{1FAB7}', '\u{1F33F}'], Color(0xFFDDF6D2)),
  CuteSpec('ducks', 'Duckies', ['\u{1F986}', '\u{1F425}', '\u{1FAE7}'], Color(0xFFFFF6B8)),
  CuteSpec('penguins', 'Penguins', ['\u{1F427}', '❄️', '\u{1F9CA}'], Color(0xFFD7EEFF)),
  CuteSpec('bears', 'Teddies', ['\u{1F9F8}', '\u{1F36F}', '\u{1F43B}'], Color(0xFFFBE3CF)),
  CuteSpec('flowers', 'Flowers', ['\u{1F338}', '\u{1F337}', '\u{1F33C}'], Color(0xFFFFE8EE)),
  CuteSpec('sunflowers', 'Sunflowers', ['\u{1F33B}', '\u{1F41D}', '\u{1F33F}'], Color(0xFFFFF3B0)),
  CuteSpec('cacti', 'Cacti', ['\u{1F335}', '☀️', '\u{1F98E}'], Color(0xFFE6F5D0)),
  CuteSpec('stars', 'Stars', ['⭐', '✨', '\u{1F319}'], Color(0xFF1B1F4B)),
  CuteSpec('clouds', 'Clouds', ['☁️', '\u{1F308}', '\u{1F4A7}'], Color(0xFFD9ECFF)),
  CuteSpec('hearts', 'Hearts', ['\u{1F497}', '\u{1F496}', '\u{1F49C}'], Color(0xFFFFD9E8)),
  CuteSpec('sweets', 'Sweets', ['\u{1F36D}', '\u{1F369}', '\u{1F9C1}'], Color(0xFFFFE0EC)),
  CuteSpec('fruit', 'Fruit salad', ['\u{1F353}', '\u{1F34B}', '\u{1F34A}'], Color(0xFFFFF0D2)),
  CuteSpec('boba', 'Boba', ['\u{1F9CB}', '\u{1F36A}', '\u{1F36E}'], Color(0xFFF1E4D3)),
  CuteSpec('pizza', 'Pizza party', ['\u{1F355}', '\u{1F9C0}', '\u{1F345}'], Color(0xFFFFE4C2)),
  CuteSpec('icecream', 'Ice cream', ['\u{1F366}', '\u{1F368}', '\u{1F36B}'], Color(0xFFE6F2FF)),
  CuteSpec('ocean', 'Under the sea', ['\u{1F420}', '\u{1F419}', '\u{1F41A}'], Color(0xFFCFEFFF)),
  CuteSpec('space', 'Space', ['\u{1F680}', '\u{1FA90}', '\u{1F47E}'], Color(0xFF14163A)),
  CuteSpec('rainbow', 'Rainbows', ['\u{1F308}', '\u{1F984}', '✨'], Color(0xFFEFE2FF)),
  CuteSpec('ghosts', 'Ghosts', ['\u{1F47B}', '\u{1F383}', '\u{1F987}'], Color(0xFF2A1B3D)),
  CuteSpec('butterflies', 'Butterflies', ['\u{1F98B}', '\u{1F33A}', '\u{1F41B}'], Color(0xFFFFE9F5)),
  CuteSpec('leaves', 'Leaves', ['\u{1F343}', '\u{1F33F}', '\u{1F331}'], Color(0xFFE3F3DA)),
  CuteSpec('music', 'Music', ['\u{1F3B5}', '\u{1F3B8}', '\u{1F3A7}'], Color(0xFFEBE3FF)),
  CuteSpec('games', 'Gamer', ['\u{1F3AE}', '\u{1F579}️', '\u{1F47E}'], Color(0xFF191A33)),
  CuteSpec('travel', 'Travel', ['✈️', '\u{1F5FA}️', '\u{1F9F3}'], Color(0xFFDDEBFF)),
  CuteSpec('winter', 'Cosy winter', ['☃️', '\u{1F9E3}', '☕'], Color(0xFFE4EEF9)),
];

CuteSpec? cuteSpecFor(String id) {
  for (final c in cuteSpecs) {
    if (c.id == id) return c;
  }
  return null;
}

class CutePainter extends CustomPainter {
  final CuteSpec spec;
  CutePainter(this.spec);

  @override
  bool shouldRepaint(CutePainter old) => old.spec.id != spec.id;

  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = spec.bg);
    final cell = (s.width / 5.2).clamp(46.0, 90.0);
    final tps = [
      for (final e in spec.emoji)
        TextPainter(text: TextSpan(text: e, style: TextStyle(fontSize: cell * 0.5)), textDirection: TextDirection.ltr)..layout(),
    ];
    var row = 0;
    for (var y = cell / 2; y < s.height + cell; y += cell) {
      final off = row.isOdd ? cell / 2 : 0.0;
      var col = 0;
      for (var x = -cell / 2 + off; x < s.width + cell; x += cell) {
        final tp = tps[(row * 2 + col) % tps.length];
        c.save();
        c.translate(x, y);
        c.rotate(((row + col) % 3 - 1) * 0.22);
        c.saveLayer(Rect.fromCenter(center: Offset.zero, width: cell, height: cell), Paint()..color = Colors.white.withOpacity(0.55));
        tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
        c.restore();
        c.restore();
        col++;
      }
      row++;
    }
  }
}
