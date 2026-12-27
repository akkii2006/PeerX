import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import '../../features/chats/chat_list_data.dart';
import '../settings/settings_service.dart';

/// Keeps the Android home-screen widget up to date with the favourite chats,
/// and opens the chat that was tapped on it.
class WidgetSync {
  static const _channel = MethodChannel('peerx/call');
  static StreamSubscription<List<ChatItem>>? _sub;
  static Timer? _wait;
  static String _last = '';
  static void Function(String chat)? _open;

  /// The native side says a chat was tapped on the widget (its channel is
  /// handled in CallService, which shares the name).
  static void nativeSaysOpen() {
    final o = _open;
    if (o != null) unawaited(_takePending(o));
  }

  static void start(void Function(String chat) open) {
    if (!Platform.isAndroid || _sub != null) return;
    _sub = watchChatItems().listen((items) {
      _wait?.cancel();
      _wait = Timer(const Duration(seconds: 1), () => _push(items));
    });
    _open = open;
    unawaited(_takePending(open));
  }

  /// A chat tapped on the widget while the app was closed or in the background.
  static Future<void> takePending(void Function(String chat) open) => _takePending(open);

  static Future<void> _takePending(void Function(String chat) open) async {
    try {
      final id = await _channel.invokeMethod<String>('pendingChat');
      if (id != null && id.isNotEmpty) open(id);
    } catch (_) {}
  }

  static Future<void> _push(List<ChatItem> items) async {
    // With the app lock on, the home screen shows no names.
    final hide = SettingsService().rawString('app_lock_on') == '1';
    final fav = items.where((i) => i.favourite && !i.archived && !i.hidden).toList()
      ..sort((a, b) => b.activity.compareTo(a.activity));
    final json = jsonEncode([for (final i in fav.take(4)) {'i': i.id, 'n': hide ? 'Favourite chat' : i.name, 'u': i.unread}]);
    if (json == _last) return;
    _last = json;
    try {
      await _channel.invokeMethod('widget', json);
    } catch (_) {}
  }
}
