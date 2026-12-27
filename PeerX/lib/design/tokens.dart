import 'package:flutter/material.dart';

/// Spacing on a 4-point grid. Page sides use [page]; groups of rows are
/// separated by [section].
abstract final class Space {
  static const double xxs = 2;
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
  static const double page = 16;
  static const double section = 24;
  static const double tap = 44; // minimum touch target
}

abstract final class Radii {
  static const double bubble = 20;
  static const double card = 22;
  static const double sheet = 22;
  static const double field = 20;
  static const double row = 12;
  static const double avatarSquircle = 0.5; // fraction: circles
}

abstract final class Motion {
  static const fast = Duration(milliseconds: 160);
  static const normal = Duration(milliseconds: 260);
  static const slow = Duration(milliseconds: 420);
  static const spring = Curves.easeOutBack;
  static const ease = Curves.easeOutCubic;
}

/// The curated accent colours. Electric blue is the brand colour.
const accentChoices = <Color>[
  Color(0xFF3D7BFF), // Electric blue
  Color(0xFF5E5CE6), // Indigo
  Color(0xFF30B0C7), // Teal
  Color(0xFF34C759), // Green
  Color(0xFFFF375F), // Pink
];

const accentNames = ['Blue', 'Indigo', 'Teal', 'Green', 'Pink'];

/// Every colour the app uses, for light and dark. Read with `context.px`.
@immutable
class PxColors extends ThemeExtension<PxColors> {
  final Brightness brightness;
  final Color accent;
  final Color onAccent;
  final Color background;       // behind everything
  final Color groupedBackground; // behind inset lists
  final Color cell;             // a row in an inset list
  final Color elevated;         // menus, popovers
  final Color label;
  final Color secondaryLabel;
  final Color tertiaryLabel;
  final Color separator;
  final Color fill;             // fields, chips, buttons at rest
  final Color sent;             // your bubble
  final Color onSent;
  final Color received;         // their bubble
  final Color onReceived;
  final Color glassTint;
  final Color glassBorder;
  final Color destructive;
  final Color success;
  final Color warning;
  final Color online;

  const PxColors({
    required this.brightness,
    required this.accent,
    required this.onAccent,
    required this.background,
    required this.groupedBackground,
    required this.cell,
    required this.elevated,
    required this.label,
    required this.secondaryLabel,
    required this.tertiaryLabel,
    required this.separator,
    required this.fill,
    required this.sent,
    required this.onSent,
    required this.received,
    required this.onReceived,
    required this.glassTint,
    required this.glassBorder,
    required this.destructive,
    required this.success,
    required this.warning,
    required this.online,
  });

  bool get isDark => brightness == Brightness.dark;

  static Color onColor(Color c) => c.computeLuminance() > 0.6 ? Colors.black : Colors.white;

  static Color _t(Color base, Color accent, double t) => t == 0 ? base : Color.lerp(base, accent, t)!;

  factory PxColors.light(Color accent, {double tint = 0}) => PxColors(
        brightness: Brightness.light,
        accent: accent,
        onAccent: onColor(accent),
        background: _t(const Color(0xFFFFFFFF), accent, tint),
        groupedBackground: _t(const Color(0xFFF2F2F7), accent, tint),
        cell: _t(const Color(0xFFFFFFFF), accent, tint * 0.6),
        elevated: const Color(0xFFFFFFFF),
        label: const Color(0xFF000000),
        secondaryLabel: const Color(0x993C3C43),
        tertiaryLabel: const Color(0x4D3C3C43),
        separator: const Color(0x4A3C3C43),
        fill: const Color(0x1F767680),
        sent: accent,
        onSent: onColor(accent),
        received: const Color(0xFFE9E9EB),
        onReceived: const Color(0xFF000000),
        glassTint: const Color(0xB8FFFFFF),
        glassBorder: const Color(0x33FFFFFF),
        destructive: const Color(0xFFFF3B30),
        success: const Color(0xFF34C759),
        warning: const Color(0xFFFF9500),
        online: const Color(0xFF34C759),
      );

