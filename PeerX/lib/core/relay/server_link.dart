import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:uuid/uuid.dart';
import '../diagnostics/error_log.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/status.dart' as status;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'wire.dart';
import '../server/server_registry.dart';

/// One connection to one PeerX server: finding a working entry point,
/// keeping the link alive, reconnecting, and timing how fast it is.
/// What to say on the link, and what to do with what comes back, is decided
/// by RelayService.
class ServerLink {
  ServerLink({
    required this.url,
    required this.deviceId,
    required this.onData,
    required this.onDown,
    required this.isStopped,
    this.guest = false,
    List<String> Function()? alternates,
    String? Function()? pinnedKey,
  })  : _alternates = alternates ?? (() => const []),
        _pinnedKey = pinnedKey ?? (() => null);

  /// Other addresses of this same server (e.g. a faster way in). Every
  /// connect races all of them and keeps whichever proves to be this server
  /// first.
  final List<String> Function() _alternates;

  /// The server identity this phone remembers, if any.
  final String? Function() _pinnedKey;

  final String url;
  final String deviceId;

  /// A guest link is opened only to deliver something to a contact who uses a
  /// server we don't. It listens for nothing and closes when idle.
  bool guest;

  final void Function(ServerLink link, dynamic raw) onData;
  final void Function(ServerLink link) onDown;
  final bool Function() isStopped;

  static const _uuid = Uuid();

  WebSocketChannel? _channel;
  int  _attemptGen = 0;
  final _pending    = <WebSocketChannel>[];
  final _candidates = <_Cand>[];
  final _candOf = <WebSocketChannel, _Cand>{};
  final _wireOf = <WebSocketChannel, WireStart>{};
  final _decided = <WebSocketChannel, WireSession?>{};
  final _deciding = <WebSocketChannel>{};
  final _early = <WebSocketChannel, List<Object>>{};
  WireSession? _session;

  /// The address in use right now (this server's own or another of its).
  String? activeUrl;

  /// How long the last connect took to hear back, per address tried.
  final lastRace = <String, int>{};
  Timer? _raceTimer;
  int    _addrRotation = 0;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;
  Timer? _connectWatchdog;
  bool   _closed = false;

  DateTime lastRx   = DateTime.now();
  /// When the server last really said something (not adjusted for timing).
  DateTime heardAt  = DateTime(2000);
  DateTime lastUsed = DateTime.now();
  bool connected    = false;
  int  reconnectDelay = 1;

  // Set when the server's challenge arrives; used by the first handshake.
  String? challengeNonce;
  String? challengeServerKey;

  /// Recent round-trip time in ms (smoothed), null until measured.
  double? rttMs;

  /// Connection attempts in a row that never reached "connected".
  int fails = 0;

  DateTime _attemptStart = DateTime.now();
  final _pingAt = <String, DateTime>{};

  bool get closed => _closed;
  bool get open   => _channel != null;

  // ── Connect ───────────────────────────────────────────────────────────────

  Future<void> connect() async {
    _closed = false;
    await _tryConnect();
  }

  Future<void> _tryConnect() async {
    if (_closed || isStopped()) return;
    final gen = ++_attemptGen;
    _closeAttempts();
    _attemptStart = DateTime.now();

    // Every address of this server, each with the entry servers behind it.
    final urls = <String>[url, if (!guest) ..._alternates().where((u) => u != url)];
    final perUrl = await Future.wait(urls.map((u) async {
      var addrs = <InternetAddress>[];
      try {
        addrs = await InternetAddress.lookup(Uri.parse(u).host).timeout(const Duration(seconds: 4));
      } catch (_) {}
      final ordered = [
        ...addrs.where((a) => a.type == InternetAddressType.IPv4),
        ...addrs.where((a) => a.type != InternetAddressType.IPv4),
      ].take(4).toList();
      // Start somewhere different each time, so a bad first entry isn't always
      // the one we wait on.
      if (ordered.length > 1) {
        final r = _addrRotation % ordered.length;
        ordered.setAll(0, [...ordered.sublist(r), ...ordered.sublist(0, r)]);
      }
      return [for (final ip in (ordered.isEmpty ? <InternetAddress?>[null] : ordered)) _Cand(u, ip, alias: u != url)];
    }));
    _addrRotation++;
    if (gen != _attemptGen || _closed || isStopped()) return;

    // Interleaved, so each address's first entry goes at once.
    _candidates.clear();
    for (var i = 0; perUrl.any((l) => i < l.length); i++) {
      for (final l in perUrl) {
        if (i < l.length) _candidates.add(l[i]);
      }
    }

    lastRx = DateTime.now();
    lastRace.clear();
    for (var i = 0; i < perUrl.length; i++) {
      _startNextCandidate(gen);
    }

    // If none answers promptly, race the next entries against them.
    _raceTimer = Timer.periodic(const Duration(milliseconds: 2500), (t) {
      if (gen != _attemptGen || _channel != null || _candidates.isEmpty) {
        t.cancel();
        return;
      }
      _startNextCandidate(gen);
    });

    // Overall limit for getting a working, authenticated connection.
    _connectWatchdog?.cancel();
    _connectWatchdog = Timer(const Duration(seconds: 14), () {
      if (gen == _attemptGen && !connected) forceReconnect();
    });
  }

