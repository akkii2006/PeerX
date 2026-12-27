import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import '../badge/badge_service.dart';
import '../chats/chat_actions.dart';
import '../diagnostics/error_log.dart';
import '../relay/relay_service.dart';
import '../share/send_shared.dart';
import '../../peerz/pz_models.dart';
import 'notification_service.dart';

/// Answering a message from its notification, without opening the chat.
class QuickReply {
  static const _channel = MethodChannel('peerx/reply');
  static const _call = MethodChannel('peerx/call');
  static bool _started = false;

  /// The id of the notification action, set on both phones' notifications.
  static const actionId = 'peerx.reply';
  static const categoryId = 'peerx.message';

  /// iPhone answers arrive from the notification while the app wakes up in the
  /// background: native code hands them over once this is listening.
  static void start() {
    if (_started) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'reply') {
        final a = call.arguments as Map;
        await send(a['chat'] as String? ?? '', a['text'] as String? ?? '', leave: false);
      } else if (call.method == 'chatOpen') {
        // iPhone: a message notification was tapped.
        final chat = call.arguments as String? ?? '';
        if (chat.isNotEmpty) NotificationService().onNotificationTap?.call(chat);
      } else if (call.method == 'requestsOpen') {
        NotificationService().onRequestsTap?.call();
      } else if (call.method == 'pzOpen') {
        // iPhone: a PeerZ push was tapped.
        NotificationService().onPeerZTap?.call(PzTarget.parse(call.arguments));
      }
      return null;
    });
    if (Platform.isIOS) _channel.invokeMethod('ready').catchError((_) {});
  }

  /// Sends [text] to [chat] (a person or a group) and marks it read. On
  /// Android the app steps back out of the way when [leave] is true.
  static Future<void> send(String chat, String text, {bool leave = true}) async {
    final t = text.trim();
    if (chat.isEmpty || t.isEmpty) return;
    try {
      await RelayService().ensureLive(fresh: true, timeout: const Duration(seconds: 10));
      final err = await sendTextTo(chat, t);
      if (err != null) ErrorLog.note('reply', err);
      await ChatActions.markRead(chat, isGroup: false);
      BadgeService.read(chat);
    } catch (e, st) {
      ErrorLog.note('reply', e, st);
    }
    if (leave && Platform.isAndroid) {
      try {
        await _call.invokeMethod('toBack');
      } catch (_) {}
    }
  }
}
