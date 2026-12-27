import 'dart:async';
import 'package:flutter/foundation.dart';
import '../relay/relay_service.dart';

/// Who is online and who is typing right now, as one thing screens can
/// listen to instead of each opening their own streams.
class Presence extends ChangeNotifier {
  Presence._();
  static final Presence instance = Presence._();

  final _typingUntil = <String, int>{};
  bool connected = false;
  final _subs = <StreamSubscription>[];
  Timer? _sweep;

  /// Not connected for a while (3 s): only then do screens show it (a small
  /// orange dot). A short blip, like opening the app, shows nothing.
  bool struggling = false;
  Timer? _struggle;
  static const graceBeforeShowing = Duration(seconds: 3);

  void _connectedChanged(bool v) {
    connected = v;
    if (v) {
      _struggle?.cancel();
      _struggle = null;
      struggling = false;
    } else {
      _struggle ??= Timer(graceBeforeShowing, () {
        _struggle = null;
        if (!connected) {
          struggling = true;
          notifyListeners();
        }
      });
    }
    notifyListeners();
  }

  @visibleForTesting
  void setConnectedForTesting(bool v) => _connectedChanged(v);

  void start() {
    if (_subs.isNotEmpty) return;
    final relay = RelayService();
    _connectedChanged(relay.isConnected);
    _subs.add(relay.onConnected.listen(_connectedChanged));
    _subs.add(relay.onPresence.listen((_) => notifyListeners()));
    _subs.add(relay.onTyping.listen((e) {
      _typingUntil[e.peerId] = DateTime.now().millisecondsSinceEpoch + 5000;
      notifyListeners();
      _sweep ??= Timer.periodic(const Duration(seconds: 1), (_) => _clearOld());
    }));
    // A message from someone means they stopped typing.
    _subs.add(relay.onMessage.listen((m) {
      if (_typingUntil.remove(m.from) != null) notifyListeners();
    }));
  }

  void _clearOld() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final before = _typingUntil.length;
    _typingUntil.removeWhere((_, until) => until < now);
    if (_typingUntil.length != before) notifyListeners();
    if (_typingUntil.isEmpty) {
      _sweep?.cancel();
      _sweep = null;
    }
  }

  bool isOnline(String id) => connected && RelayService().isOnline(id);
  bool isTyping(String id) => (_typingUntil[id] ?? 0) > DateTime.now().millisecondsSinceEpoch;
}
