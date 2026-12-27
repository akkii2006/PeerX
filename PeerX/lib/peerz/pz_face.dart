import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A face lens: things drawn on a face (ears, nose, glasses...).
class PzLens {
  final String name;
  final String emoji;
  const PzLens(this.name, this.emoji);
}

const pzLenses = <PzLens>[
  PzLens('None', '🚫'),
  PzLens('Dog', '🐶'),
  PzLens('Cat', '🐱'),
  PzLens('Bunny', '🐰'),
  PzLens('Shades', '😎'),
  PzLens('Crown', '👑'),
  PzLens('Hearts', '😍'),
  PzLens('Clown', '🤡'),
  PzLens('Devil', '😈'),
  PzLens('Halo', '😇'),
  PzLens('Flowers', '🌸'),
  PzLens('Party', '🥳'),
  PzLens('Unicorn', '🦄'),
  PzLens('Mustache', '🥸'),
  PzLens('Nerd', '🤓'),
  PzLens('Pirate', '🏴‍☠️'),
  PzLens('Alien', '👽'),
  PzLens('Cowboy', '🤠'),
  PzLens('Stars', '🤩'),
  // Build 87.
  PzLens('Bear', '🐻'),
  PzLens('Panda', '🐼'),
  PzLens('Fox', '🦊'),
  PzLens('Frog', '🐸'),
  PzLens('Lion', '🦁'),
  PzLens('Tiger', '🐯'),
  PzLens('Koala', '🐨'),
  PzLens('Mouse', '🐭'),
  PzLens('Pig', '🐷'),
  PzLens('Robot', '🤖'),
  PzLens('Zombie', '🧟'),
  PzLens('Vampire', '🧛'),
  PzLens('Ghost', '👻'),
  PzLens('Skull', '💀'),
  PzLens('Wizard', '🧙'),
  PzLens('Witch', '🧹'),
  PzLens('Hero', '🦸'),
  PzLens('Ninja', '🥷'),
  PzLens('Chef', '👨‍🍳'),
  PzLens('Graduate', '🎓'),
  PzLens('Headphones', '🎧'),
  PzLens('Big glasses', '👓'),
  PzLens('Star glasses', '🌟'),
  PzLens('Heart glasses', '💘'),
  PzLens('Tears', '😭'),
  PzLens('Blush', '☺️'),
  PzLens('Steam', '😤'),
  PzLens('Mind blown', '🤯'),
];

/// One face, in 0..1 of the picture it was found in (already upright).
class PzFace {
  final Rect box;
  final Offset? leftEye, rightEye, nose, mouth;
  final double roll; // degrees
  const PzFace(this.box, {this.leftEye, this.rightEye, this.nose, this.mouth, this.roll = 0});
}

const _channel = MethodChannel('peerx/face');

/// Eases each face toward where it was just found, so a lens glides with
/// the head instead of shaking. A face that moved far (or is new) jumps.
List<PzFace> smoothFaces(List<PzFace> before, List<PzFace> now, {double follow = 0.5}) {
  if (before.isEmpty || now.isEmpty) return now;
  Offset? mix(Offset? a, Offset? b) => a == null || b == null ? b : Offset.lerp(a, b, follow);
  final used = <int>{};
  return [
    for (final f in now)
      () {
        var best = -1;
        var bestD = double.infinity;
        for (var i = 0; i < before.length; i++) {
          if (used.contains(i)) continue;
          final d = (before[i].box.center - f.box.center).distance;
          if (d < bestD) {
            bestD = d;
            best = i;
          }
        }
        if (best < 0 || bestD > f.box.width * 0.6) return f;
        used.add(best);
        final o = before[best];
        return PzFace(
          Rect.lerp(o.box, f.box, follow)!,
          leftEye: mix(o.leftEye, f.leftEye),
          rightEye: mix(o.rightEye, f.rightEye),
          nose: mix(o.nose, f.nose),
          mouth: mix(o.mouth, f.mouth),
          roll: o.roll + (f.roll - o.roll) * follow,
        );
      }(),
  ];
}

List<PzFace> _parse(Object? raw) {
  final out = <PzFace>[];
  for (final f in (raw as List? ?? const [])) {
    try {
      final m = Map<String, dynamic>.from(f as Map);
      Offset? pt(String k) {
        final v = m[k];
        if (v is! List || v.length < 2) return null;
        return Offset((v[0] as num).toDouble(), (v[1] as num).toDouble());
      }
      final b = (m['box'] as List).map((e) => (e as num).toDouble()).toList();
      out.add(PzFace(Rect.fromLTRB(b[0], b[1], b[2], b[3]), leftEye: pt('le'), rightEye: pt('re'), nose: pt('nose'), mouth: pt('mouth')));
    } catch (_) {}
  }
  return out;
}

/// Finds faces in an upright picture file. Answers are 0..1 of that picture.
/// iPhone uses Apple's own face finder, Android Google's; both on the phone.
Future<List<PzFace>> facesInFile(String path, int width, int height) async {
  try {
    return _parse(await _channel.invokeMethod('file', {'path': path}));
  } catch (_) {
    return const [];
  }
}

const _orientations = {
  DeviceOrientation.portraitUp: 0,
  DeviceOrientation.landscapeLeft: 90,
  DeviceOrientation.portraitDown: 180,
  DeviceOrientation.landscapeRight: 270,
};

/// Finds faces in a live camera frame. Answers are 0..1 of the upright frame.
Future<List<PzFace>> facesInFrame(CameraImage img, CameraController c) async {
  try {
    if (img.planes.isEmpty) return const [];
    final sensor = c.description.sensorOrientation;
    int rot;
    if (Platform.isIOS) {
      // iPhone frames arrive already turned the way the camera shoots.
      rot = 0;
    } else {
      final comp = _orientations[c.value.deviceOrientation] ?? 0;
      rot = c.description.lensDirection == CameraLensDirection.front ? (sensor + comp) % 360 : (sensor - comp + 360) % 360;
    }
    final p = img.planes.first;
    return _parse(await _channel.invokeMethod('frame', {'bytes': p.bytes, 'w': img.width, 'h': img.height, 'bpr': p.bytesPerRow, 'rot': rot}));
  } catch (_) {
    return const [];
  }
}

/// Draws a lens on faces. [map] turns 0..1 picture points into canvas points.
class PzLensPainter extends CustomPainter {
  final int lens;
  final List<PzFace> faces;
  final Offset Function(Offset p, Size canvas) map;
  PzLensPainter({required this.lens, required this.faces, required this.map});

  static Offset fill(Offset p, Size s) => Offset(p.dx * s.width, p.dy * s.height);

  @override
  bool shouldRepaint(PzLensPainter old) => old.lens != lens || !listEquals(old.faces, faces);

