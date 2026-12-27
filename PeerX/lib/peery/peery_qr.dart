import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

final _versionFor = <int, int>{};

/// A QR code for [text] (capital letters, digits and a few symbols, which a QR
/// holds most densely). The smallest version that fits is used. A single fixed
/// mask is used instead of trying all eight, to keep up with a code every
/// split second.
QrImage peeryQrImage(String text) {
  var v = _versionFor[text.length] ?? 1;
  for (; v <= 40; v++) {
    try {
      final qr = QrCode(v, QrErrorCorrectLevel.M)..addAlphaNumeric(text);
      final img = QrImage.withMaskPattern(qr, 2);
      _versionFor[text.length] = v;
      return img;
    } on InputTooLongException {
      continue;
    }
  }
  throw StateError('Too much for one code');
}

/// Black on white with the empty border a scanner needs.
class PeerYQrPainter extends CustomPainter {
  final QrImage image;
  PeerYQrPainter(this.image);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final n = image.moduleCount;
    const quiet = 4;
    final cell = size.width / (n + quiet * 2);
    final path = Path();
    for (var r = 0; r < n; r++) {
      var c = 0;
      while (c < n) {
        if (!image.isDark(r, c)) {
          c++;
          continue;
        }
        final start = c;
        while (c < n && image.isDark(r, c)) {
          c++;
        }
        path.addRect(Rect.fromLTWH((start + quiet) * cell, (r + quiet) * cell, (c - start) * cell + 0.6, cell + 0.6));
      }
    }
    canvas.drawPath(path, Paint()
      ..color = Colors.black
      ..isAntiAlias = false);
  }

  @override
  bool shouldRepaint(PeerYQrPainter old) => !identical(old.image, image);
}
