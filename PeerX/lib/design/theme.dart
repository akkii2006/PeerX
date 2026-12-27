import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'tokens.dart';

/// Builds the app theme for light or dark with the chosen accent. The same
/// iOS-style look and page motion is used on iPhone and Android.
ThemeData buildPxTheme(Brightness brightness, Color accent, {double tint = 0, String? fontFamily}) {
  final c = brightness == Brightness.dark ? PxColors.dark(accent, tint: tint) : PxColors.light(accent, tint: tint);
  final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: brightness).copyWith(
    primary: accent,
    onPrimary: c.onAccent,
    surface: c.background,
    onSurface: c.label,
    error: c.destructive,
    outline: c.separator,
  );
  final text = TextTheme(
    displayLarge: PxType.largeTitle.copyWith(color: c.label),
    headlineMedium: PxType.title2.copyWith(color: c.label),
    titleLarge: PxType.headline.copyWith(color: c.label),
    titleMedium: PxType.body.copyWith(color: c.label),
    bodyLarge: PxType.body.copyWith(color: c.label),
    bodyMedium: PxType.subhead.copyWith(color: c.label),
    bodySmall: PxType.footnote.copyWith(color: c.secondaryLabel),
    labelLarge: PxType.headline.copyWith(color: c.label),
    labelMedium: PxType.footnote.copyWith(color: c.secondaryLabel),
    labelSmall: PxType.caption.copyWith(color: c.secondaryLabel),
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: fontFamily,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.background,
    canvasColor: c.background,
    textTheme: text,
    extensions: [c],
    splashFactory: NoSplash.splashFactory,
    highlightColor: c.fill,
    splashColor: Colors.transparent,
    dividerColor: c.separator,
    iconTheme: IconThemeData(color: c.accent, size: 24),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    }),
    cupertinoOverrideTheme: CupertinoThemeData(
      brightness: brightness,
      primaryColor: accent,
      scaffoldBackgroundColor: c.background,
      barBackgroundColor: c.glassTint,
      textTheme: CupertinoTextThemeData(
        primaryColor: accent,
        textStyle: PxType.body.copyWith(color: c.label),
        navLargeTitleTextStyle: PxType.largeTitle.copyWith(color: c.label),
        navTitleTextStyle: PxType.headline.copyWith(color: c.label),
        navActionTextStyle: PxType.body.copyWith(color: accent),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: accent,
      selectionColor: accent.withOpacity(0.3),
      selectionHandleColor: accent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.fill,
      hintStyle: PxType.body.copyWith(color: c.tertiaryLabel),
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.field), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.field), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.field), borderSide: BorderSide.none),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.elevated,
      contentTextStyle: PxType.subhead.copyWith(color: c.label),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 0,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: accent, linearTrackColor: c.fill),
    sliderTheme: SliderThemeData(activeTrackColor: accent, thumbColor: Colors.white, inactiveTrackColor: c.fill),
  );
}
