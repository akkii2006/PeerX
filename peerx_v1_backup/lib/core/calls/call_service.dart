import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';
import 'package:drift/drift.dart' show Value;
import 'package:peerx/main.dart' show navigatorKey, AppLifecycleObserver;
import '../../data/db/database.dart';
import '../../features/calls/call_screen.dart';
import '../identity/identity_service.dart';
import '../messages/call_log.dart';
import 'ringer.dart';
import 'native_ring.dart';
import '../notifications/notification_service.dart';
import '../relay/control_messages.dart';
import '../relay/relay_service.dart';

enum CallPhase { idle, calling, ringing, connecting, active, ended }

/// One voice call at a time. The two phones agree on how to connect by
/// swapping small encrypted notes through the relay; after that the audio
/// travels directly between them, encrypted by WebRTC, and never touches the
/// relay.
class CallService extends ChangeNotifier {
  CallService._();
  static final CallService _instance = CallService._();
  factory CallService() => _instance;

  // Public addresses help two phones find each other. There is no relay for
  // audio, so a call fails on networks that block direct connections.
  static const _iceServers = [
    {'urls': 'stun:stun.l.google.com:19302'},
    {'urls': 'stun:stun.cloudflare.com:3478'},
  ];

  static const _ringFor     = Duration(seconds: 45);
  static const _connectFor  = Duration(seconds: 35);
  static const _staleOffer  = Duration(seconds: 60);

  final _uuid = const Uuid();

  CallPhase phase = CallPhase.idle;
  String?   peerId;
  String?   callId;
  bool      incoming = false;
  bool      muted    = false;
  bool      speaker  = false;

