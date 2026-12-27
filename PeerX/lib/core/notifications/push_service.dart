import 'dart:async';
import '../pay/pay_alerts.dart';
import '../settings/settings_service.dart';
import '../settings/app_prefs.dart';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../../data/db/database.dart';
import '../../peerz/pz_push.dart';
import '../../peerz/pz_store.dart';
import '../../firebase_options.dart';
import '../crypto/crypto_service.dart';
import '../identity/identity_service.dart';
import '../messages/reply.dart';
import '../messages/group_protocol.dart';
import '../relay/control_messages.dart';
import '../relay/relay_service.dart';
import 'notification_service.dart';
import '../calls/native_ring.dart';
import '../calls/fake_calls.dart';
import 'notified_inbox.dart';
import '../mail/mail_notify.dart';
import '../mail/mail_service.dart';

// Runs in its own isolate when a push arrives while the app isn't in the
// foreground. On Android the relay sends data-only pushes carrying the still-
// encrypted message, and we decrypt it here to show a real notification.
// iOS shows the system alert itself, so there is nothing to do.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (!Platform.isAndroid) return;
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (_) {}
  // PeerX Mail, on its own channel: opened here, apart from PeerX.
  if (message.data['pxmail'] != null) {
    await MailNotify.show(message.data);
    return;
  }
  await showNotificationForPush(message.data);
}

String _shortId(String id) => id.substring(0, id.length < 8 ? id.length : 8).toUpperCase();

Future<void> showNotificationForPush(Map<String, dynamic> data) async {
  try {
    final type   = data['msgType'] as String?;
    final sender = data['sender']  as String?;
    if (sender == null) return;

    final notifications = NotificationService();
    await notifications.init();

    if (type == 'add_request') {
      if (await database.requestsDao.isBlocked(sender)) return;
      final name = (data['displayName'] as String?)?.trim();
      await notifications.showPeerRequestNotification(
        fromDeviceId: sender,
        name:         (name == null || name.isEmpty) ? _shortId(sender) : name,
      );
      return;
    }

    if (type == 'ring_end') {
      // The caller hung up before this phone answered: stop the ring.
      final callId = data['callId'] as String?;
      if (callId != null) await NativeRing.end(callId);
      return;
    }

    if (type != 'message') return;

    // "Call me": a ring this phone set up for itself.
    if (data['ring'] == '1' && await FakeCalls.fromPush(data)) return;

    // A push for my PeerZ identity is opened and shown by PeerZ.
    if (await showPzPush(data)) return;

    final contact = await database.contactsDao.getContact(sender);
    if (contact == null ||
        contact.status == 'removed' ||
        contact.status == 'blocked') {
      return;
    }

    final senderName = (contact.nickname?.isNotEmpty == true)
        ? contact.nickname!
        : _shortId(sender);

    var body = 'New message';
    final ciphertext = data['ciphertext'] as String?;

    // A call offer is usually too big to ride in the push (it carries the
    // connection details), so the relay just marks it as a ring. The call
    // itself arrives once the app connects; the screen is matched by sender.
    if (ciphertext == null && data['ring'] == '1') {
      await SettingsService().init();
      AppPrefs.instance.load();
      if (!AppPrefs.instance.b('allowCalls')) return; // calls turned off
      final sentAt = int.tryParse('${data['sentAt']}') ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - sentAt < 45000 && NativeRing.supported) {
        final callId = (data['callId'] as String?) ?? 'ring-${data['messageId'] ?? sentAt}';
        await NativeRing.show(callId: callId, name: senderName, sender: sender);
        return;
      }
      body = 'Incoming voice call';
    }
    // Placeholder keys (contact still being added) equal the device ID.
    if (ciphertext != null && contact.publicKey != contact.deviceId) {
      // Read-only: never let this isolate generate or overwrite an identity.
      if (await IdentityService().loadExisting()) {
        try {
          final crypto = CryptoService();
          final shared = await crypto.deriveSharedSecret(
            IdentityService().keyPair,
            contact.publicKey,
          );
          body = await crypto.decrypt(ciphertext, shared);
          // A real message (not a preview, call or note between phones): kept,
          // still encrypted, so the chat has it as soon as the app opens.
          if (data['pv'] != '1' && data['ring'] != '1' && !isControlMessage(body)) {
            final id = data['messageId'] as String?;
            final at = int.tryParse('${data['sentAt']}');
            if (id != null && at != null) await NotifiedInbox.add(from: sender, messageId: id, sentAt: at, payload: ciphertext);
          }
          final call = parseCall(body);
          if (call != null && call.action == 'offer') {
            await SettingsService().init();
            AppPrefs.instance.load();
            if (!AppPrefs.instance.b('allowCalls')) return; // calls turned off
            final fresh = call.ts != null &&
                DateTime.now().millisecondsSinceEpoch - call.ts! < 45000;
            if (fresh && NativeRing.supported) {
              // Ring like a phone call: full screen, system ringtone.
              await NativeRing.show(callId: call.id, name: senderName, sender: sender);
              return;
            }
            body = 'Incoming voice call';
          } else if (isControlMessage(body)) {
            // Only a few notes are worth a notification; the rest are silent.
            final a = controlAlert(body);
            if (a == null) return;
            await SettingsService().init();
            final group = a.groupId == null ? null : await database.groupsDao.getGroup(a.groupId!);
            await notifications.showMessageNotification(
              conversationId: group?.id ?? sender,
              senderName:     group?.name ?? senderName,
              body:           group == null ? a.body : '$senderName: ${a.body}',
            );
            return;
          } else if (parseGroupMessage(body) != null) {
            // A group message: titled with the group, "Name: text" inside.
            final g = parseGroupMessage(body)!;
            final group = await database.groupsDao.getGroup(g.groupId);
            if (group == null || group.status != 'active') return;
            await SettingsService().init(); // fresh mute list in this isolate
            await notifications.showMessageNotification(
              conversationId: group.id,
              senderName:     group.name,
              body:           '$senderName: ${messagePreview(g.text)}',
            );
            return;
          } else {
            if (body.startsWith(pzNudgePrefix)) {
              await SettingsService().init();
              AppPrefs.instance.load();
              if (PeerZ.instance.quietKinds.contains('invite') || !PeerZ.instance.enabled || !PeerZ.instance.notifications) return; // PeerZ invites turned off
            }
            body = messagePreview(body);
          }
        } catch (_) {}
      }
    }

    await SettingsService().init(); // fresh mute list in this isolate
    await notifications.showMessageNotification(
      conversationId: sender,
      senderName:     senderName,
      body:           body,
    );
  } catch (e) {
    // Nothing to do: the message is still waiting on the server.
  }
}

