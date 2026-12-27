import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'pz_theme.dart';

/// A PeerZ avatar: a handful of numbers that say which parts it is made of.
/// Friends redraw it from these numbers, so it costs almost nothing to send.
///
/// The first 15 numbers are the original avatar. Parts added later go after
/// them and are left off when unused, so an avatar that uses none of them is
/// exactly what older builds expect.
class AvatarCfg {
  final List<int> v;
  const AvatarCfg(this.v);

  static const fields = [
    'bg', 'skin', 'face', 'hair', 'hairColor', 'eyes', 'brows', 'nose', 'mouth', 'facial', 'glasses', 'hat', 'outfit', 'outfitColor', 'extra',
    // Added later.
    'eyeColor', 'lipColor', 'earrings', 'necklace', 'faceGear', 'bgStyle', 'facialColor',
    // Build 87.
    'cheeks', 'lashes', 'piercing', 'paint', 'highlight',
  ];

  /// The first, original parts.
  static const baseLength = 15;

  /// How many choices each part has.
  // New choices are only ever added at the end of a part, so an avatar made
  // before looks exactly the same after.
  static const counts = [36, 16, 10, 44, 28, 22, 14, 12, 22, 14, 20, 26, 30, 28, 10, 12, 12, 12, 12, 12, 16, 29, 6, 5, 6, 8, 29];

  /// The original choice counts: random avatars (and everyone's default one)
  /// are drawn from these so they look the same in every build.
  static const _oldCounts = [12, 8, 4, 12, 12, 8, 6, 4, 8, 5, 7, 8, 8, 12, 7];

  /// Parts that are a colour: besides the swatches they take any hue,
  /// stored as [customBase] + hue (0 to 359).
  static const colourParts = {0, 4, 13, 15, 16, 21, 26};
  static const customBase = 1000;

  static AvatarCfg random([int? seed]) {
    final r = math.Random(seed);
    final out = [for (var i = 0; i < baseLength; i++) r.nextInt(_oldCounts[i])]
      ..[10] = r.nextInt(4) == 0 ? 1 + r.nextInt(6) : 0
      ..[11] = r.nextInt(3) == 0 ? 1 + r.nextInt(7) : 0
      ..[9] = r.nextInt(4) == 0 ? 1 + r.nextInt(4) : 0
      ..[14] = r.nextInt(3) == 0 ? 1 + r.nextInt(6) : 0;
    return AvatarCfg([...out, ...List.filled(fields.length - baseLength, 0)]);
  }

  /// Every part at random, new ones included (the shuffle button).
  static AvatarCfg shuffle() {
    final r = math.Random();
    int some(int i, int oneIn) => r.nextInt(oneIn) == 0 ? 1 + r.nextInt(counts[i] - 1) : 0;
    return AvatarCfg([
      for (var i = 0; i < fields.length; i++) r.nextInt(counts[i]),
    ]
      ..[9] = some(9, 4)
      ..[10] = some(10, 4)
      ..[11] = some(11, 3)
      ..[14] = some(14, 3)
      ..[16] = some(16, 3)
      ..[17] = some(17, 3)
      ..[18] = some(18, 3)
      ..[19] = some(19, 5)
      ..[20] = some(20, 2)
      ..[21] = 0
      ..[22] = some(22, 3)
      ..[23] = some(23, 3)
      ..[24] = some(24, 6)
      ..[25] = some(25, 7)
      ..[26] = some(26, 4));
  }

  static AvatarCfg fromName(String name) => random(name.hashCode & 0x7fffffff);

  int operator [](int i) => i < v.length ? v[i] : 0;
  AvatarCfg with_(int i, int value) => AvatarCfg([...v]..[i] = value);

  static bool _custom(int part, int x) => colourParts.contains(part) && x >= customBase && x < customBase + 360;

  /// The new parts are left off when unused, for older builds.
  String toJson() {
    var n = v.length;
    while (n > baseLength && v[n - 1] == 0) {
      n--;
    }
    return jsonEncode(v.sublist(0, n));
  }

  static AvatarCfg? parse(Object? raw) {
    try {
      final l = raw is String ? jsonDecode(raw) as List : raw as List;
      if (l.length < baseLength || l.length > fields.length) return null;
      final out = <int>[
        for (var i = 0; i < fields.length; i++)
          () {
            final x = i < l.length ? (l[i] as num).toInt() : 0;
            return _custom(i, x) ? x : x.clamp(0, counts[i] - 1);
          }(),
      ];
      return AvatarCfg(out);
    } catch (_) {
      return null;
    }
  }
}

const pzBackgrounds = [
  Color(0xFFFF6B9D), Color(0xFFFFB347), Color(0xFFFFE066), Color(0xFF7BE495), Color(0xFF4FD1C5), Color(0xFF5AB2FF),
  Color(0xFF8E7CFF), Color(0xFFC77DFF), Color(0xFFFF8FA3), Color(0xFF2D3142), Color(0xFFEDEDED), Color(0xFF9BF6FF),
  Color(0xFFFFC6A5), Color(0xFFB5EAD7), Color(0xFFE2F0CB), Color(0xFFFFDAC1), Color(0xFFA0C4FF), Color(0xFFBDB2FF),
  Color(0xFFFF5D5D), Color(0xFF1B998B), Color(0xFF3D348B), Color(0xFF111111), Color(0xFFF4A261), Color(0xFF90BE6D),
  Color(0xFFFFCAD4), Color(0xFFCDB4DB), Color(0xFF00B4D8), Color(0xFF0077B6), Color(0xFFE76F51), Color(0xFF2A9D8F),
  Color(0xFFE9C46A), Color(0xFF264653), Color(0xFFF15BB5), Color(0xFF00F5D4), Color(0xFF9B5DE5), Color(0xFFFEE440),
];
const pzSkins = [
  Color(0xFFFFE0CB), Color(0xFFF8CDA6), Color(0xFFE8B48A), Color(0xFFCB8E64), Color(0xFFA9694A), Color(0xFF7C4A33), Color(0xFF55321F), Color(0xFFBFE3D0),
  Color(0xFFFFF0E1), Color(0xFFD9A07A), Color(0xFF8D5524), Color(0xFFC9B6F2),
  Color(0xFFF1C27D), Color(0xFF3B2219), Color(0xFFA8D8EA), Color(0xFF9ED99A),
];
const pzHairs = [
  Color(0xFF1C1B1F), Color(0xFF4A2F27), Color(0xFF8B5A2B), Color(0xFFD9A441), Color(0xFFF2D98D), Color(0xFFB3472F),
  Color(0xFF7A7A7F), Color(0xFFEDEDED), Color(0xFFFF4D9D), Color(0xFF4F8CFF), Color(0xFF3FC98B), Color(0xFF9D5CFF),
  Color(0xFF2B1B17), Color(0xFF6D4C41), Color(0xFFE6BE8A), Color(0xFFFF7F50), Color(0xFF00BCD4), Color(0xFFFFB6C1),
  Color(0xFFC0C0C0), Color(0xFF8B0000),
  Color(0xFF6A0DAD), Color(0xFF2E8B57), Color(0xFFFF1493), Color(0xFF1E90FF), Color(0xFFFFD700), Color(0xFF8A9A5B),
  Color(0xFFDDA0DD), Color(0xFF40E0D0),
];
const pzOutfits = [
  Color(0xFFFF4D6D), Color(0xFFFF9F1C), Color(0xFFFFD60A), Color(0xFF2EC4B6), Color(0xFF3A86FF), Color(0xFF8338EC),
  Color(0xFFFFFFFF), Color(0xFF1C1B1F), Color(0xFF06D6A0), Color(0xFFEF476F), Color(0xFF118AB2), Color(0xFF8D99AE),
  Color(0xFF2F3E46), Color(0xFF6B705C), Color(0xFFCB997E), Color(0xFFFFAFCC), Color(0xFFA2D2FF), Color(0xFF7F5539),
  Color(0xFF9B2226), Color(0xFF283618),
  Color(0xFFE63946), Color(0xFFF1FAEE), Color(0xFF457B9D), Color(0xFF1D3557), Color(0xFFFFB703), Color(0xFF8ECAE6),
  Color(0xFFB5838D), Color(0xFF6D597A),
];
const pzEyeColours = [
  Color(0xFF1C1B1F), Color(0xFF5D3A1A), Color(0xFF8B5A2B), Color(0xFF3A7D44), Color(0xFF3A86FF), Color(0xFF7A9CC6), Color(0xFF9D5CFF), Color(0xFFD62828),
  Color(0xFFFFB000), Color(0xFF00C2A8), Color(0xFFB0B7C3), Color(0xFFFF4FA3),
];
/// The first one means "no lip colour".
const pzLipColours = [
  Color(0x00000000), Color(0xFFD94F6B), Color(0xFFB5179E), Color(0xFF9B2226), Color(0xFFFF8FA3), Color(0xFFE07A5F), Color(0xFF6A040F), Color(0xFF7B2CBF),
  Color(0xFF1C1B1F), Color(0xFF3A86FF), Color(0xFFC08552), Color(0xFFFF6F00),
];

/// How a custom hue looks for each colour part.
const _customLook = {0: (0.5, 0.95), 4: (0.7, 0.75), 13: (0.75, 0.9), 15: (0.7, 0.7), 16: (0.65, 0.85), 21: (0.7, 0.6), 26: (0.75, 0.9)};

/// The colour a colour part stands for, swatch or custom hue.
Color pzColour(int part, int x) {
  if (x >= AvatarCfg.customBase) {
    final look = _customLook[part] ?? (0.7, 0.8);
    return HSVColor.fromAHSV(1, (x - AvatarCfg.customBase).clamp(0, 359).toDouble(), look.$1, look.$2).toColor();
  }
  final list = switch (part) {
    0 => pzBackgrounds,
    1 => pzSkins,
    4 => pzHairs,
    13 => pzOutfits,
    15 => pzEyeColours,
    16 => pzLipColours,
    _ => pzHairs,
  };
  if (part == 21 || part == 26) return x == 0 ? const Color(0x00000000) : pzHairs[(x - 1).clamp(0, pzHairs.length - 1)];
  return list[x.clamp(0, list.length - 1)];
}

/// Draws an avatar in a square of any size.
class PzAvatar extends StatelessWidget {
  final AvatarCfg cfg;
  final double size;
  final bool round;
  const PzAvatar({super.key, required this.cfg, this.size = 48, this.round = true});

  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: CustomPaint(painter: _AvatarPainter(cfg, round)));
}

class _AvatarPainter extends CustomPainter {
  final AvatarCfg c;
  final bool round;
  _AvatarPainter(this.c, this.round);

  @override
  bool shouldRepaint(_AvatarPainter old) => old.c.v.join() != c.v.join() || old.round != round;

