import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import '../../core/theme/theme_settings.dart';
import '../widgets/wallpaper.dart';

class AppTheme {
  static ThemeSettings get _t => ThemeSettings();

  static ThemeData dark() {
    final t       = _t;
    final seed    = t.accent;
    final base    = t.base;
    final card    = t.cardColor;
    final raised  = t.raisedColor;
    final outline = t.borderColor;
    final header  = t.customHeader ? t.headerColor : Colors.transparent;
    final headerInk = ThemeSettings.onColor(t.headerColor);
    final onHeader = headerInk;
    final button  = t.buttonColor;
    final onButton = ThemeSettings.onColor(button);

    final scheme = ColorScheme.fromSeed(
      seedColor:   seed,
      brightness:  Brightness.dark,
      surface:     base,
      onSurface:   Colors.white,
    ).copyWith(
      primary:          seed,
      surface:          base,
      surfaceContainer: card,
      surfaceContainerHigh: raised,
      surfaceContainerHighest: ThemeSettings.lift(base, 0.14),
      outline:          outline,
    );

    return ThemeData(
      useMaterial3:       true,
      colorScheme:        scheme,
      scaffoldBackgroundColor: Colors.transparent,
      fontFamily:         'Roboto',
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: _WallpaperTransitions(ZoomPageTransitionsBuilder()),
        TargetPlatform.iOS:     _WallpaperTransitions(CupertinoPageTransitionsBuilder()),
      }),

      appBarTheme: AppBarTheme(
        backgroundColor:  header,
        foregroundColor:  onHeader,
        elevation:        0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle:      false,
        iconTheme:        IconThemeData(color: onHeader),
        actionsIconTheme: IconThemeData(color: onHeader),
        titleTextStyle:   TextStyle(
          fontSize:     22,
          fontWeight:   FontWeight.w700,
          color:        onHeader,
          letterSpacing: -0.5,
        ),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(backgroundColor: button, foregroundColor: onButton),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(backgroundColor: button, foregroundColor: onButton),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: button),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: button,
        foregroundColor: onButton,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: raised,
        surfaceTintColor: Colors.transparent,
        textStyle: const TextStyle(color: Colors.white, fontSize: 14.5),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: button,
        thumbColor: button,
        inactiveTrackColor: outline,
        overlayColor: button.withOpacity(0.15),
      ),

      navigationBarTheme: NavigationBarThemeData(
        backgroundColor:      Colors.transparent,
        indicatorColor:       seed.withOpacity(0.2),
        iconTheme:            WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: seed, size: 24);
          }
          return const IconThemeData(color: Color(0xFF666666), size: 24);
        }),
        labelTextStyle:       WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: seed);
          }
          return const TextStyle(
            fontSize:   12,
            fontWeight: FontWeight.w400,
            color:      Color(0xFF666666),
          );
        }),
        height:               64,
        elevation:            0,
        shadowColor:          Colors.transparent,
        surfaceTintColor:     Colors.transparent,
      ),

      cardTheme: CardThemeData(
        color:        card,
        elevation:    0,
        shape:        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        margin:       EdgeInsets.zero,
      ),

      dialogTheme: DialogThemeData(backgroundColor: raised, surfaceTintColor: Colors.transparent),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: card, surfaceTintColor: Colors.transparent),

      inputDecorationTheme: InputDecorationTheme(
        filled:             true,
        fillColor:          raised,
        border:             OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide:   BorderSide.none,
        ),
        enabledBorder:      OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide:   BorderSide.none,
        ),
        focusedBorder:      OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide:   BorderSide(color: seed, width: 1.5),
        ),
        contentPadding:     const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        hintStyle:          const TextStyle(color: Color(0xFF555555), fontSize: 15),
      ),

      dividerTheme: DividerThemeData(
        color:   raised,
        space:   1,
        thickness: 1,
      ),

      // A switch always has an outline, on or off, so it never looks flat.
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? onButton : const Color(0xFF9A9A9A)),
        trackColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? button : ThemeSettings.lift(base, 0.08)),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected)
                ? ThemeSettings.lift(button, 0.35)
                : ThemeSettings.lift(base, 0.30)),
        trackOutlineWidth: WidgetStateProperty.all(1.5),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? button : Colors.transparent),
        checkColor: WidgetStateProperty.all(onButton),
        side: BorderSide(color: ThemeSettings.lift(base, 0.35), width: 1.5),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: BorderSide(color: outline),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: raised,
        side: BorderSide(color: outline),
      ),

      textTheme: const TextTheme(
        displayLarge:  TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: -1),
        displayMedium: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: -0.5),
        headlineLarge: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: -0.5),
        headlineMedium:TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white),
        titleLarge:    TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Colors.white),
        titleMedium:   TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: Colors.white),
        bodyLarge:     TextStyle(fontSize: 15, fontWeight: FontWeight.w400, color: Colors.white),
        bodyMedium:    TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: Color(0xFFAAAAAA)),
        labelLarge:    TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
        labelSmall:    TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: Color(0xFF666666)),
      ),
    );
  }

  // ── Colors (follow the chosen theme) ─────────────────────────────────────

  static Color get primary       => _t.accent;
  static Color get primaryDim    => Color.lerp(_t.accent, Colors.black, 0.65)!;
  static Color get surface       => _t.base;
  /// Pages are see-through: the background sits behind every screen.
  static Color get scaffold      => Colors.transparent;
  static Color get surfaceCard   => _t.cardColor.withOpacity(_t.hasWallpaper ? 0.88 : 1);
  static Color get surfaceRaised => _t.raisedColor.withOpacity(_t.hasWallpaper ? 0.92 : 1);
  static Color get border        => _t.borderColor;
  /// Sheets, dialogs and menus (solid, so text on them is always readable).
  static Color get menu          => _t.cardColor;
  static Color get menuRaised    => _t.raisedColor;
  /// Top bars: see-through (the theme shows behind them) unless you pick a colour.
  static Color get header        => _t.customHeader ? _t.headerColor : Colors.transparent;
  static Color get onHeader      => ThemeSettings.onColor(_t.headerColor);
  static Color get button        => _t.buttonColor;
  static Color get onButton      => ThemeSettings.onColor(_t.buttonColor);
  /// Bars that sit over scrolling content: solid normally, frosted over a wallpaper.
  static Color get bar           => _t.base.withOpacity(_t.hasWallpaper ? 0.8 : 1);
  /// The message-entry bar at the bottom of a chat.
  static Color get inputBar      => _t.customHeader ? _t.headerColor : Colors.transparent;
  static const textMuted     = Color(0xFF666666);
  static const textSecondary = Color(0xFFAAAAAA);
  static Color get link          => ThemeSettings.lift(_t.accent, 0.55);
  static const online        = Color(0xFF4CAF50);
  static Color get sent          => _t.sentColor;
  static Color get received      => _t.receivedColor;
  static Color get onSent        => ThemeSettings.onColor(_t.sentColor);
}

/// Gives every page its own copy of the background, so pages sliding over each
/// other never show through one another.
class _WallpaperTransitions extends PageTransitionsBuilder {
  final PageTransitionsBuilder inner;
  const _WallpaperTransitions(this.inner);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return inner.buildTransitions<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      Stack(
        fit: StackFit.expand,
        children: [const WallpaperLayer(), child],
      ),
    );
  }
}
