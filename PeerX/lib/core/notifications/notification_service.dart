import '../../peerz/pz_models.dart';
import 'dart:async';
import '../settings/settings_service.dart';
import 'quick_reply.dart';
import 'sounds.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final _plugin = FlutterLocalNotificationsPlugin();

  String? _expoPushToken;
  String? get expoPushToken => _expoPushToken;

  void Function(String conversationId)? onNotificationTap;
  void Function(PzTarget? target)? onPeerZTap;

  // ── Init ──────────────────────────────────────────────────────────────────

  Future<void> init() async {
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    final iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
      notificationCategories: [
        DarwinNotificationCategory(
          QuickReply.categoryId,
          actions: [
            DarwinNotificationAction.text(QuickReply.actionId, 'Reply', buttonTitle: 'Send', placeholder: 'Message'),
          ],
        ),
      ],
    );

    await _plugin.initialize(
      InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        final note = _noteOf(payload);
        if (note != null) {
          onNoteTap?.call(note);
          return;
        }
        if (payload == _requestsPayload) {
          onRequestsTap?.call();
          return;
        }
        if (payload != null && payload.contains('"pxmail"')) {
          onMailTap?.call();
          return;
        }
        if (payload != null && payload.contains('"peerz"')) {
          _peerzTap(payload);
          return;
        }
        if (response.actionId == QuickReply.actionId && (response.input ?? '').trim().isNotEmpty && payload != null) {
          try {
            final chat = (jsonDecode(payload) as Map<String, dynamic>)['conversationId'] as String?;
            if (chat != null) unawaited(QuickReply.send(chat, response.input!));
            return;
          } catch (_) {}
        }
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
    // PeerZ can use any of the sounds too, each on its own channel.
    for (final s in notifSounds) {
      await androidPlugin?.createNotificationChannel(
        AndroidNotificationChannel(
          'pz_${s.id}',
          'PeerZ (${s.label})',
          description: 'PeerZ with the ${s.label} sound',
          importance: Importance.high,
          playSound: s.id != 'none',
          sound: s.id == 'none' || s.id == 'default' ? null : RawResourceAndroidNotificationSound('snd_${s.id}'),
        ),
      );
    }
    // One channel per sound: Android fixes a channel's sound once it exists.
    for (final s in notifSounds) {
      if (s.id == 'default') continue;
      await androidPlugin?.createNotificationChannel(
        AndroidNotificationChannel(
          'msg_${s.id}',
          'Messages (${s.label})',
          description: 'New messages with the ${s.label} sound',
          importance: Importance.high,
          playSound: s.id != 'none',
          sound: s.id == 'none' ? null : RawResourceAndroidNotificationSound('snd_${s.id}'),
        ),
      );
    }
    // PeerX Mail: one channel per sound, plus a quiet one.
    for (final s in mailSounds) {
      await androidPlugin?.createNotificationChannel(
        AndroidNotificationChannel(
          'mail_${s.id}',
          'Mail (${s.label})',
          description: 'New mail with the ${s.label} sound',
          importance: Importance.high,
          playSound: s.id != 'none',
          sound: s.id == 'none' || s.id == 'default' ? null : RawResourceAndroidNotificationSound('snd_${s.id}'),
        ),
      );
    }
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel('mail_quiet', 'Mail (quiet)', description: 'New mail without sound', importance: Importance.defaultImportance, playSound: false),
    );
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        'reminders',
        'Reminders',
        description: 'Your reminders',
        importance: Importance.high,
      ),
    );
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        'peerz',
        'PeerZ',
        description: 'Snaps, stories and PeerZ chats',
        importance: Importance.high,
        sound: RawResourceAndroidNotificationSound('snd_peerz'),
      ),
    );
  }

  /// Opens PeerX Mail (set by the app).
  static void Function()? onMailTap;

  /// New mail: who and what, already opened on this phone.
  Future<void> showMailNotification({required String title, required String body, required String sound, required bool quiet}) async {
    final ch = quiet || sound == 'none' ? 'mail_quiet' : 'mail_$sound';
    await _plugin.show(
      'pxmail$title$body'.hashCode & 0x7fffffff,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(ch, ch == 'mail_quiet' ? 'Mail (quiet)' : 'Mail', channelDescription: 'New mail', importance: quiet ? Importance.defaultImportance : Importance.high, priority: quiet ? Priority.defaultPriority : Priority.high, groupKey: 'pxmail'),
        iOS: DarwinNotificationDetails(presentAlert: true, presentBadge: false, presentSound: !quiet && sound != 'none', sound: quiet || sound == 'none' || sound == 'default' ? null : 'snd_$sound.wav', threadIdentifier: 'pxmail'),
      ),
      payload: '{"pxmail":1}',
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
    // With the app lock on, a notification says nothing about who or what.
    final hide = SettingsService().rawString('app_lock_on') == '1';
    final shownBody = hide ? 'New message' : body;
    final sound = Sounds.forChat(conversationId);
    await _plugin.show(
      conversationId.hashCode,
      hide ? 'PeerX' : senderName,
      shownBody,
      NotificationDetails(
        android: AndroidNotificationDetails(
          sound == 'default' ? 'messages' : 'msg_$sound',
          'Messages',
          channelDescription: 'New messages',
          importance: Importance.high,
          priority: Priority.high,
          showWhen: true,
          groupKey: conversationId,
          styleInformation: BigTextStyleInformation(shownBody),
          actions: const [
            AndroidNotificationAction(
              QuickReply.actionId,
              'Reply',
              inputs: [AndroidNotificationActionInput(label: 'Message')],
              showsUserInterface: true,
              cancelNotification: true,
            ),
          ],
        ),
        // No badge here: BadgeService keeps the icon badge equal to the real
        // unread count.
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: false,
          presentSound: sound != 'none',
          sound: (sound == 'default' || sound == 'none') ? null : 'snd_$sound.wav',
          threadIdentifier: 'messages',
          categoryIdentifier: QuickReply.categoryId,
        ),
      ),
      payload: jsonEncode({'conversationId': conversationId}),
    );
  }

  /// A PeerZ notification: its own channel, sound and look, so it is never
  /// taken for a PeerX one.
  Future<void> showPzNotification({required String peerId, required String body, PzTarget? target}) async {
    final hide = SettingsService().rawString('app_lock_on') == '1';
    final sound = Sounds.pz;
    await _plugin.show(
      ('pz:$peerId').hashCode,
      'PeerZ',
      hide ? 'New activity' : body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          sound == 'peerz' ? 'peerz' : 'pz_$sound',
          'PeerZ',
          channelDescription: 'Pzzz, stories, posts and PeerZ chats',
          importance: Importance.high,
          priority: Priority.high,
          color: Color(0xFF30D158),
        ),
        iOS: DarwinNotificationDetails(presentAlert: true, presentBadge: false, presentSound: sound != 'none', sound: sound == 'default' || sound == 'none' ? null : 'snd_$sound.wav', threadIdentifier: 'peerz'),
      ),
      payload: jsonEncode({'peerz': target?.toJson() ?? {}}),
    );
  }

  Future<void> cancelPayHint() async {
    try {
      await _plugin.cancel('pay-hint'.hashCode);
    } catch (_) {}
  }

  /// A reminder that shows over the payment app: how much to pay and to whom.
  Future<void> showPayHint({required String title, required String body}) async {
    // With the app lock on, a notification says nothing about the amount.
    final hide = SettingsService().rawString('app_lock_on') == '1';
    await _plugin.show(
      'pay-hint'.hashCode,
      hide ? 'PeerX Pay' : title,
      hide ? 'Paste the ID and enter the amount' : body,
      const NotificationDetails(
        android: AndroidNotificationDetails('messages', 'Messages', channelDescription: 'New messages', importance: Importance.high, priority: Priority.high),
        iOS: DarwinNotificationDetails(presentAlert: true, presentBadge: false, presentSound: false, threadIdentifier: 'pay'),
      ),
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
      payload: _requestsPayload,
    );
  }

  static const _requestsPayload = '{"requests":1}';

  /// Called when a "wants to connect" notification is tapped.
  void Function()? onRequestsTap;

  /// Whether a "wants to connect" notification started the app.
  Future<bool> launchedFromRequest() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    return details?.didNotificationLaunchApp == true && details?.notificationResponse?.payload == _requestsPayload;
  }

  /// If the app was started by answering a notification (Android), the answer.
  Future<({String chat, String text})?> launchReply() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    final r = details?.notificationResponse;
    if (details?.didNotificationLaunchApp != true || r == null) return null;
    if (r.actionId != QuickReply.actionId || (r.input ?? '').trim().isEmpty || r.payload == null) return null;
    try {
      final chat = (jsonDecode(r.payload!) as Map<String, dynamic>)['conversationId'] as String?;
      return chat == null ? null : (chat: chat, text: r.input!);
    } catch (_) {
      return null;
    }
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

  void _peerzTap(String payload) {
    PzTarget? target;
    try {
      target = PzTarget.parse((jsonDecode(payload) as Map<String, dynamic>)['peerz']);
    } catch (_) {}
    onPeerZTap?.call(target);
  }

  /// If tapping a PeerZ notification started the app (one this app made).
  Future<void> handlePeerZLaunch() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    final payload = details?.notificationResponse?.payload;
    if (details?.didNotificationLaunchApp == true && payload != null && payload.contains('"peerz"')) _peerzTap(payload);
  }

  // ── Reminders in my own chat ──────────────────────────────────────────────

  /// Called with the note's message id when a reminder is tapped.
  void Function(String messageId)? onNoteTap;

  static String? _noteOf(String? payload) {
    if (payload == null || !payload.contains('"note"')) return null;
    try {
      return (jsonDecode(payload) as Map<String, dynamic>)['note'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// A reminder's alert, set on this phone for [at]. Works with no internet;
  /// nothing about it goes to any server.
  Future<void> scheduleNote({required int id, required String title, required String body, required DateTime at, required String messageId}) async {
    final details = NotificationDetails(
      android: const AndroidNotificationDetails(
        'reminders',
        'Reminders',
        channelDescription: 'Your reminders',
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
      ),
      iOS: const DarwinNotificationDetails(presentAlert: true, presentBadge: false, presentSound: true, threadIdentifier: 'reminders', interruptionLevel: InterruptionLevel.active),
    );
    final when = tz.TZDateTime.from(at.toUtc(), tz.UTC);
    final payload = jsonEncode({'note': messageId});
    try {
      await _plugin.zonedSchedule(id, title, body, when, details,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          payload: payload);
    } catch (_) {
      // No exact alarms allowed on this phone: a few minutes late is better
      // than not at all.
      await _plugin.zonedSchedule(id, title, body, when, details,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: payload);
    }
  }

  Future<void> cancelNote(int id) async {
    try {
      await _plugin.cancel(id);
    } catch (_) {}
  }

  /// Removes scheduled reminder alerts whose reminder is gone or done.
  Future<void> dropNotesExcept(Set<int> keep) async {
    try {
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (_noteOf(p.payload) != null && !keep.contains(p.id)) await _plugin.cancel(p.id);
      }
    } catch (_) {}
  }

  /// The reminder whose alert started the app, if one did.
  Future<String?> launchNote() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp != true) return null;
    return _noteOf(details?.notificationResponse?.payload);
  }

  static const _uploadId = 7711;

  /// Android: "Uploading to PeerX Cloud" while files go up, so the phone
  /// lets PeerX keep going in the background.
  Future<void> showUploading(int left) async {
    if (!Platform.isAndroid) return;
    try {
      await _plugin.show(
        _uploadId,
        'Uploading to PeerX Cloud',
        left == 1 ? '1 file left' : '$left files left',
        const NotificationDetails(
          android: AndroidNotificationDetails('cloud', 'PeerX Cloud', channelDescription: 'Uploads in progress', importance: Importance.low, priority: Priority.low, ongoing: true, onlyAlertOnce: true, showProgress: true, indeterminate: true, playSound: false),
        ),
      );
    } catch (_) {}
  }

  Future<void> hideUploading() async {
    try {
      await _plugin.cancel(_uploadId);
    } catch (_) {}
  }

  Future<void> cancelFor(String conversationId) =>
      _plugin.cancel(conversationId.hashCode);

  /// Takes a chat's notifications off the screen once its messages have been
  /// read, so they do not pile up in the notification list.
  Future<void> clearFor(String conversationId) async {
    try {
      await _plugin.cancel(conversationId.hashCode);
      if (Platform.isIOS) {
        await const MethodChannel('peerx/call').invokeMethod('clearNotifications', conversationId);
      }
    } catch (_) {}
  }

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