  static Path _star(Offset o, double r, {double inner = 0.45}) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5;
      final rr = i.isEven ? r : r * inner;
      final pt = Offset(o.dx + rr * math.cos(a), o.dy + rr * math.sin(a));
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  static Path _heart(Offset o, double s) => Path()
    ..moveTo(o.dx, o.dy + s * 0.9)
    ..cubicTo(o.dx - s * 1.6, o.dy - s * 0.1, o.dx - s * 0.7, o.dy - s * 1.1, o.dx, o.dy - s * 0.35)
    ..cubicTo(o.dx + s * 0.7, o.dy - s * 1.1, o.dx + s * 1.6, o.dy - s * 0.1, o.dx, o.dy + s * 0.9);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 100;
    canvas.save();
    canvas.scale(s);
    final clip = round ? RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 100, 100), const Radius.circular(50)) : RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 100, 100), const Radius.circular(24));
    canvas.clipRRect(clip);
    final fill = Paint()..style = PaintingStyle.fill;
    Paint p(Color col) => fill..color = col;
    final stroke = Paint()..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    const full = Rect.fromLTWH(0, 0, 100, 100);

    // ── Background ──
    final bg = pzColour(0, c[0]);
    canvas.drawRect(full, p(bg));
    final mark = Colors.white.withValues(alpha: 0.22);
    switch (c[20]) {
      case 1: // gradient
        canvas.drawRect(full, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(bg, Colors.white, 0.35)!, Color.lerp(bg, Colors.black, 0.3)!]).createShader(full));
      case 2: // dots
        for (var y = 6.0; y < 100; y += 12) {
          for (var x = (y ~/ 12).isEven ? 6.0 : 12.0; x < 100; x += 12) {
            canvas.drawCircle(Offset(x, y), 2, p(mark));
          }
        }
      case 3: // stripes
        for (var k = -100.0; k < 100; k += 14) {
          canvas.drawLine(Offset(k, 100), Offset(k + 100, 0), stroke..color = mark..strokeWidth = 5);
        }
      case 4: // rays
        for (var k = 0; k < 12; k++) {
          final a = k * math.pi / 6;
          final ray = Path()
            ..moveTo(50, 46)
            ..lineTo(50 + 90 * math.cos(a), 46 + 90 * math.sin(a))
            ..lineTo(50 + 90 * math.cos(a + 0.26), 46 + 90 * math.sin(a + 0.26))
            ..close();
          canvas.drawPath(ray, p(Colors.white.withValues(alpha: 0.14)));
        }
      case 5: // hearts
        for (final o in const [Offset(12, 14), Offset(86, 20), Offset(10, 60), Offset(90, 62), Offset(30, 8), Offset(72, 6)]) {
          canvas.drawPath(_heart(o, 4), p(mark));
        }
      case 6: // stars
        for (final o in const [Offset(12, 14), Offset(86, 20), Offset(10, 60), Offset(90, 62), Offset(30, 8), Offset(72, 6)]) {
          canvas.drawPath(_star(o, 4.5), p(Colors.white.withValues(alpha: 0.35)));
        }
      case 7: // checks
        for (var y = 0.0; y < 100; y += 10) {
          for (var x = 0.0; x < 100; x += 10) {
            if (((x + y) ~/ 10).isEven) canvas.drawRect(Rect.fromLTWH(x, y, 10, 10), p(Colors.white.withValues(alpha: 0.12)));
          }
        }
      case 8: // confetti
        const bits = [Color(0xFFFF4D6D), Color(0xFFFFD60A), Color(0xFF3A86FF), Color(0xFF06D6A0), Color(0xFFC77DFF)];
        for (var k = 0; k < 22; k++) {
          final x = (k * 37 % 97).toDouble() + 2, y = (k * 53 % 91).toDouble() + 3;
          canvas.save();
          canvas.translate(x, y);
          canvas.rotate(k * 0.7);
          canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-2.4, -1, 4.8, 2), const Radius.circular(1)), p(bits[k % bits.length].withValues(alpha: 0.8)));
          canvas.restore();
        }
      case 9: // waves
        for (var y = 8.0; y < 100; y += 13) {
          final w = Path()..moveTo(0, y);
          for (var x = 0.0; x < 100; x += 20) {
            w.quadraticBezierTo(x + 5, y - 4, x + 10, y);
            w.quadraticBezierTo(x + 15, y + 4, x + 20, y);
          }
          canvas.drawPath(w, stroke..color = mark..strokeWidth = 2.4);
        }
      case 10: // rings
        for (var r = 12.0; r < 80; r += 11) {
          canvas.drawCircle(const Offset(50, 46), r, stroke..color = Colors.white.withValues(alpha: 0.16)..strokeWidth = 3);
        }
      case 11: // glow
        canvas.drawRect(full, Paint()..shader = RadialGradient(colors: [Color.lerp(bg, Colors.white, 0.55)!, bg, Color.lerp(bg, Colors.black, 0.35)!], stops: const [0, 0.55, 1]).createShader(full));
      case 12: // grid
        for (var k = 0.0; k <= 100; k += 10) {
          canvas.drawLine(Offset(k, 0), Offset(k, 100), stroke..color = Colors.white.withValues(alpha: 0.16)..strokeWidth = 0.8);
          canvas.drawLine(Offset(0, k), Offset(100, k), stroke);
        }
      case 13: // zigzag
        for (var y = 10.0; y < 100; y += 16) {
          final z = Path()..moveTo(0, y);
          for (var x = 0.0; x < 100; x += 10) {
            z.lineTo(x + 5, y - 5);
            z.lineTo(x + 10, y);
          }
          canvas.drawPath(z, stroke..color = mark..strokeWidth = 2.2);
        }
      case 14: // clouds
        for (final o in const [Offset(16, 16), Offset(80, 12), Offset(86, 64), Offset(12, 70)]) {
          for (final d in const [Offset(-5, 1), Offset(0, -3), Offset(5, 1), Offset(0, 2)]) {
            canvas.drawCircle(o + d, 5, p(Colors.white.withValues(alpha: 0.35)));
          }
        }
      case 15: // night sky
        canvas.drawRect(full, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(bg, Colors.black, 0.6)!, Color.lerp(bg, Colors.black, 0.2)!]).createShader(full));
        for (var k = 0; k < 26; k++) {
          canvas.drawCircle(Offset((k * 41 % 97).toDouble() + 1, (k * 29 % 89).toDouble() + 2), k % 4 == 0 ? 1.1 : 0.6, p(Colors.white.withValues(alpha: 0.85)));
        }
        canvas.drawPath(_star(const Offset(82, 16), 3.4, inner: 0.35), p(Colors.white));
    }
    // A soft light spot behind the head.
    canvas.drawCircle(const Offset(50, 46), 40, p(Colors.white.withValues(alpha: 0.18)));

    final skin = pzColour(1, c[1]);
    final skinShade = Color.lerp(skin, Colors.black, 0.14)!;
    final hair = pzColour(4, c[4]);
    final hairShade = Color.lerp(hair, Colors.black, 0.2)!;
    final outfit = pzColour(13, c[13]);
    final outfitShade = Color.lerp(outfit, Colors.black, 0.22)!;
    final ink = const Color(0xFF1C1B1F);

    // ── Hair behind the head ──
    switch (c[3]) {
      case 5: // long
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(24, 30, 52, 62), const Radius.circular(24)), p(hair));
      case 6: // bob
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(25, 32, 50, 40), const Radius.circular(20)), p(hair));
      case 7: // afro
        canvas.drawCircle(const Offset(50, 36), 31, p(hair));
      case 10: // ponytail
        canvas.drawOval(const Rect.fromLTWH(64, 40, 18, 34), p(hair));
      case 9: // bun
        canvas.drawCircle(const Offset(50, 12), 9, p(hair));
      case 12: // braids
        for (final x in const [25.0, 75.0]) {
          for (var k = 0; k < 6; k++) {
            canvas.drawCircle(Offset(x, 46 + k * 7.0), 4.6, p(k.isEven ? hair : hairShade));
          }
        }
      case 17: // space buns
        canvas.drawCircle(const Offset(31, 19), 9, p(hair));
        canvas.drawCircle(const Offset(69, 19), 9, p(hair));
      case 19: // pigtails
        canvas.drawOval(const Rect.fromLTWH(12, 44, 14, 26), p(hair));
        canvas.drawOval(const Rect.fromLTWH(74, 44, 14, 26), p(hair));
      case 20: // dreads
        for (var k = 0; k < 7; k++) {
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(24 + k * 7.6, 30, 5.6, 48 + (k.isEven ? 6 : 0)), const Radius.circular(3)), p(k.isEven ? hair : hairShade));
        }
      case 23: // top knot
        canvas.drawCircle(const Offset(50, 13), 7, p(hair));
      case 24: // long waves
        final w = Path()..moveTo(23, 36)..lineTo(23, 84);
        for (var k = 0; k < 6; k++) {
          w.quadraticBezierTo(23 + k * 9.0 + 4.5, k.isEven ? 92 : 86, 23 + (k + 1) * 9.0, 88);
        }
        w..lineTo(77, 36)..close();
        canvas.drawPath(w, p(hair));
      case 25: // long curls
        for (var k = 0; k < 6; k++) {
          for (final x in const [25.0, 75.0]) {
            canvas.drawCircle(Offset(x + (k.isEven ? 0 : (x < 50 ? -2 : 2)), 40 + k * 8.0), 7, p(k.isEven ? hair : hairShade));
          }
        }
      case 26: // high ponytail
        canvas.drawPath(Path()..moveTo(58, 16)..quadraticBezierTo(86, 14, 82, 44)..quadraticBezierTo(80, 58, 74, 66)..quadraticBezierTo(76, 40, 62, 22)..close(), p(hair));
      case 27: // side braid
        for (var k = 0; k < 6; k++) {
          canvas.drawOval(Rect.fromCenter(center: Offset(27 - k * 0.6, 50 + k * 7.0), width: 9, height: 8), p(k.isEven ? hair : hairShade));
        }
      case 34: // wolf cut
        canvas.drawPath(Path()..moveTo(24, 36)..lineTo(22, 66)..lineTo(28, 62)..lineTo(30, 70)..lineTo(36, 64)..lineTo(64, 64)..lineTo(70, 70)..lineTo(72, 62)..lineTo(78, 66)..lineTo(76, 36)..close(), p(hair));
      case 35: // half up
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(24, 30, 52, 58), const Radius.circular(22)), p(hair));
        canvas.drawCircle(const Offset(50, 14), 6, p(hairShade));
      case 36: // long braids
        for (final x in const [24.0, 76.0]) {
          for (var k = 0; k < 8; k++) {
            canvas.drawOval(Rect.fromCenter(center: Offset(x, 44 + k * 6.5), width: 8, height: 7.5), p(k.isEven ? hair : hairShade));
          }
        }
      case 38: // long and straight
        canvas.drawRect(const Rect.fromLTWH(24, 34, 52, 60), p(hair));
      case 39: // messy bun
        canvas.drawCircle(const Offset(50, 13), 9, p(hair));
        canvas.drawCircle(const Offset(44, 10), 4, p(hairShade));
        canvas.drawLine(const Offset(58, 8), const Offset(64, 4), stroke..color = hair..strokeWidth = 1.6);
      case 40: // high pigtails
        canvas.drawPath(Path()..moveTo(30, 24)..quadraticBezierTo(8, 22, 12, 52)..quadraticBezierTo(18, 40, 30, 32)..close(), p(hair));
        canvas.drawPath(Path()..moveTo(70, 24)..quadraticBezierTo(92, 22, 88, 52)..quadraticBezierTo(82, 40, 70, 32)..close(), p(hair));
      case 43: // curly bob
        for (var k = 0; k < 7; k++) {
          canvas.drawCircle(Offset(27 + k * 7.6, 64 + (k.isEven ? 2.0 : 0)), 6, p(k.isEven ? hair : hairShade));
        }
        canvas.drawRect(const Rect.fromLTWH(24, 36, 52, 28), p(hair));
    }

    // ── Shoulders and outfit ──
    final body = Path()
      ..moveTo(12, 100)
      ..quadraticBezierTo(14, 74, 38, 70)
      ..lineTo(62, 70)
      ..quadraticBezierTo(86, 74, 88, 100)
      ..close();
    canvas.drawPath(body, p(outfit));
    // Every detail stays inside the shirt.
    canvas.save();
    canvas.clipPath(body);
    switch (c[12]) {
      case 1: // hoodie strings
        canvas.drawLine(const Offset(44, 74), const Offset(44, 86), stroke..color = Colors.white70..strokeWidth = 1.6);
        canvas.drawLine(const Offset(56, 74), const Offset(56, 86), stroke);
      case 2: // stripes
        for (var i = 0; i < 5; i++) {
          canvas.drawRect(Rect.fromLTWH(0, 76 + i * 6.0, 100, 2.6), p(Colors.white.withValues(alpha: 0.55)));
        }
      case 3: // collar
        final col = Path()..moveTo(38, 70)..lineTo(50, 82)..lineTo(44, 72)..close();
        final col2 = Path()..moveTo(62, 70)..lineTo(50, 82)..lineTo(56, 72)..close();
        canvas.drawPath(col, p(Colors.white));
        canvas.drawPath(col2, p(Colors.white));
      case 4: // star
        canvas.drawPath(_star(const Offset(50, 88), 7), p(Colors.white.withValues(alpha: 0.85)));
      case 5: // overalls straps
        canvas.drawRect(const Rect.fromLTWH(34, 70, 6, 30), p(Colors.white.withValues(alpha: 0.4)));
        canvas.drawRect(const Rect.fromLTWH(60, 70, 6, 30), p(Colors.white.withValues(alpha: 0.4)));
      case 6: // zip
        canvas.drawLine(const Offset(50, 72), const Offset(50, 100), stroke..color = Colors.black26..strokeWidth = 1.4);
      case 7: // scarf
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(34, 68, 32, 9), const Radius.circular(5)), p(Colors.white.withValues(alpha: 0.75)));
      case 8: // shirt and tie
        canvas.drawPath(Path()..moveTo(40, 70)..lineTo(50, 80)..lineTo(60, 70)..close(), p(Colors.white));
        canvas.drawPath(Path()..moveTo(48, 76)..lineTo(52, 76)..lineTo(54, 96)..lineTo(50, 100)..lineTo(46, 96)..close(), p(outfitShade));
      case 9: // dress with straps
        canvas.drawPath(Path()..moveTo(30, 70)..quadraticBezierTo(50, 86, 70, 70)..lineTo(30, 70)..close(), p(skin));
        canvas.drawLine(const Offset(36, 70), const Offset(38, 78), stroke..color = outfitShade..strokeWidth = 2.2);
        canvas.drawLine(const Offset(64, 70), const Offset(62, 78), stroke);
      case 10: // jersey
        canvas.drawRect(const Rect.fromLTWH(0, 70, 100, 3), p(Colors.white.withValues(alpha: 0.7)));
        final tp = TextPainter(text: const TextSpan(text: '7', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)), textDirection: TextDirection.ltr)..layout();
        tp.paint(canvas, Offset(50 - tp.width / 2, 78));
      case 11: // turtleneck
        canvas.drawRect(const Rect.fromLTWH(0, 70, 100, 30), p(outfit));
        for (var i = 0; i < 4; i++) {
          canvas.drawLine(Offset(20 + i * 20.0, 78), Offset(20 + i * 20.0, 100), stroke..color = outfitShade..strokeWidth = 1.2);
        }
      case 12: // polka dots
        for (var y = 74.0; y < 100; y += 8) {
          for (var x = (y ~/ 8).isEven ? 14.0 : 18.0; x < 90; x += 8) {
            canvas.drawCircle(Offset(x, y), 1.8, p(Colors.white.withValues(alpha: 0.75)));
          }
        }
      case 13: // checks
        for (var x = 10.0; x < 92; x += 8) {
          canvas.drawRect(Rect.fromLTWH(x, 70, 3, 30), p(Colors.black.withValues(alpha: 0.18)));
        }
        for (var y = 74.0; y < 100; y += 8) {
          canvas.drawRect(Rect.fromLTWH(0, y, 100, 3), p(Colors.black.withValues(alpha: 0.18)));
        }
      case 14: // tie-dye
        for (var k = 5; k >= 1; k--) {
          canvas.drawCircle(const Offset(50, 92), k * 9.0, p(HSVColor.fromAHSV(1, (k * 60.0) % 360, 0.55, 0.95).toColor().withValues(alpha: 0.55)));
        }
      case 15: // suit
        canvas.drawPath(Path()..moveTo(42, 70)..lineTo(50, 92)..lineTo(58, 70)..close(), p(Colors.white));
        canvas.drawPath(Path()..moveTo(49, 76)..lineTo(51, 76)..lineTo(52.5, 90)..lineTo(50, 93)..lineTo(47.5, 90)..close(), p(const Color(0xFF9B2226)));
        canvas.drawPath(Path()..moveTo(38, 70)..lineTo(46, 88)..lineTo(42, 70)..close(), p(outfitShade));
        canvas.drawPath(Path()..moveTo(62, 70)..lineTo(54, 88)..lineTo(58, 70)..close(), p(outfitShade));
      case 16: // hoodie with a pocket
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(36, 86, 28, 12), const Radius.circular(3)), p(outfitShade));
        canvas.drawPath(Path()..moveTo(34, 70)..quadraticBezierTo(50, 82, 66, 70), stroke..color = outfitShade..strokeWidth = 3);
      case 17: // leather jacket
        canvas.drawRect(const Rect.fromLTWH(0, 70, 100, 30), p(const Color(0xFF1C1B1F)));
        canvas.drawPath(Path()..moveTo(42, 70)..lineTo(50, 86)..lineTo(58, 70)..close(), p(outfit));
        canvas.drawLine(const Offset(50, 86), const Offset(50, 100), stroke..color = const Color(0xFFC0C0C0)..strokeWidth = 1);
        canvas.drawPath(Path()..moveTo(38, 70)..lineTo(46, 84)..lineTo(40, 86), stroke..color = const Color(0xFF3A3A3F)..strokeWidth = 1.6);
        canvas.drawPath(Path()..moveTo(62, 70)..lineTo(54, 84)..lineTo(60, 86), stroke);
      case 18: // heart sweater
        canvas.drawPath(_heart(const Offset(50, 86), 6), p(Colors.white.withValues(alpha: 0.85)));
        canvas.drawRect(const Rect.fromLTWH(0, 96, 100, 4), p(outfitShade));
      case 19: // tank top
        canvas.drawPath(Path()..moveTo(14, 100)..quadraticBezierTo(16, 76, 34, 72)..lineTo(36, 100)..close(), p(skin));
        canvas.drawPath(Path()..moveTo(86, 100)..quadraticBezierTo(84, 76, 66, 72)..lineTo(64, 100)..close(), p(skin));
        canvas.drawPath(Path()..moveTo(38, 70)..quadraticBezierTo(50, 80, 62, 70), stroke..color = outfitShade..strokeWidth = 1.6);
      case 20: // wrap
        canvas.drawPath(Path()..moveTo(38, 70)..lineTo(62, 100)..lineTo(54, 100)..lineTo(34, 74)..close(), p(outfitShade));
        canvas.drawRect(const Rect.fromLTWH(0, 88, 100, 5), p(const Color(0xFFFFD60A).withValues(alpha: 0.85)));
      case 21: // denim jacket
        canvas.drawRect(const Rect.fromLTWH(0, 70, 100, 30), p(const Color(0xFF457B9D)));
        canvas.drawPath(Path()..moveTo(42, 70)..lineTo(50, 84)..lineTo(58, 70)..close(), p(outfit));
        for (final x in const [32.0, 68.0]) {
          canvas.drawRect(Rect.fromCenter(center: Offset(x, 84), width: 10, height: 6), stroke..color = const Color(0xFFF1FAEE).withValues(alpha: 0.6)..strokeWidth = 0.8);
        }
        canvas.drawLine(const Offset(50, 84), const Offset(50, 100), stroke);
      case 22: // lab coat
        canvas.drawRect(const Rect.fromLTWH(0, 70, 100, 30), p(Colors.white));
        canvas.drawPath(Path()..moveTo(42, 70)..lineTo(50, 88)..lineTo(58, 70)..close(), p(outfit));
        canvas.drawLine(const Offset(50, 88), const Offset(50, 100), stroke..color = const Color(0xFFCCCCCC)..strokeWidth = 1);
        canvas.drawRect(const Rect.fromLTWH(60, 84, 8, 6), stroke);
        canvas.drawLine(const Offset(62, 83), const Offset(62, 87), stroke..color = const Color(0xFF3A86FF)..strokeWidth = 1.2);
      case 23: // track jacket
        for (final x in const [20.0, 80.0]) {
          for (var k = -1; k <= 1; k++) {
            canvas.drawLine(Offset(x + k * 3.0, 76), Offset(x + k * 3.0 + (x < 50 ? -6 : 6), 100), stroke..color = Colors.white..strokeWidth = 1.4);
          }
        }
        canvas.drawLine(const Offset(50, 72), const Offset(50, 100), stroke..color = outfitShade..strokeWidth = 1.4);
      case 24: // raincoat
        canvas.drawRect(const Rect.fromLTWH(0, 70, 100, 30), p(const Color(0xFFFFD60A)));
        canvas.drawPath(Path()..moveTo(32, 70)..quadraticBezierTo(50, 78, 68, 70), stroke..color = const Color(0xFFE0B800)..strokeWidth = 4);
        for (final y in const [82.0, 90.0, 98.0]) {
          canvas.drawCircle(Offset(46, y), 1.3, p(const Color(0xFF1C1B1F)));
        }
      case 25: // sailor collar
        canvas.drawPath(Path()..moveTo(30, 70)..lineTo(50, 90)..lineTo(70, 70)..lineTo(62, 70)..lineTo(50, 82)..lineTo(38, 70)..close(), p(const Color(0xFF1D3557)));
        canvas.drawPath(Path()..moveTo(46, 86)..lineTo(54, 86)..lineTo(50, 94)..close(), p(const Color(0xFFE63946)));
      case 26: // vest over a shirt
        canvas.drawRect(const Rect.fromLTWH(0, 70, 100, 30), p(Colors.white));
        canvas.drawPath(Path()..moveTo(14, 100)..quadraticBezierTo(16, 74, 38, 70)..lineTo(48, 96)..lineTo(48, 100)..close(), p(outfit));
        canvas.drawPath(Path()..moveTo(86, 100)..quadraticBezierTo(84, 74, 62, 70)..lineTo(52, 96)..lineTo(52, 100)..close(), p(outfit));
      case 27: // lightning
        canvas.drawPath(Path()..moveTo(54, 74)..lineTo(44, 88)..lineTo(50, 88)..lineTo(46, 100)..lineTo(58, 84)..lineTo(52, 84)..close(), p(const Color(0xFFFFD60A)));
      case 28: // flannel
        for (var x = 6.0; x < 100; x += 10) {
          canvas.drawRect(Rect.fromLTWH(x, 70, 4, 30), p(Colors.black.withValues(alpha: 0.22)));
        }
        for (var y = 74.0; y < 100; y += 10) {
          canvas.drawRect(Rect.fromLTWH(0, y, 100, 4), p(Colors.black.withValues(alpha: 0.22)));
        }
        canvas.drawLine(const Offset(50, 72), const Offset(50, 100), stroke..color = Colors.white54..strokeWidth = 1);
      case 29: // puffer
        for (var y = 76.0; y < 100; y += 7) {
          canvas.drawLine(Offset(0, y), Offset(100, y), stroke..color = outfitShade..strokeWidth = 1.4);
        }
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(34, 66, 32, 9), const Radius.circular(4.5)), p(outfitShade));
    }
    canvas.restore();

    // Neck.
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(43, 60, 14, 16), const Radius.circular(5)), p(skinShade));
    if (c[12] == 11) canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(40, 64, 20, 9), const Radius.circular(4)), p(outfitShade));

    // ── Necklace ──
    switch (c[18]) {
      case 1: // gold chain
        canvas.drawArc(const Rect.fromLTWH(38, 58, 24, 18), 0.3, math.pi - 0.6, false, stroke..color = const Color(0xFFFFC300)..strokeWidth = 1.3);
      case 2: // pearls
        for (var k = 0; k <= 8; k++) {
          final a = 0.3 + k * (math.pi - 0.6) / 8;
          canvas.drawCircle(Offset(50 + 12 * math.cos(a), 67 + 9 * math.sin(a)), 1.3, p(Colors.white));
        }
      case 3: // choker
        canvas.drawRect(const Rect.fromLTWH(43, 66, 14, 3), p(const Color(0xFF1C1B1F)));
      case 4: // bow tie
        canvas.drawPath(Path()..moveTo(50, 73)..lineTo(43, 69)..lineTo(43, 77)..close(), p(const Color(0xFFD62828)));
        canvas.drawPath(Path()..moveTo(50, 73)..lineTo(57, 69)..lineTo(57, 77)..close(), p(const Color(0xFFD62828)));
        canvas.drawCircle(const Offset(50, 73), 1.6, p(const Color(0xFF9B2226)));
      case 5: // heart pendant
        canvas.drawArc(const Rect.fromLTWH(40, 58, 20, 16), 0.3, math.pi - 0.6, false, stroke..color = const Color(0xFFFFC300)..strokeWidth = 1);
        canvas.drawPath(_heart(const Offset(50, 75), 2.4), p(const Color(0xFFFF2D6F)));
      case 6: // star pendant
        canvas.drawArc(const Rect.fromLTWH(40, 58, 20, 16), 0.3, math.pi - 0.6, false, stroke..color = const Color(0xFFC0C0C0)..strokeWidth = 1);
        canvas.drawPath(_star(const Offset(50, 76), 3), p(const Color(0xFFFFD60A)));
      case 7: // tooth
        canvas.drawArc(const Rect.fromLTWH(40, 58, 20, 16), 0.3, math.pi - 0.6, false, stroke..color = const Color(0xFF6D4C41)..strokeWidth = 1);
        canvas.drawPath(Path()..moveTo(48, 73)..lineTo(52, 73)..lineTo(50, 79)..close(), p(Colors.white));
      case 8: // beads
        const beads = [Color(0xFFFF4D6D), Color(0xFFFFD60A), Color(0xFF3A86FF), Color(0xFF06D6A0)];
        for (var k = 0; k <= 10; k++) {
          final a = 0.3 + k * (math.pi - 0.6) / 10;
          canvas.drawCircle(Offset(50 + 12 * math.cos(a), 67 + 9 * math.sin(a)), 1.4, p(beads[k % beads.length]));
        }
      case 9: // lanyard
        canvas.drawPath(Path()..moveTo(40, 70)..lineTo(48, 86)..moveTo(60, 70)..lineTo(52, 86), stroke..color = const Color(0xFF3A86FF)..strokeWidth = 1.6);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(44, 86, 12, 9), const Radius.circular(1.5)), p(Colors.white));
        canvas.drawRect(const Rect.fromLTWH(46, 88, 4, 4), p(const Color(0xFFB0B7C3)));
      case 10: // medal
        canvas.drawPath(Path()..moveTo(42, 70)..lineTo(48, 82)..lineTo(52, 82)..lineTo(58, 70), stroke..color = const Color(0xFFE63946)..strokeWidth = 2);
        canvas.drawCircle(const Offset(50, 85), 4, p(const Color(0xFFFFC300)));
        canvas.drawPath(_star(const Offset(50, 85), 2), p(const Color(0xFFE0A800)));
      case 11: // crystal
        canvas.drawArc(const Rect.fromLTWH(40, 58, 20, 16), 0.3, math.pi - 0.6, false, stroke..color = const Color(0xFFC0C0C0)..strokeWidth = 0.9);
        canvas.drawPath(Path()..moveTo(50, 72)..lineTo(52.4, 75.5)..lineTo(50, 80)..lineTo(47.6, 75.5)..close(), p(const Color(0xFFB388FF)));
    }

    // ── Ears and head ──
    canvas.drawCircle(const Offset(27, 48), 5, p(skin));
    canvas.drawCircle(const Offset(73, 48), 5, p(skin));
    final headRect = switch (c[2]) {
      1 => const Rect.fromLTWH(28, 24, 44, 50), // oval
      2 => const Rect.fromLTWH(27, 28, 46, 44), // squarer
      4 => const Rect.fromLTWH(29, 22, 42, 54), // long
      5 => const Rect.fromLTWH(25, 28, 50, 44), // wide
      _ => const Rect.fromLTWH(27, 26, 46, 46), // round, heart-ish
    };
    final head = c[2] == 2
        ? RRect.fromRectAndRadius(headRect, const Radius.circular(14))
        : RRect.fromRectAndRadius(headRect, Radius.circular(c[2] == 1 || c[2] == 4 ? 23 : 22));
    switch (c[2]) {
      case 6: // heart
        canvas.drawPath(Path()..moveTo(27, 44)..quadraticBezierTo(26, 25, 50, 25)..quadraticBezierTo(74, 25, 73, 44)..quadraticBezierTo(72, 62, 50, 75)..quadraticBezierTo(28, 62, 27, 44)..close(), p(skin));
      case 7: // diamond
        canvas.drawPath(Path()..moveTo(50, 24)..quadraticBezierTo(66, 26, 73, 46)..quadraticBezierTo(68, 66, 50, 74)..quadraticBezierTo(32, 66, 27, 46)..quadraticBezierTo(34, 26, 50, 24)..close(), p(skin));
      case 8: // full cheeks
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(24, 27, 52, 47), const Radius.circular(24)), p(skin));
        canvas.drawOval(const Rect.fromLTWH(24, 44, 18, 22), p(skin));
        canvas.drawOval(const Rect.fromLTWH(58, 44, 18, 22), p(skin));
      case 9: // pointed chin
        canvas.drawPath(Path()..moveTo(27, 44)..quadraticBezierTo(27, 24, 50, 24)..quadraticBezierTo(73, 24, 73, 44)..quadraticBezierTo(73, 64, 50, 76)..quadraticBezierTo(27, 64, 27, 44)..close(), p(skin));
      default:
        canvas.drawRRect(head, p(skin));
    }

    // ── Earrings ──
    switch (c[17]) {
      case 1:
        canvas.drawCircle(const Offset(26, 53), 1.6, p(const Color(0xFFFFC300)));
        canvas.drawCircle(const Offset(74, 53), 1.6, p(const Color(0xFFFFC300)));
      case 2:
        canvas.drawCircle(const Offset(26, 56), 3.2, stroke..color = const Color(0xFFFFC300)..strokeWidth = 1.2);
        canvas.drawCircle(const Offset(74, 56), 3.2, stroke);
      case 3:
        for (final x in const [26.0, 74.0]) {
          canvas.drawLine(Offset(x, 53), Offset(x, 57), stroke..color = const Color(0xFFC0C0C0)..strokeWidth = 0.9);
          canvas.drawOval(Rect.fromCenter(center: Offset(x, 59), width: 3, height: 4.4), p(const Color(0xFF3A86FF)));
        }
      case 4:
        canvas.drawPath(_star(const Offset(26, 55), 2.6), p(const Color(0xFFFFD60A)));
        canvas.drawPath(_star(const Offset(74, 55), 2.6), p(const Color(0xFFFFD60A)));
      case 5:
        canvas.drawCircle(const Offset(26, 54), 1.9, p(Colors.white));
        canvas.drawCircle(const Offset(74, 54), 1.9, p(Colors.white));
      case 6: // big hoops
        canvas.drawCircle(const Offset(25, 59), 5.4, stroke..color = const Color(0xFFFFC300)..strokeWidth = 1.3);
        canvas.drawCircle(const Offset(75, 59), 5.4, stroke);
      case 7: // hearts
        canvas.drawPath(_heart(const Offset(26, 54.5), 2), p(const Color(0xFFFF2D6F)));
        canvas.drawPath(_heart(const Offset(74, 54.5), 2), p(const Color(0xFFFF2D6F)));
      case 8: // moon and star
        canvas.drawCircle(const Offset(26, 56), 2.4, p(const Color(0xFFFFD60A)));
        canvas.drawCircle(const Offset(27.2, 55.2), 2, p(skin));
        canvas.drawPath(_star(const Offset(74, 56), 2.6), p(const Color(0xFFFFD60A)));
      case 9: // feathers
        for (final x in const [26.0, 74.0]) {
          canvas.drawLine(Offset(x, 53), Offset(x, 56), stroke..color = const Color(0xFFC0C0C0)..strokeWidth = 0.8);
          canvas.drawOval(Rect.fromCenter(center: Offset(x, 61), width: 3.4, height: 9), p(const Color(0xFF2EC4B6)));
          canvas.drawLine(Offset(x, 57), Offset(x, 65), stroke..color = Colors.white70..strokeWidth = 0.5);
        }
      case 10: // pearl drops
        for (final x in const [26.0, 74.0]) {
          canvas.drawLine(Offset(x, 53), Offset(x, 57), stroke..color = const Color(0xFFFFC300)..strokeWidth = 0.8);
          canvas.drawCircle(Offset(x, 58.6), 1.9, p(Colors.white));
        }
      case 11: // crosses
        for (final x in const [26.0, 74.0]) {
          canvas.drawLine(Offset(x, 54), Offset(x, 60), stroke..color = const Color(0xFFC0C0C0)..strokeWidth = 1);
          canvas.drawLine(Offset(x - 1.8, 56), Offset(x + 1.8, 56), stroke);
        }
    }

    // ── Extras: freckles, blush, mole, ears ──
    switch (c[14]) {
      case 1:
        for (final o in const [Offset(40, 54), Offset(44, 57), Offset(36, 57), Offset(60, 54), Offset(56, 57), Offset(64, 57)]) {
          canvas.drawCircle(o, 0.9, p(skinShade));
        }
      case 2:
        canvas.drawCircle(const Offset(36, 56), 4.5, p(const Color(0xFFFF7B9C).withValues(alpha: 0.45)));
        canvas.drawCircle(const Offset(64, 56), 4.5, p(const Color(0xFFFF7B9C).withValues(alpha: 0.45)));
      case 3:
        canvas.drawCircle(const Offset(61, 61), 1.1, p(const Color(0xFF3A2A22)));
      case 4:
        canvas.drawCircle(const Offset(26, 54), 2.2, p(const Color(0xFFFFD700)));
        canvas.drawCircle(const Offset(74, 54), 2.2, p(const Color(0xFFFFD700)));
      case 5:
        canvas.drawLine(const Offset(34, 48), const Offset(38, 51), stroke..color = const Color(0xFFFF4D6D)..strokeWidth = 1.4);
      case 6:
        canvas.drawCircle(const Offset(50, 38), 1.2, p(const Color(0xFFFF4D6D))); // a dot on the forehead
      case 7: // face paint
        for (final x in const [36.0, 64.0]) {
          canvas.drawLine(Offset(x - 3, 54), Offset(x + 3, 54), stroke..color = const Color(0xFF3A86FF)..strokeWidth = 1.6);
          canvas.drawLine(Offset(x - 3, 57), Offset(x + 3, 57), stroke..color = const Color(0xFFFF4D6D));
        }
      case 8: // sparkles
        canvas.drawPath(_star(const Offset(33, 41), 2.4, inner: 0.3), p(Colors.white));
        canvas.drawPath(_star(const Offset(68, 54), 1.8, inner: 0.3), p(Colors.white));
      case 9: // a tear
        canvas.drawPath(Path()..moveTo(42, 51)..quadraticBezierTo(39.5, 55.5, 42, 56.5)..quadraticBezierTo(44.5, 55.5, 42, 51)..close(), p(const Color(0xFF7FD1FF)));
    }

    // ── Cheeks ──
    switch (c[22]) {
      case 1: // rosy
        for (final x in const [35.0, 65.0]) {
          canvas.drawCircle(Offset(x, 57), 6, p(const Color(0xFFFF6F91).withValues(alpha: 0.32)));
        }
      case 2: // lots of freckles
        for (var k = 0; k < 14; k++) {
          final side = k.isEven ? 1.0 : -1.0;
          canvas.drawCircle(Offset(50 + side * (8 + (k * 7 % 9)), 52 + (k * 5 % 7)), 0.8, p(skinShade));
        }
      case 3: // hearts
        canvas.drawPath(_heart(const Offset(34, 57), 2.6), p(const Color(0xFFFF4D8D).withValues(alpha: 0.8)));
        canvas.drawPath(_heart(const Offset(66, 57), 2.6), p(const Color(0xFFFF4D8D).withValues(alpha: 0.8)));
      case 4: // stars
        canvas.drawPath(_star(const Offset(34, 57), 3), p(const Color(0xFFFFD60A)));
        canvas.drawPath(_star(const Offset(66, 57), 3), p(const Color(0xFFFFD60A)));
      case 5: // dimples
        canvas.drawArc(Rect.fromCenter(center: const Offset(40, 62), width: 3, height: 3), 0, math.pi, false, stroke..color = skinShade..strokeWidth = 1);
        canvas.drawArc(Rect.fromCenter(center: const Offset(60, 62), width: 3, height: 3), 0, math.pi, false, stroke);
    }

    // ── Face paint ──
    switch (c[25]) {
      case 1: // tiger stripes
        for (final x in const [30.0, 70.0]) {
          final d = x < 50 ? 1.0 : -1.0;
          for (var k = 0; k < 3; k++) {
            canvas.drawPath(Path()..moveTo(x, 50 + k * 4.0)..lineTo(x + d * 7, 51.5 + k * 4.0)..lineTo(x, 53 + k * 4.0)..close(), p(const Color(0xFF1C1B1F).withValues(alpha: 0.85)));
          }
        }
      case 2: // sport stripes
        for (final x in const [36.0, 64.0]) {
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, 56), width: 8, height: 2.2), const Radius.circular(1)), p(const Color(0xFF3A86FF)));
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, 59), width: 8, height: 2.2), const Radius.circular(1)), p(Colors.white));
        }
      case 3: // a heart
        canvas.drawPath(_heart(const Offset(65, 56), 3.6), p(const Color(0xFFFF2D6F)));
      case 4: // butterfly
        for (final x in const [40.0, 60.0]) {
          final d = x < 50 ? -1.0 : 1.0;
          canvas.drawOval(Rect.fromCenter(center: Offset(x + d * 4, 44), width: 9, height: 11), p(const Color(0xFFC77DFF).withValues(alpha: 0.55)));
          canvas.drawOval(Rect.fromCenter(center: Offset(x + d * 3, 53), width: 7, height: 7), p(const Color(0xFF4FD1C5).withValues(alpha: 0.55)));
        }
      case 5: // clown diamonds
        for (final x in const [40.0, 60.0]) {
          canvas.drawPath(Path()..moveTo(x, 40)..lineTo(x + 2.6, 47)..lineTo(x, 54)..lineTo(x - 2.6, 47)..close(), p(const Color(0xFF3A86FF).withValues(alpha: 0.75)));
        }
      case 6: // lines
        for (final x in const [33.0, 67.0]) {
          canvas.drawLine(Offset(x, 50), Offset(x, 60), stroke..color = const Color(0xFFD62828)..strokeWidth = 1.6);
          canvas.drawLine(Offset(x + (x < 50 ? 3 : -3), 51), Offset(x + (x < 50 ? 3 : -3), 59), stroke);
        }
      case 7: // glitter
        for (var k = 0; k < 12; k++) {
          canvas.drawCircle(Offset(34 + (k * 13 % 33).toDouble(), 50 + (k * 7 % 9).toDouble()), 0.7, p(k.isEven ? Colors.white : const Color(0xFFFFD60A)));
        }
    }

    // ── Eyes ──
    final iris = pzColour(15, c[15]);
    final coloured = c[15] != 0;
    void eye(double x, double y, {bool right = false}) {
      switch (c[5]) {
        case 0:
          canvas.drawCircle(Offset(x, y), 2.6, p(coloured ? iris : ink));
        case 1:
          canvas.drawCircle(Offset(x, y), 4.4, p(Colors.white));
          canvas.drawCircle(Offset(x + (right ? -0.6 : 0.6), y + 0.6), 2.4, p(coloured ? iris : ink));
          if (coloured) canvas.drawCircle(Offset(x + (right ? -0.6 : 0.6), y + 0.6), 1.1, p(ink));
        case 2:
          canvas.drawArc(Rect.fromCenter(center: Offset(x, y + 1), width: 8, height: 7), math.pi, math.pi, false, stroke..color = ink..strokeWidth = 1.9);
        case 3:
          canvas.drawLine(Offset(x - 3.6, y), Offset(x + 3.6, y), stroke..color = ink..strokeWidth = 1.9);
        case 4:
          if (right) {
            canvas.drawArc(Rect.fromCenter(center: Offset(x, y + 1), width: 8, height: 7), math.pi, math.pi, false, stroke..color = ink..strokeWidth = 1.9);
          } else {
            canvas.drawCircle(Offset(x, y), 2.6, p(coloured ? iris : ink));
          }
        case 5:
          canvas.drawCircle(Offset(x, y), 4.2, p(coloured ? iris : ink));
          canvas.drawCircle(Offset(x - 1.2, y - 1.2), 1.3, p(Colors.white));
          canvas.drawCircle(Offset(x + 1.2, y + 1), 0.7, p(Colors.white));
        case 6:
          canvas.drawPath(_heart(Offset(x, y), 2.8), p(const Color(0xFFFF2D6F)));
        case 8: // lashes
          canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: 5.4, height: 7.4), p(coloured ? iris : ink));
          canvas.drawCircle(Offset(x - 0.8, y - 1.4), 1, p(Colors.white));
          final d = right ? 1.0 : -1.0;
          stroke..color = ink..strokeWidth = 1.1;
          for (var k = 0; k < 3; k++) {
            canvas.drawLine(Offset(x + d * (1.4 + k * 1.2), y - 3.2 + k * 0.9), Offset(x + d * (3.6 + k * 1.4), y - 5.2 + k * 1.3), stroke);
          }
        case 9: // sleepy
          canvas.drawArc(Rect.fromCenter(center: Offset(x, y), width: 8, height: 6), 0, math.pi, true, p(coloured ? iris : ink));
          canvas.drawLine(Offset(x - 4.4, y), Offset(x + 4.4, y), stroke..color = ink..strokeWidth = 1.6);
        case 10: // star eyes
          canvas.drawPath(_star(Offset(x, y), 4.6), p(const Color(0xFFFFC300)));
        case 11: // big and bright
          canvas.drawCircle(Offset(x, y), 4.8, p(Colors.white));
          canvas.drawCircle(Offset(x, y + 0.4), 3.2, p(coloured ? iris : const Color(0xFF3A86FF)));
          canvas.drawCircle(Offset(x, y + 0.4), 1.5, p(ink));
          canvas.drawCircle(Offset(x - 1.1, y - 1), 1, p(Colors.white));
        case 12: // cross
          canvas.drawCircle(Offset(x, y), 2.8, p(coloured ? iris : ink));
          final d = right ? -1.0 : 1.0;
          canvas.drawLine(Offset(x - 4 * d, y - 4.4), Offset(x + 4 * d, y - 2.2), stroke..color = ink..strokeWidth = 1.8);
        case 13: // sparkly
          canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: 6.4, height: 8.4), p(coloured ? iris : ink));
          canvas.drawCircle(Offset(x - 1.2, y - 1.8), 1.4, p(Colors.white));
          canvas.drawCircle(Offset(x + 1.3, y + 1.6), 0.8, p(Colors.white));
          canvas.drawPath(_star(Offset(x + (right ? 5 : -5), y - 4.5), 1.6, inner: 0.35), p(Colors.white));
        case 14: // cat
          final eyeShape = Path()..moveTo(x - 4.6, y)..quadraticBezierTo(x, y - 4.6, x + 4.6, y)..quadraticBezierTo(x, y + 4.6, x - 4.6, y)..close();
          canvas.drawPath(eyeShape, p(coloured ? iris : const Color(0xFF9ACD32)));
          canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: 1.4, height: 6), p(ink));
        case 15: // dizzy
          final sp = Path()..moveTo(x, y);
          for (var k = 1; k <= 14; k++) {
            final a = k * 0.75, r = k * 0.3;
            sp.lineTo(x + r * math.cos(a), y + r * math.sin(a));
          }
          canvas.drawPath(sp, stroke..color = ink..strokeWidth = 1.1);
        case 16: // X
          canvas.drawLine(Offset(x - 3, y - 3), Offset(x + 3, y + 3), stroke..color = ink..strokeWidth = 1.8);
          canvas.drawLine(Offset(x + 3, y - 3), Offset(x - 3, y + 3), stroke);
        case 17: // teary
          canvas.drawCircle(Offset(x, y), 4.4, p(Colors.white));
          canvas.drawCircle(Offset(x, y + 0.6), 3, p(coloured ? iris : ink));
          canvas.drawCircle(Offset(x - 1, y - 0.6), 1.1, p(Colors.white));
          canvas.drawArc(Rect.fromCenter(center: Offset(x, y + 1), width: 9.4, height: 8), 0.2, math.pi - 0.4, false, stroke..color = const Color(0xFF7FD1FF)..strokeWidth = 1.4);
        case 18: // side glance
          canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: 9, height: 6.4), p(Colors.white));
          canvas.drawCircle(Offset(x + 2.2, y + 0.3), 2.3, p(coloured ? iris : ink));
          canvas.drawLine(Offset(x - 4.6, y - 2.4), Offset(x + 4.6, y - 2.4), stroke..color = ink..strokeWidth = 1.3);
        case 19: // happy closed, with lashes
          canvas.drawArc(Rect.fromCenter(center: Offset(x, y + 1.5), width: 8, height: 6), math.pi + 0.15, math.pi - 0.3, false, stroke..color = ink..strokeWidth = 1.8);
          final d = right ? 1.0 : -1.0;
          canvas.drawLine(Offset(x + d * 3.6, y + 0.4), Offset(x + d * 5.4, y - 1.2), stroke..strokeWidth = 1.1);
        case 20: // surprised
          canvas.drawCircle(Offset(x, y), 4.6, p(Colors.white));
          canvas.drawCircle(Offset(x, y), 4.6, stroke..color = ink..strokeWidth = 0.9);
          canvas.drawCircle(Offset(x, y), 1.3, p(coloured ? iris : ink));
        case 21: // gems
          canvas.drawPath(Path()..moveTo(x, y - 4.6)..lineTo(x + 4, y)..lineTo(x, y + 4.6)..lineTo(x - 4, y)..close(), p(coloured ? iris : const Color(0xFF00C2E0)));
          canvas.drawPath(Path()..moveTo(x, y - 4.6)..lineTo(x + 1.4, y)..lineTo(x, y + 4.6)..lineTo(x - 1.4, y)..close(), p(Colors.white.withValues(alpha: 0.45)));
        default:
          canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: 5.4, height: 8), p(coloured ? iris : ink));
          canvas.drawCircle(Offset(x - 0.8, y - 1.6), 1.1, p(Colors.white));
      }
    }
    eye(40, 47);
    eye(60, 47, right: true);

    // ── Lashes ──
    const y0 = 47.0;
    if (c[23] != 0) {
      stroke..color = ink..strokeWidth = 1.05;
      for (final x in const [40.0, 60.0]) {
        final d = x < 50 ? -1.0 : 1.0;
        switch (c[23]) {
          case 1: // short
            for (var k = 0; k < 3; k++) {
              canvas.drawLine(Offset(x + d * (1 + k * 1.4), y0 - 3.6 + k * 0.4), Offset(x + d * (1.6 + k * 1.8), y0 - 5.4 + k * 0.6), stroke);
            }
          case 2: // long
            for (var k = 0; k < 4; k++) {
              canvas.drawLine(Offset(x + d * (0.6 + k * 1.3), y0 - 3.8 + k * 0.5), Offset(x + d * (1.8 + k * 2.1), y0 - 7 + k * 1.1), stroke);
            }
          case 3: // under
            for (var k = 0; k < 3; k++) {
              canvas.drawLine(Offset(x - 2 + k * 2.0, y0 + 4), Offset(x - 2.4 + k * 2.4, y0 + 5.8), stroke..strokeWidth = 0.8);
            }
            stroke.strokeWidth = 1.05;
          case 4: // dramatic wing
            canvas.drawPath(Path()..moveTo(x - d * 4, y0 - 3.4)..quadraticBezierTo(x, y0 - 5.2, x + d * 4.4, y0 - 3)..lineTo(x + d * 7, y0 - 5.4), stroke..strokeWidth = 1.6);
            stroke.strokeWidth = 1.05;
        }
      }
    }

    // ── Brows ──
    stroke..color = hairShade..strokeWidth = 1.9;
    void brow(double x, bool right) {
      final dir = right ? -1.0 : 1.0;
      switch (c[6]) {
        case 0:
          canvas.drawLine(Offset(x - 4, 40.5), Offset(x + 4, 40.5), stroke);
        case 1:
          canvas.drawLine(Offset(x - 4, 41 + dir * 1.4), Offset(x + 4, 41 - dir * 1.4), stroke);
        case 2:
          canvas.drawLine(Offset(x - 4, 39.4 - dir * 1.4), Offset(x + 4, 39.4 + dir * 1.4), stroke);
        case 3:
          canvas.drawArc(Rect.fromCenter(center: Offset(x, 42), width: 9, height: 6), math.pi, math.pi, false, stroke);
        case 4:
          canvas.drawLine(Offset(x - 4, 40), Offset(x + 4, 40), stroke..strokeWidth = 3.2);
          stroke.strokeWidth = 1.9;
        case 6: // thick arch
          canvas.drawArc(Rect.fromCenter(center: Offset(x, 42.5), width: 10, height: 7), math.pi + 0.2, math.pi - 0.4, false, stroke..strokeWidth = 3);
          stroke.strokeWidth = 1.9;
        case 8: // worried
          canvas.drawPath(Path()..moveTo(x - 4 * dir, 40)..quadraticBezierTo(x, 41.5, x + 4 * dir, 38), stroke);
        case 9: // cross and thick
          canvas.drawLine(Offset(x - 4.5, 39 + dir * 2.2), Offset(x + 4.5, 41.5 - dir * 2.2), stroke..strokeWidth = 3.4);
          stroke.strokeWidth = 1.9;
        case 10: // thin and high
          canvas.drawArc(Rect.fromCenter(center: Offset(x, 40.5), width: 10, height: 5), math.pi + 0.3, math.pi - 0.6, false, stroke..strokeWidth = 1.1);
          stroke.strokeWidth = 1.9;
        case 11: // dots
          canvas.drawOval(Rect.fromCenter(center: Offset(x + dir * 1.4, 39.6), width: 4, height: 2.6), p(hairShade));
        case 12: // bushy
          for (var k = 0; k < 4; k++) {
            canvas.drawCircle(Offset(x - 3.6 + k * 2.4, 40.2 + (k.isEven ? 0 : -0.6)), 1.7, p(hairShade));
          }
        case 13: // with a gap
          canvas.drawLine(Offset(x - 4, 40.5), Offset(x - 0.6, 40.5), stroke);
          canvas.drawLine(Offset(x + 1.4, 40.5), Offset(x + 4, 40.5), stroke);
        default:
          break;
      }
    }
    if (c[6] == 7) {
      // one brow
      canvas.drawLine(const Offset(35, 40.5), const Offset(65, 40.5), stroke..strokeWidth = 2.6);
      stroke.strokeWidth = 1.9;
    } else {
      brow(40, false);
      brow(60, true);
    }

    // ── Nose ──
    stroke..color = skinShade..strokeWidth = 1.5;
    switch (c[7]) {
      case 0:
        canvas.drawLine(const Offset(50, 50), const Offset(48.6, 55.5), stroke);
        canvas.drawLine(const Offset(48.6, 55.5), const Offset(51.4, 55.5), stroke);
      case 1:
        canvas.drawCircle(const Offset(50, 55), 1.5, p(skinShade));
      case 2:
        canvas.drawArc(Rect.fromCenter(center: const Offset(50, 54.5), width: 6, height: 4), 0, math.pi, false, stroke);
      case 4: // round
        canvas.drawCircle(const Offset(50, 54), 3, p(skinShade));
        canvas.drawCircle(const Offset(49, 53), 0.9, p(Colors.white.withValues(alpha: 0.5)));
      case 5: // pointed
        canvas.drawPath(Path()..moveTo(50, 48)..lineTo(53.5, 56)..lineTo(48.5, 56), stroke);
      case 6: // big button
        canvas.drawOval(Rect.fromCenter(center: const Offset(50, 54.5), width: 8, height: 6), p(skinShade));
      case 7: // button and freckles
        canvas.drawCircle(const Offset(50, 54.5), 1.8, p(skinShade));
        for (final o in const [Offset(46, 52), Offset(54, 52), Offset(47.5, 50), Offset(52.5, 50)]) {
          canvas.drawCircle(o, 0.7, p(skinShade));
        }
      case 8: // long
        canvas.drawLine(const Offset(50, 45), const Offset(50, 55.5), stroke);
        canvas.drawArc(Rect.fromCenter(center: const Offset(50, 55.5), width: 5, height: 2.6), 0, math.pi, false, stroke);
      case 9: // nostrils
        canvas.drawOval(Rect.fromCenter(center: const Offset(48, 55.5), width: 1.8, height: 1.3), p(skinShade));
        canvas.drawOval(Rect.fromCenter(center: const Offset(52, 55.5), width: 1.8, height: 1.3), p(skinShade));
      case 10: // clown
        canvas.drawCircle(const Offset(50, 54), 4.2, p(const Color(0xFFE63946)));
        canvas.drawCircle(const Offset(48.6, 52.6), 1.2, p(Colors.white.withValues(alpha: 0.7)));
      case 11: // hooked
        canvas.drawPath(Path()..moveTo(49, 47)..quadraticBezierTo(55, 52, 52.5, 56)..lineTo(48.4, 55.6), stroke);
      default:
        break;
    }

    // ── Mouth ──
    final lipOn = c[16] != 0;
    final lip = pzColour(16, c[16]);
    final line = lipOn ? lip : ink;
    final lineW = lipOn ? 2.8 : 1.9;
    final inside = lipOn ? Color.lerp(lip, Colors.black, 0.35)! : const Color(0xFF7A1F36);
    switch (c[8]) {
      case 0:
        canvas.drawArc(Rect.fromCenter(center: const Offset(50, 61), width: 14, height: 9), 0.2, math.pi - 0.4, false, stroke..color = line..strokeWidth = lineW);
      case 1:
        final m = Path()..moveTo(41, 61)..quadraticBezierTo(50, 74, 59, 61)..close();
        canvas.drawPath(m, p(inside));
        canvas.drawRect(const Rect.fromLTWH(44, 61, 12, 3), p(Colors.white));
      case 2:
        canvas.drawArc(Rect.fromCenter(center: const Offset(52, 62), width: 12, height: 7), 0.15, math.pi - 0.5, false, stroke..color = line..strokeWidth = lineW);
      case 3:
        canvas.drawOval(Rect.fromCenter(center: const Offset(50, 64), width: 7, height: 9), p(inside));
      case 4:
        canvas.drawLine(const Offset(44, 63), const Offset(56, 63), stroke..color = line..strokeWidth = lineW);
      case 5:
        canvas.drawArc(Rect.fromCenter(center: const Offset(50, 61), width: 14, height: 9), 0.2, math.pi - 0.4, false, stroke..color = line..strokeWidth = lineW);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(47, 63, 7, 8), const Radius.circular(3.5)), p(const Color(0xFFFF6B8B)));
      case 6:
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(41, 59, 18, 8), const Radius.circular(4)), p(Colors.white));
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(41, 59, 18, 8), const Radius.circular(4)), stroke..color = line..strokeWidth = 1.4);
      case 8: // tongue out
        canvas.drawLine(const Offset(43, 62), const Offset(57, 62), stroke..color = line..strokeWidth = lineW);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(46.5, 62, 7, 7), const Radius.circular(3.5)), p(const Color(0xFFFF6B8B)));
      case 9: // smirk
        canvas.drawPath(Path()..moveTo(44, 63)..quadraticBezierTo(52, 64, 57, 59), stroke..color = line..strokeWidth = lineW);
      case 10: // big laugh
        final m = Path()..moveTo(40, 59)..lineTo(60, 59)..quadraticBezierTo(60, 72, 50, 72)..quadraticBezierTo(40, 72, 40, 59)..close();
        canvas.drawPath(m, p(inside));
        canvas.drawRect(const Rect.fromLTWH(42, 59, 16, 2.6), p(Colors.white));
        canvas.drawOval(const Rect.fromLTWH(45, 66, 10, 5), p(const Color(0xFFFF6B8B)));
      case 11: // braces
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(41, 59, 18, 7), const Radius.circular(3.5)), p(Colors.white));
        canvas.drawLine(const Offset(42, 62.5), const Offset(58, 62.5), stroke..color = const Color(0xFF9AA0A6)..strokeWidth = 1);
        for (var k = 0; k < 5; k++) {
          canvas.drawRect(Rect.fromCenter(center: Offset(43.5 + k * 3.25, 62.5), width: 1.4, height: 1.8), p(const Color(0xFF9AA0A6)));
        }
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(41, 59, 18, 7), const Radius.circular(3.5)), stroke..color = line..strokeWidth = 1.2);
      case 12: // kiss
        canvas.drawPath(_heart(const Offset(50, 62), 2.6), p(lipOn ? lip : const Color(0xFFD94F6B)));
      case 13: // wide grin
        final m = Path()..moveTo(38, 59)..quadraticBezierTo(50, 66, 62, 59)..quadraticBezierTo(50, 72, 38, 59)..close();
        canvas.drawPath(m, p(Colors.white));
        canvas.drawPath(m, stroke..color = line..strokeWidth = 1.3);
        canvas.drawLine(const Offset(40, 61.2), const Offset(60, 61.2), stroke..strokeWidth = 0.7);
      case 14: // fangs
        canvas.drawArc(Rect.fromCenter(center: const Offset(50, 60), width: 16, height: 8), 0.15, math.pi - 0.3, false, stroke..color = line..strokeWidth = lineW);
        for (final x in const [45.0, 55.0]) {
          canvas.drawPath(Path()..moveTo(x - 1.6, 63.2)..lineTo(x + 1.6, 63.2)..lineTo(x, 67.4)..close(), p(Colors.white));
        }
      case 15: // shocked
        canvas.drawOval(Rect.fromCenter(center: const Offset(50, 64), width: 10, height: 12), p(inside));
        canvas.drawOval(Rect.fromCenter(center: const Offset(50, 67), width: 6, height: 4), p(const Color(0xFFFF6B8B)));
      case 16: // wobbly
        final w = Path()..moveTo(42, 63);
        for (var k = 0; k < 4; k++) {
          w.quadraticBezierTo(43 + k * 4.0, k.isEven ? 60.5 : 65.5, 46 + k * 4.0, 63);
        }
        canvas.drawPath(w, stroke..color = line..strokeWidth = lineW * 0.8);
      case 17: // cat mouth
        canvas.drawArc(Rect.fromCenter(center: const Offset(46.5, 61), width: 7, height: 6), 0, math.pi, false, stroke..color = line..strokeWidth = lineW * 0.85);
        canvas.drawArc(Rect.fromCenter(center: const Offset(53.5, 61), width: 7, height: 6), 0, math.pi, false, stroke);
      case 18: // drool
        canvas.drawArc(Rect.fromCenter(center: const Offset(50, 61), width: 14, height: 9), 0.2, math.pi - 0.4, false, stroke..color = line..strokeWidth = lineW);
        canvas.drawPath(Path()..moveTo(55, 64)..quadraticBezierTo(53.5, 69, 55.5, 70)..quadraticBezierTo(57.5, 69, 56, 64)..close(), p(const Color(0xFF9ED8FF)));
      case 19: // gap tooth
        final m = Path()..moveTo(41, 60)..quadraticBezierTo(50, 72, 59, 60)..close();
        canvas.drawPath(m, p(inside));
        canvas.drawRect(const Rect.fromLTWH(45, 60, 4.2, 3.4), p(Colors.white));
        canvas.drawRect(const Rect.fromLTWH(50.8, 60, 4.2, 3.4), p(Colors.white));
      case 20: // pout
        canvas.drawOval(Rect.fromCenter(center: const Offset(50, 63), width: 9, height: 5.4), p(lipOn ? lip : const Color(0xFFE8838F)));
        canvas.drawLine(const Offset(46.5, 63), const Offset(53.5, 63), stroke..color = Color.lerp(lipOn ? lip : const Color(0xFFE8838F), Colors.black, 0.35)!..strokeWidth = 0.8);
      case 21: // biting a lip
        canvas.drawArc(Rect.fromCenter(center: const Offset(50, 61), width: 14, height: 8), 0.25, math.pi - 0.5, false, stroke..color = line..strokeWidth = lineW);
        canvas.drawRect(const Rect.fromLTWH(46, 63.4, 3.4, 2.2), p(Colors.white));
        canvas.drawRect(const Rect.fromLTWH(50.6, 63.4, 3.4, 2.2), p(Colors.white));
      default:
        canvas.drawArc(Rect.fromCenter(center: const Offset(50, 67), width: 12, height: 8), math.pi + 0.3, math.pi - 0.6, false, stroke..color = line..strokeWidth = lineW);
    }

    // ── Facial hair ──
    final fh = c[21] == 0 ? hairShade : pzColour(21, c[21]);
    switch (c[9]) {
      case 1:
        canvas.drawArc(Rect.fromCenter(center: const Offset(50, 60), width: 28, height: 24), 0.25, math.pi - 0.5, false, stroke..color = fh.withValues(alpha: 0.5)..strokeWidth = 4);
      case 2:
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(41, 56, 18, 3.6), const Radius.circular(2)), p(fh));
      case 3:
        final b = Path()
          ..moveTo(28, 52)
          ..quadraticBezierTo(30, 78, 50, 78)
          ..quadraticBezierTo(70, 78, 72, 52)
          ..quadraticBezierTo(64, 66, 50, 66)
          ..quadraticBezierTo(36, 66, 28, 52);
        canvas.drawPath(b, p(fh));
      case 4:
        canvas.drawOval(const Rect.fromLTWH(45, 69, 10, 7), p(fh));
      case 5: // goatee
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(43, 56.5, 14, 2.6), const Radius.circular(1.3)), p(fh));
        canvas.drawPath(Path()..moveTo(45, 67)..quadraticBezierTo(50, 66, 55, 67)..lineTo(52.5, 75)..lineTo(47.5, 75)..close(), p(fh));
      case 6: // short beard
        final b = Path()
          ..moveTo(28, 52)
          ..quadraticBezierTo(30, 74, 50, 74)
          ..quadraticBezierTo(70, 74, 72, 52)
          ..quadraticBezierTo(64, 64, 50, 64)
          ..quadraticBezierTo(36, 64, 28, 52);
        canvas.drawPath(b, p(fh.withValues(alpha: 0.75)));
      case 7: // handlebar
        canvas.drawPath(
            Path()
              ..moveTo(50, 57)
              ..quadraticBezierTo(42, 55, 38, 58)
              ..quadraticBezierTo(36, 60, 38, 61)
              ..moveTo(50, 57)
              ..quadraticBezierTo(58, 55, 62, 58)
              ..quadraticBezierTo(64, 60, 62, 61),
            stroke..color = fh..strokeWidth = 2.4);
      case 8: // chin strap
        canvas.drawPath(Path()..moveTo(28, 50)..quadraticBezierTo(30, 76, 50, 77)..quadraticBezierTo(70, 76, 72, 50), stroke..color = fh..strokeWidth = 2.6);
      case 9: // stubble
        for (var k = 0; k < 40; k++) {
          final a = 0.25 + (k % 20) / 19 * (math.pi - 0.5);
          final r = 13.0 + (k ~/ 20) * 3;
          canvas.drawCircle(Offset(50 + r * math.cos(a), 58 + r * 0.9 * math.sin(a)), 0.55, p(fh.withValues(alpha: 0.7)));
        }
      case 10: // long beard
        final b = Path()
          ..moveTo(28, 52)
          ..quadraticBezierTo(28, 86, 50, 92)
          ..quadraticBezierTo(72, 86, 72, 52)
          ..quadraticBezierTo(64, 66, 50, 66)
          ..quadraticBezierTo(36, 66, 28, 52);
        canvas.drawPath(b, p(fh));
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(41, 56, 18, 3.6), const Radius.circular(2)), p(fh));
      case 11: // soul patch
        canvas.drawPath(Path()..moveTo(48, 67)..lineTo(52, 67)..lineTo(50, 71)..close(), p(fh));
      case 12: // mutton chops
        canvas.drawPath(Path()..moveTo(27, 44)..lineTo(33, 44)..quadraticBezierTo(34, 60, 40, 64)..quadraticBezierTo(30, 64, 27, 52)..close(), p(fh));
        canvas.drawPath(Path()..moveTo(73, 44)..lineTo(67, 44)..quadraticBezierTo(66, 60, 60, 64)..quadraticBezierTo(70, 64, 73, 52)..close(), p(fh));
      case 13: // pencil mustache
        canvas.drawLine(const Offset(43, 57.4), const Offset(49, 57), stroke..color = fh..strokeWidth = 1);
        canvas.drawLine(const Offset(51, 57), const Offset(57, 57.4), stroke);
    }

    // ── Hair in front ──
    final cap = Path()..moveTo(27, 42)..quadraticBezierTo(27, 20, 50, 20)..quadraticBezierTo(73, 20, 73, 42)..quadraticBezierTo(62, 30, 50, 31)..quadraticBezierTo(38, 30, 27, 42);
    switch (c[3]) {
      case 1:
        final h = Path()..moveTo(26, 44)..quadraticBezierTo(26, 18, 50, 18)..quadraticBezierTo(74, 18, 74, 44)..quadraticBezierTo(62, 30, 50, 32)..quadraticBezierTo(38, 30, 26, 44);
        canvas.drawPath(h, p(hair));
      case 2:
        final h = Path()..moveTo(28, 40)..quadraticBezierTo(30, 22, 50, 22)..quadraticBezierTo(70, 22, 72, 40)..quadraticBezierTo(60, 30, 50, 31)..quadraticBezierTo(40, 30, 28, 40);
        canvas.drawPath(h, p(hair.withValues(alpha: 0.7)));
      case 3:
        final h = Path()..moveTo(26, 46)..quadraticBezierTo(24, 16, 52, 17)..quadraticBezierTo(78, 18, 74, 46)..quadraticBezierTo(70, 34, 56, 30)..quadraticBezierTo(36, 36, 26, 46);
        canvas.drawPath(h, p(hair));
      case 4:
        for (final o in const [Offset(34, 28), Offset(44, 22), Offset(56, 22), Offset(66, 28), Offset(50, 28), Offset(30, 38), Offset(70, 38)]) {
          canvas.drawCircle(o, 8, p(hair));
        }
      case 5:
        final h = Path()..moveTo(25, 52)..quadraticBezierTo(22, 16, 50, 16)..quadraticBezierTo(78, 16, 75, 52)..quadraticBezierTo(70, 32, 50, 32)..quadraticBezierTo(30, 32, 25, 52);
        canvas.drawPath(h, p(hair));
      case 6:
        final h = Path()..moveTo(24, 44)..quadraticBezierTo(22, 14, 50, 15)..quadraticBezierTo(78, 14, 76, 44)..quadraticBezierTo(60, 28, 50, 30)..quadraticBezierTo(40, 28, 24, 44);
        canvas.drawPath(h, p(hair));
      case 7:
        final h = Path()..moveTo(30, 40)..quadraticBezierTo(50, 24, 70, 40)..quadraticBezierTo(50, 32, 30, 40);
        canvas.drawPath(h, p(hair));
      case 8:
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(44, 8, 12, 26), const Radius.circular(6)), p(hair));
      case 9:
      case 10:
      case 12:
      case 17:
      case 19:
      case 20:
      case 23:
        canvas.drawPath(cap, p(hair));
      case 11:
        final h = Path()..moveTo(28, 40);
        for (var i = 0; i < 6; i++) {
          h.lineTo(28 + i * 8.8 + 4.4, 12 + (i.isEven ? 0 : 3));
          h.lineTo(28 + (i + 1) * 8.8, 36);
        }
        h.close();
        canvas.drawPath(h, p(hair));
      case 13: // curtains
        canvas.drawPath(cap, p(hair));
        canvas.drawPath(Path()..moveTo(50, 24)..quadraticBezierTo(36, 26, 29, 48)..quadraticBezierTo(36, 36, 48, 33)..close(), p(hair));
        canvas.drawPath(Path()..moveTo(50, 24)..quadraticBezierTo(64, 26, 71, 48)..quadraticBezierTo(64, 36, 52, 33)..close(), p(hair));
      case 14: // buzz
        final h = Path()..moveTo(28, 38)..quadraticBezierTo(30, 23, 50, 23)..quadraticBezierTo(70, 23, 72, 38)..quadraticBezierTo(50, 29, 28, 38);
        canvas.drawPath(h, p(hair.withValues(alpha: 0.75)));
      case 15: // mohawk
        final h = Path()..moveTo(45, 34);
        for (var i = 0; i < 4; i++) {
          h.lineTo(45 + i * 2.5 + 1.25, 6.0 + i * 2);
          h.lineTo(45 + (i + 1) * 2.5, 14.0 + i * 3);
        }
        h..lineTo(55, 34)..close();
        canvas.drawPath(h, p(hair));
      case 16: // waves
        final h = Path()..moveTo(26, 44)..quadraticBezierTo(26, 17, 50, 17)..quadraticBezierTo(74, 17, 74, 44);
        for (var k = 0; k < 6; k++) {
          final x0 = 74 - k * 8.0;
          h.quadraticBezierTo(x0 - 4, k.isEven ? 30 : 36, x0 - 8, 33);
        }
        h.close();
        canvas.drawPath(h, p(hair));
      case 18: // side part
        final h = Path()..moveTo(26, 50)..quadraticBezierTo(22, 16, 50, 17)..quadraticBezierTo(76, 17, 74, 40)..quadraticBezierTo(60, 26, 40, 30)..quadraticBezierTo(30, 36, 26, 50);
        canvas.drawPath(h, p(hair));
        canvas.drawLine(const Offset(40, 19), const Offset(37, 28), stroke..color = hairShade..strokeWidth = 1);
      case 21: // undercut
        canvas.drawPath(Path()..moveTo(30, 34)..quadraticBezierTo(34, 12, 56, 12)..quadraticBezierTo(76, 14, 72, 32)..quadraticBezierTo(58, 22, 30, 34), p(hair));
        canvas.drawPath(Path()..moveTo(28, 40)..quadraticBezierTo(29, 30, 33, 28)..lineTo(31, 40)..close(), p(hair.withValues(alpha: 0.45)));
      case 22: // bangs
        canvas.drawPath(cap, p(hair));
        canvas.drawRRect(RRect.fromRectAndCorners(const Rect.fromLTWH(30, 24, 40, 14), bottomLeft: const Radius.circular(4), bottomRight: const Radius.circular(4)), p(hair));
      case 24 || 26 || 27 || 35 || 39 || 40: // the long ones: hair framing the face
        canvas.drawPath(cap, p(hair));
        canvas.drawPath(Path()..moveTo(27, 42)..quadraticBezierTo(25, 56, 28, 66)..lineTo(31, 44)..close(), p(hair));
        canvas.drawPath(Path()..moveTo(73, 42)..quadraticBezierTo(75, 56, 72, 66)..lineTo(69, 44)..close(), p(hair));
      case 25 || 43: // curls on top
        for (final o in const [Offset(32, 32), Offset(40, 24), Offset(50, 21), Offset(60, 24), Offset(68, 32), Offset(45, 30), Offset(56, 30)]) {
          canvas.drawCircle(o, 6.4, p(hair));
        }
      case 28: // pixie
        final h = Path()..moveTo(27, 44)..quadraticBezierTo(26, 18, 50, 18)..quadraticBezierTo(74, 18, 73, 40);
        for (var k = 0; k < 5; k++) {
          h.lineTo(73 - k * 9.0 - 4.5, 34 + (k.isEven ? 4 : 0));
          h.lineTo(73 - (k + 1) * 9.0, 33);
        }
        h.close();
        canvas.drawPath(h, p(hair));
      case 29: // slicked back
        canvas.drawPath(Path()..moveTo(28, 40)..quadraticBezierTo(28, 17, 50, 17)..quadraticBezierTo(72, 17, 72, 40)..quadraticBezierTo(60, 27, 50, 27)..quadraticBezierTo(40, 27, 28, 40), p(hair));
        canvas.drawArc(const Rect.fromLTWH(38, 20, 24, 12), math.pi + 0.4, math.pi - 0.8, false, stroke..color = Colors.white.withValues(alpha: 0.35)..strokeWidth = 1.4);
      case 30: // quiff
        canvas.drawPath(cap, p(hair));
        canvas.drawPath(Path()..moveTo(34, 30)..quadraticBezierTo(36, 6, 60, 8)..quadraticBezierTo(70, 10, 66, 22)..quadraticBezierTo(54, 18, 46, 30)..close(), p(hair));
      case 31: // side fringe
        canvas.drawPath(cap, p(hair));
        canvas.drawPath(Path()..moveTo(66, 24)..quadraticBezierTo(44, 26, 30, 52)..quadraticBezierTo(42, 38, 62, 34)..close(), p(hair));
      case 32: // cornrows
        canvas.drawPath(cap, p(hair));
        for (var k = 0; k < 5; k++) {
          canvas.drawLine(Offset(36 + k * 7.0, 34), Offset(40 + k * 5.0, 20), stroke..color = hairShade..strokeWidth = 1.2);
        }
      case 33: // shaggy
        final h = Path()..moveTo(25, 48)..quadraticBezierTo(23, 15, 50, 15)..quadraticBezierTo(77, 15, 75, 48);
        for (var k = 0; k < 7; k++) {
          h.lineTo(75 - k * 7.1 - 3.5, 30 + (k.isEven ? 8 : 2));
          h.lineTo(75 - (k + 1) * 7.1, 32);
        }
        h.close();
        canvas.drawPath(h, p(hair));
      case 34: // wolf cut, in front
        final h = Path()..moveTo(25, 48)..quadraticBezierTo(23, 15, 50, 15)..quadraticBezierTo(77, 15, 75, 48)..lineTo(68, 34)..lineTo(62, 40)..lineTo(56, 32)..lineTo(50, 38)..lineTo(44, 32)..lineTo(38, 40)..lineTo(32, 34)..close();
        canvas.drawPath(h, p(hair));
      case 36 || 38: // middle part
        canvas.drawPath(Path()..moveTo(50, 19)..quadraticBezierTo(30, 19, 26, 50)..lineTo(30, 52)..quadraticBezierTo(34, 30, 50, 24)..close(), p(hair));
        canvas.drawPath(Path()..moveTo(50, 19)..quadraticBezierTo(70, 19, 74, 50)..lineTo(70, 52)..quadraticBezierTo(66, 30, 50, 24)..close(), p(hair));
        canvas.drawPath(Path()..moveTo(30, 30)..quadraticBezierTo(50, 14, 70, 30)..quadraticBezierTo(50, 22, 30, 30), p(hair));
      case 37: // curly top, short sides
        canvas.drawPath(Path()..moveTo(28, 40)..quadraticBezierTo(29, 26, 34, 24)..lineTo(32, 40)..close(), p(hair.withValues(alpha: 0.45)));
        canvas.drawPath(Path()..moveTo(72, 40)..quadraticBezierTo(71, 26, 66, 24)..lineTo(68, 40)..close(), p(hair.withValues(alpha: 0.45)));
        for (final o in const [Offset(38, 24), Offset(46, 18), Offset(54, 18), Offset(62, 24), Offset(50, 25), Offset(42, 28), Offset(58, 28)]) {
          canvas.drawCircle(o, 5.4, p(hair));
        }
      case 41: // spiky
        final h = Path()..moveTo(26, 44);
        const tips = [Offset(22, 22), Offset(34, 26), Offset(32, 6), Offset(44, 20), Offset(52, 2), Offset(58, 20), Offset(70, 6), Offset(66, 26), Offset(80, 22)];
        for (var k = 0; k < tips.length; k++) {
          h.lineTo(tips[k].dx, tips[k].dy);
          if (k < tips.length - 1) h.lineTo((tips[k].dx + tips[k + 1].dx) / 2, 30);
        }
        h..lineTo(74, 44)..quadraticBezierTo(60, 30, 50, 31)..quadraticBezierTo(40, 30, 26, 44)..close();
        canvas.drawPath(h, p(hair));
      case 42: // flat top
        canvas.drawRRect(RRect.fromRectAndCorners(const Rect.fromLTWH(28, 10, 44, 26), bottomLeft: const Radius.circular(8), bottomRight: const Radius.circular(8)), p(hair));
    }

    // ── Highlights: a few streaks in another colour ──
    if (c[26] != 0 && c[3] != 0 && c[3] != 14) {
      final hl = pzColour(26, c[26]);
      stroke..color = hl.withValues(alpha: 0.9)..strokeWidth = 2.4;
      canvas.drawPath(Path()..moveTo(36, 34)..quadraticBezierTo(38, 24, 46, 20), stroke);
      canvas.drawPath(Path()..moveTo(58, 21)..quadraticBezierTo(66, 24, 68, 34), stroke);
      if (const {5, 24, 25, 35, 36, 38, 43}.contains(c[3])) {
        canvas.drawLine(const Offset(26, 56), const Offset(26, 76), stroke);
        canvas.drawLine(const Offset(74, 56), const Offset(74, 76), stroke);
      }
    }

    // ── Glasses ──
    final gl = c[10];
    if (gl != 0) {
      stroke..color = const Color(0xFF1C1B1F)..strokeWidth = 1.7;
      void frame(Offset o, {double w = 14, double h = 12, bool filled = false, Color tint = const Color(0x00000000), bool square = false}) {
        final r = square ? RRect.fromRectAndRadius(Rect.fromCenter(center: o, width: w, height: h), const Radius.circular(3)) : RRect.fromRectAndRadius(Rect.fromCenter(center: o, width: w, height: h), Radius.circular(h / 2));
        if (filled) canvas.drawRRect(r, p(tint));
        canvas.drawRRect(r, stroke);
      }
      switch (gl) {
        case 1:
          frame(const Offset(40, 47), w: 13, h: 13);
          frame(const Offset(60, 47), w: 13, h: 13);
          canvas.drawLine(const Offset(46.5, 47), const Offset(53.5, 47), stroke);
        case 2:
          frame(const Offset(40, 47), square: true);
          frame(const Offset(60, 47), square: true);
          canvas.drawLine(const Offset(47, 46), const Offset(53, 46), stroke);
        case 3:
          frame(const Offset(40, 47), filled: true, tint: const Color(0xDD111111), square: true, w: 16, h: 11);
          frame(const Offset(60, 47), filled: true, tint: const Color(0xDD111111), square: true, w: 16, h: 11);
          canvas.drawLine(const Offset(48, 45), const Offset(52, 45), stroke);
        case 4:
          for (final x in [40.0, 60.0]) {
            canvas.drawPath(_heart(Offset(x, 47), 4.6), p(const Color(0xDDFF2D6F)));
          }
        case 5:
          frame(const Offset(40, 47), filled: true, tint: const Color(0x88FFD60A), w: 15, h: 15);
          frame(const Offset(60, 47), filled: true, tint: const Color(0x88FFD60A), w: 15, h: 15);
          canvas.drawLine(const Offset(47.5, 47), const Offset(52.5, 47), stroke);
        case 7: // round gold
          stroke.color = const Color(0xFFC9A227);
          frame(const Offset(40, 47), w: 12, h: 12);
          frame(const Offset(60, 47), w: 12, h: 12);
          canvas.drawLine(const Offset(46, 46), const Offset(54, 46), stroke);
        case 8: // cat-eye
          for (final x in [40.0, 60.0]) {
            final d = x < 50 ? -1.0 : 1.0;
            final g = Path()
              ..moveTo(x - 6 * d, 44)
              ..lineTo(x + 8 * d, 41.5)
              ..quadraticBezierTo(x + 6 * d, 52, x, 52)
              ..quadraticBezierTo(x - 7 * d, 52, x - 6 * d, 44)
              ..close();
            canvas.drawPath(g, p(const Color(0x33FF2D6F)));
            canvas.drawPath(g, stroke);
          }
        case 9: // monocle
          canvas.drawCircle(const Offset(60, 47), 6.5, stroke..color = const Color(0xFFC9A227)..strokeWidth = 1.6);
          canvas.drawPath(Path()..moveTo(66, 49)..quadraticBezierTo(70, 60, 66, 72), stroke..strokeWidth = 0.9);
        case 10: // star glasses
          for (final x in [40.0, 60.0]) {
            canvas.drawPath(_star(Offset(x, 47), 8, inner: 0.55), p(const Color(0xAAFF4D9D)));
            canvas.drawPath(_star(Offset(x, 47), 8, inner: 0.55), stroke..color = const Color(0xFFB5179E)..strokeWidth = 1.2);
          }
        case 11: // aviators
          for (final x in [40.0, 60.0]) {
            final g = Path()..moveTo(x - 7, 43)..lineTo(x + 7, 43)..quadraticBezierTo(x + 7, 53, x, 53)..quadraticBezierTo(x - 7, 53, x - 7, 43)..close();
            canvas.drawPath(g, p(const Color(0xAA3D5A80)));
            canvas.drawPath(g, stroke..color = const Color(0xFFC9A227)..strokeWidth = 1.2);
          }
          canvas.drawLine(const Offset(47, 43.5), const Offset(53, 43.5), stroke);
        case 12: // thick round
          stroke.strokeWidth = 3;
          frame(const Offset(40, 47), w: 15, h: 15);
          frame(const Offset(60, 47), w: 15, h: 15);
          canvas.drawLine(const Offset(47.5, 46), const Offset(52.5, 46), stroke);
          stroke.strokeWidth = 1.7;
        case 13: // half rims
          for (final x in [40.0, 60.0]) {
            canvas.drawLine(Offset(x - 7, 43), Offset(x + 7, 43), stroke..strokeWidth = 2.4);
            canvas.drawArc(Rect.fromCenter(center: Offset(x, 46), width: 14, height: 11), 0, math.pi, false, stroke..strokeWidth = 0.8);
          }
          stroke.strokeWidth = 1.7;
        case 14: // ski goggles
          canvas.drawRect(const Rect.fromLTWH(24, 44, 52, 4), p(const Color(0xFF1C1B1F)));
          final gg = RRect.fromRectAndRadius(const Rect.fromLTWH(31, 39, 38, 16), const Radius.circular(8));
          canvas.drawRRect(gg, p(const Color(0xFFFF9F1C)));
          canvas.drawRRect(gg.deflate(2), Paint()..shader = const LinearGradient(colors: [Color(0xFF3A86FF), Color(0xFFC77DFF), Color(0xFFFF9F1C)]).createShader(gg.outerRect));
        case 15: // 3D
          canvas.drawRect(const Rect.fromLTWH(32, 42, 14, 10), p(const Color(0xCCE63946)));
          canvas.drawRect(const Rect.fromLTWH(54, 42, 14, 10), p(const Color(0xCC00B4D8)));
          canvas.drawRect(const Rect.fromLTWH(31, 41, 38, 12), stroke..color = Colors.white..strokeWidth = 1.6);
          canvas.drawLine(const Offset(46, 41), const Offset(46, 53), stroke);
          canvas.drawLine(const Offset(54, 41), const Offset(54, 53), stroke);
        case 16: // visor
          canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(28, 41, 44, 11), const Radius.circular(5.5)), p(const Color(0xBB00F5D4)));
          canvas.drawLine(const Offset(32, 44), const Offset(44, 44), stroke..color = Colors.white70..strokeWidth = 1.2);
        case 17: // pixel shades
          for (final x in [33.0, 53.0]) {
            canvas.drawRect(Rect.fromLTWH(x, 43, 14, 4), p(const Color(0xFF111111)));
            canvas.drawRect(Rect.fromLTWH(x + 2, 47, 10, 3), p(const Color(0xFF111111)));
            canvas.drawRect(Rect.fromLTWH(x + 2, 44, 2, 2), p(Colors.white));
          }
          canvas.drawRect(const Rect.fromLTWH(47, 43, 6, 2), p(const Color(0xFF111111)));
        case 18: // rose round
          frame(const Offset(40, 47), filled: true, tint: const Color(0x88FF8FA3), w: 13, h: 13);
          frame(const Offset(60, 47), filled: true, tint: const Color(0x88FF8FA3), w: 13, h: 13);
          canvas.drawLine(const Offset(46.5, 47), const Offset(53.5, 47), stroke);
        case 19: // eye patch
          canvas.drawLine(const Offset(26, 38), const Offset(74, 52), stroke..color = const Color(0xFF1C1B1F)..strokeWidth = 1.4);
          canvas.drawOval(Rect.fromCenter(center: const Offset(60, 47), width: 12, height: 11), p(const Color(0xFF1C1B1F)));
        default:
          frame(const Offset(60, 47), w: 13, h: 13);
      }
    }

    // ── Face gear ──
    switch (c[19]) {
      case 1: // headphones
        canvas.drawArc(const Rect.fromLTWH(22, 14, 56, 56), math.pi, math.pi, false, stroke..color = const Color(0xFF1C1B1F)..strokeWidth = 3);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(19, 40, 9, 16), const Radius.circular(4)), p(const Color(0xFF1C1B1F)));
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(72, 40, 9, 16), const Radius.circular(4)), p(const Color(0xFF1C1B1F)));
      case 2: // mask
        canvas.drawLine(const Offset(36, 56), const Offset(27, 50), stroke..color = Colors.white..strokeWidth = 1);
        canvas.drawLine(const Offset(64, 56), const Offset(73, 50), stroke);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(35, 52, 30, 16), const Radius.circular(6)), p(const Color(0xFFA2D2FF)));
        for (final y in const [57.0, 61.0]) {
          canvas.drawLine(Offset(38, y), Offset(62, y), stroke..color = const Color(0x553A86FF)..strokeWidth = 0.8);
        }
      case 3: // bandana
        canvas.drawPath(Path()..moveTo(30, 53)..lineTo(70, 53)..lineTo(50, 74)..close(), p(const Color(0xFFD62828)));
        for (final o in const [Offset(40, 57), Offset(50, 60), Offset(60, 57), Offset(50, 66)]) {
          canvas.drawCircle(o, 1, p(Colors.white));
        }
      case 4: // nose ring
        canvas.drawArc(Rect.fromCenter(center: const Offset(52.5, 56.5), width: 3, height: 3), -0.5, math.pi, false, stroke..color = const Color(0xFFC0C0C0)..strokeWidth = 0.9);
      case 5: // brow piercing
        canvas.drawCircle(const Offset(64, 38.5), 0.9, p(const Color(0xFFC0C0C0)));
        canvas.drawCircle(const Offset(65, 42), 0.9, p(const Color(0xFFC0C0C0)));
      case 6: // plaster
        canvas.save();
        canvas.translate(63, 56);
        canvas.rotate(-0.5);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-5, -1.8, 10, 3.6), const Radius.circular(1.8)), p(const Color(0xFFF4C7A1)));
        canvas.drawRect(const Rect.fromLTWH(-1.6, -1.8, 3.2, 3.6), p(const Color(0xFFE0A87D)));
        canvas.restore();
      case 7: // eye mask
        canvas.drawPath(Path()..moveTo(28, 44)..quadraticBezierTo(40, 38, 50, 44)..quadraticBezierTo(60, 38, 72, 44)..quadraticBezierTo(70, 54, 60, 53)..quadraticBezierTo(54, 52, 50, 49)..quadraticBezierTo(46, 52, 40, 53)..quadraticBezierTo(30, 54, 28, 44)..close(), p(const Color(0xFF1C1B1F)));
        for (final x in const [40.0, 60.0]) {
          canvas.drawOval(Rect.fromCenter(center: Offset(x, 47), width: 6, height: 4), p(skin));
        }
        eye(40, 47);
        eye(60, 47, right: true);
      case 8: // star stickers
        canvas.drawPath(_star(const Offset(66, 58), 3.4), p(const Color(0xFFFFD60A)));
        canvas.drawPath(_star(const Offset(71, 52), 2), p(const Color(0xFFFF4D9D)));
      case 9: // lollipop
        canvas.drawLine(const Offset(55, 63), const Offset(66, 70), stroke..color = Colors.white..strokeWidth = 1.4);
        canvas.drawCircle(const Offset(68, 71), 5, p(const Color(0xFFFF4D9D)));
        canvas.drawArc(Rect.fromCenter(center: const Offset(68, 71), width: 6, height: 6), 0, math.pi * 1.5, false, stroke..color = Colors.white..strokeWidth = 1.1);
      case 10: // bubble gum
        canvas.drawCircle(const Offset(50, 64), 7.5, p(const Color(0xFFFF8FC7).withValues(alpha: 0.92)));
        canvas.drawCircle(const Offset(47, 61), 1.8, p(Colors.white.withValues(alpha: 0.7)));
      case 11: // earbuds
        for (final x in const [26.0, 74.0]) {
          canvas.drawCircle(Offset(x, 49), 2.2, p(Colors.white));
          canvas.drawLine(Offset(x, 50), Offset(x, 56), stroke..color = Colors.white..strokeWidth = 1.3);
        }
    }

    // ── Piercings ──
    switch (c[24]) {
      case 1: // septum
        canvas.drawArc(Rect.fromCenter(center: const Offset(50, 57), width: 3.6, height: 3), 0, math.pi, false, stroke..color = const Color(0xFFC0C0C0)..strokeWidth = 0.9);
      case 2: // lip ring
        canvas.drawArc(Rect.fromCenter(center: const Offset(55, 65.5), width: 3, height: 3), -0.4, math.pi, false, stroke..color = const Color(0xFFC0C0C0)..strokeWidth = 0.9);
      case 3: // brow bar
        canvas.drawLine(const Offset(63, 37.5), const Offset(66, 42.5), stroke..color = const Color(0xFFC0C0C0)..strokeWidth = 0.8);
        canvas.drawCircle(const Offset(63, 37.5), 0.9, p(const Color(0xFFC0C0C0)));
        canvas.drawCircle(const Offset(66, 42.5), 0.9, p(const Color(0xFFC0C0C0)));
      case 4: // ear cuffs
        for (final x in const [24.0, 76.0]) {
          canvas.drawCircle(Offset(x, 45), 1, p(const Color(0xFFFFC300)));
          canvas.drawCircle(Offset(x + (x < 50 ? 0.4 : -0.4), 48), 1, p(const Color(0xFFFFC300)));
        }
      case 5: // nose stud
        canvas.drawCircle(const Offset(53, 55), 0.9, p(const Color(0xFFFFE066)));
    }

    // ── Hats ──
    final hatColor = c[13] < 12 ? pzOutfits[(c[13] + 5) % 12] : Color.lerp(outfit, Colors.white, 0.35)!;
    switch (c[11]) {
      case 1: // beanie
        final b = Path()..moveTo(26, 36)..quadraticBezierTo(26, 12, 50, 12)..quadraticBezierTo(74, 12, 74, 36)..close();
        canvas.drawPath(b, p(hatColor));
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(24, 32, 52, 8), const Radius.circular(4)), p(Color.lerp(hatColor, Colors.black, 0.15)!));
        canvas.drawCircle(const Offset(50, 11), 4, p(Colors.white));
      case 2: // cap
        final b = Path()..moveTo(26, 34)..quadraticBezierTo(26, 14, 50, 14)..quadraticBezierTo(74, 14, 74, 34)..close();
        canvas.drawPath(b, p(hatColor));
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(46, 30, 40, 6), const Radius.circular(3)), p(Color.lerp(hatColor, Colors.black, 0.2)!));
      case 3: // crown
        final b = Path()..moveTo(32, 26)..lineTo(32, 12)..lineTo(41, 20)..lineTo(50, 8)..lineTo(59, 20)..lineTo(68, 12)..lineTo(68, 26)..close();
        canvas.drawPath(b, p(const Color(0xFFFFC300)));
        canvas.drawCircle(const Offset(50, 21), 2.2, p(const Color(0xFFFF2D6F)));
      case 4: // headband
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(26, 28, 48, 6), const Radius.circular(3)), p(hatColor));
      case 5: // cowboy
        canvas.drawOval(const Rect.fromLTWH(16, 24, 68, 12), p(const Color(0xFF9C6644)));
        final b = Path()..moveTo(32, 28)..quadraticBezierTo(32, 8, 50, 8)..quadraticBezierTo(68, 8, 68, 28)..close();
        canvas.drawPath(b, p(const Color(0xFFB07D55)));
      case 6: // bow
        canvas.drawCircle(const Offset(66, 24), 4, p(hatColor));
        canvas.drawPath(Path()..moveTo(66, 24)..lineTo(56, 18)..lineTo(56, 30)..close(), p(hatColor));
        canvas.drawPath(Path()..moveTo(66, 24)..lineTo(76, 18)..lineTo(76, 30)..close(), p(hatColor));
      case 7: // halo
        canvas.drawOval(const Rect.fromLTWH(34, 6, 32, 9), stroke..color = const Color(0xFFFFD60A)..strokeWidth = 2.6);
      case 8: // bucket hat
        canvas.drawPath(Path()..moveTo(32, 30)..lineTo(35, 12)..quadraticBezierTo(50, 8, 65, 12)..lineTo(68, 30)..close(), p(hatColor));
        canvas.drawPath(Path()..moveTo(20, 36)..quadraticBezierTo(50, 22, 80, 36)..lineTo(74, 28)..quadraticBezierTo(50, 22, 26, 28)..close(), p(Color.lerp(hatColor, Colors.black, 0.15)!));
      case 9: // beret
        canvas.drawOval(const Rect.fromLTWH(24, 12, 52, 20), p(const Color(0xFF9B2226)));
        canvas.drawCircle(const Offset(52, 11), 2, p(const Color(0xFF9B2226)));
      case 10: // party hat
        final cone = Path()..moveTo(38, 26)..lineTo(50, 0)..lineTo(62, 26)..close();
        canvas.drawPath(cone, p(hatColor));
        canvas.save();
        canvas.clipPath(cone);
        for (var y = 4.0; y < 26; y += 7) {
          canvas.drawRect(Rect.fromLTWH(30, y, 40, 2.4), p(Colors.white.withValues(alpha: 0.7)));
        }
        canvas.restore();
        canvas.drawCircle(const Offset(50, 1.5), 3, p(const Color(0xFFFFD60A)));
      case 11: // flower crown
        const petals = [Color(0xFFFF8FA3), Color(0xFFFFD60A), Color(0xFFC77DFF), Color(0xFF7BE495), Color(0xFFFF6B9D)];
        for (var k = 0; k < 7; k++) {
          final x = 29 + k * 7.0;
          final y = 25 - math.sin(k / 6 * math.pi) * 6;
          canvas.drawCircle(Offset(x, y), 3.6, p(petals[k % petals.length]));
          canvas.drawCircle(Offset(x, y), 1.2, p(Colors.white));
        }
      case 12: // bunny ears
        for (final x in const [40.0, 60.0]) {
          canvas.drawOval(Rect.fromCenter(center: Offset(x, 12), width: 9, height: 26), p(Colors.white));
          canvas.drawOval(Rect.fromCenter(center: Offset(x, 13), width: 4.4, height: 18), p(const Color(0xFFFFB6C1)));
        }
      case 13: // cat ears
        canvas.drawPath(Path()..moveTo(28, 30)..lineTo(32, 10)..lineTo(44, 22)..close(), p(hair));
        canvas.drawPath(Path()..moveTo(72, 30)..lineTo(68, 10)..lineTo(56, 22)..close(), p(hair));
        canvas.drawPath(Path()..moveTo(31, 26)..lineTo(33, 15)..lineTo(40, 22)..close(), p(const Color(0xFFFFB6C1)));
        canvas.drawPath(Path()..moveTo(69, 26)..lineTo(67, 15)..lineTo(60, 22)..close(), p(const Color(0xFFFFB6C1)));
      case 14: // top hat
        canvas.drawOval(const Rect.fromLTWH(22, 24, 56, 9), p(const Color(0xFF1C1B1F)));
        canvas.drawRect(const Rect.fromLTWH(32, 2, 36, 26), p(const Color(0xFF1C1B1F)));
        canvas.drawRect(const Rect.fromLTWH(32, 21, 36, 4), p(hatColor));
      case 15: // chef hat
        canvas.drawRect(const Rect.fromLTWH(32, 18, 36, 12), p(Colors.white));
        for (final o in const [Offset(36, 12), Offset(50, 7), Offset(64, 12), Offset(43, 9), Offset(57, 9)]) {
          canvas.drawCircle(o, 8, p(Colors.white));
        }
        canvas.drawLine(const Offset(32, 26), const Offset(68, 26), stroke..color = const Color(0xFFDDDDDD)..strokeWidth = 1);
      case 16: // graduation cap
        canvas.drawRect(const Rect.fromLTWH(34, 18, 32, 10), p(const Color(0xFF1C1B1F)));
        canvas.drawPath(Path()..moveTo(18, 16)..lineTo(50, 6)..lineTo(82, 16)..lineTo(50, 26)..close(), p(const Color(0xFF2B2B2F)));
        canvas.drawLine(const Offset(50, 16), const Offset(74, 20), stroke..color = const Color(0xFFFFC300)..strokeWidth = 1.2);
        canvas.drawLine(const Offset(74, 20), const Offset(74, 32), stroke);
        canvas.drawCircle(const Offset(74, 33), 1.8, p(const Color(0xFFFFC300)));
      case 17: // wizard hat
        canvas.drawOval(const Rect.fromLTWH(20, 24, 60, 9), p(const Color(0xFF3D348B)));
        canvas.drawPath(Path()..moveTo(32, 28)..quadraticBezierTo(46, 14, 56, -2)..quadraticBezierTo(60, 12, 68, 28)..close(), p(const Color(0xFF3D348B)));
        canvas.drawPath(_star(const Offset(50, 18), 3), p(const Color(0xFFFFD60A)));
        canvas.drawPath(_star(const Offset(58, 10), 2), p(const Color(0xFFFFD60A)));
      case 18: // viking helmet
        canvas.drawPath(Path()..moveTo(26, 34)..quadraticBezierTo(26, 12, 50, 12)..quadraticBezierTo(74, 12, 74, 34)..close(), p(const Color(0xFF8D99AE)));
        canvas.drawRect(const Rect.fromLTWH(26, 30, 48, 5), p(const Color(0xFF6C757D)));
        canvas.drawPath(Path()..moveTo(28, 26)..quadraticBezierTo(14, 22, 14, 4)..quadraticBezierTo(22, 16, 30, 18)..close(), p(const Color(0xFFF1FAEE)));
        canvas.drawPath(Path()..moveTo(72, 26)..quadraticBezierTo(86, 22, 86, 4)..quadraticBezierTo(78, 16, 70, 18)..close(), p(const Color(0xFFF1FAEE)));
      case 19: // backwards cap
        canvas.drawPath(Path()..moveTo(26, 34)..quadraticBezierTo(26, 14, 50, 14)..quadraticBezierTo(74, 14, 74, 34)..close(), p(hatColor));
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(14, 28, 18, 6), const Radius.circular(3)), p(Color.lerp(hatColor, Colors.black, 0.2)!));
        canvas.drawCircle(const Offset(50, 15), 1.6, p(Color.lerp(hatColor, Colors.black, 0.3)!));
      case 20: // santa hat
        canvas.drawPath(Path()..moveTo(28, 30)..quadraticBezierTo(40, 2, 66, 6)..quadraticBezierTo(80, 10, 82, 24)..quadraticBezierTo(70, 12, 72, 30)..close(), p(const Color(0xFFD62828)));
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(25, 27, 50, 8), const Radius.circular(4)), p(Colors.white));
        canvas.drawCircle(const Offset(82, 26), 4.4, p(Colors.white));
      case 21: // tiara
        canvas.drawPath(Path()..moveTo(34, 28)..lineTo(38, 20)..lineTo(44, 24)..lineTo(50, 14)..lineTo(56, 24)..lineTo(62, 20)..lineTo(66, 28)..close(), p(const Color(0xFFD9D9E0)));
        canvas.drawCircle(const Offset(50, 21), 2, p(const Color(0xFF9B5DE5)));
        canvas.drawCircle(const Offset(40, 24), 1.2, p(const Color(0xFF00B4D8)));
        canvas.drawCircle(const Offset(60, 24), 1.2, p(const Color(0xFF00B4D8)));
      case 22: // horns
        canvas.drawPath(Path()..moveTo(32, 28)..quadraticBezierTo(26, 18, 30, 8)..quadraticBezierTo(34, 18, 40, 24)..close(), p(const Color(0xFFD62828)));
        canvas.drawPath(Path()..moveTo(68, 28)..quadraticBezierTo(74, 18, 70, 8)..quadraticBezierTo(66, 18, 60, 24)..close(), p(const Color(0xFFD62828)));
      case 23: // headscarf
        canvas.drawPath(Path()..moveTo(24, 46)..quadraticBezierTo(22, 12, 50, 12)..quadraticBezierTo(78, 12, 76, 46)..quadraticBezierTo(68, 28, 50, 28)..quadraticBezierTo(32, 28, 24, 46)..close(), p(hatColor));
        canvas.drawCircle(const Offset(74, 20), 4, p(Color.lerp(hatColor, Colors.black, 0.2)!));
        for (var k = 0; k < 5; k++) {
          canvas.drawCircle(Offset(34 + k * 8.0, 20 + (k.isEven ? 0 : 2)), 1.2, p(Colors.white.withValues(alpha: 0.7)));
        }
      case 24: // pirate hat
        canvas.drawPath(Path()..moveTo(18, 30)..quadraticBezierTo(30, 4, 50, 8)..quadraticBezierTo(70, 4, 82, 30)..quadraticBezierTo(50, 20, 18, 30)..close(), p(const Color(0xFF1C1B1F)));
        canvas.drawCircle(const Offset(50, 17), 3.6, p(Colors.white));
        canvas.drawLine(const Offset(45, 22), const Offset(55, 24), stroke..color = Colors.white..strokeWidth = 1.2);
        canvas.drawLine(const Offset(55, 22), const Offset(45, 24), stroke);
      case 25: // sun hat
        canvas.drawOval(const Rect.fromLTWH(12, 22, 76, 14), p(const Color(0xFFE9C46A)));
        canvas.drawPath(Path()..moveTo(32, 28)..quadraticBezierTo(32, 8, 50, 8)..quadraticBezierTo(68, 8, 68, 28)..close(), p(const Color(0xFFF4D58D)));
        canvas.drawRect(const Rect.fromLTWH(32, 22, 36, 4), p(hatColor));
    }
    canvas.restore();
  }
}

