import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../features/share/share_page.dart';
import '../../main.dart' show navigatorKey;
import '../settings/app_prefs.dart';

/// One file someone shared to PeerX from another app. The native side has
/// already copied it somewhere this app can read.
class SharedItem {
  final String path;
  final String name;
  final String mime;
  final int size;
  final bool tooBig; // not copied: over the size limit
  const SharedItem(this.path, this.name, this.mime, this.size, this.tooBig);
}

/// What another app handed to PeerX through the share sheet.
class IncomingShare {
  final String id;
  final String text;
  final List<SharedItem> files;
  const IncomingShare(this.id, this.text, this.files);

  bool get isEmpty => text.trim().isEmpty && files.isEmpty;

  static IncomingShare? parse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final files = <SharedItem>[];
      for (final f in (j['files'] as List? ?? const [])) {
        final m = f as Map;
        final path = m['path'] as String? ?? '';
        final name = m['name'] as String? ?? 'file';
        if (path.isEmpty && m['big'] != true) continue;
        files.add(SharedItem(path, name, m['mime'] as String? ?? 'application/octet-stream', (m['size'] as num?)?.toInt() ?? 0, m['big'] == true));
      }
      return IncomingShare(j['id'] as String? ?? '', j['text'] as String? ?? '', files);
    } catch (_) {
      return null;
    }
  }
}

/// Picks up what was shared to PeerX (the native side keeps it until the app
/// asks) and opens the "Send to" screen.
class ShareInbox with WidgetsBindingObserver {
  ShareInbox._();
  static final ShareInbox instance = ShareInbox._();
  static const _channel = MethodChannel('peerx/share');

  bool _busy = false;
  bool _again = false;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'ready') unawaited(check());
    });
    unawaited(check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(check());
  }

  /// Looks for something shared and opens the "Send to" screen. Only one runs
  /// at a time (the app asks from several places at once when it starts), or
  /// a second copy would close the first one's screen and delete the files
  /// the screen is still using.
  Future<void> check() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      String? raw;
      try {
        raw = await _channel.invokeMethod<String>('getPending');
      } catch (_) {
        return;
      }
      final share = IncomingShare.parse(raw);
      if (share == null) return;
      if (share.isEmpty || !AppPrefs.instance.onboarded) {
        await _clear(share.id);
        return;
      }
      try {
        // The app may still be starting up: wait briefly for the navigator.
        for (var i = 0; i < 40 && navigatorKey.currentState == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        final nav = navigatorKey.currentState;
        if (nav == null) return;
        nav.popUntil((r) => r.isFirst);
        await nav.push<void>(ShareSheetRoute(share));
      } finally {
        await _clear(share.id);
      }
    } finally {
      _busy = false;
    }
    // Something else may have been shared while this was open.
    if (_again) {
      _again = false;
      unawaited(check());
    }
  }

  Future<void> _clear(String id) async {
    try {
      await _channel.invokeMethod<void>('clear', id);
    } catch (_) {}
  }
}
