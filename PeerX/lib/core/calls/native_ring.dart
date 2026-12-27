import 'dart:async';
import 'phone_history.dart';
import 'dart:io';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import '../settings/app_prefs.dart';
import 'call_service.dart';
import 'fake_calls.dart';

/// The phone's own incoming-call screen (full screen over the lock screen,
/// system ringtone), like any other calling app. On Android and iPhone.
///
/// On iPhone a closed app is woken by an Apple call push; the native side
/// (AppDelegate) shows the call screen right away, and this side picks it up
/// once the app is running.
class NativeRing {
  NativeRing._();
  static bool _listening = false;

  static bool get supported => Platform.isAndroid || Platform.isIOS;

  /// iPhone call-push token, sent to the relay so it can ring a closed phone.
  static String? voipToken;


  static Future<void> init() async {
    if (!supported || _listening) return;
    _listening = true;
    FlutterCallkitIncoming.onEvent.listen((event) {
      if (event == null) return;
      // "Call me": a call from no one. Answering just connects it, silent,
      // until hung up; nothing goes anywhere.
      final params = switch (event) {
        CallEventActionCallIncoming(:final callKitParams) => callKitParams,
        CallEventActionCallAccept(:final callKitParams) => callKitParams,
        CallEventActionCallDecline(:final callKitParams) => callKitParams,
        CallEventActionCallEnded(:final callKitParams) => callKitParams,
        _ => null,
      };
      if (event is CallEventActionCallTimeout && FakeCalls.isFake(event.id)) {
        unawaited(FakeCalls.done(event.id));
        return;
      }
      if (params != null && (params.extra?['fake']?.toString() == '1' || FakeCalls.isFake(params.id))) {
        if (event is CallEventActionCallAccept) unawaited(connected(params.id));
        if (event is! CallEventActionCallIncoming) unawaited(FakeCalls.done(params.id));
        return;
      }
      switch (event) {
        case CallEventActionCallIncoming():
          // Rung by a push: connect so the call itself arrives.
          CallService().onNativeRinging();
        case CallEventActionCallAccept():
          CallService().onNativeAccept(event.callKitParams.id, _sender(event.callKitParams));
        case CallEventActionCallDecline():
          if (_selfEnding) break; // the app closed it itself
          CallService().onNativeDecline(event.callKitParams.id, _sender(event.callKitParams));
        case CallEventActionCallEnded():
          if (_selfEnding) break;
          CallService().onNativeEnded(event.callKitParams.id, _sender(event.callKitParams));
        case CallEventActionCallToggleMute():
          CallService().onNativeMute(event.isMuted);
        case CallEventActionCallTimeout():
          CallService().onNativeTimeout();
        case CallEventActionDidUpdateDevicePushTokenVoip():
          unawaited(_loadToken());
        default:
          break;
      }
    });
    if (Platform.isIOS) {
      await _loadToken();
      // Woken by a call push: the call screen is already up, so connect.
      try {
        if ((await FlutterCallkitIncoming.activeCalls()).isNotEmpty) CallService().onNativeRinging();
      } catch (_) {}
      return;
    }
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
  }

  static Future<void> _loadToken() async {
    try {
      final t = await FlutterCallkitIncoming.getDevicePushTokenVoIP();
      if (t != null && t.isNotEmpty) voipToken = t;
    } catch (_) {}
  }

  static String? _sender(CallKitParams p) => p.extra?['sender']?.toString();

  static Future<void> show({
    required String callId,
    required String name,
    required String sender,
    bool fake = false,
  }) async {
    if (!supported) return;
    try {
      await FlutterCallkitIncoming.showCallkitIncoming(CallKitParams(
        id:         callId,
        nameCaller: name,
        appName:    'PeerX',
        handle:     fake ? 'Mobile' : 'PeerX voice call',
        type:       0,
        duration:   45000,
        extra:      {'sender': sender, if (fake) 'fake': '1'},
        ios: IOSParams(
          handleType:               'generic',
          supportsVideo:            false,
          maximumCallGroups:        1,
          maximumCallsPerCallGroup: 1,
          includesCallsInRecents:   PhoneHistory.on,
          ringtonePath:             'system_ringtone_default',
          configureAudioSession:    false, // WebRTC sets the audio up itself
          audioSessionMode:         'default',
          audioSessionActive:       true,
          audioSessionPreferredSampleRate: 44100.0,
          audioSessionPreferredIOBufferDuration: 0.005,
        ),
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

  /// True while the system call screen for this call (or a call from this
  /// person, if the phone couldn't read the call's ID) is up.
  static Future<bool> isShowing(String callId, {String? sender}) async =>
      await find(callId, sender: sender) != null;

  /// The system call for this call, if one is up.
  static Future<CallKitParams?> find(String callId, {String? sender}) async {
    if (!supported) return null;
    try {
      final calls = await FlutterCallkitIncoming.activeCalls();
      for (final c in calls) {
        if (c.id.toLowerCase() == callId.toLowerCase() || (sender != null && _sender(c) == sender)) return c;
      }
    } catch (_) {}
    return null;
  }

  /// While the app itself is closing system calls, their "ended" and
  /// "declined" events are not the person hanging up.
  static DateTime? _selfEndUntil;
  static bool get _selfEnding => _selfEndUntil != null && DateTime.now().isBefore(_selfEndUntil!);

  /// iPhone: an outgoing call goes through the system call screen too, so its
  /// audio comes up the same way as an answered one (and it shows in the
  /// status bar, Recents and on Bluetooth devices).
  static bool get outgoingSupported => Platform.isIOS && AppPrefs.instance.b('outgoingCallKit');

  static Future<void> startOutgoing({required String callId, required String name, required String to}) async {
    if (!outgoingSupported) return;
    try {
      await FlutterCallkitIncoming.startCall(CallKitParams(
        id:         callId,
        nameCaller: name,
        appName:    'PeerX',
        handle:     'PeerX voice call',
        type:       0,
        extra:      {'to': to},
        ios: IOSParams(
          handleType:               'generic',
          supportsVideo:            false,
          maximumCallGroups:        1,
          maximumCallsPerCallGroup: 1,
          includesCallsInRecents:   PhoneHistory.on,
          configureAudioSession:    false,
          audioSessionActive:       true,
        ),
      ));
    } catch (_) {}
  }

  /// Keeps the system call screen's mute button in step with the app's.
  static Future<void> setMuted(String callId, bool muted) async {
    if (!outgoingSupported) return;
    try { await FlutterCallkitIncoming.muteCall(callId, isMuted: muted); } catch (_) {}
  }

  /// Ends one system call (the caller gave up).
  static Future<void> end(String callId) async {
    if (!supported) return;
    _selfEndUntil = DateTime.now().add(const Duration(seconds: 2));
    try { await FlutterCallkitIncoming.endCall(callId); } catch (_) {}
  }

  /// Marks the answered system call as connected (iPhone starts its timer).
  static Future<void> connected(String callId) async {
    if (!supported) return;
    try { await FlutterCallkitIncoming.setCallConnected(callId); } catch (_) {}
  }

  static Future<void> endAll() async {
    if (!supported) return;
    _selfEndUntil = DateTime.now().add(const Duration(seconds: 2));
    try { await FlutterCallkitIncoming.endAllCalls(); } catch (_) {}
  }
}