  Future<void> _startNextCandidate(int gen) async {
    if (_candidates.isEmpty || gen != _attemptGen) return;
    final cand = _candidates.removeAt(0);
    try {
      final wire = await WireStart.create();
      if (gen != _attemptGen || _closed) return;
      final base = Uri.parse(cand.url);
      final uri = wire.ask(base);
      final channel = IOWebSocketChannel.connect(
        uri,
        customClient: cand.ip == null || base.scheme != 'wss' ? null : _clientFor(cand.ip!, base.host),
        connectTimeout: const Duration(seconds: 10),
      );
      _pending.add(channel);
      _candOf[channel] = cand;
      _wireOf[channel] = wire;
      final started = DateTime.now();

      channel.stream.listen(
        (d) {
          if (gen != _attemptGen) return;
          if (!_decided.containsKey(channel)) {
            // The first thing the server says decides how this link talks.
            unawaited(_decide(channel, cand, wire, d, gen, started));
            return;
          }
          // More can arrive while the first is being checked: it waits, in order.
          if (_deciding.contains(channel)) {
            (_early[channel] ??= []).add(d);
            return;
          }
          if (!identical(channel, _channel)) return;
          _deliver(channel, d);
        },
        onDone:  () => _attemptEnded(channel, gen),
        onError: (_) => _attemptEnded(channel, gen),
        cancelOnError: false,
      );
      channel.ready.catchError((Object e) {
        _noteFailure(e);
        _attemptEnded(channel, gen);
      });
    } catch (e) {
      _noteFailure(e);
      _attemptFailedToStart(gen);
    }
  }

  /// The server's first message on [channel]: its signed hello for the
  /// encrypted wire, or (an older server, on this server's own address only)
  /// a plain challenge. Anything else, or a hello that isn't genuine, and the
  /// candidate is dropped.
  void _deliver(WebSocketChannel channel, Object d) {
    final session = _decided[channel];
    if (session == null) {
      onData(this, d);
    } else {
      session.receive(d, (text) {
        if (identical(channel, _channel)) onData(this, text);
      }, () => _wireBroke(channel));
    }
  }

  Future<void> _decide(WebSocketChannel channel, _Cand cand, WireStart wire, Object d, int gen, DateTime started) async {
    _decided[channel] = null;
    _deciding.add(channel); // further frames wait for this decision
    try {
      await _decideInner(channel, cand, wire, d, gen, started);
    } finally {
      _deciding.remove(channel);
      final waiting = _early.remove(channel) ?? const [];
      if (identical(channel, _channel)) {
        for (final w in waiting) {
          _deliver(channel, w);
        }
      }
    }
  }

  Future<void> _decideInner(WebSocketChannel channel, _Cand cand, WireStart wire, Object d, int gen, DateTime started) async {
    Map? first;
    try {
      if (d is String) first = jsonDecode(d) as Map?;
    } catch (_) {}
    WireSession? session;
    var ok = false;
    if (first != null && first['type'] == 'wire') {
      session = await wire.finish(first, pinned: _pinnedKey());
      ok = session != null;
      if (!ok) ErrorLog.note('wire', Exception('A server at ${Uri.parse(cand.url).host} did not prove who it is'));
    } else if (first != null && first['type'] == 'challenge' && !cand.alias) {
      ok = true; // an older server: plain, as before (only on its own address)
    }
    if (gen != _attemptGen) return;
    if (!ok || _channel != null || !_pending.contains(channel)) {
      try { channel.sink.close(status.normalClosure); } catch (_) {}
      _pending.remove(channel);
      if (ok) return;
      if (_channel == null && _candidates.isNotEmpty) {
        unawaited(_startNextCandidate(gen));
      } else if (_channel == null && _pending.isEmpty) {
        _onDone();
      }
      return;
    }
    _decided[channel] = session;
    lastRace[cand.url] = DateTime.now().difference(started).inMilliseconds;
    // First to hear back (and check out) wins.
    _session = session;
    activeUrl = cand.url;
    _promote(channel);
    if (session == null) onData(this, d);
  }