/// Where the swatches of a colour part come from.
List<Color>? _swatches(int part) => switch (part) {
      0 => pzBackgrounds,
      1 => pzSkins,
      4 => pzHairs,
      13 => pzOutfits,
      15 => pzEyeColours,
      16 => pzLipColours,
      21 || 26 => [const Color(0x00000000), ...pzHairs],
      _ => null,
    };

/// The avatar maker: a big preview and every part to change, in groups.
class AvatarEditor extends StatefulWidget {
  final AvatarCfg start;
  const AvatarEditor({super.key, required this.start});
  @override
  State<AvatarEditor> createState() => _AvatarEditorState();
}

class _AvatarEditorState extends State<AvatarEditor> {
  late AvatarCfg _cfg = AvatarCfg.parse(widget.start.v) ?? widget.start;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(icon: Icon(CupertinoIcons.xmark, color: kFg), onPressed: () => Navigator.pop(context)),
        title: Text('Your avatar', style: TextStyle(color: kFg, fontWeight: FontWeight.w700)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, _cfg), child: Text('Done', style: TextStyle(color: kGold, fontWeight: FontWeight.w800, fontSize: 16))),
        ],
      ),
      body: SafeArea(child: AvatarEditorBody(value: _cfg, onChanged: (v) => setState(() => _cfg = v))),
    );
  }
}

