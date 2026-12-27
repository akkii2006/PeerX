import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// One shared animation clock for every live background. It only runs while
/// something is watching it and the app is on screen, and it ticks at about
/// 30 frames a second to go easy on the battery.
class LiveClock with WidgetsBindingObserver {
  LiveClock._() {
    WidgetsBinding.instance.addObserver(this);
  }
  static final LiveClock instance = LiveClock._();

  final ValueNotifier<double> seconds = ValueNotifier<double>(0);

  Ticker? _ticker;
  int _users = 0;
  bool _visible = true;
  Duration _last = Duration.zero;
  double _elapsed = 0;

  void attach() {
    _users++;
    _update();
  }

  void detach() {
    _users = (_users - 1).clamp(0, 1 << 20);
    _update();
  }

  void _update() {
    final shouldRun = _users > 0 && _visible;
    if (shouldRun && _ticker == null) {
      _last = Duration.zero;
      _ticker = Ticker(_tick)..start();
    } else if (!shouldRun && _ticker != null) {
      _ticker!.dispose();
      _ticker = null;
    }
  }

  void _tick(Duration d) {
    final dt = (d - _last).inMicroseconds / 1e6;
    if (dt < 0.032) return; // ~30 fps
    _last = d;
    _elapsed += dt.clamp(0, 0.1);
    seconds.value = _elapsed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    _update();
  }
}
