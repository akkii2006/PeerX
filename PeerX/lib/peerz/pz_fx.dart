import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// A colour look: a 4x5 colour matrix.
class PzLook {
  final String name;
  final List<double> m;
  const PzLook(this.name, this.m);
  ColorFilter get filter => ColorFilter.matrix(m);
  bool get isNone => identical(this, pzLooks.first);
}

List<double> _sat(double s) {
  const r = 0.2126, g = 0.7152, b = 0.0722;
  return [
    r * (1 - s) + s, g * (1 - s), b * (1 - s), 0, 0,
    r * (1 - s), g * (1 - s) + s, b * (1 - s), 0, 0,
    r * (1 - s), g * (1 - s), b * (1 - s) + s, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

List<double> _mix(double rr, double gg, double bb, [double or = 0, double og = 0, double ob = 0, double sat = 1, double contrast = 1]) {
  final s = _sat(sat);
  final c = contrast;
  final t = (1 - c) * 128;
  return [
    s[0] * rr * c, s[1] * rr * c, s[2] * rr * c, 0, t * rr + or,
    s[5] * gg * c, s[6] * gg * c, s[7] * gg * c, 0, t * gg + og,
    s[10] * bb * c, s[11] * bb * c, s[12] * bb * c, 0, t * bb + ob,
    0, 0, 0, 1, 0,
  ];
}

final pzLooks = <PzLook>[
  const PzLook('Normal', [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0]),
  PzLook('Vivid', _mix(1, 1, 1, 0, 0, 0, 1.6, 1.08)),
  PzLook('Warm', _mix(1.1, 1.0, 0.86, 8, 2, -6, 1.1)),
  PzLook('Cool', _mix(0.9, 1.0, 1.12, -4, 0, 10, 1.05)),
  PzLook('Mono', _sat(0)),
  PzLook('Noir', _mix(1, 1, 1, -6, -6, -6, 0, 1.35)),
  PzLook('Vintage', _mix(1.05, 0.95, 0.8, 18, 10, 0, 0.75, 0.92)),
  PzLook('Fade', _mix(1, 1, 1, 22, 22, 28, 0.8, 0.8)),
  PzLook('Rose', _mix(1.12, 0.92, 1.02, 16, 0, 10, 1.2, 1.0)),
  PzLook('Mint', _mix(0.9, 1.08, 1.0, -4, 12, 8, 1.15, 1.0)),
  PzLook('Sunny', _mix(1.12, 1.05, 0.8, 14, 8, -10, 1.3, 1.05)),
  PzLook('Night', _mix(0.7, 0.8, 1.15, -14, -8, 14, 1.1, 1.18)),
  PzLook('Punch', _mix(1, 1, 1, 0, 0, 0, 1.3, 1.3)),
  PzLook('Dream', _mix(1.05, 0.98, 1.1, 20, 8, 22, 0.9, 0.85)),
];

/// A fun effect that bends or repeats the picture. Applied to photos.
class PzFx {
  final String name;
  final int mode; // matches pz_fx.frag
  const PzFx(this.name, this.mode);
}

const pzFx = <PzFx>[
  PzFx('None', 0),
  PzFx('Big head', 4),
  PzFx('Swirl', 5),
  PzFx('Mirror', 3),
  PzFx('Kaleido', 2),
  PzFx('Pixels', 1),
  PzFx('Glitch', 6),
  PzFx('Heat', 7),
  PzFx('Poster', 8),
  PzFx('Tiles', 9),
  PzFx('Wavy', 11),
  PzFx('Zoom', 10),
  PzFx('Fisheye', 12),
  PzFx('Bulge', 13),
  PzFx('Pinch', 14),
  PzFx('Stretch', 15),
  PzFx('Squeeze', 16),
  PzFx('Comic', 17),
  PzFx('Sketch', 18),
  PzFx('Neon', 19),
  PzFx('Split', 20),
  PzFx('VHS', 21),
  PzFx('Halftone', 22),
  PzFx('Frosted', 23),
  PzFx('Infrared', 24),
  PzFx('Prism', 25),
];

ui.FragmentProgram? _program;

Future<ui.FragmentShader?> loadFxShader() async {
  try {
    _program ??= await ui.FragmentProgram.fromAsset('shaders/pz_fx.frag');
    return _program!.fragmentShader();
  } catch (_) {
    return null;
  }
}

/// Cuts [src] to the shape of [aspect] (width / height), like a "fill" fit,
/// so the effect and the screen see the same picture.
Future<ui.Image> coverCrop(ui.Image src, double aspect, {int maxSide = 1600}) async {
  final sw = src.width.toDouble(), sh = src.height.toDouble();
  double cw = sw, ch = sh;
  if (sw / sh > aspect) {
    cw = sh * aspect;
  } else {
    ch = sw / aspect;
  }
  final scale = (maxSide / (cw > ch ? cw : ch)).clamp(0.1, 1.0);
  final ow = (cw * scale).round(), oh = (ch * scale).round();
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  canvas.drawImageRect(src, Rect.fromLTWH((sw - cw) / 2, (sh - ch) / 2, cw, ch), Rect.fromLTWH(0, 0, ow.toDouble(), oh.toDouble()), Paint()..filterQuality = FilterQuality.high);
  return rec.endRecording().toImage(ow, oh);
}

/// Draws a picture with a colour look and an effect.
class PzFxPainter extends CustomPainter {
  final ui.Image image;
  final ui.FragmentShader? shader;
  final int mode;
  final List<double> matrix;
  final bool mirror;
  PzFxPainter({required this.image, required this.shader, required this.mode, required this.matrix, required this.mirror});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()..colorFilter = ColorFilter.matrix(matrix)..filterQuality = FilterQuality.high;
    final sh = shader;
    if (sh != null) {
      sh
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, mode.toDouble())
        ..setFloat(3, mirror ? 1 : 0)
        ..setImageSampler(0, image);
      paint.shader = sh;
      canvas.drawRect(rect, paint);
    } else {
      // No effects on this phone: the colour look still works.
      canvas.save();
      if (mirror) {
        canvas.translate(size.width, 0);
        canvas.scale(-1, 1);
      }
      canvas.drawImageRect(image, Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()), rect, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(PzFxPainter old) => old.image != image || old.mode != mode || old.matrix != matrix || old.mirror != mirror || old.shader != shader;
}
