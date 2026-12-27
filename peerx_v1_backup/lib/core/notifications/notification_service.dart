import '../settings/settings_service.dart';
import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final _plugin = FlutterLocalNotificationsPlugin();

  String? _expoPushToken;
  String? get expoPushToken => _expoPushToken;

  void Function(String conversationId)? onNotificationTap;

  // ── Init ──────────────────────────────────────────────────────────────────

  Future<void> init() async {
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    await _plugin.initialize(
      const InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && onNotificationTap != null) {
          try {
            final data = jsonDecode(payload) as Map<String, dynamic>;
            final conversationId = data['conversationId'] as String?;
            if (conversationId != null) {
              onNotificationTap!(conversationId);
            }
          } catch (_) {}
        }
      },
    );

    final androidPlugin =
        _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        'messages',
        'Messages',
        description: 'New messages',
        importance: Importance.high,
      ),
    );
  }

  // ── Show Notification ─────────────────────────────────────────────────────

  /// One notification per conversation, showing the latest message.
  Future<void> showMessageNotification({
    required String conversationId,
    required String senderName,
    required String body,
  }) async {
    if (SettingsService().isMuted(conversationId)) return;
    await _plugin.show(
      conversationId.hashCode,
      senderName,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          'messages',
          'Messages',
          channelDescription: 'New messages',
          importance: Importance.high,
          priority: Priority.high,
          showWhen: true,
          groupKey: conversationId,
          styleInformation: BigTextStyleInformation(body),
        ),
        // No badge here: BadgeService keeps the icon badge equal to the real
        // unread count.
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: false,
          presentSound: true,
          threadIdentifier: 'messages',
        ),
      ),
      payload: jsonEncode({'conversationId': conversationId}),
    );
  }

  Future<void> showPeerRequestNotification({
    required String fromDeviceId,
    required String name,
  }) async {
    await _plugin.show(
      ('request:$fromDeviceId').hashCode,
      'New peer request',
      '$name wants to connect',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'messages',
          'Messages',
          channelDescription: 'New messages',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: false,
          presentSound: true,
        ),
      ),
    );
  }

  /// Conversation to open if the app was launched by tapping a notification.
  Future<String?> launchConversationId() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp != true) return null;
    final payload = details?.notificationResponse?.payload;
    if (payload == null) return null;
    try {
      return (jsonDecode(payload) as Map<String, dynamic>)['conversationId']
          as String?;
    } catch (_) {
      return null;
    }
  }

  Future<void> cancelFor(String conversationId) =>
      _plugin.cancel(conversationId.hashCode);

  // ── Push Token ────────────────────────────────────────────────────────────

  void registerPushToken(String token) {
    _expoPushToken = token;
  }

  // ── Send Push via Expo ────────────────────────────────────────────────────

  Future<void> sendExpoPush({
    required String token,
    required String title,
    required String body,
    Map<String, dynamic>? data,
  }) async {
    try {
      await http.post(
        Uri.parse('https://exp.host/--/api/v2/push/send'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'to': token,
          'title': title,
          'body': body,
          'data': data ?? {},
          'sound': 'default',
          'priority': 'high',
        }),
      );
    } catch (_) {}
  }
}