  DateTime? _lastFailureNote;

  /// Why the server couldn't be reached, in the error log (at most every ten
  /// minutes), so a phone that can't connect says why.
  void _noteFailure(Object e) {
    final now = DateTime.now();
    if (_lastFailureNote != null && now.difference(_lastFailureNote!) < const Duration(minutes: 10)) return;
    _lastFailureNote = now;
    final text = '$e';
    final reason = switch (e) {
      _ when text.contains('Failed host lookup') || text.contains('nodename nor servname') || text.contains('No address associated') => 'cannot find the server (DNS)',
      HandshakeException() || TlsException() => 'secure connection refused (certificate)',
      TimeoutException() => 'timed out',
      _ when text.contains('Connection refused') => 'connection refused',
      _ when text.contains('Network is unreachable') || text.contains('No route') => 'no network route',
      _ => e.runtimeType.toString(),
    };
    ErrorLog.note('connect', Exception('Cannot reach ${routeName(url)}: $reason'));
  }

  void _wireBroke(WebSocketChannel channel) {
    ErrorLog.note('wire', Exception('The encrypted connection broke'));
    if (identical(channel, _channel)) forceReconnect();
  }

  void _promote(WebSocketChannel winner) {
    _channel = winner;
    _candOf.removeWhere((c, _) => !identical(c, winner));
    _wireOf.clear();
    _decided.removeWhere((c, _) => !identical(c, winner));
    lastRx   = DateTime.now();
    _raceTimer?.cancel();
    _candidates.clear();
    for (final other in List.of(_pending)) {
      if (!identical(other, winner)) {
        try { other.sink.close(status.normalClosure); } catch (_) {}
      }
    }
    _pending.clear();
  }

  void _attemptEnded(WebSocketChannel channel, int gen) {
    if (gen != _attemptGen) return;
    if (identical(channel, _channel)) {
      _onDone(); // the live connection closed
      return;
    }
    if (!_pending.remove(channel)) return;
    if (_channel != null) return;
    if (_candidates.isNotEmpty) {
      _startNextCandidate(gen);
    } else if (_pending.isEmpty) {
      _raceTimer?.cancel();
      _connectWatchdog?.cancel();
      _onDone(); // all failed: back off and retry
    }
  }

  void _attemptFailedToStart(int gen) {
    if (gen != _attemptGen) return;
    if (_candidates.isNotEmpty) {
      _startNextCandidate(gen);
    } else if (_pending.isEmpty && _channel == null) {
      _onDone();
    }
  }

  void _closeAttempts() {
    _raceTimer?.cancel();
    _candidates.clear();
    _wireOf.clear();
    _decided.removeWhere((c, _) => !identical(c, _channel));
    _candOf.removeWhere((c, _) => !identical(c, _channel));
    _early.removeWhere((c, _) => !identical(c, _channel));
    for (final c in List.of(_pending)) {
      try { c.sink.close(status.normalClosure); } catch (_) {}
    }
    _pending.clear();
  }

  // Connects to one specific entry server but does TLS for the real hostname,
  // so the certificate is still fully checked.
  HttpClient _clientFor(InternetAddress ip, String host) {
    return HttpClient()
      ..connectionFactory = (uri, proxyHost, proxyPort) {
        Socket? raw;
        final secure = Socket.connect(ip, uri.port == 0 ? 443 : uri.port,
                timeout: const Duration(seconds: 8))
            .then<Socket>((r) {
          raw = r;
          return SecureSocket.secure(r, host: host);
        }).timeout(const Duration(seconds: 8), onTimeout: () {
          raw?.destroy();
          throw TimeoutException('secure connection timed out');
        });
        return Future.value(ConnectionTask.fromSocket(secure, () => raw?.destroy()));
      };
  }

  // ── State ─────────────────────────────────────────────────────────────────

