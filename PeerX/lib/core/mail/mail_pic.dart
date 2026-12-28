import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/painting.dart';

/// An address's picture: a photo, or one of the gradient styles (made from
/// the address and a seed, so the same pair always looks the same, on the
/// phone and on mail.peerx.win; see webMail.ts pxGrad).
class MailPic {
  final String kind; // 'photo' | 'grad'
  final Uint8List? photo;
  final int style, seed, at;
  const MailPic.photo(this.photo, this.at) : kind = 'photo', style = 0, seed = 0;
  const MailPic.grad(this.style, this.seed, this.at) : kind = 'grad', photo = null;

  static MailPic? fromJson(Map<String, dynamic> j) {
    final at = (j['at'] as num?)?.toInt() ?? 0;
    switch (j['k']) {
      case 'grad':
        return MailPic.grad((j['s'] as num?)?.toInt() ?? 0, (j['n'] as num?)?.toInt() ?? 0, at);
      case 'photo':
        final d = j['d'] as String?;
        if (d == null) return null;
        try {
          return MailPic.photo(base64Decode(d), at);
        } catch (_) {
          return null;
        }
    }
    return null;
  }

  Map<String, dynamic> toJson() => kind == 'grad' ? {'k': 'grad', 's': style, 'n': seed, 'at': at} : {'k': 'photo', 'd': base64Encode(photo!), 'at': at};
}

/// The gradient styles, by name for the picker.
const mailGradStyles = ['Aurora', 'Sunset', 'Orb', 'Sweep', 'Shapes', 'Duo'];

int _fnv(String s) {
  var h = 0x811c9dc5;
  for (final c in utf8.encode(s)) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// mulberry32, as in the browser (32-bit maths).
class _Rand {
  int _a;
  _Rand(this._a);
  double next() {
    _a = (_a + 0x6d2b79f5) & 0xffffffff;
    var t = _a;
    t = ((t ^ (t >> 15)) * (t | 1)) & 0xffffffff;
    t = (t ^ (t + (((t ^ (t >> 7)) * (t | 61)) & 0xffffffff))) & 0xffffffff;
    return ((t ^ (t >> 14)) & 0xffffffff) / 4294967296;
  }
}

Color _hsl(double h, double s, double l) => HSLColor.fromAHSL(1, h % 360, s, l).toColor();

/// Paints style [style] for [addr] + [seed] into a square of [size].
void paintMailGrad(Canvas canvas, Size size, String addr, int style, int seed) {
  final r = _Rand((_fnv(addr.toLowerCase()) ^ seed) & 0xffffffff);
  final h = r.next() * 360;
  final rect = Offset.zero & size;
  final paint = Paint();
  switch (style % 6) {
    case 0: // Aurora
      paint.shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [_hsl(h, .85, .58), _hsl(h + 70, .8, .52)]).createShader(rect);
      canvas.drawRect(rect, paint);
    case 1: // Sunset
      paint.shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_hsl(h, .9, .62), _hsl(h + 35, .85, .55), _hsl(h + 85, .7, .45)]).createShader(rect);
      canvas.drawRect(rect, paint);
    case 2: // Orb
      paint.shader = RadialGradient(center: const Alignment(-.4, -.4), radius: 1.1, colors: [_hsl(h + 25, .9, .75), _hsl(h, .75, .45), _hsl(h - 20, .7, .25)], stops: const [0, .55, 1]).createShader(rect);
      canvas.drawRect(rect, paint);
    case 3: // Sweep
      paint.shader = SweepGradient(colors: [_hsl(h, .85, .55), _hsl(h + 120, .85, .55), _hsl(h + 240, .85, .55), _hsl(h, .85, .55)]).createShader(rect);
      canvas.drawRect(rect, paint);
    case 4: // Shapes (like wallet icons)
      canvas.drawRect(rect, Paint()..color = _hsl(h, .75, .5));
      for (var i = 0; i < 3; i++) {
        final angle = r.next() * math.pi * 2;
        final dx = (r.next() - .5) * size.width * .9, dy = (r.next() - .5) * size.height * .9;
        canvas.save();
        canvas.translate(size.width / 2 + dx, size.height / 2 + dy);
        canvas.rotate(angle);
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: size.width * 1.1, height: size.height * .55), Paint()..color = _hsl(h + 35.0 * (i + 1), .8, .45 + .08 * i));
        canvas.restore();
      }
    default: // Duo
      final a = r.next() * math.pi;
      paint.shader = LinearGradient(
        begin: Alignment(math.cos(a), math.sin(a)),
        end: Alignment(-math.cos(a), -math.sin(a)),
        colors: [_hsl(h, .8, .55), _hsl(h, .8, .55), _hsl(h + 180, .75, .5), _hsl(h + 180, .75, .5)],
        stops: const [0, .5, .5, 1],
      ).createShader(rect);
      canvas.drawRect(rect, paint);
  }
}
