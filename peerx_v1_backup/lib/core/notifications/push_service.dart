import '../settings/settings_service.dart';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../../data/db/database.dart';
import '../../firebase_options.dart';
import '../crypto/crypto_service.dart';
import '../identity/identity_service.dart';
import '../messages/reply.dart';
import '../relay/control_messages.dart';
import '../relay/relay_service.dart';
import 'notification_service.dart';
import '../calls/native_ring.dart';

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

    if (type != 'message') return;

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
          final call = parseCall(body);
          if (call != null && call.action == 'offer') {
            final fresh = call.ts != null &&
                DateTime.now().millisecondsSinceEpoch - call.ts! < 45000;
            if (fresh && NativeRing.supported) {
              // Ring like a phone call: full screen, system ringtone.
              await NativeRing.show(callId: call.id, name: senderName, sender: sender);
              return;
            }
            body = 'Incoming voice call';
          } else if (isControlMessage(body)) {
            return; // not a chat message
          } else {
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
    print('[PushService] background notification failed: $e');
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
      print('[PushService] FCM token refreshed');
      RelayService().refreshSubscriptions();
    });

    // While the app is open the WebSocket already delivers messages, so a
    // foreground push is ignored to avoid a duplicate notification.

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
          print('[PushService] APNs token unavailable, add Push Notifications '
              'capability in Xcode → Runner → Signing & Capabilities.');
          return;
        }
      }
      _fcmToken = await _messaging.getToken();
      print('[PushService] FCM token obtained');
      // The first handshake usually goes out before the token exists.
      RelayService().refreshSubscriptions();
    } catch (e) {
      // Non-fatal, app works fine without push when online
      print('[PushService] Could not get FCM token: $e');
    }
  }
}