class PushService {
  PushService._();
  static final PushService _instance = PushService._();
  factory PushService() => _instance;

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  String? _fcmToken;
  String? get fcmToken => _fcmToken;

  Future<void> init() async {
    // Request permission on iOS
    if (Platform.isIOS) {
      await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
    }

    // Get FCM token safely, APNs token may not be ready immediately on iOS
    await _fetchToken();

    // Listen for token refresh
    _messaging.onTokenRefresh.listen((newToken) {
      _fcmToken = newToken;
      RelayService().refreshSubscriptions();
      PeerZ.instance.resumed();
    });

    // While the app is open the WebSocket already delivers messages, so a
    // foreground push is ignored to avoid a duplicate notification. PeerX
    // Mail has no such connection: its pushes are acted on here.
    FirebaseMessaging.onMessage.listen((m) {
      if (m.data['pxmail'] == null) return;
      unawaited(MailService.instance.onPush(m.data));
      if (m.data['pxmail'] == 'new') unawaited(MailService.instance.newWhileOpen(m.data));
    });

    // iOS: don't show Firebase's own alert/badge in the foreground, the app
    // owns both.
    await _messaging.setForegroundNotificationPresentationOptions(
      alert: false,
      badge: false,
      sound: false,
    );
  }

  Future<void> _fetchToken() async {
    try {
      if (Platform.isIOS) {
        // APNs token must exist before FCM token is available.
        // Retry once after a short delay if not immediately ready.
        String? apnsToken = await _messaging.getAPNSToken();
        if (apnsToken == null) {
          await Future.delayed(const Duration(seconds: 3));
          apnsToken = await _messaging.getAPNSToken();
        }
        if (apnsToken == null) {
          return;
        }
      }
      _fcmToken = await _messaging.getToken();
      // The first handshake usually goes out before the token exists.
      RelayService().refreshSubscriptions();
      PeerZ.instance.resumed();
    } catch (e) {
      // Non-fatal, app works fine without push when online
    }
  }
}