  /// The server accepted us.
  void markUp() {
    _connectWatchdog?.cancel();
    connected      = true;
    reconnectDelay = 1;
    fails          = 0;
    final ms = DateTime.now().difference(_attemptStart).inMilliseconds.toDouble();
    rttMs ??= ms.clamp(1, 5000).toDouble();
  }

  void forceReconnect() {
    _attemptGen++; // late callbacks from the old attempts are ignored
    _closeAttempts();
    final ch = _channel;
    _channel = null;
    try { ch?.sink.close(status.normalClosure); } catch (_) {}
    _onDone();
  }

  void _onDone() {
    final wasUp = connected;
    connected = false;
    _channel  = null;
    _session  = null;
    activeUrl = null;
    _heartbeatTimer?.cancel();
    _connectWatchdog?.cancel();
    if (!wasUp) fails++;
    onDown(this);
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_closed || isStopped()) return;
    // A guest that can't be reached stops trying; the router picks another.
    if (guest && fails >= 4) {
      _closed = true;
      return;
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: reconnectDelay), () {
      // Short cap: a long wait just looks like "offline" to the person.
      reconnectDelay = min(reconnectDelay * 2, 5);
      _tryConnect();
    });
  }

  /// Back from the background: reconnect right away.
  void restart() {
    reconnectDelay = 1;
    _reconnectTimer?.cancel();
    _closed = false;
    if (connected && _channel != null) {
      ping();
      lastRx = DateTime.now().subtract(const Duration(seconds: 20));
      return;
    }
    _teardown();
    _tryConnect();
  }

  /// Drops the socket and opens a new one at once, even if it looks fine. After
  /// iOS has frozen the app the old socket can look connected but be dead.
  void reconnectNow() {
    reconnectDelay = 1;
    _reconnectTimer?.cancel();
    _closed = false;
    _teardown();
    _tryConnect();
  }

  /// Closes for good (until [connect] or [restart] is called again).
  void close() {
    _closed = true;
    _teardown();
  }

  void _teardown() {
    _attemptGen++;
    _closeAttempts();
    _reconnectTimer?.cancel();
    _heartbeatTimer?.cancel();
    _connectWatchdog?.cancel();
    try { _channel?.sink.close(status.normalClosure); } catch (_) {}
    _channel  = null;
    _session  = null;
    activeUrl = null;
    _decided.clear();
    _candOf.clear();
    connected = false;
  }

  // ── Heartbeat and timing ──────────────────────────────────────────────────

  void startHeartbeat() {
    if (_heartbeatTimer?.isActive == true) return;
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      // Every ping is answered; silence this long means the link is dead even
      // though the OS hasn't noticed (wifi switch, tunnel, sleeping radio).
      if (connected && DateTime.now().difference(lastRx) > const Duration(seconds: 30)) {
        forceReconnect();
        return;
      }
      ping();
    });
  }

  void ping() {
    final id = _uuid.v4();
    _pingAt[id] = DateTime.now();
    if (_pingAt.length > 12) _pingAt.remove(_pingAt.keys.first);
    send({
      'type':      'ping',
      'from':      deviceId,
      'messageId': id,
      'sentAt':    DateTime.now().millisecondsSinceEpoch,
    });
  }

  void onPong(String? messageId) {
    final t = messageId == null ? null : _pingAt.remove(messageId);
    if (t == null) return;
    final ms = DateTime.now().difference(t).inMilliseconds.toDouble();
    rttMs = rttMs == null ? ms : rttMs! * 0.7 + ms * 0.3;
  }

  // ── Send ──────────────────────────────────────────────────────────────────

  void send(Map<String, dynamic> data) {
    lastUsed = DateTime.now();
    final ch = _channel;
    if (ch == null) return;
    final session = _session;
    try {
      if (session == null) {
        ch.sink.add(jsonEncode(data));
      } else {
        session.send(jsonEncode(data), (frame) {
          try {
            if (identical(ch, _channel)) ch.sink.add(frame);
          } catch (_) {}
        }, () => _wireBroke(ch));
      }
    } catch (_) {}
  }

  /// Whether this link's traffic goes through the encrypted wire.
  bool get encrypted => _session != null;
}

/// One way in to try: an address and one entry server behind it.
class _Cand {
  const _Cand(this.url, this.ip, {required this.alias});
  final String url;
  final InternetAddress? ip;
  final bool alias; // another address of this server: needs the encrypted wire
}
