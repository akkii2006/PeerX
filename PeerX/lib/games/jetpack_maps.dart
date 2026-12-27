// The jetpack battlefields. Each is drawn as a left half and a middle; the
// right half is the left one in a mirror, so neither side has it better.
import 'package:flutter/material.dart';

class JetMap {
  final String name;
  final double w, h;
  final List<Rect> ground;
  /// Where soldiers appear; even ones on the left, odd ones mirrored.
  final List<Offset> spawns;
  /// Where things to pick up sit.
  final List<Offset> items;
  /// The two flags' homes.
  final List<Offset> bases;
  /// Where the hill moves between.
  final List<Offset> hills;
  final Color skyTop, skyLow, rock, turf, far;
  const JetMap(this.name, this.w, this.h, this.ground, this.spawns, this.items, this.bases, this.hills, this.skyTop, this.skyLow, this.rock, this.turf, this.far);
}

/// [side] and [mid] rectangles are (left, top, width, height).
JetMap _make(
  String name,
  double w,
  double h, {
  required List<(double, double, double, double)> side,
  List<(double, double, double, double)> mid = const [],
  required List<(double, double)> spawns,
  required List<(double, double)> sideItems,
  List<(double, double)> midItems = const [],
  required (double, double) base,
  required List<(double, double)> hills,
  required List<int> colors,
}) {
  Rect r((double, double, double, double) x) => Rect.fromLTWH(x.$1, x.$2, x.$3, x.$4);
  Offset p((double, double) x) => Offset(x.$1, x.$2);
  Offset m((double, double) x) => Offset(w - x.$1, x.$2);
  return JetMap(
    name,
    w,
    h,
    [
      Rect.fromLTWH(0, h - 0.1, w, 0.1),
      for (final x in side) ...[r(x), Rect.fromLTWH(w - x.$1 - x.$3, x.$2, x.$3, x.$4)],
      for (final x in mid) r(x),
    ],
    [for (final x in spawns) ...[p(x), m(x)]],
    [for (final x in sideItems) ...[p(x), m(x)], for (final x in midItems) p(x)],
    [p(base), m(base)],
    [for (final x in hills) p(x)],
    Color(colors[0]),
    Color(colors[1]),
    Color(colors[2]),
    Color(colors[3]),
    Color(colors[4]),
  );
}