/// The Mix button: a random combo of every part.
class AvatarMixButton extends StatelessWidget {
  final VoidCallback onTap;
  const AvatarMixButton({super.key, required this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
        key: const ValueKey('avatar-mix'),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(color: kFg12, borderRadius: BorderRadius.circular(100)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(CupertinoIcons.shuffle, color: kGold, size: 17),
            const SizedBox(width: 6),
            Text('Mix', style: TextStyle(color: kFg, fontWeight: FontWeight.w800)),
          ]),
        ),
      );
}

/// The preview, the Mix button, the part groups and their choices. Used on
/// its own page and inside PeerZ setup. [scrolls] false lays the choices out
/// in full, for a page that scrolls itself.
class AvatarEditorBody extends StatefulWidget {
  final AvatarCfg value;
  final ValueChanged<AvatarCfg> onChanged;
  final double previewSize;
  final bool scrolls;
  const AvatarEditorBody({super.key, required this.value, required this.onChanged, this.previewSize = 190, this.scrolls = true});
  @override
  State<AvatarEditorBody> createState() => _AvatarEditorBodyState();
}

class _AvatarEditorBodyState extends State<AvatarEditorBody> {
  int _group = 0;

  static const _groups = <(String, List<(String, int)>)>[
    ('Face', [('Skin', 1), ('Shape', 2), ('Cheeks', 22), ('Extras', 14), ('Face paint', 25)]),
    ('Hair', [('Style', 3), ('Colour', 4), ('Highlights', 26), ('Facial hair', 9), ('Facial hair colour', 21)]),
    ('Eyes', [('Eyes', 5), ('Eye colour', 15), ('Lashes', 23), ('Brows', 6), ('Nose', 7)]),
    ('Mouth', [('Mouth', 8), ('Lip colour', 16)]),
    ('Style', [('Glasses', 10), ('Hat', 11), ('Earrings', 17), ('Necklace', 18), ('Piercings', 24), ('More', 19)]),
    ('Outfit', [('Outfit', 12), ('Colour', 13)]),
    ('Back', [('Colour', 0), ('Pattern', 20)]),
  ];

