import 'package:flutter/services.dart';

/// Every touch of feedback in the app goes through here, so one switch in
/// Settings can turn it all off.
abstract final class Haptics {
  static bool enabled = true;
  /// 1 soft, 2 normal, 3 strong.
  static int level = 2;
  static int _lastKey = 0;

  /// Selection ticks: toggles, tab changes, pickers.
  static void tick() {
    if (!enabled) return;
    level >= 3 ? HapticFeedback.lightImpact() : HapticFeedback.selectionClick();
  }

  /// A key press while typing, at most every 45 ms so fast typing stays soft.
  static void key() {
    if (!enabled) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastKey < 45) return;
    _lastKey = now;
    HapticFeedback.selectionClick();
  }

  static void tap() {
    if (!enabled) return;
    level <= 1 ? HapticFeedback.selectionClick() : (level >= 3 ? HapticFeedback.mediumImpact() : HapticFeedback.lightImpact());
  }

  /// Sending, reacting.
  static void send() {
    if (!enabled) return;
    level <= 1 ? HapticFeedback.lightImpact() : (level >= 3 ? HapticFeedback.heavyImpact() : HapticFeedback.mediumImpact());
  }

  /// Long-press lift, starting a recording.
  static void lift() {
    if (enabled) HapticFeedback.heavyImpact();
  }

  static Future<void> success() async {
    if (!enabled) return;
    HapticFeedback.lightImpact();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    HapticFeedback.mediumImpact();
  }

  static void warning() {
    if (enabled) HapticFeedback.vibrate();
  }
}
