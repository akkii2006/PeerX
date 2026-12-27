import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'store.dart';

/// The connection for a live game: each player's phone to the host's.
///
/// Two paths, used together: a direct link between the phones (fast, set up
/// the way calls are), and, whenever that isn't open, the PeerX server, which
/// passes encrypted game notes along. So a game starts as soon as everyone has
/// the screen open, whatever their network, and a direct link that drops or
/// never comes up only makes it a little slower, never stuck.
class GameLink {
  final GameStore store;
  final GameMatch match;
  GameLink(this.store, this.match);

  static const _ice = [
    {'urls': 'stun:stun.l.google.com:19302'},
    {'urls': 'stun:stun.cloudflare.com:3478'},
  ];

  /// Through the server, at most this often per person (it has a fair-use limit).
  static const _relayEvery = Duration(milliseconds: 100);

  /// Nothing heard from someone for this long: the game waits for them.
  static const _silent = Duration(seconds: 6);

  final _peers = <int, RTCPeerConnection>{};
  final _channels = <int, RTCDataChannel>{};
  final _sessions = <int, String>{};
  final _early = <int, List<RTCIceCandidate>>{};
  final _readyFrom = <int>{};
  final _heard = <int, DateTime>{};
  final _relayAt = <int, DateTime>{};
  final _inbox = StreamController<(int, Map<String, dynamic>)>.broadcast();
  StreamSubscription<dynamic>? _sub;
  Timer? _tick;
  bool _closed = false, _go = false;
  int _knocks = 0;
  final String _session = '${clock.now().microsecondsSinceEpoch}${math.Random().nextInt(9999)}';

  /// Everyone is here and playing. False while someone has gone quiet.
  final ready = ValueNotifier<bool>(false);

  Stream<(int, Map<String, dynamic>)> get inbox => _inbox.stream;
  int get me => store.myPlace(match);
  bool get _host => me == 0;
  List<int> get _others => _host ? [for (var p = 1; p < match.players.length; p++) p] : [0];

  /// Who isn't being heard from (for the "waiting for" line).
  List<int> get missing => [for (final p in _others) if (!_alive(p)) p];

  bool _alive(int p) {
    final at = _heard[p];
    return at != null && clock.now().difference(at) < _silent;
  }