  AvatarCfg get _cfg => widget.value;
  void _set(int part, int value) => widget.onChanged(_cfg.with_(part, value));

  @override
  Widget build(BuildContext context) {
    final g = _groups[_group];
    final choices = <Widget>[
      for (final part in g.$2) ...[
        Padding(padding: const EdgeInsets.only(bottom: 8, top: 4), child: Text(part.$1.toUpperCase(), style: TextStyle(color: kFg70, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1))),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (var i = 0; i < AvatarCfg.counts[part.$2]; i++) _option(part.$2, i),
        ]),
        if (AvatarCfg.colourParts.contains(part.$2)) ...[
          const SizedBox(height: 12),
          _HueBar(
            key: ValueKey('hue-${part.$2}'),
            value: _cfg[part.$2] >= AvatarCfg.customBase ? _cfg[part.$2] - AvatarCfg.customBase : null,
            onChanged: (h) => _set(part.$2, AvatarCfg.customBase + h),
          ),
        ],
        const SizedBox(height: 14),
      ],
    ];
    final top = <Widget>[
      const SizedBox(height: 8),
      Center(child: PzAvatar(cfg: _cfg, size: widget.previewSize, round: false)),
      const SizedBox(height: 12),
      Center(child: AvatarMixButton(onTap: () => widget.onChanged(AvatarCfg.shuffle()))),
      const SizedBox(height: 12),
      SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (var i = 0; i < _groups.length; i++)
            GestureDetector(
              key: ValueKey('avatar-group-$i'),
              onTap: () => setState(() => _group = i),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: i == _group ? kGold : kFg12, borderRadius: BorderRadius.circular(100)),
                child: Text(_groups[i].$1, style: TextStyle(color: i == _group ? Colors.black : kFg, fontWeight: FontWeight.w700)),
              ),
            ),
        ]),
      ),
    ];
    if (!widget.scrolls) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        ...top,
        Padding(padding: const EdgeInsets.fromLTRB(4, 14, 4, 0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: choices)),
      ]);
    }
    return Column(children: [
      ...top,
      Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 24), children: choices)),
    ]);
  }

  Widget _option(int part, int i) {
    final on = _cfg[part] == i;
    final colours = _swatches(part);
    final none = colours != null && colours[i].a == 0;
    return GestureDetector(
      onTap: () => _set(part, i),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(shape: colours != null ? BoxShape.circle : BoxShape.rectangle, borderRadius: colours != null ? null : BorderRadius.circular(18), border: Border.all(color: on ? kGold : Colors.transparent, width: 2.5)),
        child: colours != null
            ? Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: none ? kCard : colours[i], shape: BoxShape.circle, border: Border.all(color: kFg24)),
                // "None" for lips and highlights, "same as hair" for facial hair.
                child: none ? Icon(part == 21 ? CupertinoIcons.link : CupertinoIcons.nosign, size: 18, color: kFg54) : null,
              )
            : PzAvatar(cfg: _cfg.with_(part, i), size: 52, round: false),
      ),
    );
  }
}

/// A rainbow bar for picking any colour.
class _HueBar extends StatelessWidget {
  final int? value;
  final ValueChanged<int> onChanged;
  const _HueBar({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      void at(double x) => onChanged(((x / w).clamp(0.0, 1.0) * 359).round());
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => at(d.localPosition.dx),
        onHorizontalDragUpdate: (d) => at(d.localPosition.dx),
        child: SizedBox(
          height: 34,
          child: Stack(alignment: Alignment.centerLeft, children: [
            Container(
              height: 22,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: kFg24),
                gradient: LinearGradient(colors: [for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h.toDouble(), 0.8, 0.95).toColor()]),
              ),
            ),
            if (value != null)
              Positioned(
                left: (value! / 359 * w - 15).clamp(0.0, w - 30),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: HSVColor.fromAHSV(1, value!.toDouble(), 0.8, 0.95).toColor(),
                    border: Border.all(color: kGold, width: 3),
                  ),
                ),
              ),
          ]),
        ),
      );
    });
  }
}