  // Video: our camera, and what the other person is sending.
  bool         videoOn        = false;
  bool         remoteVideo    = false;
  bool         frontCamera    = true;
  MediaStream? localVideoStream;
  MediaStream? remoteStream;
  int       seconds  = 0;
  String    endNote  = '';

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
  final _earlyIce   = <String, List<RTCIceCandidate>>{};
  bool   _wasConnected = false;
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
    final ear = live && !speaker && !videoOn && !remoteVideo;
    if (ear != _nearEar) {
      _nearEar = ear;
      _native.invokeMethod('proximity', ear).catchError((_) {});
    }
    _native.invokeMethod('keepAwake', inCall).catchError((_) {});
  }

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

  /// Video calls use the loudspeaker, unless something is plugged in.
  Future<void> _autoSpeaker() async {
    if (speaker || await _headsetConnected()) return;
    speaker = true;
    await Helper.setSpeakerphoneOn(true);
    _syncDevice();
    notifyListeners();
  }

  void _set(void Function() change) {
    change();
    _syncDevice();
    notifyListeners();
  }

  // ── Starting a call ───────────────────────────────────────────────────────

  /// Returns an error to show, or null if the call has started.
  Future<String?> startCall(String to) async {
    if (inCall) return 'You are already in a call';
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

    try {
      await _prepare();
      final offer = await _pc!.createOffer({'offerToReceiveAudio': true});
      await _pc!.setLocalDescription(offer);
      final sdp = await _gatheredSdp(offer.sdp);
      if (phase != CallPhase.calling || callId != id) return null; // cancelled meanwhile
      await _relay.sendEncryptedText(
        to,
        callSignal('offer', id,
            sdp: sdp, ts: DateTime.now().millisecondsSinceEpoch),
        ring: true,
      );
      unawaited(Ringer().ringback());
      _ringTimer = Timer(_ringFor, () => _finish(CallResult.noAnswer, tell: true));
    } catch (_) {
      await _finish(CallResult.failed, tell: true);
    }
    return null;
  }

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

  Future<void> _prepare() async {
    _pc = await createPeerConnection({
      'iceServers':   _iceServers,
      'sdpSemantics': 'unified-plan',
    });
    _local = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl':  true,
      },
      'video': false,
    });
    for (final t in _local!.getAudioTracks()) {
      await _pc!.addTrack(t, _local!);
    }
    _pc!.onIceCandidate = (c) {
      final to = peerId, id = callId;
      if (to == null || id == null || c.candidate == null) return;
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
          if (inCall) _finish(CallResult.failed, tell: true);
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          // Often a blip; give it a moment to come back.
          try { _pc?.restartIce(); } catch (_) {}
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
    if (phase == CallPhase.active) return;
    _ringTimer?.cancel();
    _connectTimer?.cancel();
    _stopBuzz();
    _wasConnected = true;
    _set(() {
      phase   = CallPhase.active;
      seconds = 0;
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _set(() => seconds++));
    Helper.setSpeakerphoneOn(speaker);
    _syncDevice();
  }

  // ── Incoming ──────────────────────────────────────────────────────────────

  Future<void> onSignal(String from, CallSignal c) async {
    switch (c.action) {
      case 'offer':
        await _onOffer(from, c);
      case 'answer':
        if (c.id != callId || from != peerId || incoming || _pc == null) return;
        if (_remoteSet) return;
        _ringTimer?.cancel();
        _stopBuzz();
        _set(() => phase = CallPhase.connecting);
        _armConnectTimer();
        try {
          await _pc!.setRemoteDescription(RTCSessionDescription(c.sdp, 'answer'));
          _remoteSet = true;
          await _flushIce();
        } catch (_) {
          await _finish(CallResult.failed, tell: true);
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
          try { await _pc!.addCandidate(cand); } catch (_) {}
        } else {
          _pendingIce.add(cand);
        }
      case 'reoffer':
        if (c.id != callId || from != peerId || phase != CallPhase.active) return;
        await _onReoffer(c.sdp!);
      case 'reanswer':
        if (c.id != callId || from != peerId || phase != CallPhase.active) return;
        try {
          if (_pc?.signalingState == RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
            await _pc!.setRemoteDescription(RTCSessionDescription(c.sdp, 'answer'));
          }
        } catch (_) {}
      case 'video':
        if (c.id != callId || from != peerId || phase != CallPhase.active) return;
        _set(() => remoteVideo = c.video ?? false);
      case 'end':
        if (c.id != callId || from != peerId || !inCall) return;
        await _finish(
          _wasConnected
              ? CallResult.done
              : (incoming ? CallResult.missed : CallResult.cancelled),
          tell: false,
        );
      case 'decline':
        if (c.id != callId || from != peerId || !inCall) return;
        await _finish(CallResult.declined, tell: false);
      case 'busy':
        if (c.id != callId || from != peerId || !inCall) return;
        await _finish(CallResult.busy, tell: false);
    }
  }

  Future<void> _onOffer(String from, CallSignal c) async {
    if (_handled.contains(c.id)) return;
    _handled.add(c.id);

    final age = DateTime.now().millisecondsSinceEpoch - (c.ts ?? 0);
    if (c.ts == null || age > _staleOffer.inMilliseconds) {
      // Rang while we were away: just leave a note in the chat.
      await _logCall(from, c.id, CallLog(false, CallResult.missed, 0));
      return;
    }
    if (inCall || phase == CallPhase.ended) {
      await _relay.sendEncryptedText(from, callSignal('busy', c.id));
      await _logCall(from, c.id, CallLog(false, CallResult.missed, 0));
      return;
    }

    _reset();
    _remoteOfferSdp = c.sdp;
    _pendingIce.addAll(_earlyIce.remove(c.id) ?? const []);
    unawaited(NativeRing.endAll()); // this screen takes over from the system one
    _set(() {
      phase    = CallPhase.ringing;
      peerId   = from;
      callId   = c.id;
      incoming = true;
    });
    final auto = _autoAccept == c.id, refuse = _autoDecline == c.id;
    _autoAccept = _autoDecline = null;
    if (refuse) {
      await decline();
      return;
    }
    if (!auto) _startBuzz();
    _ringTimer = Timer(_ringFor + const Duration(seconds: 5),
        () => _finish(CallResult.missed, tell: false));

    if (!AppLifecycleObserver.isInForeground) {
      final name = await _relay.displayNameOf(from);
      try {
        await NotificationService().showMessageNotification(
          conversationId: from,
          senderName:     name,
          body:           'Incoming voice call',
        );
      } catch (_) {}
    }
    _openScreen();
    if (auto) await accept();
  }

  /// Answered from the phone's own call screen. The app may have just
  /// started, in which case the offer arrives a moment later.
  void onNativeAccept(String id) {
    if (phase == CallPhase.ringing && callId == id) {
      _openScreen();
      accept();
    } else {
      _autoAccept = id;
    }
  }

  void onNativeDecline(String id) {
    if (phase == CallPhase.ringing && callId == id) {
      decline();
    } else {
      _autoDecline = id;
    }
  }

  Future<void> accept() async {
    if (phase != CallPhase.ringing || _remoteOfferSdp == null) return;
    if (!await _askMic()) {
      await decline();
      return;
    }
    _stopBuzz();
    _ringTimer?.cancel();
    _set(() => phase = CallPhase.connecting);
    _armConnectTimer();
    try {
      await _prepare();
      await _pc!.setRemoteDescription(RTCSessionDescription(_remoteOfferSdp, 'offer'));
      _remoteSet = true;
      final answer = await _pc!.createAnswer();
      await _pc!.setLocalDescription(answer);
      final sdp = await _gatheredSdp(answer.sdp);
      if (phase != CallPhase.connecting || peerId == null) return;
      await _relay.sendEncryptedText(peerId!, callSignal('answer', callId!, sdp: sdp));
      await _flushIce();
    } catch (_) {
      await _finish(CallResult.failed, tell: true);
    }
  }

  Future<void> decline() async {
    if (phase != CallPhase.ringing) return;
    final to = peerId, id = callId;
    if (to != null && id != null) {
      unawaited(_relay.sendEncryptedText(to, callSignal('decline', id)));
    }
    await _finish(CallResult.declined, tell: false);
  }

  /// Hang up, or cancel while it is still ringing.
  Future<void> hangUp() async {
    if (!inCall) return;
    if (phase == CallPhase.ringing && incoming) return decline();
    await _finish(
      _wasConnected ? CallResult.done : CallResult.cancelled,
      tell: true,
    );
  }

  // ── In-call controls ──────────────────────────────────────────────────────

  void toggleMute() {
    muted = !muted;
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

  void toggleSpeaker() {
    speaker = !speaker;
    Helper.setSpeakerphoneOn(speaker);
    _syncDevice();
    notifyListeners();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  Future<void> _flushIce() async {
    final list = List<RTCIceCandidate>.of(_pendingIce);
    _pendingIce.clear();
    for (final c in list) {
      try { await _pc?.addCandidate(c); } catch (_) {}
    }
  }

  void _armConnectTimer() {
    _connectTimer?.cancel();
    _connectTimer = Timer(_connectFor, () {
      if (phase == CallPhase.connecting) _finish(CallResult.failed, tell: true);
    });
  }

  /// The connection details with every address the phone found folded in,
  /// so one message carries everything even if separate notes get lost or
  /// arrive before the call itself. Waits at most a few seconds.
  Future<String?> _gatheredSdp(String? fallback) async {
    final pc = _pc;
    if (pc == null) return fallback;
    final done = Completer<void>();
    pc.onIceGatheringState = (st) {
      if (st == RTCIceGatheringState.RTCIceGatheringStateComplete && !done.isCompleted) {
        done.complete();
      }
    };
    if (pc.iceGatheringState == RTCIceGatheringState.RTCIceGatheringStateComplete) return
        (await pc.getLocalDescription())?.sdp ?? fallback;
    await done.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    return (await pc.getLocalDescription())?.sdp ?? fallback;
  }

  void _startBuzz() {
    _buzz?.cancel();
    unawaited(Ringer().incoming());
    HapticFeedback.heavyImpact();
    _buzz = Timer.periodic(const Duration(milliseconds: 1300), (_) => HapticFeedback.heavyImpact());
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
  void minimize() {
    if (phase == CallPhase.ringing || phase == CallPhase.ended || !inCall) return;
    _closeScreen();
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

  Future<void> _logCall(String peer, String id, CallLog l) async {
    try {
      final me = IdentityService().deviceId;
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
    _finishing = true;
    final to = peerId, id = callId;
    final out = !incoming;
    final length = seconds;
    final pc = _pc, local = _local;
    final camera = localVideoStream;
    _pc = null;
    _local = null;
    _videoTrack = null;

    _ringTimer?.cancel();
    _connectTimer?.cancel();
    _tick?.cancel();
    _stopBuzz();
    unawaited(NativeRing.endAll());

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
      unawaited(_relay.sendEncryptedText(to, callSignal('end', id)));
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
      unawaited(_logCall(to, id, CallLog(out, shown, shown == CallResult.done ? length : 0)));
    }

    // Show "Call ended" for a moment, then close the screen.
    Timer(const Duration(milliseconds: 1200), () {
      _finishing = false;
      if (phase == CallPhase.ended) {
        _reset();
        _syncDevice();
        notifyListeners();
      }
      _closeScreen();
    });
  }

  void _reset() {
    phase           = CallPhase.idle;
    peerId          = null;
    callId          = null;
    incoming        = false;
    muted           = false;
    speaker         = false;
    videoOn         = false;
    remoteVideo     = false;
    localVideoStream = null;
    remoteStream    = null;
    _makingOffer    = false;
    seconds         = 0;
    endNote         = '';
    _remoteOfferSdp = null;
    _remoteSet      = false;
    _wasConnected   = false;
    _pendingIce.clear();
  }
}