  @override
  void paint(Canvas canvas, Size size) {
    if (lens == 0) return;
    for (final f in faces) {
      final tl = map(f.box.topLeft, size), br = map(f.box.bottomRight, size);
      final box = Rect.fromPoints(tl, br);
      final w = box.width;
      if (w < 8) continue;
      final c = box.center;
      Offset pt(Offset? p, Offset fallback) => p == null ? fallback : map(p, size);
      final le = pt(f.leftEye, Offset(c.dx - w * 0.18, c.dy - w * 0.1));
      final re = pt(f.rightEye, Offset(c.dx + w * 0.18, c.dy - w * 0.1));
      final nose = pt(f.nose, Offset(c.dx, c.dy + w * 0.05));
      final mouth = pt(f.mouth, Offset(c.dx, c.dy + w * 0.3));
      // Turn with the head: from the line between the eyes.
      final angle = math.atan2(re.dy - le.dy, re.dx - le.dx);
      final eyesMid = Offset((le.dx + re.dx) / 2, (le.dy + re.dy) / 2);
      final top = Offset(c.dx, box.top);
      canvas.save();
      canvas.translate(eyesMid.dx, eyesMid.dy);
      canvas.rotate(angle.abs() > math.pi / 2 ? angle - math.pi : angle);
      canvas.translate(-eyesMid.dx, -eyesMid.dy);
      // A soft shadow first, so the lens sits on the face instead of on top
      // of the picture.
      canvas.saveLayer(box.inflate(w * 1.2), Paint()
        ..colorFilter = const ColorFilter.mode(Color(0x55000000), BlendMode.srcIn)
        ..imageFilter = ui.ImageFilter.blur(sigmaX: w * 0.02, sigmaY: w * 0.02));
      canvas.translate(w * 0.012, w * 0.02);
      _draw(canvas, w, box, le, re, nose, mouth, top);
      canvas.restore();
      _draw(canvas, w, box, le, re, nose, mouth, top);
      canvas.restore();
    }
  }

