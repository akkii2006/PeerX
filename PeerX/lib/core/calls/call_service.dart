import 'dart:async';
import 'phone_history.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../diagnostics/error_log.dart';
import '../notifications/widget_sync.dart';
import '../../peerz/pz_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';
import 'package:drift/drift.dart' show Value;
import 'package:peerx/main.dart' show navigatorKey;
import '../../data/db/database.dart';
import '../../features/calls/call_screen.dart';
import '../identity/identity_service.dart';
import '../messages/call_log.dart';
import '../settings/app_prefs.dart';
import '../settings/settings_service.dart';
import 'ringer.dart';
import 'native_ring.dart';
import 'call_availability.dart';
import '../lock/app_lock.dart';
import '../notifications/notification_service.dart';
import '../relay/control_messages.dart';
import '../relay/relay_service.dart';
import 'call_voice.dart';

enum CallPhase { idle, calling, ringing, connecting, active, ended }

/// Where the call sound goes: the earpiece, the loudspeaker, or headphones.
enum CallRoute { phone, speaker, headset }

/// One voice call at a time. The two phones agree on how to connect by
/// swapping small encrypted notes through the relay; after that the audio
/// travels directly between them, encrypted by WebRTC, and never touches the
/// relay.
class CallService extends ChangeNotifier {
  CallService._() {
    _native.setMethodCallHandler((call) async {
      // "End call" on the ongoing-call notification (Android).
      if (call.method == 'hangup' && inCall) unawaited(hangUp());
      if (call.method == 'openChat') WidgetSync.nativeSaysOpen();
      // iPhone: the short background stay is running out. Close now.
      if (call.method == 'graceOver') unawaited(RelayService().leaveNow());
      if (call.method == 'screenshot') {
        final s = pzOpenSnap;
        if (s != null && !s.mine) unawaited(PeerZ.instance.screenshotTaken(s));
      }
      return null;
    });
  }
  static final CallService _instance = CallService._();

  /// How long the steps of the last call took (You > Server > Last call).
  CallTiming? _timing;
  String lastTiming = SettingsService().rawString('last_call_timing') ?? '';
  factory CallService() => _instance;

  // Public addresses help two phones find each other. There is no relay for
  // audio, so a call fails on networks that block direct connections.
  static const _iceServers = [
    {'urls': 'stun:stun.l.google.com:19302'},
    {'urls': 'stun:stun.cloudflare.com:3478'},
  ];

  static const _ringFor     = Duration(seconds: 45);
  static const _connectFor  = Duration(seconds: 35);
  static const _staleOffer  = Duration(seconds: 50);

  final _uuid = const Uuid();

  CallPhase phase = CallPhase.idle;
  String?   peerId;
  String?   callId;
  bool      incoming = false;
  bool      muted    = false;
  CallRoute route = CallRoute.phone;
  bool      headsetPresent = false; // headphones or a Bluetooth headset are connected
  bool get  speaker => route == CallRoute.speaker;

  // Video: our camera, and what the other person is sending.
  bool         videoOn        = false;
  bool         remoteVideo    = false;
  bool         frontCamera    = true;
  MediaStream? localVideoStream;
  MediaStream? remoteStream;
  int       seconds  = 0;
  String    endNote  = '';

  /// Caller: the other phone confirmed it has the call and is ringing.
  bool      remoteRinging = false;

  bool get inCall => phase != CallPhase.idle && phase != CallPhase.ended;

  RTCPeerConnection? _pc;
  MediaStreamTrack?  _videoTrack;
  bool               _makingOffer = false;
  MediaStream?       _local;
  String?            _remoteOfferSdp;
  bool               _remoteSet = false;
  final _pendingIce = <RTCIceCandidate>[];
  final _handled    = <String>{};
  String? _autoAccept;
  String? _autoDecline;
  String? _autoAcceptFrom;
  String? _autoDeclineFrom;
  DateTime? _autoAt;
  final _earlyIce   = <String, List<RTCIceCandidate>>{};
  bool   _wasConnected = false;
  // Every step re-sends until the other phone confirms it, so a message stuck
  // on a frozen phone or a dropped connection never ends a call.
  String? _offerSdp;          // caller: the offer, for re-sending
  int?    _offerTs;
  String? _answerSdp;         // callee: the answer, for re-sending
  bool    _answerAcked = false;
  bool    _settingRemote = false;
  DateTime? _answerSentAt;
  bool    _sdpSent = false;   // connection details only trickle after this
  Timer?  _resend;
  int     _gen = 0;           // bumps when a call is dropped, so old timers do nothing
  final _latestOffer = <String, int>{}; // sender -> newest call they started
  Timer? _ringTimer;
  Timer? _connectTimer;
  Timer? _tick;
  Timer? _buzz;

  RelayService get _relay => RelayService();

  // Screen off near the ear, screen kept awake otherwise (native side).
  static const _native = MethodChannel('peerx/call');
  bool _nearEar = false;

  void _syncDevice() {
    final live = phase == CallPhase.calling ||
        phase == CallPhase.connecting ||
        phase == CallPhase.active ||
        false;
    final ear = live && route == CallRoute.phone && !videoOn && !remoteVideo;
    if (ear != _nearEar) {
      _nearEar = ear;
      _native.invokeMethod('proximity', ear).catchError((_) {});
    }
    _native.invokeMethod('keepAwake', inCall && !ear).catchError((_) {});
    _watchRoute(inCall);
    if (Platform.isAndroid) {
      final over = inCall;
      if (over != _overLock) {
        _overLock = over;
        _native.invokeMethod('callActive', over).catchError((_) {});
      }
      // Mic in use: keep it working with the screen locked.
      final mic = phase == CallPhase.calling || phase == CallPhase.connecting || phase == CallPhase.active;
      if (mic != _micService) {
        _micService = mic;
        _native.invokeMethod('micService', mic).catchError((_) {});
      }
    }
  }

  bool _overLock = false;
  bool _micService = false;

  Route<void>? _route;

  /// True while the call screen is on top. When false during a call, a bar at
  /// the top of the app lets you jump back in.
  bool screenOpen = false;

  /// Whether headphones or a Bluetooth headset are the current output.
  Future<bool> _headsetConnected() async {
    try {
      return (await _native.invokeMethod<bool>('headset')) ?? false;
    } catch (_) {
      return false;
    }
  }

  // ── Where the sound goes ──────────────────────────────────────────────────
  // Phone, speaker or (when something is connected) headphones. The choice is
  // checked after it is made and again while the call runs, because the phone
  // can quietly switch it back (the call audio starting up, a headset coming
  // or going).

  bool _routeTouched = false; // the person chose; don't override it
  DateTime _routeSetAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _routeFails = 0;
  bool _routeBusy = false;
  Timer? _routeTimer;

  /// The routes the button goes through: three with a headset, two without.
  List<CallRoute> get routes => headsetPresent
      ? const [CallRoute.headset, CallRoute.speaker, CallRoute.phone]
      : const [CallRoute.phone, CallRoute.speaker];

  static String _routeName(CallRoute r) => r.name;