  void open() {
    _sub = store.signals.stream.where((s) => s.match == match.id).listen((s) => _onSignal(match.players.indexOf(s.from), s.data));
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) => _every());
    _every();
  }

  /// Twice a second: keep saying hello, try the direct link, decide if playing.
  void _every() {
    if (_closed) return;
    _knocks++;
    if (_host) {
      // Everyone has said they're ready: the game may begin, and stays begun.
      if (!_go && _readyFrom.length == _others.length) _go = true;
      if (_go) {
        for (final p in _others) {
          // Tell newcomers and stragglers, and now and then everyone.
          if (!_alive(p) || _knocks % 4 == 0) _sendTo(p, {'_': 'go'});
        }
      }
      // Offer a direct link to anyone without one, now and then.
      if (_knocks % 12 == 1) {
        for (final p in _others) {
          if (_channels[p] == null) unawaited(store.signal(match, match.players[p], {'here': 1}));
        }
      }
    } else {
      // Say ready (through whichever path is up) until the host says go.
      if (!_go || !_alive(0) || _knocks % 4 == 0) _sendTo(0, {'_': 'ready'});
      if (_knocks % 12 == 1 && _channels[0] == null) unawaited(store.signal(match, match.players.first, {'hello': _session}));
    }
    final now = _go && _others.every(_alive);
    if (ready.value != now) ready.value = now;
  }

  void _got(int p, Map<String, dynamic> j) {
    if (_closed || p < 0 || p >= match.players.length || p == me) return;
    if (!_host && p != 0) return;
    _heard[p] = clock.now();
    final tag = j['_'];
    if (tag == 'ready') {
      if (_host) {
        _readyFrom.add(p);
        if (_go) _sendTo(p, {'_': 'go'});
      }
      return;
    }
    if (tag == 'go') {
      if (!_host && !_go) {
        _go = true;
        _every();
      }
      return;
    }
    if (!_inbox.isClosed) _inbox.add((p, j));
  }

  // ── The direct link ───────────────────────────────────────────────────────

  Future<RTCPeerConnection> _peer(int p, String session) async {
    final old = _peers.remove(p);
    _channels.remove(p);
    await old?.close().catchError((_) {});
    final pc = await createPeerConnection({'iceServers': _ice, 'sdpSemantics': 'unified-plan'});
    _peers[p] = pc;
    pc.onConnectionState = (state) {
      // "Disconnected" often mends itself; only a failure is final.
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed || state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) _dropDirect(p, pc);
    };
    pc.onIceCandidate = (c) {
      if (c.candidate != null) unawaited(store.signal(match, match.players[p], {'s': session, 'ice': c.candidate, 'mid': c.sdpMid, 'line': c.sdpMLineIndex}));
    };
    return pc;
  }

  /// The direct link is gone; the server carries the game until a new one.
  void _dropDirect(int p, RTCPeerConnection pc) {
    if (_closed || _peers[p] != pc) return;
    _channels.remove(p);
    _peers.remove(p);
    if (_host) _sessions.remove(p);
    unawaited(pc.close().catchError((_) {}));
  }

  void _use(int p, RTCDataChannel channel) {
    channel.onMessage = (m) {
      try {
        _got(p, jsonDecode(m.text) as Map<String, dynamic>);
      } catch (_) {}
    };
    void opened() {
      if (!_closed) _channels[p] = channel;
    }

    channel.onDataChannelState = (state) {
      if (state == RTCDataChannelState.RTCDataChannelOpen) opened();
      if (state == RTCDataChannelState.RTCDataChannelClosed && _channels[p] == channel) _channels.remove(p);
    };
    // A channel handed over by the other side may already be open.
    if (channel.state == RTCDataChannelState.RTCDataChannelOpen) opened();
  }

  Future<void> _onSignal(int p, Map<String, dynamic> d) async {
    if (_closed || p < 0 || p == me) return;
    // A game message that came through the server.
    final rt = d['rt'];
    if (rt is Map) return _got(p, Map<String, dynamic>.from(rt));
    try {
      if (d['hello'] is String && _host) {
        final session = d['hello'] as String;
        if (_sessions[p] == session && _peers[p] != null) return; // already answering this one
        _sessions[p] = session;
        final pc = await _peer(p, session);
        _use(p, await pc.createDataChannel('game', RTCDataChannelInit()
          ..ordered = false
          ..maxRetransmits = 0));
        final offer = await pc.createOffer();
        await pc.setLocalDescription(offer);
        await store.signal(match, match.players[p], {'s': session, 'offer': offer.sdp});
      } else if (d['here'] == 1 && !_host) {
        if (_channels[0] == null && _peers[0] == null) await store.signal(match, match.players.first, {'hello': _session});
      } else if (d['offer'] is String && !_host && d['s'] == _session && p == 0) {
        final pc = await _peer(0, _session);
        pc.onDataChannel = (c) => _use(0, c);
        await pc.setRemoteDescription(RTCSessionDescription(d['offer'] as String, 'offer'));
        for (final c in _early.remove(0) ?? <RTCIceCandidate>[]) {
          await pc.addCandidate(c);
        }
        final answer = await pc.createAnswer();
        await pc.setLocalDescription(answer);
        await store.signal(match, match.players.first, {'s': _session, 'answer': answer.sdp});
      } else if (d['answer'] is String && _host && d['s'] == _sessions[p]) {
        final pc = _peers[p];
        if (pc == null) return;
        await pc.setRemoteDescription(RTCSessionDescription(d['answer'] as String, 'answer'));
        for (final c in _early.remove(p) ?? <RTCIceCandidate>[]) {
          await pc.addCandidate(c);
        }
      } else if (d['ice'] is String && d['s'] == (_host ? _sessions[p] : _session)) {
        final c = RTCIceCandidate(d['ice'] as String, d['mid'] as String?, (d['line'] as num?)?.toInt());
        final pc = _peers[p];
        if (pc != null && await pc.getRemoteDescription() != null) {
          await pc.addCandidate(c);
        } else {
          (_early[p] ??= []).add(c);
        }
      }
    } catch (_) {}
  }

  // ── Sending ───────────────────────────────────────────────────────────────

  void _sendTo(int p, Map<String, dynamic> data) {
    final c = _channels[p];
    if (c != null && c.state == RTCDataChannelState.RTCDataChannelOpen) {
      unawaited(c.send(RTCDataChannelMessage(jsonEncode(data))).catchError((_) {}));
      return;
    }
    // No direct link: through the server, a little less often. Notes that
    // set the game up always go; the next picture or move soon follows anyway.
    final now = clock.now();
    if (data['_'] == null) {
      final last = _relayAt[p];
      if (last != null && now.difference(last) < _relayEvery) return;
      _relayAt[p] = now;
    }
    unawaited(store.liveSignal(match, match.players[p], {'rt': data}));
  }

  /// From the host to everyone, or from a player to the host.
  void send(Map<String, dynamic> data) {
    for (final p in _others) {
      _sendTo(p, data);
    }
  }

  Future<void> close() async {
    _closed = true;
    _tick?.cancel();
    await _sub?.cancel();
    for (final c in _channels.values) {
      try {
        await c.close();
      } catch (_) {}
    }
    for (final pc in _peers.values) {
      try {
        await pc.close();
      } catch (_) {}
    }
    await _inbox.close();
    ready.dispose();
  }
}