  void _draw(Canvas canvas, double w, Rect box, Offset le, Offset re, Offset nose, Offset mouth, Offset top) {
    final p = Paint()..isAntiAlias = true;
    void ear(Offset at, double rot, Color outer, Color inner, double ew, double eh, {bool point = false}) {
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(rot);
      if (point) {
        final path = Path()..moveTo(-ew / 2, eh / 2)..lineTo(0, -eh / 2)..lineTo(ew / 2, eh / 2)..close();
        canvas.drawPath(path, p..color = outer);
        final pin = Path()..moveTo(-ew / 4, eh / 2.4)..lineTo(0, -eh / 5)..lineTo(ew / 4, eh / 2.4)..close();
        canvas.drawPath(pin, p..color = inner);
      } else {
        canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: ew, height: eh), p..color = outer);
        canvas.drawOval(Rect.fromCenter(center: Offset(0, eh * 0.06), width: ew * 0.55, height: eh * 0.7), p..color = inner);
      }
      canvas.restore();
    }

    switch (lens) {
      case 1: // dog
        ear(Offset(box.left + w * 0.08, box.top + w * 0.18), -0.5, const Color(0xFF8B5A2B), const Color(0xFFC68A5A), w * 0.32, w * 0.55);
        ear(Offset(box.right - w * 0.08, box.top + w * 0.18), 0.5, const Color(0xFF8B5A2B), const Color(0xFFC68A5A), w * 0.32, w * 0.55);
        canvas.drawOval(Rect.fromCenter(center: nose, width: w * 0.2, height: w * 0.14), p..color = const Color(0xFF1C1B1F));
        canvas.drawCircle(nose + Offset(-w * 0.03, -w * 0.02), w * 0.02, p..color = Colors.white70);
        final tongue = RRect.fromRectAndRadius(Rect.fromCenter(center: mouth + Offset(0, w * 0.12), width: w * 0.18, height: w * 0.26), Radius.circular(w * 0.09));
        canvas.drawRRect(tongue, p..color = const Color(0xFFFF6B8B));
        canvas.drawLine(mouth + Offset(0, w * 0.02), mouth + Offset(0, w * 0.2), Paint()..color = const Color(0xFFE0446A)..strokeWidth = w * 0.012..strokeCap = StrokeCap.round);
      case 2: // cat
        ear(Offset(box.left + w * 0.18, box.top + w * 0.02), -0.3, const Color(0xFFFF9F43), const Color(0xFFFFB3C6), w * 0.4, w * 0.46, point: true);
        ear(Offset(box.right - w * 0.18, box.top + w * 0.02), 0.3, const Color(0xFFFF9F43), const Color(0xFFFFB3C6), w * 0.4, w * 0.46, point: true);
        final n = Path()..moveTo(nose.dx - w * 0.05, nose.dy - w * 0.03)..lineTo(nose.dx + w * 0.05, nose.dy - w * 0.03)..lineTo(nose.dx, nose.dy + w * 0.03)..close();
        canvas.drawPath(n, p..color = const Color(0xFFFF6B8B));
        final wh = Paint()..color = Colors.white..strokeWidth = w * 0.01..strokeCap = StrokeCap.round;
        for (final s in [-1.0, 1.0]) {
          for (final dy in [-0.03, 0.0, 0.03]) {
            canvas.drawLine(nose + Offset(s * w * 0.1, w * dy), nose + Offset(s * w * 0.38, w * (dy * 2.2)), wh);
          }
        }
      case 3: // bunny
        ear(Offset(box.left + w * 0.28, box.top - w * 0.3), -0.15, Colors.white, const Color(0xFFFFB3C6), w * 0.22, w * 0.7);
        ear(Offset(box.right - w * 0.28, box.top - w * 0.3), 0.15, Colors.white, const Color(0xFFFFB3C6), w * 0.22, w * 0.7);
        canvas.drawOval(Rect.fromCenter(center: nose, width: w * 0.1, height: w * 0.07), p..color = const Color(0xFFFF6B8B));
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(mouth.dx - w * 0.055, mouth.dy - w * 0.1, w * 0.05, w * 0.08), Radius.circular(w * 0.01)), p..color = Colors.white);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(mouth.dx + w * 0.005, mouth.dy - w * 0.1, w * 0.05, w * 0.08), Radius.circular(w * 0.01)), p..color = Colors.white);
      case 4: // shades
        final g = w * 0.4;
        for (final e in [le, re]) {
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: e, width: g, height: g * 0.72), Radius.circular(g * 0.2)), p..color = const Color(0xF0111111));
          canvas.drawLine(e + Offset(-g * 0.3, -g * 0.15), e + Offset(-g * 0.1, -g * 0.25), Paint()..color = Colors.white54..strokeWidth = w * 0.015..strokeCap = StrokeCap.round);
        }
        canvas.drawLine(le + Offset(g / 2, -g * 0.1), re - Offset(g / 2, g * 0.1), Paint()..color = const Color(0xFF111111)..strokeWidth = w * 0.03);
      case 5: // crown
        final cw = w * 0.85, ch = w * 0.4;
        final b = Offset(top.dx, top.dy - ch * 0.15);
        final crown = Path()
          ..moveTo(b.dx - cw / 2, b.dy)
          ..lineTo(b.dx - cw / 2, b.dy - ch)
          ..lineTo(b.dx - cw / 4, b.dy - ch * 0.45)
          ..lineTo(b.dx, b.dy - ch * 1.15)
          ..lineTo(b.dx + cw / 4, b.dy - ch * 0.45)
          ..lineTo(b.dx + cw / 2, b.dy - ch)
          ..lineTo(b.dx + cw / 2, b.dy)
          ..close();
        canvas.drawPath(crown, p..color = const Color(0xFFFFC300));
        canvas.drawCircle(Offset(b.dx, b.dy - ch * 0.35), w * 0.035, p..color = const Color(0xFFFF4D6D));
      case 6: // hearts
        void heart(Offset at, double s) {
          final h = Path()
            ..moveTo(at.dx, at.dy + s * 0.35)
            ..cubicTo(at.dx - s, at.dy - s * 0.3, at.dx - s * 0.4, at.dy - s, at.dx, at.dy - s * 0.4)
            ..cubicTo(at.dx + s * 0.4, at.dy - s, at.dx + s, at.dy - s * 0.3, at.dx, at.dy + s * 0.35);
          canvas.drawPath(h, p..color = const Color(0xFFFF4D6D));
        }
        heart(Offset(top.dx, top.dy - w * 0.14), w * 0.2);
        heart(Offset(top.dx - w * 0.34, top.dy - w * 0.02), w * 0.15);
        heart(Offset(top.dx + w * 0.34, top.dy - w * 0.02), w * 0.15);
        heart(le, w * 0.12);
        heart(re, w * 0.12);
      case 7: // clown
        canvas.drawCircle(nose, w * 0.12, p..color = const Color(0xFFFF2E2E));
        canvas.drawCircle(nose + Offset(-w * 0.03, -w * 0.03), w * 0.025, p..color = Colors.white60);
        canvas.drawCircle(Offset(le.dx - w * 0.06, le.dy + w * 0.2), w * 0.07, p..color = const Color(0x66FF4D6D));
        canvas.drawCircle(Offset(re.dx + w * 0.06, re.dy + w * 0.2), w * 0.07, p..color = const Color(0x66FF4D6D));
      case 8: // devil
        for (final s in [-1.0, 1.0]) {
          final base = Offset(top.dx + s * w * 0.26, top.dy + w * 0.06);
          final horn = Path()
            ..moveTo(base.dx - w * 0.1, base.dy)
            ..quadraticBezierTo(base.dx - s * w * 0.02, base.dy - w * 0.22, base.dx + s * w * 0.14, base.dy - w * 0.34)
            ..quadraticBezierTo(base.dx + s * w * 0.06, base.dy - w * 0.12, base.dx + w * 0.1, base.dy)
            ..close();
          canvas.drawPath(horn, p..color = const Color(0xFFE53935));
        }
      case 9: // halo
        final r = Rect.fromCenter(center: Offset(top.dx, top.dy - w * 0.12), width: w * 0.6, height: w * 0.17);
        canvas.drawOval(r, Paint()..color = const Color(0x55FFE066)..style = PaintingStyle.stroke..strokeWidth = w * 0.09..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.04));
        canvas.drawOval(r, Paint()..color = const Color(0xFFFFD54A)..style = PaintingStyle.stroke..strokeWidth = w * 0.045);
      case 10: // flower crown
        final colors = [const Color(0xFFFF6FA5), const Color(0xFFFFD54A), const Color(0xFFB57BFF), const Color(0xFFFFFFFF), const Color(0xFFFF9A6B)];
        for (var i = 0; i < 7; i++) {
          final t = i / 6;
          final ang = math.pi * (1.05 + 0.9 * t);
          final at = Offset(top.dx + math.cos(ang) * w * 0.5, top.dy + w * 0.16 + math.sin(ang) * w * 0.22);
          final col = colors[i % colors.length];
          for (var k = 0; k < 5; k++) {
            final a = k * math.pi * 2 / 5;
            canvas.drawCircle(at + Offset(math.cos(a), math.sin(a)) * (w * 0.035), w * 0.032, p..color = col);
          }
          canvas.drawCircle(at, w * 0.02, p..color = const Color(0xFFFFE08A));
        }
      case 11: // party hat
        final b = Offset(top.dx + w * 0.05, top.dy + w * 0.04);
        final hat = Path()..moveTo(b.dx - w * 0.2, b.dy)..lineTo(b.dx, b.dy - w * 0.5)..lineTo(b.dx + w * 0.2, b.dy)..close();
        canvas.drawPath(hat, p..color = const Color(0xFF7C4DFF));
        for (var i = 1; i < 4; i++) {
          canvas.drawLine(Offset(b.dx - w * 0.2 + i * w * 0.07, b.dy), Offset(b.dx - w * 0.02 + i * w * 0.02, b.dy - w * 0.45 + i * w * 0.04), Paint()..color = const Color(0xFFFFD54A)..strokeWidth = w * 0.02);
        }
        canvas.drawCircle(Offset(b.dx, b.dy - w * 0.5), w * 0.05, p..color = const Color(0xFFFF6FA5));
      case 12: // unicorn
        final b = Offset(top.dx, top.dy + w * 0.06);
        final horn = Path()..moveTo(b.dx - w * 0.08, b.dy)..lineTo(b.dx, b.dy - w * 0.46)..lineTo(b.dx + w * 0.08, b.dy)..close();
        canvas.drawPath(horn, p..color = const Color(0xFFFFE08A));
        for (var i = 1; i < 4; i++) {
          canvas.drawLine(Offset(b.dx - w * 0.075 + i * w * 0.005, b.dy - i * w * 0.1), Offset(b.dx + w * 0.075 - i * w * 0.005, b.dy - i * w * 0.1 + w * 0.025), Paint()..color = const Color(0xFFFF9ECF)..strokeWidth = w * 0.018);
        }
        ear(Offset(box.left + w * 0.22, box.top + w * 0.02), -0.4, const Color(0xFFF3E9FF), const Color(0xFFFFB3C6), w * 0.2, w * 0.3, point: true);
        ear(Offset(box.right - w * 0.22, box.top + w * 0.02), 0.4, const Color(0xFFF3E9FF), const Color(0xFFFFB3C6), w * 0.2, w * 0.3, point: true);
      case 13: // mustache
        final m = Offset(nose.dx, (nose.dy + mouth.dy) / 2 - w * 0.01);
        final path = Path()
          ..moveTo(m.dx, m.dy)
          ..cubicTo(m.dx - w * 0.08, m.dy - w * 0.08, m.dx - w * 0.22, m.dy - w * 0.04, m.dx - w * 0.3, m.dy + w * 0.06)
          ..cubicTo(m.dx - w * 0.18, m.dy + w * 0.03, m.dx - w * 0.08, m.dy + w * 0.04, m.dx, m.dy + w * 0.03)
          ..cubicTo(m.dx + w * 0.08, m.dy + w * 0.04, m.dx + w * 0.18, m.dy + w * 0.03, m.dx + w * 0.3, m.dy + w * 0.06)
          ..cubicTo(m.dx + w * 0.22, m.dy - w * 0.04, m.dx + w * 0.08, m.dy - w * 0.08, m.dx, m.dy)
          ..close();
        canvas.drawPath(path, p..color = const Color(0xFF3B2A20));
      case 14: // nerd glasses
        final g = w * 0.36;
        final ring = Paint()..color = const Color(0xFF222222)..style = PaintingStyle.stroke..strokeWidth = w * 0.035;
        for (final e in [le, re]) {
          canvas.drawCircle(e, g / 2, Paint()..color = const Color(0x22FFFFFF));
          canvas.drawCircle(e, g / 2, ring);
        }
        canvas.drawLine(le + Offset(g / 2, 0), re - Offset(g / 2, 0), ring);
        canvas.drawLine(le - Offset(g / 2, 0), le - Offset(g / 2 + w * 0.12, -w * 0.02), ring);
        canvas.drawLine(re + Offset(g / 2, 0), re + Offset(g / 2 + w * 0.12, w * 0.02), ring);
      case 15: // pirate
        final eye = re;
        canvas.drawCircle(eye, w * 0.13, p..color = const Color(0xFF151515));
        canvas.drawLine(eye + Offset(-w * 0.13, -w * 0.08), Offset(box.left + w * 0.02, top.dy + w * 0.2), Paint()..color = const Color(0xFF151515)..strokeWidth = w * 0.025);
        canvas.drawLine(eye + Offset(w * 0.13, -w * 0.04), Offset(box.right - w * 0.02, top.dy + w * 0.2), Paint()..color = const Color(0xFF151515)..strokeWidth = w * 0.025);
        final band = Rect.fromLTRB(box.left - w * 0.02, top.dy + w * 0.02, box.right + w * 0.02, top.dy + w * 0.2);
        canvas.drawRRect(RRect.fromRectAndRadius(band, Radius.circular(w * 0.06)), p..color = const Color(0xFFD62828));
        for (var i = 0; i < 6; i++) {
          canvas.drawCircle(Offset(band.left + band.width * (0.12 + i * 0.15), band.center.dy), w * 0.014, p..color = Colors.white);
        }
      case 16: // alien
        for (final s in [-1.0, 1.0]) {
          final base = Offset(top.dx + s * w * 0.2, top.dy + w * 0.04);
          final tip = Offset(base.dx + s * w * 0.12, base.dy - w * 0.4);
          canvas.drawLine(base, tip, Paint()..color = const Color(0xFF5BD97A)..strokeWidth = w * 0.03..strokeCap = StrokeCap.round);
          canvas.drawCircle(tip, w * 0.055, p..color = const Color(0xFF8CF5A6));
        }
        for (final e in [le, re]) {
          canvas.save();
          canvas.translate(e.dx, e.dy);
          canvas.rotate(e == le ? 0.35 : -0.35);
          canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: w * 0.3, height: w * 0.17), p..color = const Color(0xF0101418));
          canvas.drawOval(Rect.fromCenter(center: Offset(-w * 0.04, -w * 0.02), width: w * 0.06, height: w * 0.03), p..color = Colors.white54);
          canvas.restore();
        }
      case 17: // cowboy hat
        final b = Offset(top.dx, top.dy + w * 0.08);
        canvas.drawOval(Rect.fromCenter(center: b, width: w * 1.15, height: w * 0.2), p..color = const Color(0xFF9C6B3F));
        final crown = RRect.fromRectAndRadius(Rect.fromLTRB(b.dx - w * 0.27, b.dy - w * 0.38, b.dx + w * 0.27, b.dy), Radius.circular(w * 0.12));
        canvas.drawRRect(crown, p..color = const Color(0xFFB07C4A));
        canvas.drawRect(Rect.fromLTRB(b.dx - w * 0.27, b.dy - w * 0.12, b.dx + w * 0.27, b.dy - w * 0.04), p..color = const Color(0xFF5A3A1E));
      case 18: // stars
        void star(Offset at, double r, Color c) {
          final path = Path();
          for (var i = 0; i < 10; i++) {
            final rr = i.isEven ? r : r * 0.45;
            final a = -math.pi / 2 + i * math.pi / 5;
            final pt = at + Offset(math.cos(a), math.sin(a)) * rr;
            i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
          }
          path.close();
          canvas.drawPath(path, p..color = c);
        }
        star(le, w * 0.15, const Color(0xFFFFD54A));
        star(re, w * 0.15, const Color(0xFFFFD54A));
        star(Offset(top.dx - w * 0.38, top.dy + w * 0.1), w * 0.07, Colors.white);
        star(Offset(top.dx + w * 0.4, top.dy - w * 0.02), w * 0.09, const Color(0xFFFF9ECF));
        star(Offset(top.dx + w * 0.05, top.dy - w * 0.16), w * 0.06, Colors.white);
        star(Offset(box.right + w * 0.02, mouth.dy), w * 0.06, const Color(0xFFB57BFF));
      default:
        _more(canvas, w, box, le, re, nose, mouth, top);
    }
  }

  // ── The lenses added in build 87 ──
  void _more(Canvas canvas, double w, Rect box, Offset le, Offset re, Offset nose, Offset mouth, Offset top) {
    final p = Paint()..isAntiAlias = true;
    Paint line(Color c, double width) => Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = width..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round..isAntiAlias = true;
    void roundEar(Offset at, double r, Color outer, Color inner) {
      canvas.drawCircle(at, r, p..color = outer);
      canvas.drawCircle(at, r * 0.55, p..color = inner);
      canvas.drawCircle(at, r, line(Color.lerp(outer, Colors.black, 0.35)!, w * 0.012));
    }
    void snout(Color c, {double width = 0.36, double height = 0.24}) {
      final r = Rect.fromCenter(center: Offset(nose.dx, (nose.dy + mouth.dy) / 2), width: w * width, height: w * height);
      canvas.drawOval(r, p..color = c);
      canvas.drawOval(r, line(Color.lerp(c, Colors.black, 0.3)!, w * 0.01));
    }
    void noseBlob(Color c, double size) {
      canvas.drawOval(Rect.fromCenter(center: nose, width: w * size, height: w * size * 0.7), p..color = c);
      canvas.drawCircle(nose + Offset(-w * size * 0.2, -w * size * 0.12), w * size * 0.12, p..color = Colors.white60);
    }
    Path pointEar(Offset base, double s, double h, double width) => Path()
      ..moveTo(base.dx - width / 2, base.dy)
      ..quadraticBezierTo(base.dx + s * width * 0.1, base.dy - h * 0.5, base.dx + s * width * 0.25, base.dy - h)
      ..quadraticBezierTo(base.dx + width * 0.5, base.dy - h * 0.4, base.dx + width / 2, base.dy)
      ..close();
    void star(Offset at, double r, Color c, {double inner = 0.45}) {
      final path = Path();
      for (var i = 0; i < 10; i++) {
        final rr = i.isEven ? r : r * inner;
        final a = -math.pi / 2 + i * math.pi / 5;
        final pt = at + Offset(math.cos(a), math.sin(a)) * rr;
        i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(path..close(), p..color = c);
    }
    void heart(Offset at, double s, Color c) {
      final h = Path()
        ..moveTo(at.dx, at.dy + s * 0.35)
        ..cubicTo(at.dx - s, at.dy - s * 0.3, at.dx - s * 0.4, at.dy - s, at.dx, at.dy - s * 0.4)
        ..cubicTo(at.dx + s * 0.4, at.dy - s, at.dx + s, at.dy - s * 0.3, at.dx, at.dy + s * 0.35);
      canvas.drawPath(h, p..color = c);
    }
    void hatBrim(Offset b, double width, Color c) => canvas.drawOval(Rect.fromCenter(center: b, width: width, height: w * 0.16), p..color = c);
    final l = Offset(box.left + w * 0.12, box.top + w * 0.08), r = Offset(box.right - w * 0.12, box.top + w * 0.08);

    switch (lens) {
      case 19: // bear
        roundEar(l, w * 0.15, const Color(0xFF8B5A2B), const Color(0xFFC68A5A));
        roundEar(r, w * 0.15, const Color(0xFF8B5A2B), const Color(0xFFC68A5A));
        snout(const Color(0xFFD9A877));
        noseBlob(const Color(0xFF2B1B12), 0.14);
      case 20: // panda
        roundEar(l, w * 0.14, const Color(0xFF151515), const Color(0xFF2E2E2E));
        roundEar(r, w * 0.14, const Color(0xFF151515), const Color(0xFF2E2E2E));
        for (final e in [le, re]) {
          canvas.save();
          canvas.translate(e.dx, e.dy);
          canvas.rotate(e == le ? 0.5 : -0.5);
          canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: w * 0.24, height: w * 0.3), p..color = const Color(0xCC151515));
          canvas.restore();
          canvas.drawCircle(e, w * 0.035, p..color = Colors.white70);
        }
        noseBlob(const Color(0xFF151515), 0.12);
      case 21: // fox
        canvas.drawPath(pointEar(Offset(box.left + w * 0.2, box.top + w * 0.1), -1, w * 0.42, w * 0.3), p..color = const Color(0xFFFF7A1A));
        canvas.drawPath(pointEar(Offset(box.right - w * 0.2, box.top + w * 0.1), 1, w * 0.42, w * 0.3), p..color = const Color(0xFFFF7A1A));
        canvas.drawPath(pointEar(Offset(box.left + w * 0.2, box.top + w * 0.08), -1, w * 0.26, w * 0.15), p..color = const Color(0xFF2B1B12));
        canvas.drawPath(pointEar(Offset(box.right - w * 0.2, box.top + w * 0.08), 1, w * 0.26, w * 0.15), p..color = const Color(0xFF2B1B12));
        noseBlob(const Color(0xFF1C1B1F), 0.11);
        final wh = line(Colors.white, w * 0.009);
        for (final s in [-1.0, 1.0]) {
          canvas.drawLine(nose + Offset(s * w * 0.1, w * 0.04), nose + Offset(s * w * 0.32, 0), wh);
          canvas.drawLine(nose + Offset(s * w * 0.1, w * 0.07), nose + Offset(s * w * 0.32, w * 0.08), wh);
        }
      case 22: // frog
        for (final e in [le, re]) {
          final c = Offset(e.dx, box.top + w * 0.02);
          canvas.drawCircle(c, w * 0.17, p..color = const Color(0xFF52C76A));
          canvas.drawCircle(c, w * 0.11, p..color = Colors.white);
          canvas.drawCircle(c + Offset(0, w * 0.02), w * 0.06, p..color = const Color(0xFF151515));
          canvas.drawCircle(c, w * 0.17, line(const Color(0xFF2E8B57), w * 0.012));
        }
        canvas.drawArc(Rect.fromCenter(center: mouth, width: w * 0.62, height: w * 0.3), 0.15, math.pi - 0.3, false, line(const Color(0xFF2E8B57), w * 0.025));
        for (final s in [-1.0, 1.0]) {
          canvas.drawCircle(Offset(nose.dx + s * w * 0.28, nose.dy + w * 0.04), w * 0.06, p..color = const Color(0x66FF6F91));
        }
      case 23: // lion
        for (var i = 0; i < 16; i++) {
          final a = math.pi * 2 * i / 16;
          final c = box.center + Offset(math.cos(a) * w * 0.62, math.sin(a) * w * 0.72);
          canvas.drawCircle(c, w * 0.17, p..color = i.isEven ? const Color(0xC8D9822B) : const Color(0xC8B5651D));
        }
        roundEar(l, w * 0.1, const Color(0xFFE0A040), const Color(0xFFF3C77A));
        roundEar(r, w * 0.1, const Color(0xFFE0A040), const Color(0xFFF3C77A));
        snout(const Color(0xFFF3D9A8), width: 0.32, height: 0.2);
        noseBlob(const Color(0xFF6B3E1F), 0.12);
      case 24: // tiger
        roundEar(l, w * 0.13, const Color(0xFFFF8C1A), const Color(0xFFFFE0B2));
        roundEar(r, w * 0.13, const Color(0xFFFF8C1A), const Color(0xFFFFE0B2));
        final st = p..color = const Color(0xE6151515);
        for (final s in [-1.0, 1.0]) {
          for (var k = 0; k < 3; k++) {
            final y = nose.dy - w * 0.05 + k * w * 0.08;
            final x = box.center.dx + s * w * 0.48;
            canvas.drawPath(Path()..moveTo(x, y)..lineTo(x - s * w * 0.16, y + w * 0.02)..lineTo(x, y + w * 0.045)..close(), st);
          }
        }
        for (var k = -1; k <= 1; k++) {
          canvas.drawPath(Path()..moveTo(top.dx + k * w * 0.08, top.dy + w * 0.04)..lineTo(top.dx + k * w * 0.06, top.dy + w * 0.2)..lineTo(top.dx + k * w * 0.1, top.dy + w * 0.04)..close(), st);
        }
        noseBlob(const Color(0xFFFF6B8B), 0.1);
      case 25: // koala
        for (final c in [Offset(box.left - w * 0.02, box.top + w * 0.2), Offset(box.right + w * 0.02, box.top + w * 0.2)]) {
          canvas.drawCircle(c, w * 0.2, p..color = const Color(0xFF9EA3A8));
          canvas.drawCircle(c, w * 0.13, p..color = const Color(0xFFF1E4E8));
        }
        canvas.drawOval(Rect.fromCenter(center: nose, width: w * 0.18, height: w * 0.24), p..color = const Color(0xFF2E2E33));
        canvas.drawCircle(nose + Offset(-w * 0.03, -w * 0.06), w * 0.02, p..color = Colors.white54);
      case 26: // mouse
        roundEar(Offset(box.left - w * 0.02, box.top + w * 0.02), w * 0.21, const Color(0xFFB0B7C3), const Color(0xFFFFB3C6));
        roundEar(Offset(box.right + w * 0.02, box.top + w * 0.02), w * 0.21, const Color(0xFFB0B7C3), const Color(0xFFFFB3C6));
        noseBlob(const Color(0xFFFF6B8B), 0.08);
        final wh = line(const Color(0xFF555555), w * 0.008);
        for (final s in [-1.0, 1.0]) {
          for (final dy in [-0.02, 0.02]) {
            canvas.drawLine(nose + Offset(s * w * 0.06, w * dy), nose + Offset(s * w * 0.34, w * dy * 3), wh);
          }
        }
      case 27: // pig
        canvas.drawPath(pointEar(Offset(box.left + w * 0.18, box.top + w * 0.12), -1, w * 0.26, w * 0.24), p..color = const Color(0xFFFFA7C4));
        canvas.drawPath(pointEar(Offset(box.right - w * 0.18, box.top + w * 0.12), 1, w * 0.26, w * 0.24), p..color = const Color(0xFFFFA7C4));
        final sn = Rect.fromCenter(center: nose + Offset(0, w * 0.02), width: w * 0.24, height: w * 0.16);
        canvas.drawOval(sn, p..color = const Color(0xFFFF8FB1));
        canvas.drawOval(sn, line(const Color(0xFFE06C93), w * 0.01));
        for (final s in [-1.0, 1.0]) {
          canvas.drawOval(Rect.fromCenter(center: sn.center + Offset(s * w * 0.05, 0), width: w * 0.04, height: w * 0.06), p..color = const Color(0xFFB8436B));
        }
      case 28: // robot
        final plate = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset((le.dx + re.dx) / 2, le.dy), width: w * 0.86, height: w * 0.24), Radius.circular(w * 0.05));
        canvas.drawRRect(plate, p..color = const Color(0xFF8D99AE));
        canvas.drawRRect(plate, line(const Color(0xFF4A5568), w * 0.015));
        for (final e in [le, re]) {
          canvas.drawCircle(e, w * 0.08, p..color = const Color(0xFF00F5D4));
          canvas.drawCircle(e, w * 0.04, p..color = Colors.white);
        }
        canvas.drawLine(Offset(top.dx, top.dy + w * 0.04), Offset(top.dx, top.dy - w * 0.2), line(const Color(0xFF4A5568), w * 0.02));
        canvas.drawCircle(Offset(top.dx, top.dy - w * 0.22), w * 0.045, p..color = const Color(0xFFFF4D6D));
        final grill = RRect.fromRectAndRadius(Rect.fromCenter(center: mouth, width: w * 0.34, height: w * 0.1), Radius.circular(w * 0.02));
        canvas.drawRRect(grill, p..color = const Color(0xFF4A5568));
        for (var k = 1; k < 5; k++) {
          canvas.drawLine(Offset(grill.left + grill.width * k / 5, grill.top), Offset(grill.left + grill.width * k / 5, grill.bottom), line(const Color(0xFF8D99AE), w * 0.008));
        }
      case 29: // zombie
        canvas.drawOval(box.inflate(-w * 0.04), p..color = const Color(0x3355AA55));
        for (final e in [le, re]) {
          canvas.drawCircle(e, w * 0.1, p..color = const Color(0x664A2A5A));
        }
        canvas.drawLine(Offset(box.left + w * 0.2, top.dy + w * 0.18), Offset(box.left + w * 0.36, top.dy + w * 0.3), line(const Color(0xFF7A1F1F), w * 0.014));
        for (var k = 0; k < 3; k++) {
          canvas.drawLine(Offset(box.left + w * (0.23 + k * 0.05), top.dy + w * (0.18 + k * 0.04)), Offset(box.left + w * (0.27 + k * 0.05), top.dy + w * (0.16 + k * 0.04)), line(const Color(0xFF7A1F1F), w * 0.008));
        }
        canvas.drawArc(Rect.fromCenter(center: mouth, width: w * 0.3, height: w * 0.14), math.pi + 0.3, math.pi - 0.6, false, line(const Color(0xFF3A2A22), w * 0.02));
      case 30: // vampire
        canvas.drawPath(Path()..moveTo(box.left - w * 0.2, box.bottom)..lineTo(box.left - w * 0.05, mouth.dy - w * 0.1)..lineTo(box.left + w * 0.15, box.bottom + w * 0.1)..close(), p..color = const Color(0xFF8B0000));
        canvas.drawPath(Path()..moveTo(box.right + w * 0.2, box.bottom)..lineTo(box.right + w * 0.05, mouth.dy - w * 0.1)..lineTo(box.right - w * 0.15, box.bottom + w * 0.1)..close(), p..color = const Color(0xFF8B0000));
        for (final s in [-1.0, 1.0]) {
          canvas.drawPath(Path()..moveTo(mouth.dx + s * w * 0.06 - w * 0.025, mouth.dy)..lineTo(mouth.dx + s * w * 0.06 + w * 0.025, mouth.dy)..lineTo(mouth.dx + s * w * 0.06, mouth.dy + w * 0.09)..close(), p..color = Colors.white);
        }
        canvas.drawPath(Path()..moveTo(top.dx - w * 0.1, top.dy + w * 0.02)..lineTo(top.dx, top.dy + w * 0.12)..lineTo(top.dx + w * 0.1, top.dy + w * 0.02)..close(), p..color = const Color(0xFF151515));
      case 31: // ghost
        canvas.drawOval(box.inflate(w * 0.06), p..color = const Color(0x55FFFFFF));
        for (final e in [le, re]) {
          canvas.drawOval(Rect.fromCenter(center: e, width: w * 0.14, height: w * 0.2), p..color = const Color(0xFF151515));
        }
        canvas.drawOval(Rect.fromCenter(center: mouth, width: w * 0.14, height: w * 0.18), p..color = const Color(0xFF151515));
      case 32: // skull
        canvas.drawOval(box.inflate(-w * 0.02), p..color = const Color(0x88FFFFFF));
        for (final e in [le, re]) {
          canvas.drawOval(Rect.fromCenter(center: e, width: w * 0.2, height: w * 0.18), p..color = const Color(0xFF151515));
        }
        canvas.drawPath(Path()..moveTo(nose.dx, nose.dy - w * 0.05)..lineTo(nose.dx + w * 0.05, nose.dy + w * 0.04)..lineTo(nose.dx - w * 0.05, nose.dy + w * 0.04)..close(), p..color = const Color(0xFF151515));
        final t = Rect.fromCenter(center: mouth, width: w * 0.36, height: w * 0.1);
        canvas.drawRect(t, p..color = Colors.white);
        for (var k = 0; k <= 6; k++) {
          canvas.drawLine(Offset(t.left + t.width * k / 6, t.top), Offset(t.left + t.width * k / 6, t.bottom), line(const Color(0xFF151515), w * 0.008));
        }
        canvas.drawRect(t, line(const Color(0xFF151515), w * 0.01));
      case 33 || 34: // wizard and witch hats
        final b = Offset(top.dx, top.dy + w * 0.08);
        final col = lens == 33 ? const Color(0xFF3D348B) : const Color(0xFF1C1B1F);
        hatBrim(b, w * 1.2, col);
        canvas.drawPath(Path()..moveTo(b.dx - w * 0.3, b.dy)..quadraticBezierTo(b.dx - w * 0.05, b.dy - w * 0.4, b.dx + w * 0.2, b.dy - w * 0.75)..quadraticBezierTo(b.dx + w * 0.12, b.dy - w * 0.3, b.dx + w * 0.3, b.dy)..close(), p..color = col);
        if (lens == 33) {
          star(Offset(b.dx - w * 0.05, b.dy - w * 0.2), w * 0.06, const Color(0xFFFFD60A));
          star(Offset(b.dx + w * 0.1, b.dy - w * 0.42), w * 0.04, const Color(0xFFFFD60A));
        } else {
          canvas.drawRect(Rect.fromLTRB(b.dx - w * 0.29, b.dy - w * 0.1, b.dx + w * 0.29, b.dy - w * 0.02), p..color = const Color(0xFF7B2CBF));
          canvas.drawRect(Rect.fromCenter(center: Offset(b.dx, b.dy - w * 0.06), width: w * 0.08, height: w * 0.08), line(const Color(0xFFFFD60A), w * 0.012));
        }
      case 35: // hero mask
        final m = Path()
          ..moveTo(box.left - w * 0.04, le.dy - w * 0.02)
          ..quadraticBezierTo(le.dx, le.dy - w * 0.2, (le.dx + re.dx) / 2, le.dy - w * 0.04)
          ..quadraticBezierTo(re.dx, re.dy - w * 0.2, box.right + w * 0.04, re.dy - w * 0.02)
          ..quadraticBezierTo(re.dx + w * 0.06, re.dy + w * 0.16, (le.dx + re.dx) / 2, le.dy + w * 0.06)
          ..quadraticBezierTo(le.dx - w * 0.06, le.dy + w * 0.16, box.left - w * 0.04, le.dy - w * 0.02)
          ..close();
        canvas.drawPath(m, p..color = const Color(0xFFD62828));
        for (final e in [le, re]) {
          canvas.drawOval(Rect.fromCenter(center: e, width: w * 0.16, height: w * 0.1), p..color = Colors.white);
        }
      case 36: // ninja
        final band = Rect.fromLTRB(box.left - w * 0.06, top.dy + w * 0.06, box.right + w * 0.06, le.dy - w * 0.1);
        canvas.drawRRect(RRect.fromRectAndRadius(band, Radius.circular(w * 0.08)), p..color = const Color(0xFF1C1B1F));
        canvas.drawRRect(RRect.fromRectAndCorners(Rect.fromLTRB(box.left - w * 0.02, le.dy + w * 0.1, box.right + w * 0.02, box.bottom + w * 0.04), bottomLeft: Radius.circular(w * 0.4), bottomRight: Radius.circular(w * 0.4), topLeft: Radius.circular(w * 0.06), topRight: Radius.circular(w * 0.06)), p..color = const Color(0xFF1C1B1F));
        canvas.drawRect(Rect.fromCenter(center: Offset(top.dx, band.center.dy), width: w * 0.16, height: band.height * 0.6), p..color = const Color(0xFFB0B7C3));
        canvas.drawPath(Path()..moveTo(box.right + w * 0.04, band.center.dy)..lineTo(box.right + w * 0.36, band.center.dy - w * 0.1)..lineTo(box.right + w * 0.3, band.center.dy + w * 0.06)..close(), p..color = const Color(0xFF1C1B1F));
      case 37: // chef
        final b = Offset(top.dx, top.dy + w * 0.06);
        canvas.drawRect(Rect.fromLTRB(b.dx - w * 0.3, b.dy - w * 0.22, b.dx + w * 0.3, b.dy), p..color = Colors.white);
        for (final o in [Offset(-0.22, -0.32), Offset(0, -0.4), Offset(0.22, -0.32), Offset(-0.11, -0.38), Offset(0.11, -0.38)]) {
          canvas.drawCircle(b + Offset(o.dx * w, o.dy * w), w * 0.17, p..color = Colors.white);
        }
        canvas.drawLine(Offset(b.dx - w * 0.3, b.dy - w * 0.05), Offset(b.dx + w * 0.3, b.dy - w * 0.05), line(const Color(0xFFDDDDDD), w * 0.012));
        final m = Offset(nose.dx, (nose.dy + mouth.dy) / 2);
        canvas.drawPath(Path()..moveTo(m.dx, m.dy)..quadraticBezierTo(m.dx - w * 0.12, m.dy - w * 0.06, m.dx - w * 0.24, m.dy - w * 0.08)..quadraticBezierTo(m.dx - w * 0.12, m.dy + w * 0.04, m.dx, m.dy + w * 0.02)..quadraticBezierTo(m.dx + w * 0.12, m.dy + w * 0.04, m.dx + w * 0.24, m.dy - w * 0.08)..quadraticBezierTo(m.dx + w * 0.12, m.dy - w * 0.06, m.dx, m.dy)..close(), p..color = const Color(0xFF2B1B12));
      case 38: // graduation cap
        final b = Offset(top.dx, top.dy + w * 0.04);
        canvas.drawRect(Rect.fromLTRB(b.dx - w * 0.26, b.dy - w * 0.14, b.dx + w * 0.26, b.dy + w * 0.02), p..color = const Color(0xFF1C1B1F));
        canvas.drawPath(Path()..moveTo(b.dx - w * 0.6, b.dy - w * 0.18)..lineTo(b.dx, b.dy - w * 0.36)..lineTo(b.dx + w * 0.6, b.dy - w * 0.18)..lineTo(b.dx, b.dy - w * 0.02)..close(), p..color = const Color(0xFF2B2B2F));
        canvas.drawLine(Offset(b.dx, b.dy - w * 0.19), Offset(b.dx + w * 0.42, b.dy - w * 0.1), line(const Color(0xFFFFC300), w * 0.015));
        canvas.drawLine(Offset(b.dx + w * 0.42, b.dy - w * 0.1), Offset(b.dx + w * 0.42, b.dy + w * 0.14), line(const Color(0xFFFFC300), w * 0.015));
        canvas.drawCircle(Offset(b.dx + w * 0.42, b.dy + w * 0.16), w * 0.03, p..color = const Color(0xFFFFC300));
      case 39: // headphones
        canvas.drawArc(Rect.fromCenter(center: box.center, width: w * 1.18, height: box.height * 1.2), math.pi + 0.15, math.pi - 0.3, false, line(const Color(0xFF1C1B1F), w * 0.06));
        for (final s in [-1.0, 1.0]) {
          final c = Offset(box.center.dx + s * w * 0.58, le.dy + w * 0.06);
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: w * 0.2, height: w * 0.36), Radius.circular(w * 0.08)), p..color = const Color(0xFF1C1B1F));
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: w * 0.12, height: w * 0.26), Radius.circular(w * 0.05)), p..color = const Color(0xFFFF4D6D));
        }
      case 40: // big glasses
        final g = w * 0.42;
        for (final e in [le, re]) {
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: e, width: g, height: g * 0.86), Radius.circular(g * 0.3)), p..color = const Color(0x22FFFFFF));
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: e, width: g, height: g * 0.86), Radius.circular(g * 0.3)), line(const Color(0xFFFF4D6D), w * 0.04));
        }
        canvas.drawLine(le + Offset(g / 2, 0), re - Offset(g / 2, 0), line(const Color(0xFFFF4D6D), w * 0.03));
      case 41: // star glasses
        for (final e in [le, re]) {
          star(e, w * 0.24, const Color(0xCCFFD60A), inner: 0.55);
          canvas.drawCircle(e, w * 0.05, p..color = Colors.white60);
        }
        canvas.drawLine(le + Offset(w * 0.14, 0), re - Offset(w * 0.14, 0), line(const Color(0xFFFFB000), w * 0.025));
      case 42: // heart glasses
        for (final e in [le, re]) {
          heart(e + Offset(0, w * 0.04), w * 0.24, const Color(0xDDFF2D6F));
        }
        canvas.drawLine(le + Offset(w * 0.14, -w * 0.02), re - Offset(w * 0.14, w * 0.02), line(const Color(0xFFB5179E), w * 0.025));
      case 43: // tears
        for (final e in [le, re]) {
          final s = e == le ? -1.0 : 1.0;
          final stream = Path()..moveTo(e.dx - w * 0.04, e.dy + w * 0.05)..quadraticBezierTo(e.dx + s * w * 0.02, box.bottom, e.dx + s * w * 0.06, box.bottom + w * 0.2)..lineTo(e.dx + s * w * 0.14, box.bottom + w * 0.2)..quadraticBezierTo(e.dx + s * w * 0.08, box.bottom, e.dx + w * 0.04, e.dy + w * 0.05)..close();
          canvas.drawPath(stream, p..color = const Color(0xCC7FD1FF));
        }
      case 44: // blush and sparkles
        for (final e in [le, re]) {
          canvas.drawOval(Rect.fromCenter(center: e + Offset(0, w * 0.2), width: w * 0.22, height: w * 0.12), p..color = const Color(0x66FF6F91));
        }
        star(Offset(box.left, top.dy + w * 0.2), w * 0.06, Colors.white, inner: 0.3);
        star(Offset(box.right, top.dy + w * 0.1), w * 0.08, Colors.white, inner: 0.3);
        star(Offset(box.right + w * 0.06, mouth.dy), w * 0.05, const Color(0xFFFFE066), inner: 0.3);
      case 45: // angry steam
        for (final s in [-1.0, 1.0]) {
          final c = Offset(box.center.dx + s * w * 0.6, top.dy + w * 0.1);
          for (var k = 0; k < 3; k++) {
            canvas.drawCircle(c + Offset(s * k * w * 0.08, -k * w * 0.1), w * (0.08 - k * 0.015), p..color = const Color(0xCCFFFFFF));
          }
        }
        canvas.drawOval(box.inflate(-w * 0.06), p..color = const Color(0x33FF2E2E));
        for (final s in [-1.0, 1.0]) {
          final at = Offset(top.dx + s * w * 0.22, top.dy + w * 0.12);
          canvas.drawLine(at - Offset(w * 0.04, w * 0.04), at + Offset(w * 0.04, w * 0.04), line(const Color(0xFFD62828), w * 0.02));
          canvas.drawLine(at + Offset(-w * 0.04, w * 0.04), at + Offset(w * 0.04, -w * 0.04), line(const Color(0xFFD62828), w * 0.02));
        }
      case 46: // mind blown
        for (var i = 0; i < 9; i++) {
          final a = math.pi * (1.1 + 0.8 * i / 8);
          final c = Offset(top.dx + math.cos(a) * w * 0.35, top.dy + math.sin(a) * w * 0.35);
          canvas.drawCircle(c, w * (0.1 + (i % 3) * 0.03), p..color = i.isEven ? const Color(0xE6FF9F1C) : const Color(0xE6FFD60A));
        }
        canvas.drawCircle(Offset(top.dx, top.dy - w * 0.3), w * 0.16, p..color = const Color(0xE6FF4D1A));
        star(Offset(top.dx, top.dy - w * 0.3), w * 0.12, const Color(0xFFFFF3B0));
    }
  }
}

/// Paints the lens into a still picture, for sending.
Future<ui.Image> bakeLens(ui.Image img, int lens, List<PzFace> faces) async {
  if (lens == 0 || faces.isEmpty) return img;
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  final size = Size(img.width.toDouble(), img.height.toDouble());
  canvas.drawImage(img, Offset.zero, Paint());
  PzLensPainter(lens: lens, faces: faces, map: PzLensPainter.fill).paint(canvas, size);
  return rec.endRecording().toImage(img.width, img.height);
}
