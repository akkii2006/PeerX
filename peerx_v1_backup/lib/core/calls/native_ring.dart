import 'dart:io';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'call_service.dart';

/// The phone's own incoming-call screen (full screen over the lock screen,
/// system ringtone), like any other calling app. Android only for now.
class NativeRing {
  NativeRing._();
  static bool _listening = false;

  static bool get supported => Platform.isAndroid;

  static Future<void> init() async {
    if (!supported || _listening) return;
    _listening = true;
    try {
      await FlutterCallkitIncoming.requestNotificationPermission({
        'title': 'Notification permission',
        'rationaleMessagePermission': 'PeerX needs notifications to show incoming calls.',
        'postNotificationMessageRequired': 'Allow notifications to see incoming calls.',
      });
      if (!await FlutterCallkitIncoming.canUseFullScreenIntent()) {
        await FlutterCallkitIncoming.requestFullIntentPermission();
      }
    } catch (_) {}
    FlutterCallkitIncoming.onEvent.listen((event) {
      if (event is CallEventActionCallAccept) {
        CallService().onNativeAccept(event.callKitParams.id);
      } else if (event is CallEventActionCallDecline) {
        CallService().onNativeDecline(event.callKitParams.id);
      }
    });
  }

  static Future<void> show({
    required String callId,
    required String name,
    required String sender,
  }) async {
    if (!supported) return;
    try {
      await FlutterCallkitIncoming.showCallkitIncoming(CallKitParams(
        id:         callId,
        nameCaller: name,
        appName:    'PeerX',
        handle:     'Voice call',
        type:       0,
        duration:   45000,
        extra:      {'sender': sender},
        android: const AndroidParams(
          isCustomNotification:             true,
          isShowLogo:                       false,
          ringtonePath:                     'system_ringtone_default',
          backgroundColor:                  '#07201F',
          actionColor:                      '#0D9488',
          textColor:                        '#ffffff',
          incomingCallNotificationChannelName: 'Incoming calls',
          missedCallNotificationChannelName:   'Missed calls',
          isShowFullLockedScreen:           true,
        ),
      ));
    } catch (_) {}
  }

  static Future<void> endAll() async {
    if (!supported) return;
    try { await FlutterCallkitIncoming.endAllCalls(); } catch (_) {}
  }
}