  factory PxColors.dark(Color accent, {double tint = 0}) => PxColors(
        brightness: Brightness.dark,
        accent: accent,
        onAccent: onColor(accent),
        background: _t(const Color(0xFF000000), accent, tint * 0.8),
        groupedBackground: _t(const Color(0xFF000000), accent, tint * 0.8),
        cell: _t(const Color(0xFF1C1C1E), accent, tint * 0.8),
        elevated: const Color(0xFF2C2C2E),
        label: const Color(0xFFFFFFFF),
        secondaryLabel: const Color(0x99EBEBF5),
        tertiaryLabel: const Color(0x4DEBEBF5),
        separator: const Color(0x99545458),
        fill: const Color(0x3D767680),
        sent: accent,
        onSent: onColor(accent),
        received: const Color(0xFF262628),
        onReceived: const Color(0xFFFFFFFF),
        glassTint: const Color(0xB31C1C1E),
        glassBorder: const Color(0x1FFFFFFF),
        destructive: const Color(0xFFFF453A),
        success: const Color(0xFF30D158),
        warning: const Color(0xFFFF9F0A),
        online: const Color(0xFF30D158),
      );

  @override
  PxColors copyWith({Color? accent}) =>
      brightness == Brightness.dark ? PxColors.dark(accent ?? this.accent) : PxColors.light(accent ?? this.accent);

  @override
  PxColors lerp(ThemeExtension<PxColors>? other, double t) {
    if (other is! PxColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return PxColors(
      brightness: t < 0.5 ? brightness : other.brightness,
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      background: l(background, other.background),
      groupedBackground: l(groupedBackground, other.groupedBackground),
      cell: l(cell, other.cell),
      elevated: l(elevated, other.elevated),
      label: l(label, other.label),
      secondaryLabel: l(secondaryLabel, other.secondaryLabel),
      tertiaryLabel: l(tertiaryLabel, other.tertiaryLabel),
      separator: l(separator, other.separator),
      fill: l(fill, other.fill),
      sent: l(sent, other.sent),
      onSent: l(onSent, other.onSent),
      received: l(received, other.received),
      onReceived: l(onReceived, other.onReceived),
      glassTint: l(glassTint, other.glassTint),
      glassBorder: l(glassBorder, other.glassBorder),
      destructive: l(destructive, other.destructive),
      success: l(success, other.success),
      warning: l(warning, other.warning),
      online: l(online, other.online),
    );
  }
}

/// The type scale (iOS sizes, on the phone's own font).
abstract final class PxType {
  static const largeTitle = TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: 0.37, height: 1.2);
  static const title1 = TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 0.36, height: 1.2);
  static const title2 = TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 0.35, height: 1.25);
  static const title3 = TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: 0.38, height: 1.25);
  static const headline = TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.41, height: 1.3);
  static const body = TextStyle(fontSize: 17, fontWeight: FontWeight.w400, letterSpacing: -0.41, height: 1.3);
  static const callout = TextStyle(fontSize: 16, fontWeight: FontWeight.w400, letterSpacing: -0.32, height: 1.3);
  static const subhead = TextStyle(fontSize: 15, fontWeight: FontWeight.w400, letterSpacing: -0.24, height: 1.3);
  static const footnote = TextStyle(fontSize: 13, fontWeight: FontWeight.w400, letterSpacing: -0.08, height: 1.3);
  static const caption = TextStyle(fontSize: 12, fontWeight: FontWeight.w400, letterSpacing: 0, height: 1.3);
  static const caption2 = TextStyle(fontSize: 11, fontWeight: FontWeight.w400, letterSpacing: 0.07, height: 1.3);
}

extension PxContext on BuildContext {
  PxColors get px => Theme.of(this).extension<PxColors>()!;
}
