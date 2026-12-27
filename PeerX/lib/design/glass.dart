import 'dart:io';
import 'dart:ui' as ui;
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import '../core/diagnostics/error_log.dart';
import 'tokens.dart';

enum GlassMode { auto, full, frosted }

/// Decides whether live blur is affordable. On a capable phone it is; on a
/// low-memory phone, or if frames start running late while blur is on, the
/// app switches to a frosted look that needs no live blur.
class GlassQuality {
  GlassQuality._();
  static final instance = GlassQuality._();

  final ValueNotifier<bool> liveBlur = ValueNotifier(true);
  GlassMode mode = GlassMode.auto;
  bool _lowEnd = false;
  int _slow = 0;
  int _frames = 0;

  Future<void> init() async {
    try {
      if (Platform.isAndroid) {
        final info = await DeviceInfoPlugin().androidInfo;
        _lowEnd = info.isLowRamDevice || info.version.sdkInt < 29;
      }
    } catch (_) {}
    _apply();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void setMode(GlassMode m) {
    mode = m;
    _slow = 0;
    _frames = 0;
    _apply();
  }

  // Live blur is off everywhere: solid, translucent bars look the same on
  // every phone and cost nothing.
  void _apply() {
    liveBlur.value = false;
  }

  // A quiet count of late frames, noted in the error log (when it is on) if
  // a minute had many: how smooth the app really is on this phone.
  int _jank = 0, _seen = 0;
  DateTime _since = DateTime.now();
  void _countJank(List<ui.FrameTiming> timings) {
    for (final t in timings) {
      _seen++;
      if (t.totalSpan.inMilliseconds > 34) _jank++;
    }
    if (DateTime.now().difference(_since) < const Duration(minutes: 1)) return;
    if (_jank >= 10) ErrorLog.note('frames', Exception('Slow frames: $_jank of $_seen in a minute'));
    _jank = 0;
    _seen = 0;
    _since = DateTime.now();
  }

  // Watch real frame times; many late frames with blur on means fall back.
  void _onTimings(List<ui.FrameTiming> timings) {
    _countJank(timings);
    if (mode != GlassMode.auto || !liveBlur.value) return;
    for (final t in timings) {
      _frames++;
      if (t.totalSpan.inMilliseconds > 24) _slow++;
    }
    if (_frames >= 240) {
      if (_slow / _frames > 0.25) liveBlur.value = false;
      _frames = 0;
      _slow = 0;
    }
  }
}

/// A plain, slightly see-through bar surface. No blur: it is cheap and
/// looks the same on every phone.
class GlassSurface extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final double blur;
  final Color? tint;
  final bool border;
  final EdgeInsetsGeometry? padding;

  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.blur = 0,
    this.tint,
    this.border = true,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final base = tint ?? c.glassTint;
    // Nearly opaque, so text over a wallpaper stays readable.
    final fill = tint != null ? base : Color.alphaBlend(base.withOpacity(0.96), c.background);
    return ClipRRect(
      borderRadius: borderRadius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          color: fill,
          border: border ? Border.all(color: c.glassBorder, width: 0.5) : null,
        ),
        child: padding == null ? child : Padding(padding: padding!, child: child),
      ),
    );
  }
}