  void _watchRoute(bool on) {
    if (on && _routeTimer == null) {
      _routeTimer = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(_routeTick()));
    } else if (!on && _routeTimer != null) {
      _routeTimer?.cancel();
      _routeTimer = null;
    }
  }

  Future<String?> _currentRoute() async {
    try {
      final r = await _native.invokeMethod<String>('getRoute');
      return (r == null || r.isEmpty) ? null : r;
    } catch (_) {
      return null;
    }
  }

  Future<void> _setNativeRoute(CallRoute r) async {
    try {
      if (Platform.isIOS) {
        await _native.invokeMethod<String>('setRoute', _routeName(r));
        return;
      }
      // Android 12+: the communication device (setSpeakerphoneOn is ignored).
      if (await _native.invokeMethod<bool>('setRoute', _routeName(r)) == true) return;
      switch (r) {
        case CallRoute.speaker:
          await Helper.setSpeakerphoneOn(true);
        case CallRoute.phone:
          await Helper.setSpeakerphoneOn(false);
          if (headsetPresent) await Helper.selectAudioOutput('earpiece');
        case CallRoute.headset:
          final kind = await _native.invokeMethod<String>('headsetKind');
          await Helper.selectAudioOutput(kind ?? 'wired-headset');
      }
    } catch (_) {}
  }

  /// Sends the sound where [route] says, and checks that it got there.
  Future<void> _applyRoute() async {
    final want = route;
    _routeSetAt = DateTime.now();
    for (var i = 0; i < 3; i++) {
      await _setNativeRoute(want);
      await Future<void>.delayed(Duration(milliseconds: 250 + i * 300));
      if (route != want || !inCall) return;
      final now = await _currentRoute();
      if (now == null || now == _routeName(want)) {
        _routeFails = 0;
        return;
      }
    }
  }

  /// Once a second during a call: notice a headset coming or going, and put the
  /// sound back where it was chosen if the phone moved it.
  Future<void> _routeTick() async {
    if (_routeBusy || !inCall) return;
    _routeBusy = true;
    try {
      final h = await _headsetConnected();
      if (h != headsetPresent) {
        headsetPresent = h;
        if (h) {
          route = CallRoute.headset;
        } else if (route == CallRoute.headset) {
          route = (AppPrefs.instance.callOnSpeaker || videoOn) ? CallRoute.speaker : CallRoute.phone;
        }
        _routeTouched = false;
        _routeFails = 0;
        _syncDevice();
        notifyListeners();
        if (phase == CallPhase.active) await _applyRoute();
        return;
      }
      if (phase == CallPhase.active && DateTime.now().difference(_routeSetAt) > const Duration(milliseconds: 1500)) {
        final now = await _currentRoute();
        if (now != null && now != _routeName(route)) {
          // iPhone: a change made on the lock screen or in the system call
          // screen is the person's choice. Follow it, once the call audio has
          // settled (early on, iOS itself may move it).
          final settled = DateTime.now().difference(_routeSetAt) > const Duration(seconds: 4);
          final real = CallRoute.values.where((r) => r.name == now).firstOrNull;
          if (Platform.isIOS && settled && real != null) {
            route = real;
            _routeTouched = true;
            _routeFails = 0;
            _routeSetAt = DateTime.now();
            _syncDevice();
            notifyListeners();
            return;
          }
          if (_routeFails >= 3) {
            // The phone will not go there (wired headphones keep the sound,
            // say): show what is really happening.
            final real = CallRoute.values.where((r) => r.name == now).firstOrNull;
            if (real != null && real != route) {
              route = real;
              _routeFails = 0;
              _syncDevice();
              notifyListeners();
            }
          } else {
            _routeFails++;
            await _applyRoute();
          }
        } else {
          _routeFails = 0;
        }
      }
    } finally {
      _routeBusy = false;
    }
  }

  /// Where the sound should start, unless the person already chose.
  Future<void> _initRoute() async {
    headsetPresent = await _headsetConnected();
    if (_routeTouched) return;
    route = headsetPresent
        ? CallRoute.headset
        : ((AppPrefs.instance.callOnSpeaker || videoOn || remoteVideo) ? CallRoute.speaker : CallRoute.phone);
  }

  /// Video calls use the loudspeaker, unless something is plugged in.
  Future<void> _autoSpeaker() async {
    if (_routeTouched || route == CallRoute.speaker || await _headsetConnected()) return;
    route = CallRoute.speaker;
    _syncDevice();
    notifyListeners();
    await _applyRoute();
  }

  // ── Buzzes during a call ──────────────────────────────────────────────────
  // One when they pick up, two when the call connects, three when they hang
  // up, one when I do. (The iPhone mutes its taps while the microphone is
  // on, so it uses the plain vibration there.)

  Future<void> _pulses(int n) async {
    if (!AppPrefs.instance.b('callHaptics')) return;
    for (var i = 0; i < n; i++) {
      try {
        if (Platform.isIOS) {
          await _native.invokeMethod('buzz');
        } else {
          await HapticFeedback.vibrate();
        }
      } catch (_) {}
      if (i < n - 1) await Future<void>.delayed(Duration(milliseconds: Platform.isIOS ? 480 : 260));
    }
  }

  /// The route button: through the available routes, one after another.
  void cycleRoute() {
    final r = routes;
    final i = r.indexOf(route);
    route = r[(i + 1) % r.length];
    _routeTouched = true;
    _routeFails = 0;
    HapticFeedback.selectionClick();
    _syncDevice();
    notifyListeners();
    unawaited(_applyRoute());
  }

  void _set(void Function() change) {
    change();
    _syncDevice();
    notifyListeners();
  }

  // ── Starting a call ───────────────────────────────────────────────────────

  /// Returns an error to show, or null if the call has started.
  bool _wantVideo = false;

  /// [video] turns the camera on as soon as the call connects.
  Future<String?> startCall(String to, {bool video = false}) async {
    if (!AppPrefs.instance.b('allowCalls')) return 'Calls are turned off in Privacy';
    if (!CallAvailability.instance.takesCalls(to)) return 'They have calls turned off';
    if (inCall) return 'You are already in a call';
    _wantVideo = video;
    if (!_relay.isConnected) return 'Not connected';
    if (!await _askMic()) return 'Allow the microphone to make calls';

    if (phase == CallPhase.ended) return 'One moment';
    final id = _uuid.v4();
    _reset();
    _set(() {
      phase    = CallPhase.calling;
      peerId   = to;
      callId   = id;
      incoming = false;
    });
    _handled.add(id);
    _openScreen();

    _timing = CallTiming(outgoing: true);
    try {
      // The call goes out while the iPhone gets its call audio ready, not
      // after: the network side needs no audio. The microphone itself still
      // starts only once CallKit has handed the audio over.
      Future<void> audioReady = Future.value();
      if (NativeRing.outgoingSupported) {
        // Voice-call audio mode first, so the engine can start once iOS hands the audio over.
        try { await _native.invokeMethod('audioPrepare'); } catch (_) {}
        await NativeRing.startOutgoing(callId: id, name: await _relay.displayNameOf(to), to: to);
        audioReady = _waitForCallKitAudio();
      }
      await _prepare();
      _audioSlot = await _pc!.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv),
      );
      final offer = await _pc!.createOffer({'offerToReceiveAudio': true});
      await _pc!.setLocalDescription(offer);
      final sdp = await _quickSdp(offer.sdp);
      if (phase != CallPhase.calling || callId != id) return null; // cancelled meanwhile
      _offerSdp = sdp;
      _offerTs = DateTime.now().millisecondsSinceEpoch;
      _sdpSent = true;
      await _sendOffer();
      _timing?.mark('sent');
      // Addresses found after that go along too (folded into a re-send, so
      // they reach a phone that was asleep as well).
      unawaited(_whenGathered().then((full) {
        if (full == null || phase != CallPhase.calling || callId != id || full == _offerSdp) return;
        _offerSdp = full;
        unawaited(_sendOffer());
      }));
      await audioReady;
      if (phase != CallPhase.calling && phase != CallPhase.connecting && phase != CallPhase.active || callId != id) return null;
      await _attachMic();
      // Answered already (while the audio was being handed over): no ringing
      // tone and no "no answer" timer for a call that is connecting.
      if (phase != CallPhase.calling || callId != id) return null;
      // The tone starts as the call goes out, not when their phone confirms: a
      // sleeping phone can take a few seconds to wake and say so.
      unawaited(Ringer().ringback());
      _ringTimer = Timer(_ringFor, () => _finish(CallResult.noAnswer, tell: true));
      // Until their phone says it's ringing, keep re-sending (same call).
      _resend = Timer.periodic(const Duration(seconds: 4), (t) {
        if (phase != CallPhase.calling || callId != id || remoteRinging) {
          t.cancel();
          return;
        }
        unawaited(_sendOffer());
      });
    } catch (_) {
      await _finish(CallResult.failed, tell: true);
    }
    return null;
  }

  /// Makes sure the call's audio is on once connected (iPhone: through
  /// WebRTC's session when CallKit didn't hand it over; Android: call audio
  /// mode and focus), then checks once more a moment later.
  Future<void> _startAudio() async {
    final id = callId;
    for (var i = 0; i < 4; i++) {
      if (phase != CallPhase.active || callId != id) return;
      try {
        final s = await _native.invokeMethod<String>('audioStart');
        if (Platform.isIOS) {
          final ok = (s?.contains('engine=true') ?? false) && (s?.contains('recording=true') ?? false);
          if (ok) return;
          // Engine or mic not up: switch it off and on again, then look again.
          await _native.invokeMethod<String>('audioRepair');
        }
      } catch (_) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 1200));
    }
  }

  Future<void> _sendOffer() async {
    final to = peerId, id = callId, sdp = _offerSdp;
    if (to == null || id == null || sdp == null) return;
    await _relay.sendEncryptedText(
      to,
      callSignal('offer', id, sdp: sdp, ts: _offerTs),
      ring: true,
      ringId: id,
    );
  }

  void _sendAnswer({bool force = false}) {
    final to = peerId, id = callId, sdp = _answerSdp;
    if (to == null || id == null || sdp == null) return;
    // Not more than once every 2 seconds, however many offers come in.
    final last = _answerSentAt;
    if (!force && last != null && DateTime.now().difference(last) < const Duration(seconds: 2)) return;
    _answerSentAt = DateTime.now();
    unawaited(_relay.sendEncryptedText(to, callSignal('answer', id, sdp: sdp)));
  }

  bool get _onScreen => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// Asks the same way voice messages do, which works on both platforms.
  Future<bool> _askMic() async {
    final probe = AudioRecorder();
    try {
      return await probe.hasPermission();
    } catch (_) {
      return false;
    } finally {
      await probe.dispose();
    }
  }

  bool _publicSeen = false; // a public address has been found for this call

  Future<void> _prepare() async {
    _pc = await createPeerConnection({
      'iceServers':   _iceServers,
      'sdpSemantics': 'unified-plan',
      // One network path for voice and control, and addresses looked up
      // ahead of time, so connecting takes fewer steps.
      'bundlePolicy':  'max-bundle',
      'rtcpMuxPolicy': 'require',
      'iceCandidatePoolSize': 2,
    });
    _wirePc();
  }

  /// The microphone into the call. On iPhone only after CallKit has handed the
  /// audio over (the order that keeps calls from being silent).
  Future<void> _attachMic() async {
    final pc = _pc;
    if (pc == null || _local != null) return;
    _local = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl':  true,
      },
      'video': false,
    });
    final track = _local!.getAudioTracks().firstOrNull;
    if (track == null) return;
    // The caller made the audio slot already (to send the call sooner): fill it.
    final slot = _audioSlot;
    if (slot != null) {
      await slot.sender.replaceTrack(track);
      // Ties the track to its stream for the other side; not everywhere supported,
      // and the sound works without it.
      try { await slot.sender.setStreams([_local!]); } catch (_) {}
    } else {
      await pc.addTrack(track, _local!);
    }
  }

  RTCRtpTransceiver? _audioSlot;

  void _wirePc() {
    _pc!.onIceCandidate = (c) {
      final line = c.candidate;
      if (line != null && (line.contains(' typ srflx') || line.contains(' typ relay'))) _publicSeen = true;
      final to = peerId, id = callId;
      if (to == null || id == null || c.candidate == null) return;
      // Before the offer or answer is sent these are folded into it anyway.
      if (!_sdpSent) return;
      unawaited(_relay.sendControlLive(
        to,
        callSignal('ice', id, candidate: {
          'c': c.candidate,
          'm': c.sdpMid,
          'i': c.sdpMLineIndex,
        }),
      ));
    };
    _pc!.onTrack = (e) {
      if (e.track.kind == 'video' && e.streams.isNotEmpty) {
        remoteStream = e.streams.first;
        _set(() => remoteVideo = true);
        unawaited(_autoSpeaker());
      }
    };
    _pc!.onConnectionState = (state) {
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _onConnected();
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          if (!inCall) return;
          unawaited(() async {
            if (await _tryAgain('connection failed')) return;
            if (incoming && (phase == CallPhase.connecting || phase == CallPhase.active)) {
              // The caller tries again from their side: give it time.
              _armConnectTimer(const Duration(seconds: 20));
              if (phase == CallPhase.active) {
                Timer(const Duration(seconds: 20), () {
                  if (phase == CallPhase.active && _pc?.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
                    _finish(CallResult.failed, tell: true);
                  }
                });
              }
              return;
            }
            _noteFailure('connection failed');
            await _finish(CallResult.failed, tell: true);
          }());
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          // Often a blip; give it a moment, then (the caller) new paths.
          Timer(const Duration(seconds: 2), () {
            if (_pc?.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) unawaited(_iceRestart());
          });
          Timer(const Duration(seconds: 15), () {
            if (phase == CallPhase.active &&
                _pc?.connectionState ==
                    RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
              _finish(CallResult.done, tell: true);
            }
          });
        default:
          break;
      }
    };
  }

  void _onConnected() {
    if (phase == CallPhase.active || !inCall) return;
    final t = _timing;
    if (t != null) {
      t.mark('connected');
      lastTiming = t.summary();
      unawaited(SettingsService().putString('last_call_timing', lastTiming));
    }
    _resend?.cancel();
    _ringTimer?.cancel();
    _connectTimer?.cancel();
    _stopBuzz();
    _wasConnected = true;
    _set(() {
      phase   = CallPhase.active;
      seconds = 0;
    });
    unawaited(_pulses(2)); // the call is connected: two buzzes
    unawaited(_startAudio().then((_) => _applyRoute())); // the audio engine can reset the route when it starts
    unawaited(() async {
      await _initRoute();
      _syncDevice();
      notifyListeners();
      await _applyRoute();
    }());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _set(() => seconds++));
    _syncDevice();
    if (AppPrefs.instance.callOnSpeaker) unawaited(_autoSpeaker());
    if (AppPrefs.instance.b('muteOnStart') && !muted) toggleMute();
    if (_wantVideo) {
      _wantVideo = false;
      Timer(const Duration(milliseconds: 700), () {
        if (phase == CallPhase.active) toggleVideo();
      });
    }
  }

  // ── Incoming ──────────────────────────────────────────────────────────────

  Future<void> onSignal(String from, CallSignal c) async {
    switch (c.action) {
      case 'offer':
        await _onOffer(from, c);
      case 'ringing':
        if (c.id != callId || from != peerId || incoming || phase != CallPhase.calling) return;
        if (remoteRinging) return;
        _resend?.cancel();
        _timing?.mark('ringing');
        _set(() => remoteRinging = true);
      case 'ack':
        if (c.id != callId || from != peerId || !incoming) return;
        _answerAcked = true;
      case 'answer':
        if (c.id != callId || from != peerId || incoming || _pc == null) return;
        // Every copy is confirmed, so their phone stops re-sending it.
        unawaited(_relay.sendControlLive(from, callSignal('ack', c.id)));
        // The answer is re-sent until confirmed, so copies arrive while the
        // first is still being applied: only the first one is applied, later
        // copies add any addresses it didn't have.
        if (_remoteSet) {
          for (final x in candidatesInSdp(c.sdp ?? '')) {
            if (_knownRemote.add(x.candidate ?? '')) await _addIce(x);
          }
          return;
        }
        if (_settingRemote) return;
        _settingRemote = true;
        _timing?.mark('answered');
        _resend?.cancel();
        _ringTimer?.cancel();
        _stopBuzz();
        unawaited(_pulses(1)); // they picked up
        _set(() => phase = CallPhase.connecting);
        _armConnectTimer();
        final pc = _pc;
        try {
          await pc!.setRemoteDescription(RTCSessionDescription(c.sdp, 'answer'));
          _remoteSet = true;
          for (final x in candidatesInSdp(c.sdp ?? '')) {
            _knownRemote.add(x.candidate ?? '');
          }
          await _flushIce();
        } catch (e) {
          // Applied already (by a racing copy): nothing wrong.
          final applied = _remoteSet || (await pc?.getRemoteDescription()) != null;
          if (!applied) await _finish(CallResult.failed, tell: true);
          _remoteSet = true;
        } finally {
          _settingRemote = false;
        }
      case 'ice':
        final m = c.candidate;
        if (m == null) return;
        final cand = RTCIceCandidate(m['c'] as String?, m['m'] as String?, m['i'] as int?);
        if (c.id != callId || from != peerId) {
          // Can overtake the offer on the way; hold it until the offer lands.
          if (_earlyIce.length > 4) _earlyIce.remove(_earlyIce.keys.first);
          final list = _earlyIce.putIfAbsent(c.id, () => <RTCIceCandidate>[]);
          if (list.length < 30) list.add(cand);
          return;
        }
        if (_pc != null && _remoteSet) {
          if (!_knownRemote.add(cand.candidate ?? '')) return;
          await _addIce(cand);
        } else {
          _pendingIce.add(cand);
        }
      case 'reoffer':
        if (c.id != callId || from != peerId || (phase != CallPhase.active && phase != CallPhase.connecting)) return;
        // The caller is trying again: wait for it.
        if (phase == CallPhase.connecting) _armConnectTimer(const Duration(seconds: 20));
        await _onReoffer(c.sdp!);
      case 'reanswer':
        if (c.id != callId || from != peerId || (phase != CallPhase.active && phase != CallPhase.connecting)) return;
        try {
          if (_pc?.signalingState == RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
            await _pc!.setRemoteDescription(RTCSessionDescription(c.sdp, 'answer'));
          }
        } catch (_) {}
      case 'video':
        if (c.id != callId || from != peerId || phase != CallPhase.active) return;
        _set(() => remoteVideo = c.video ?? false);
      case 'end':
        if (c.id != callId || from != peerId || !inCall) {
          // They gave up before this phone picked the call up: stop the ring.
          if (await NativeRing.isShowing(c.id)) await NativeRing.end(c.id);
          return;
        }
        // They hung up: three buzzes (not for a caller who gave up while this phone rang).
        if (_wasConnected || !incoming) unawaited(_pulses(3));
        await _finish(
          _wasConnected
              ? CallResult.done
              : (incoming ? CallResult.missed : CallResult.cancelled),
          tell: false,
        );
      case 'decline':
        if (c.id != callId || from != peerId || !inCall) return;
        unawaited(_pulses(3));
        await _finish(CallResult.declined, tell: false);
      case 'busy':
        if (c.id != callId || from != peerId || !inCall) return;
        unawaited(_pulses(3));
        await _finish(CallResult.busy, tell: false);
    }
  }

  Future<void> _onOffer(String from, CallSignal c) async {
    // The same call again: the caller re-sends until we confirm.
    if (incoming && c.id == callId && from == peerId) {
      if (c.sdp != null) unawaited(_mergeOffer(c.sdp!));
      if (phase == CallPhase.ringing) {
        unawaited(_relay.sendControlLive(from, callSignal('ringing', c.id)));
      } else if (phase == CallPhase.connecting && !_answerAcked) {
        _sendAnswer();
      }
      return;
    }
    if (_handled.contains(c.id)) return;
    // An older call from the same person, delivered late: ignore it.
    final ts = c.ts ?? 0;
    if (ts < (_latestOffer[from] ?? 0)) return;
    _handled.add(c.id);
    _latestOffer[from] = ts;

    final age = DateTime.now().millisecondsSinceEpoch - ts;
    if (c.ts == null || age > _staleOffer.inMilliseconds) {
      // Rang while we were away: just leave a note in the chat.
      if (!(inCall && peerId == from) && await NativeRing.isShowing(c.id)) await NativeRing.end(c.id);
      await _logCall(from, c.id, CallLog(false, CallResult.missed, 0));
      return;
    }
    if (!AppPrefs.instance.b('allowCalls')) {
      // Calls are turned off in Privacy: turn it down without ringing.
      if (await NativeRing.isShowing(c.id, sender: from)) await NativeRing.endAll();
      await _relay.sendEncryptedText(from, callSignal('decline', c.id));
      return;
    }
    // The "call ended" screen from the last call is still up: drop it.
    if (phase == CallPhase.ended) _abandon();
    if (inCall) {
      if (peerId == from) {
        // They called again (their phone gave up on the last try): take the new call.
        _abandon();
      } else {
        // Really on another call.
        await _relay.sendEncryptedText(from, callSignal('busy', c.id));
        await _logCall(from, c.id, CallLog(false, CallResult.missed, 0));
        return;
      }
    }

    _reset();
    _expectUntil = null;
    _expectTimer?.cancel();
    _remoteOfferSdp = c.sdp;
    _pendingIce.addAll(_earlyIce.remove(c.id) ?? const []);
    // App not on screen: the phone's own call screen rings (full screen when
    // locked). It may already be up, from the call push that woke the app.
    // App on screen: our own screen takes over from the system one.
    final onScreen = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    final native = await NativeRing.find(c.id, sender: from);
    // Already answered on the system screen (maybe before the app was even
    // running, so the tap never reached us): connect right away.
    final answered = native?.isAccepted ?? false;
    final background = (!onScreen || answered) && NativeRing.supported;
    if (background) {
      if (native == null) {
        final name = await _relay.displayNameOf(from);
        await NativeRing.show(callId: c.id, name: name, sender: from);
      }
    } else {
      unawaited(NativeRing.endAll());
    }
    _set(() {
      phase    = CallPhase.ringing;
      peerId   = from;
      callId   = c.id;
      incoming = true;
    });
    // Lets the caller know it's ringing here (their screen and ringback).
    unawaited(_relay.sendControlLive(from, callSignal('ringing', c.id)));
    // A tap on the system screen only counts for a call that came in just now.
    final fresh = _autoAt != null && DateTime.now().difference(_autoAt!) < const Duration(seconds: 60);
    final auto = answered || (fresh && (_autoAccept == c.id || (_autoAcceptFrom != null && _autoAcceptFrom == from)));
    final refuse = !auto && fresh && (_autoDecline == c.id || (_autoDeclineFrom != null && _autoDeclineFrom == from));
    _autoAccept = _autoDecline = _autoAcceptFrom = _autoDeclineFrom = null;
    if (refuse) {
      await decline();
      return;
    }
    if (!auto && !background) _startBuzz();
    _ringTimer = Timer(_ringFor + const Duration(seconds: 5),
        () => _finish(CallResult.missed, tell: false));

    if (!onScreen && !background) {
      final name = await _relay.displayNameOf(from);
      try {
        await NotificationService().showMessageNotification(
          conversationId: from,
          senderName:     name,
          body:           'Incoming voice call',
        );
      } catch (_) {}
    }
    if (!background || onScreen) _openScreen();
    _timing = CallTiming(outgoing: false);
    _ready = _preAnswer(c.id);
    if (auto) await accept(viaSystem: true);
  }

  Future<void>? _ready;

  /// While it rings: set up the connection from their offer, privately. No
  /// microphone, no answer and no addresses go anywhere until Accept, so the
  /// caller learns nothing about this phone (not even its IP) before then.
  Future<void> _preAnswer(String id) async {
    try {
      if (_pc != null || callId != id) return;
      await _prepare();
      if (callId != id || phase != CallPhase.ringing) return;
      await _pc!.setRemoteDescription(RTCSessionDescription(_remoteOfferSdp, 'offer'));
      _remoteSet = true;
      await _flushIce();
    } catch (_) {
      // Accept starts over if this didn't work.
      _remoteSet = false;
    }
  }

  /// The system call screen started ringing (from a push): connect, so the
  /// call itself arrives.
  void onNativeRinging() {
    _expectCall();
    if (!_onScreen) unawaited(_relay.ensureLive(fresh: true));
  }

  /// A call was rung or answered on the system screen but hasn't reached the
  /// app yet. Until it does, the connection stays open in the background.
  DateTime? _expectUntil;
  Timer? _expectTimer;
  bool get expectingCall => _expectUntil != null && DateTime.now().isBefore(_expectUntil!);

  void _expectCall() {
    _expectUntil = DateTime.now().add(_staleOffer);
    _expectTimer?.cancel();
    _expectTimer = Timer(_staleOffer, () {
      _expectUntil = null;
      if (!inCall && !_onScreen) unawaited(_relay.suspend());
    });
  }

  /// Rang out on the system screen with no answer.
  void onNativeTimeout() {
    if (phase == CallPhase.ringing && incoming) unawaited(_finish(CallResult.missed, tell: false));
  }

  /// Answered from the phone's own call screen. The app may have just
  /// started, in which case the offer arrives a moment later.
  void onNativeAccept(String id, [String? sender]) {
    if (phase == CallPhase.ringing && (callId == id || (sender != null && peerId == sender))) {
      _openScreen();
      accept(viaSystem: true);
    } else {
      // The call hasn't reached the app yet: connect now so it does.
      _expectCall();
      unawaited(_relay.ensureLive(fresh: !_onScreen));
      _autoAccept = id;
      _autoAcceptFrom = sender;
      _autoAt = DateTime.now();
    }
  }

  void onNativeDecline(String id, [String? sender]) {
    if (phase == CallPhase.ringing && (callId == id || (sender != null && peerId == sender))) {
      decline();
    } else {
      _autoDecline = id;
      _autoDeclineFrom = sender;
      _autoAt = DateTime.now();
    }
  }

  /// Hung up on the system call screen (the app may not be open).
  void onNativeEnded(String id, [String? sender]) {
    if (!inCall) return;
    if (callId == id || (sender != null && peerId == sender)) unawaited(hangUp());
  }

  /// Answered on the iPhone's call screen: iOS only allows call audio once
  /// CallKit hands it over, a moment after the answer. Starting the audio
  /// before that leaves the call silent, so wait for it (briefly).
  Future<void> _waitForCallKitAudio() async {
    if (!Platform.isIOS) return;
    final until = DateTime.now().add(const Duration(seconds: 4));
    while (DateTime.now().isBefore(until)) {
      try {
        if (await _native.invokeMethod<bool>('callkitAudio') == true) {
          return;
        }
      } catch (_) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> accept({bool viaSystem = false}) async {
    if (phase != CallPhase.ringing || _remoteOfferSdp == null) return;
    if (!await _askMic()) {
      await decline();
      return;
    }
    _stopBuzz();
    _ringTimer?.cancel();
    _set(() => phase = CallPhase.connecting);
    _armConnectTimer();
    // Answered from the lock screen: the app was probably frozen and its
    // connection dead, so open a fresh one while the call is set up.
    final live = _relay.ensureLive(fresh: !_onScreen);
    final id = callId;
    _timing?.mark('accepted');
    try {
      final ready = _ready;
      if (viaSystem) await _waitForCallKitAudio();
      if (ready != null) await ready;
      if (phase != CallPhase.connecting || callId != id) return;
      if (_pc == null || !_remoteSet) {
        // Not ready from the ring (it failed, or the call came in a different way).
        if (_pc == null) await _prepare();
        await _pc!.setRemoteDescription(RTCSessionDescription(_remoteOfferSdp, 'offer'));
        _remoteSet = true;
      }
      await _attachMic();
      final answer = await _pc!.createAnswer();
      await _pc!.setLocalDescription(answer);
      final sdp = await _quickSdp(answer.sdp);
      if (phase != CallPhase.connecting || peerId == null || callId != id) return;
      _answerSdp = sdp;
      _sdpSent = true;
      await live;
      if (phase != CallPhase.connecting || callId != id) return;
      _sendAnswer();
      unawaited(_whenGathered().then((full) {
        if (full == null || callId != id || phase != CallPhase.connecting || full == _answerSdp) return;
        _answerSdp = full; // later copies carry every address
        _sendAnswer(force: true); // and it goes once more, even if the first was confirmed
      }));
      _resend?.cancel();
      _resend = Timer.periodic(const Duration(seconds: 3), (t) {
        if (callId != id || phase != CallPhase.connecting || _answerAcked) {
          t.cancel();
          return;
        }
        _sendAnswer();
      });
      await _flushIce();
    } catch (_) {
      await _finish(CallResult.failed, tell: true);
    }
  }

  Future<void> decline() async {
    if (phase != CallPhase.ringing) return;
    final to = peerId, id = callId;
    unawaited(_pulses(1));
    if (to != null && id != null) {
      unawaited(_relay.sendEncryptedText(to, callSignal('decline', id)));
    }
    await _finish(CallResult.declined, tell: false);
  }

  /// Hang up, or cancel while it is still ringing.
  Future<void> hangUp() async {
    if (!inCall) return;
    if (phase == CallPhase.ringing && incoming) return decline();
    unawaited(_pulses(1)); // I hung up: one buzz
    await _finish(
      _wasConnected ? CallResult.done : CallResult.cancelled,
      tell: true,
    );
  }

  // ── In-call controls ──────────────────────────────────────────────────────

  /// Mute pressed on the iPhone's call screen.
  void onNativeMute(bool on) {
    if (inCall && on != muted) toggleMute(fromSystem: true);
  }

  void toggleMute({bool fromSystem = false}) {
    muted = !muted;
    if (!fromSystem && callId != null) unawaited(NativeRing.setMuted(callId!, muted));
    for (final t in _local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = !muted;
    }
    notifyListeners();
  }

  /// First tap turns the camera on (the phones renegotiate the call to carry
  /// video); after that it just switches the camera on and off.
  Future<void> toggleVideo() async {
    final pc = _pc;
    if (phase != CallPhase.active || pc == null) return;
    final id = callId, to = peerId;
    if (id == null || to == null) return;

    if (_videoTrack == null) {
      try {
        final stream = await navigator.mediaDevices.getUserMedia({
          'audio': false,
          // A firm range, so the phone starts on a good format instead of
          // a tiny one that only improves after the camera restarts.
          'video': {
            'facingMode': 'user',
            'mandatory': {
              'minWidth':     '640',
              'minHeight':    '480',
              'maxWidth':     '1280',
              'maxHeight':    '720',
              'minFrameRate': '24',
              'maxFrameRate': '30',
            },
          },
        });
        if (phase != CallPhase.active || _pc != pc) {
          for (final t in stream.getTracks()) { await t.stop(); }
          await stream.dispose();
          return;
        }
        localVideoStream = stream;
        _videoTrack = stream.getVideoTracks().first;
        frontCamera = true;
        await pc.addTrack(_videoTrack!, stream);
        _set(() => videoOn = true);
        unawaited(_autoSpeaker());
        await _renegotiate();
        unawaited(_tuneVideo(pc));
        await _relay.sendControlLive(to, callSignal('video', id, video: true));
      } catch (_) {
        videoOn = false;
        notifyListeners();
      }
      return;
    }

    final on = !videoOn;
    _videoTrack!.enabled = on;
    _set(() => videoOn = on);
    await _relay.sendControlLive(to, callSignal('video', id, video: on));
  }

  /// Tells the encoder not to start small: a floor and ceiling on bitrate, and
  /// to drop frames before it drops sharpness.
  Future<void> _tuneVideo(RTCPeerConnection pc) async {
    try {
      for (final sender in await pc.getSenders()) {
        if (sender.track?.kind != 'video') continue;
        final p = sender.parameters;
        p.degradationPreference = RTCDegradationPreference.MAINTAIN_RESOLUTION;
        p.encodings = [
          RTCRtpEncoding(
            minBitrate:           900000,
            maxBitrate:           2500000,
            maxFramerate:         30,
            scaleResolutionDownBy: 1.0,
          ),
        ];
        await sender.setParameters(p);
      }
    } catch (_) {}
  }

  Future<void> switchCamera() async {
    final t = _videoTrack;
    if (t == null || !videoOn) return;
    try {
      await Helper.switchCamera(t);
      frontCamera = !frontCamera;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _renegotiate() async {
    final pc = _pc, to = peerId, id = callId;
    if (pc == null || to == null || id == null) return;
    _makingOffer = true;
    try {
      final offer = await pc.createOffer();
      if (pc.signalingState != RTCSignalingState.RTCSignalingStateStable) return;
      await pc.setLocalDescription(offer);
      await _relay.sendEncryptedText(to, callSignal('reoffer', id, sdp: offer.sdp));
    } finally {
      _makingOffer = false;
    }
  }

  Future<void> _onReoffer(String sdp) async {
    final pc = _pc, to = peerId, id = callId;
    if (pc == null || to == null || id == null) return;
    final clash = _makingOffer ||
        pc.signalingState != RTCSignalingState.RTCSignalingStateStable;
    // Both sides changed at once: the caller's change wins.
    if (clash && !incoming) return;
    try {
      if (clash) {
        await pc.setLocalDescription(RTCSessionDescription('', 'rollback'));
      }
      await pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      await _relay.sendEncryptedText(to, callSignal('reanswer', id, sdp: answer.sdp));
    } catch (_) {}
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  /// iOS throws a native exception (not catchable here) on a candidate with
  /// no mid or index, so those are never passed on.
  Future<void> _addIce(RTCIceCandidate c) async {
    if (!iceUsable(c)) return;
    try { await _pc?.addCandidate(c); } catch (_) {}
  }

  Future<void> _flushIce() async {
    final list = List<RTCIceCandidate>.of(_pendingIce);
    _pendingIce.clear();
    for (final c in list) {
      await _addIce(c);
    }
  }

  void _armConnectTimer([Duration? after]) {
    _connectTimer?.cancel();
    _connectTimer = Timer(after ?? _connectFor, () async {
      if (phase != CallPhase.connecting) return;
      if (await _tryAgain('no connection')) return;
      unawaited(_finish(CallResult.failed, tell: true));
    });
  }

  // ── Trying again after they picked up ─────────────────────────────────────
  // A call that doesn't connect gets up to two more tries on the same call
  // (fresh network paths, no ringing again), with a spoken "Call failed.
  // Retrying." for the caller.

  int _retries = 0;
  static const _maxRetries = 2;

  /// Starts another try if any are left (the caller drives it). False if not.
  Future<bool> _tryAgain(String why) async {
    if (incoming || !inCall || _pc == null) return false;
    if (_retries >= _maxRetries) return false;
    _retries++;
    _noteFailure('$why, try ${_retries + 1}');
    unawaited(CallVoice.say(CallPrompt.retry));
    _armConnectTimer(const Duration(seconds: 15));
    await _iceRestart();
    return true;
  }

  /// New network paths for the same call: an offer with an ICE restart.
  Future<void> _iceRestart() async {
    final pc = _pc, to = peerId, id = callId;
    if (pc == null || to == null || id == null || incoming) return;
    if (_makingOffer || pc.signalingState != RTCSignalingState.RTCSignalingStateStable) return;
    _makingOffer = true;
    try {
      try { await pc.restartIce(); } catch (_) {}
      final offer = await pc.createOffer({'iceRestart': true});
      if (!identical(pc, _pc)) return;
      await pc.setLocalDescription(offer);
      final sdp = await _quickSdp(offer.sdp);
      await _relay.sendEncryptedText(to, callSignal('reoffer', id, sdp: sdp));
    } catch (_) {
    } finally {
      _makingOffer = false;
    }
  }

  /// What went wrong with calls, without any addresses (You > About > Error log).
  void _noteFailure(String what) => ErrorLog.note('call', Exception('Call trouble: $what'));

  /// The connection details as soon as they're good enough to send: once a
  /// public address is known (or very soon after starting), not after every
  /// last one. The rest follow by [_whenGathered] and as separate notes.
  Future<String?> _quickSdp(String? fallback) async {
    final pc = _pc;
    if (pc == null) return fallback;
    final start = DateTime.now();
    while (DateTime.now().difference(start) < const Duration(milliseconds: 1200)) {
      if (pc.iceGatheringState == RTCIceGatheringState.RTCIceGatheringStateComplete) break;
      if (_publicSeen && DateTime.now().difference(start) >= const Duration(milliseconds: 250)) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return (await pc.getLocalDescription())?.sdp ?? fallback;
  }

  /// The connection details with every address, once gathering finishes (or
  /// after a few seconds). Null if the call went away meanwhile.
  Future<String?> _whenGathered() async {
    final pc = _pc;
    if (pc == null) return null;
    final start = DateTime.now();
    while (DateTime.now().difference(start) < const Duration(seconds: 4)) {
      if (!identical(pc, _pc)) return null;
      if (pc.iceGatheringState == RTCIceGatheringState.RTCIceGatheringStateComplete) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!identical(pc, _pc)) return null;
    return (await pc.getLocalDescription())?.sdp;
  }

  final _knownRemote = <String>{};

  /// A newer copy of the offer: any addresses in it this phone doesn't have yet.
  Future<void> _mergeOffer(String sdp) async {
    final found = candidatesInSdp(sdp);
    if (!_remoteSet) {
      // Not applied yet: use the fuller copy.
      if ((_remoteOfferSdp?.length ?? 0) < sdp.length) _remoteOfferSdp = sdp;
      return;
    }
    for (final c in found) {
      if (!_knownRemote.add(c.candidate ?? '')) continue;
      await _addIce(c);
    }
  }

  void _startBuzz() {
    _buzz?.cancel();
    unawaited(Ringer().incoming());
    if (AppPrefs.instance.b('ringVibrate')) {
      HapticFeedback.heavyImpact();
      _buzz = Timer.periodic(const Duration(milliseconds: 1300), (_) => HapticFeedback.heavyImpact());
    }
  }

  void _stopBuzz() {
    _buzz?.cancel();
    _buzz = null;
    unawaited(Ringer().stop());
  }

  void _openScreen() {
    if (_route != null) return;
    final route = PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (_, __, ___) => const CallScreen(),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    );
    _route = route;
    screenOpen = true;
    notifyListeners();
    void push(int tries) {
      final nav = navigatorKey.currentState;
      if (nav != null) {
        nav.push(route);
      } else if (tries > 0 && _route == route) {
        Timer(const Duration(milliseconds: 300), () => push(tries - 1));
      }
    }
    push(20);
  }

  /// Leave the call screen without ending the call.
  Future<void> minimize() async {
    if (phase == CallPhase.ringing || phase == CallPhase.ended || !inCall) return;
    // Android shows the call above the lock screen. Anything else in PeerX
    // (chats, wallet) stays behind the lock: leaving the call screen asks for
    // the fingerprint, face or PIN first.
    if (!await _unlockedForApp()) return;
    if (!inCall) return;
    _closeScreen();
  }

  Future<bool> _unlockedForApp() async {
    // PeerX's own lock (PIN) first, then the phone's lock screen on Android.
    if (AppLock.instance.locked && !await AppLock.instance.requestUnlock()) return false;
    if (!Platform.isAndroid) return true;
    try {
      final locked = await _native.invokeMethod<bool>('isLocked') ?? false;
      if (!locked) return true;
      return await _native.invokeMethod<bool>('unlock') ?? false;
    } catch (_) {
      return true;
    }
  }

  /// Back to the call screen from the bar at the top.
  void reopen() {
    if (inCall && _route == null) _openScreen();
  }

  void _closeScreen() {
    final r = _route;
    _route = null;
    screenOpen = false;
    notifyListeners();
    if (r == null) return;
    final nav = navigatorKey.currentState;
    if (nav == null || !r.isActive) return;
    if (r.isCurrent) {
      nav.pop();
    } else {
      nav.removeRoute(r);
    }
  }

  Future<void> _logCall(String peer, String id, CallLog l, {bool video = false}) async {
    if (PhoneHistory.on) {
      unawaited(_relay.displayNameOf(peer).then((name) => PhoneHistory.add(name: name, outgoing: l.outgoing, missed: l.result == CallResult.missed, seconds: l.seconds)));
    }
    try {
      final me = IdentityService().deviceId;
      await database.callsDao.add(CallRecordsCompanion.insert(
        id: 'call-$id-${me.substring(0, 6)}',
        peerId: peer,
        outgoing: l.outgoing,
        result: l.result.name,
        seconds: Value(l.seconds),
        video: Value(video),
        at: DateTime.now().millisecondsSinceEpoch,
      ));
      await database.messagesDao.insertMessage(MessagesCompanion(
        conversationId: Value(peer),
        fromId:         Value(l.outgoing ? me : peer),
        ciphertext:     const Value(''),
        plaintext:      Value(callLogMessage(l)),
        sentAt:         Value(DateTime.now().millisecondsSinceEpoch),
        delivered:      const Value(true),
        read:           Value(!(l.result == CallResult.missed && !l.outgoing)),
        messageId:      Value('call-$id-${me.substring(0, 6)}'),
        isQueued:       const Value(false),
      ));
    } catch (_) {}
  }

  bool _finishing = false;

  Future<void> _finish(CallResult result, {required bool tell}) async {
    if (!inCall || _finishing) return;
    if (result == CallResult.failed) ErrorLog.note('call', 'call failed in ${phase.name}');
    _finishing = true;
    final to = peerId, id = callId;
    final out = !incoming;
    final length = seconds;
    final pc = _pc, local = _local;
    final camera = localVideoStream;
    final hadVideo = videoOn || remoteVideo || _wantVideo;
    _pc = null;
    _local = null;
    _videoTrack = null;

    _ringTimer?.cancel();
    _connectTimer?.cancel();
    _tick?.cancel();
    _resend?.cancel();
    _stopBuzz();
    unawaited(NativeRing.endAll());
    final unanswered = !incoming && !_wasConnected && phase == CallPhase.calling;

    // The screen changes straight away; the rest happens behind it.
    final shown = result == CallResult.done && !_wasConnected ? CallResult.cancelled : result;
    _set(() {
      videoOn = false;
      remoteVideo = false;
      phase   = CallPhase.ended;
      endNote = shown == CallResult.done
          ? 'Call ended, ${formatCallLength(length)}'
          : CallLog(out, shown, length).title;
    });

    if (tell && to != null && id != null) {
      // Gave up before they answered: the relay can stop a ring on a phone
      // the app can't reach.
      unawaited(_relay.sendEncryptedText(to, callSignal('end', id), ringEnd: unanswered ? id : null));
    }
    unawaited(() async {
      for (final t in local?.getTracks() ?? <MediaStreamTrack>[]) {
        try { await t.stop(); } catch (_) {}
      }
      try { await local?.dispose(); } catch (_) {}
      for (final t in camera?.getTracks() ?? <MediaStreamTrack>[]) {
        try { await t.stop(); } catch (_) {}
      }
      try { await camera?.dispose(); } catch (_) {}
      try { await pc?.close(); } catch (_) {}
    }());
    if (to != null && id != null) {
      unawaited(_logCall(to, id, CallLog(out, shown, shown == CallResult.done ? length : 0), video: hadVideo));
    }

    // The caller hears why it ended (or that it could not connect), and can
    // leave a voicemail if they didn't pick up.
    if (!incoming && !_wasConnected) {
      final prompt = switch (shown) {
        CallResult.declined => CallPrompt.declined,
        CallResult.noAnswer => CallPrompt.noanswer,
        CallResult.busy => CallPrompt.busy,
        CallResult.failed => CallPrompt.failed,
        _ => null,
      };
      if (prompt != null) unawaited(CallVoice.say(prompt));
      if (shown == CallResult.failed) _noteFailure('could not connect');
    }
    voicemailTo = (!incoming && !_wasConnected && (shown == CallResult.declined || shown == CallResult.noAnswer)) ? to : null;

    // Show "Call ended" for a moment (longer with the voicemail choice), then
    // close the screen.
    final gen = _gen;
    _closeTimer?.cancel();
    _closeTimer = Timer(Duration(milliseconds: voicemailTo != null ? 9000 : 1200), () => _wrapUp(gen));
  }

  /// Someone to leave a voicemail for, on the ended screen (null if none).
  String? voicemailTo;
  Timer? _closeTimer;

  /// Keeps the ended screen while a voicemail is recorded.
  void holdEndedScreen() => _closeTimer?.cancel();

  /// Closes the ended screen now.
  void closeEndedScreen() {
    _closeTimer?.cancel();
    if (phase == CallPhase.ended) _wrapUp(_gen);
  }

  void _wrapUp(int gen) {
    {
      if (gen != _gen) return; // a new call took over the screen
      voicemailTo = null;
      _finishing = false;
      if (phase == CallPhase.ended) {
        _reset();
        _syncDevice();
        notifyListeners();
      }
      _closeScreen();
      // In the background the connection stayed open only for the call.
      Timer(const Duration(seconds: 2), () {
        if (!inCall && !_onScreen) unawaited(_relay.suspend());
      });
    }
  }

  /// Drops the current call (or its "ended" screen) at once, without telling
  /// anyone: a newer call from the same person replaces it.
  void _abandon() {
    _gen++;
    _closeTimer?.cancel();
    voicemailTo = null;
    _ringTimer?.cancel();
    _connectTimer?.cancel();
    _tick?.cancel();
    _resend?.cancel();
    _stopBuzz();
    final pc = _pc, local = _local, camera = localVideoStream;
    _pc = null;
    _local = null;
    _videoTrack = null;
    unawaited(() async {
      for (final t in local?.getTracks() ?? <MediaStreamTrack>[]) {
        try { await t.stop(); } catch (_) {}
      }
      try { await local?.dispose(); } catch (_) {}
      for (final t in camera?.getTracks() ?? <MediaStreamTrack>[]) {
        try { await t.stop(); } catch (_) {}
      }
      try { await camera?.dispose(); } catch (_) {}
      try { await pc?.close(); } catch (_) {}
    }());
    _finishing = false;
    _reset();
  }

  void _reset() {
    phase           = CallPhase.idle;
    peerId          = null;
    callId          = null;
    incoming        = false;
    muted           = false;
    route           = CallRoute.phone;
    headsetPresent  = false;
    _routeTouched   = false;
    _routeFails     = 0;
    _retries        = 0;
    videoOn         = false;
    remoteVideo     = false;
    localVideoStream = null;
    remoteStream    = null;
    _makingOffer    = false;
    seconds         = 0;
    endNote         = '';
    _remoteOfferSdp = null;
    _remoteSet      = false;
    _audioSlot      = null;
    _publicSeen     = false;
    _ready          = null;
    _knownRemote.clear();
    _wasConnected   = false;
    remoteRinging   = false;
    _offerSdp       = null;
    _offerTs        = null;
    _answerSdp      = null;
    _answerAcked    = false;
    _settingRemote  = false;
    _answerSentAt   = null;
    _sdpSent        = false;
    _resend?.cancel();
    _resend         = null;
    _pendingIce.clear();
  }
}

/// When each step of one call happened, to see how fast calls connect.
class CallTiming {
  CallTiming({required this.outgoing}) : _start = DateTime.now();
  final bool outgoing;
  final DateTime _start;
  final _at = <String, DateTime>{};

  void mark(String step) => _at.putIfAbsent(step, DateTime.now);

  String _s(DateTime? from, DateTime? to) =>
      from == null || to == null ? '?' : '${(to.difference(from).inMilliseconds / 1000).toStringAsFixed(1)} s';

  /// e.g. "call sent 0.4 s · ringing 1.6 s · connected 0.8 s after answer".
  String summary() {
    if (outgoing) {
      return [
        'call sent ${_s(_start, _at['sent'])}',
        if (_at['ringing'] != null) 'ringing ${_s(_start, _at['ringing'])}',
        'connected ${_s(_at['answered'], _at['connected'])} after answer',
      ].join(' · ');
    }
    return 'connected ${_s(_at['accepted'], _at['connected'])} after you answered';
  }
}

/// Whether a candidate is safe to hand to WebRTC.
bool iceUsable(RTCIceCandidate c) {
  final text = c.candidate;
  if (text == null || text.isEmpty) return false;
  final mid = c.sdpMid;
  return mid != null && mid.isNotEmpty && c.sdpMLineIndex != null;
}

/// The addresses (ICE candidates) in an SDP, each with the section it is for.
/// The section's mid can come before or after its candidates, so each section
/// is read whole first. Candidates without a mid are skipped (iOS crashes on
/// a null mid).
List<RTCIceCandidate> candidatesInSdp(String sdp) {
  final out = <RTCIceCandidate>[];
  var section = -1;
  String? mid;
  final pending = <String>[];
  void flush() {
    if (section >= 0 && mid != null && mid.isNotEmpty) {
      for (final c in pending) {
        out.add(RTCIceCandidate(c, mid, section));
      }
    }
    pending.clear();
  }

  for (final raw in sdp.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.startsWith('m=')) {
      flush();
      section++;
      mid = null;
    } else if (line.startsWith('a=mid:')) {
      mid = line.substring(6).trim();
    } else if (line.startsWith('a=candidate:') && section >= 0) {
      pending.add(line.substring(2));
    }
  }
  flush();
  return out;
}