final List<JetMap> jetMaps = [
  _make('Outpost', 3.6, 2.2,
      side: [(0.25, 1.66, 0.6, 0.07), (0.75, 1.18, 0.55, 0.07), (0.0, 0.68, 0.45, 0.07)],
      mid: [(1.45, 1.66, 0.7, 0.07), (1.5, 0.82, 0.6, 0.07)],
      spawns: [(0.15, 1.95), (0.2, 0.5), (0.55, 1.5)],
      sideItems: [(1.0, 1.06), (0.15, 0.55)],
      midItems: [(1.8, 0.68), (1.8, 1.54)],
      base: (0.45, 1.52),
      hills: [(1.8, 1.4), (1.8, 0.6), (1.0, 0.95), (2.6, 0.95)],
      colors: [0xFF101D36, 0xFF46699A, 0xFF5A4636, 0xFF63B45A, 0xFF223552]),
  _make('Canyon', 5.0, 2.5,
      side: [(0.0, 1.5, 0.75, 0.9), (1.15, 1.9, 0.5, 0.08), (0.95, 1.1, 0.45, 0.07), (1.7, 0.8, 0.45, 0.07), (0.25, 0.65, 0.45, 0.07)],
      mid: [(2.25, 1.55, 0.5, 0.08), (2.2, 2.05, 0.6, 0.35)],
      spawns: [(0.2, 1.3), (0.45, 0.45), (1.4, 1.7)],
      sideItems: [(1.15, 0.98), (1.9, 0.66), (1.35, 2.25)],
      midItems: [(2.5, 1.43), (2.5, 0.35)],
      base: (0.3, 1.38),
      hills: [(2.5, 1.3), (2.5, 0.5), (1.15, 0.9), (3.85, 0.9)],
      colors: [0xFF3B1F2B, 0xFFD9825F, 0xFF7A4228, 0xFFC9853F, 0xFF5E2F35]),
  _make('Towers', 4.4, 2.8,
      side: [(0.65, 1.5, 0.22, 1.2), (0.0, 1.05, 0.5, 0.07), (0.95, 2.1, 0.45, 0.07), (1.15, 1.05, 0.45, 0.07), (0.45, 0.55, 0.5, 0.07), (1.4, 1.65, 0.35, 0.07)],
      mid: [(2.08, 1.35, 0.24, 1.35), (1.85, 0.6, 0.7, 0.07)],
      spawns: [(0.2, 2.55), (0.2, 0.9), (1.2, 1.9)],
      sideItems: [(0.76, 1.38), (1.35, 0.92), (1.65, 2.55)],
      midItems: [(2.2, 1.22), (2.2, 0.45)],
      base: (0.25, 2.55),
      hills: [(2.2, 1.0), (1.35, 0.85), (3.05, 0.85), (2.2, 0.35)],
      colors: [0xFF14101F, 0xFF4A3466, 0xFF4B4E5C, 0xFF9AA3B8, 0xFF272038]),
  _make('Caves', 5.2, 2.6,
      side: [(0.0, 1.95, 0.9, 0.08), (1.15, 1.6, 0.6, 0.08), (0.35, 1.25, 0.6, 0.08), (0.0, 0.6, 0.4, 0.08), (0.75, 0.75, 0.7, 0.08), (1.7, 1.05, 0.5, 0.08), (1.5, 0.0, 0.15, 0.5), (1.85, 2.0, 0.15, 0.6)],
      mid: [(2.25, 1.4, 0.7, 0.09), (2.45, 1.49, 0.3, 0.55), (2.1, 0.6, 1.0, 0.09)],
      spawns: [(0.2, 2.35), (0.2, 1.05), (0.95, 0.55)],
      sideItems: [(0.3, 1.8), (1.1, 0.62), (1.95, 0.92), (2.2, 2.35)],
      midItems: [(2.6, 1.27), (2.6, 0.47)],
      base: (0.18, 1.8),
      hills: [(2.6, 1.15), (2.6, 0.35), (1.1, 0.5), (4.1, 0.5)],
      colors: [0xFF07140F, 0xFF1E4A3C, 0xFF2F3B36, 0xFF4FBF9A, 0xFF0F2A22]),
  _make('Sky Islands', 5.8, 3.0,
      side: [(0.15, 2.2, 0.7, 0.1), (1.3, 1.85, 0.55, 0.1), (0.5, 1.35, 0.5, 0.1), (1.55, 1.05, 0.55, 0.1), (0.1, 0.7, 0.55, 0.1), (2.15, 2.35, 0.4, 0.1)],
      mid: [(2.55, 1.5, 0.7, 0.1), (2.6, 0.6, 0.6, 0.1)],
      spawns: [(0.35, 2.0), (0.3, 0.5), (1.55, 1.65)],
      sideItems: [(0.75, 1.22), (1.8, 0.92), (2.35, 2.2), (0.9, 2.75)],
      midItems: [(2.9, 1.36), (2.9, 0.46)],
      base: (0.55, 2.06),
      hills: [(2.9, 1.25), (2.9, 0.35), (1.8, 0.8), (4.0, 0.8)],
      colors: [0xFF1B4E86, 0xFF9AD0F0, 0xFF6B5138, 0xFF6FCB5B, 0xFFBFE3F7]),
  _make('Factory', 4.8, 2.6,
      side: [(0.0, 1.95, 1.0, 0.07), (1.35, 1.95, 0.6, 0.07), (0.35, 1.4, 0.9, 0.07), (1.55, 1.4, 0.45, 0.07), (0.0, 0.85, 0.7, 0.07), (1.05, 0.85, 0.75, 0.07), (1.8, 0.4, 0.3, 0.07), (1.22, 1.47, 0.08, 0.25)],
      mid: [(2.15, 1.7, 0.5, 0.07), (2.2, 1.1, 0.4, 0.07), (2.36, 0.0, 0.08, 0.55)],
      spawns: [(0.2, 2.35), (0.2, 1.25), (0.25, 0.65)],
      sideItems: [(0.8, 1.28), (1.45, 0.72), (1.65, 1.82), (1.95, 0.27)],
      midItems: [(2.4, 1.57), (2.4, 0.97)],
      base: (0.3, 1.8),
      hills: [(2.4, 1.55), (2.4, 0.85), (0.8, 1.25), (4.0, 1.25)],
      colors: [0xFF1A1712, 0xFF5C4A2E, 0xFF45474A, 0xFFE0A526, 0xFF2E2921]),
  _make('Bunker', 4.0, 2.2,
      side: [(0.55, 1.6, 0.1, 0.5), (0.55, 1.55, 0.65, 0.08), (0.0, 1.05, 0.5, 0.08), (0.85, 0.95, 0.5, 0.08), (0.35, 0.45, 0.45, 0.08), (1.45, 1.35, 0.25, 0.08)],
      mid: [(1.75, 1.75, 0.5, 0.35), (1.7, 0.65, 0.6, 0.08)],
      spawns: [(0.25, 1.95), (0.2, 0.85), (1.3, 1.95)],
      sideItems: [(0.9, 1.43), (0.55, 0.32), (1.55, 1.22)],
      midItems: [(2.0, 1.62), (2.0, 0.52)],
      base: (0.2, 1.95),
      hills: [(2.0, 1.5), (2.0, 0.45), (1.1, 0.75), (2.9, 0.75)],
      colors: [0xFF0E1418, 0xFF33505C, 0xFF525A52, 0xFF9BB36A, 0xFF1C2B30]),
  _make('Frontier', 6.6, 3.0,
      side: [(0.0, 2.3, 0.8, 0.09), (1.2, 2.45, 0.55, 0.09), (0.55, 1.75, 0.65, 0.09), (1.65, 1.9, 0.5, 0.09), (0.0, 1.15, 0.55, 0.09), (1.05, 1.2, 0.6, 0.09), (2.15, 1.35, 0.55, 0.09), (0.7, 0.6, 0.55, 0.09), (1.95, 0.7, 0.5, 0.09), (2.5, 2.3, 0.3, 0.09)],
      mid: [(3.0, 1.8, 0.6, 0.09), (3.22, 1.89, 0.16, 1.01), (2.95, 0.95, 0.7, 0.09)],
      spawns: [(0.2, 2.1), (0.2, 0.95), (1.4, 2.25)],
      sideItems: [(0.85, 1.62), (1.3, 1.07), (2.25, 0.56), (2.4, 1.22), (1.0, 2.75)],
      midItems: [(3.3, 1.66), (3.3, 0.81), (3.3, 0.35)],
      base: (0.3, 2.15),
      hills: [(3.3, 1.55), (3.3, 0.7), (1.35, 1.05), (5.25, 1.05)],
      colors: [0xFF22123A, 0xFFE06C5A, 0xFF4A3A52, 0xFFF2A65A, 0xFF3A2350]),
];
