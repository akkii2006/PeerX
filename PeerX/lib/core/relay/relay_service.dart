import '../watch/watch.dart';
import 'package:cryptography/cryptography.dart' show SecretKey;
import '../diagnostics/error_log.dart';
import 'dart:async';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show WidgetsBinding, AppLifecycleState;
import 'dart:convert';
import 'dart:io' show Directory, File, Platform;
import 'dart:typed_data';
import 'dart:math';
import 'package:uuid/uuid.dart';
import 'package:drift/drift.dart' show Value;
import '../identity/identity_service.dart';
import '../crypto/crypto_service.dart';
import '../notifications/push_service.dart';
import '../notifications/notification_service.dart';
import '../settings/settings_service.dart';
import '../badge/badge_service.dart';
import '../../data/db/database.dart';
import 'message_queue.dart';
import 'server_link.dart';
import '../server/server_keys.dart';
import '../server/server_migration.dart';
import '../server/server_registry.dart';
import '../server/server_sharing.dart';
import '../messages/scheduled_messages.dart';
import '../wallet/pay_protocol.dart';
import '../wallet/wallet_service.dart';
import 'control_messages.dart';
import '../attachments/attachment.dart';
import '../attachments/transfer.dart';
import '../messages/group_protocol.dart';
import '../messages/reply.dart';
import '../cloud/cloud_invite.dart';
import '../notifications/push_preview.dart';
import '../notifications/notified_inbox.dart';
import '../split/split_store.dart';
import '../messages/disappearing.dart';
import '../../peerz/pz_store.dart';
import '../../games/app.dart';
import '../../games/quizbook.dart' show quizNotePrefix;
import '../update/app_update.dart';
import '../../games/store.dart' show gameNotePrefix, gameAlertPrefix;
import '../polls/poll.dart' show pollNotePrefix;
import '../polls/polls.dart';
import '../location/live_location.dart' show LiveLocation, locationNotePrefix;
import '../calls/fake_calls.dart' show FakeCalls, fakeCallPrefix;
import '../pay/pay_protocol.dart';
import '../pay/pay_alerts.dart';
import '../messages/erase.dart';
import '../messages/marks.dart';
import '../messages/group_events.dart';
import '../profile/avatar_store.dart';
import '../calls/call_service.dart';
import '../calls/native_ring.dart';
import '../calls/call_availability.dart';
import '../settings/app_prefs.dart';
import '../profile/profile_sharing.dart';
import 'package:peerx/main.dart' show AppLifecycleObserver;
import '../news/peerx_news.dart';

// ── Event Types ───────────────────────────────────────────────────────────────

class RelayMessage {
  final String from;
  final String messageId;
  final String ciphertext;
  final int    sentAt;
  final bool   queued;

  /// The chat it belongs to: the sender for one-to-one, the group otherwise.
  final String conversationId;

  RelayMessage({
    required this.from,
    required this.messageId,
    required this.ciphertext,
    required this.sentAt,
    required this.queued,
    String? conversationId,
  }) : conversationId = conversationId ?? from;
}

class PresenceEvent {
  final String  peerId;
  final bool    online;
  final String? publicKey;

  PresenceEvent({
    required this.peerId,
    required this.online,
    this.publicKey,
  });
}

class TypingEvent {
  final String peerId;
  TypingEvent(this.peerId);
}

class KeyChangedEvent {
  final String peerId;
  KeyChangedEvent(this.peerId);
}

class ReRequestEvent {
  final String peerId;
  ReRequestEvent(this.peerId);
}

class KeySyncEvent {
  final String peerId;
  final String publicKey;
  KeySyncEvent({required this.peerId, required this.publicKey});
}

class AddRequestEvent {
  final String  fromDeviceId;
  final String  requestId;
  final String? displayName;
  AddRequestEvent({
    required this.fromDeviceId,
    required this.requestId,
    this.displayName,
  });
}

class AddResponseEvent {
  final String  fromDeviceId;
  final String  requestId;
  final bool    accepted;
  final String? displayName;
  AddResponseEvent({
    required this.fromDeviceId,
    required this.requestId,
    required this.accepted,
    this.displayName,
  });
}

// ── Relay Service ─────────────────────────────────────────────────────────────

class RelayService {
  static final RelayService _instance = RelayService._internal();
  factory RelayService() => _instance;
  RelayService._internal();

  static String get defaultRelayUrl => ServerRegistry.instance.defaultUrl;
  static const _ackTimeout  = Duration(seconds: 5);

  final _identity = IdentityService();
  final _crypto   = CryptoService();
  final _msgQueue = MessageQueue();
  final _uuid     = const Uuid();

  // One link per server in use: the ones switched on, plus short-lived guest
  // links opened to deliver to a contact on a server we don't use.
  final _links = <String, ServerLink>{};
  Timer? _guestSweep;
  Timer? _queueRetry;

  // Which servers each contact is online on; online if any.
  final _onlineVia      = <String, Set<String>>{};
  final _lastReRequest  = <String, int>{};
  final _lastTypingSent = <String, int>{};

  bool _intentionalStop = false;
  bool get _connected => _links.values.any((l) => l.connected);

  final _keyCache      = <String, String>{};
  final _keyCompleters = <String, Completer<String>>{};

  // Tracks pending ack timers, messageId → timer
  // If no ack arrives within _ackTimeout, message is re-queued
  final _ackTimers = <String, Timer>{};

  // ── Streams ───────────────────────────────────────────────────────────────

  final _messageController     = StreamController<RelayMessage>.broadcast();
  final _presenceController    = StreamController<PresenceEvent>.broadcast();
  final _keySyncController     = StreamController<KeySyncEvent>.broadcast();
  final _addRequestController  = StreamController<AddRequestEvent>.broadcast();
  final _addResponseController = StreamController<AddResponseEvent>.broadcast();
  final _connectedController   = StreamController<bool>.broadcast();
  final _reRequestController   = StreamController<ReRequestEvent>.broadcast();
  final _typingController      = StreamController<TypingEvent>.broadcast();
  final _keyChangedController  = StreamController<KeyChangedEvent>.broadcast();

  Stream<RelayMessage>     get onMessage     => _messageController.stream;
  Stream<PresenceEvent>    get onPresence    => _presenceController.stream;
  Stream<KeySyncEvent>     get onKeySync     => _keySyncController.stream;
  Stream<AddRequestEvent>  get onAddRequest  => _addRequestController.stream;
  Stream<AddResponseEvent> get onAddResponse => _addResponseController.stream;
  Stream<bool>             get onConnected   => _connectedController.stream;
  Stream<TypingEvent>      get onTyping      => _typingController.stream;
  /// A contact's key came back different from the one we trust.
  Stream<KeyChangedEvent>  get onKeyChanged  => _keyChangedController.stream;
  /// Fired when someone had removed us and we sent them a fresh request.
  Stream<ReRequestEvent>   get onReRequest   => _reRequestController.stream;
  bool                     get isConnected   => _connected;

  // ── Connect ───────────────────────────────────────────────────────────────

  Future<void> connect() async {
    _intentionalStop = false;
    await _notifiedFirst();
    _ensureWatchers();
    _syncLinks();
  }

  /// Messages a notification already brought go into the chat first, so they
  /// are there the moment the app opens. Never holds up connecting for long.
  Future<void> _notifiedFirst() async {
    try {
      await takeNotified().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<void>? _taking;

  /// Puts messages already brought by notifications into their chats. Each
  /// goes through the normal path, so blocked people, copies and keys are
  /// handled exactly as if the relay had delivered it.
  Future<void> takeNotified() => _taking ??= () async {
        try {
          if (!_identity.isReady) return;
          for (final m in await NotifiedInbox.take()) {
            if (m.from == _identity.deviceId) continue;
            try {
              await _processIncoming({
                'type': 'message',
                'from': m.from,
                'to': _identity.deviceId,
                'messageId': m.messageId,
                'sentAt': m.sentAt,
                'payload': m.payload,
                'queued': true,
              }, null);
            } catch (_) {}
          }
        } finally {
          _taking = null;
        }
      }();

  /// The things that keep links tidy: reacting to list changes, closing idle
  /// guests, and retrying messages that are waiting for a server.
  void _ensureWatchers() {
    ServerRegistry.instance.removeListener(_registryChanged);
    ServerRegistry.instance.addListener(_registryChanged);
    _guestSweep ??= Timer.periodic(const Duration(seconds: 20), (_) => _sweepGuests());
    _queueRetry ??= Timer.periodic(const Duration(seconds: 4), (_) {
      if (_msgQueue.length > 0) _flushQueue();
    });
  }

  void _registryChanged() {
    if (_intentionalStop) return;
    _syncLinks();
  }

  ServerLink _newLink(String url, {required bool guest}) => ServerLink(
        url:        url,
        deviceId:   _identity.deviceId,
        guest:      guest,
        onData:     _onData,
        onDown:     _onLinkDown,
        isStopped:  () => _intentionalStop,
        alternates: () => ServerRegistry.instance.aliasesOf(url),
        pinnedKey:  () => ServerKeys.instance.pinned(url),
      );

  /// Opens a link for every server switched on and closes the rest.
  void _syncLinks() {
    final want = ServerRegistry.instance.enabledUrls.toSet();
    for (final l in List.of(_links.values)) {
      if (!l.guest && !want.contains(l.url)) {
        l.close();
        _links.remove(l.url);
        _dropOnline(l);
      }
    }
    for (final u in want) {
      final existing = _links[u];
      if (existing == null || existing.closed) {
        final l = _newLink(u, guest: false);
        _links[u] = l;
        unawaited(l.connect());
      } else if (existing.guest) {
        // Already open as a guest: now it is one of ours, so subscribe.
        existing.guest = false;
        if (existing.connected) unawaited(_sendHandshake(existing));
      }
    }
  }

  /// A link to the server [url], opened on demand for delivering to a contact.
  ServerLink _linkFor(String url) {
    var l = _links[url];
    if (l == null || l.closed) {
      l = _newLink(url, guest: !ServerRegistry.instance.enabledUrls.contains(url));
      _links[url] = l;
      unawaited(l.connect());
    }
    return l;
  }

  void _sweepGuests() {
    final now = DateTime.now();
    for (final l in List.of(_links.values)) {
      if (!l.guest) continue;
      final idle = now.difference(l.lastUsed) > const Duration(seconds: 90);
      if (l.closed || (idle && _msgQueue.all.every((m) => _candidateUrls(m.to).first != l.url))) {
        l.close();
        _links.remove(l.url);
      }
    }
  }

  // ── Moving to a new phone ─────────────────────────────────────────────────
  // The relay sends messages for an ID to whoever connected last. While a move
  // is in progress, this phone keeps sending short notes to its own ID and
  // checks they come back. If the relay says "delivered" but nothing arrives,
  // another phone has taken over the ID, and this one can reset itself.

  // Requests to the server that expect an answer (scheduling and cancelling).
  final _ctlWaiters = <String, Completer<Map<String, dynamic>>>{};

  final _probeWait   = <String, Completer<void>>{};
  final _probeAck    = <String, bool>{};
  final _probeMisses = <String, int>{};
  Timer? _moveTimer;
  DateTime? _moveUntil;
  bool _probing = false;
  void Function()? _onMovedAway;

  bool get moveWatchOn => _moveUntil != null && DateTime.now().isBefore(_moveUntil!);

  void armMoveWatch(Duration howLong, void Function() onMovedAway) {
    _moveUntil = DateTime.now().add(howLong);
    _onMovedAway = onMovedAway;
    _probeMisses.clear();
    _moveTimer ??= Timer.periodic(const Duration(seconds: 3), (_) => unawaited(_moveTick()));
  }

  void disarmMoveWatch() {
    _moveTimer?.cancel();
    _moveTimer = null;
    _moveUntil = null;
    _onMovedAway = null;
  }

  Future<void> _moveTick() async {
    if (_probing) return;
    if (!moveWatchOn) {
      disarmMoveWatch();
      return;
    }
    _probing = true;
    try {
      for (final l in _links.values.where((l) => l.connected && !l.guest).toList()) {
        final id = _uuid.v4();
        final waiter = Completer<void>();
        _probeWait[id] = waiter;
        l.send({
          'type':      'message',
          'from':      _identity.deviceId,
          'to':        _identity.deviceId,
          'messageId': id,
          'sentAt':    DateTime.now().millisecondsSinceEpoch,
          'silent':    true,
          'payload':   'x',
        });
        await Future.any([waiter.future, Future<void>.delayed(const Duration(milliseconds: 2500))]);
        final cameBack = waiter.isCompleted;
        final ack = _probeAck.remove(id);
        _probeWait.remove(id);
        if (cameBack) {
          _probeMisses[l.url] = 0;
        } else if (ack == true) {
          // The relay handed it to a socket, but not to us: someone else holds this ID.
          final n = (_probeMisses[l.url] ?? 0) + 1;
          _probeMisses[l.url] = n;
          if (n >= 3) {
            final cb = _onMovedAway;
            disarmMoveWatch();
            cb?.call();
            return;
          }
        }
      }
    } finally {
      _probing = false;
    }
  }

  /// A note addressed to ourselves: either our own probe coming back, or a
  /// probe from the old phone after a move. Never shown, always confirmed.
  void _handleSelfMessage(Map<String, dynamic> data, ServerLink link) {
    final id = data['messageId'] as String?;
    if (id == null) return;
    final w = _probeWait[id];
    if (w != null && !w.isCompleted) w.complete();
    _sendReceipt(id, link);
  }

  // ── Choosing a server for a contact ───────────────────────────────────────

  /// Servers to try for [peerId], best first. Servers we both use come first;
  /// then the ones only they use (we visit as a guest).
  List<String> _candidateUrls(String peerId) {
    final reg    = ServerRegistry.instance;
    final mine   = reg.enabledUrls;
    final theirs = ContactServers.instance.of(peerId);
    List<String> order;
    if (theirs.isEmpty) {
      // Nothing known: they may be on an older version, which only has the
      // default server. Try what we have, then the default.
      order = [
        ..._rank(mine),
        // The built-in default and the current one (they differ after a move).
        for (final d in {kDefaultServerUrl, reg.defaultUrl}) if (!mine.contains(d)) d,
      ];
    } else {
      final shared = theirs.where(mine.contains).toList();
      final others = theirs.where((u) => !mine.contains(u)).toList();
      order = [..._rank(shared), ..._rank(others)];
    }
    return order.isEmpty ? [reg.defaultUrl] : order;
  }

  List<String> _rank(List<String> urls) {
    final reg = ServerRegistry.instance;
    final list = [...urls];
    if (!reg.smart) {
      list.sort((a, b) => reg.priorityOf(a).compareTo(reg.priorityOf(b)));
      return list;
    }
    double score(String u) {
      final l = _links[u];
      final rtt = l?.rttMs ?? 800;
      var sc = rtt + (l?.fails ?? 0) * 1200 + (l?.connected == true ? 0 : 600);
      sc -= min(ContactServers.instance.popularity(u), 10) * 25; // many contacts here
      sc += reg.priorityOf(u) * 40;                              // your order breaks ties
      return sc;
    }
    list.sort((a, b) => score(a).compareTo(score(b)));
    return list;
  }

  /// The main server's link, if it is up and [peerId] can be reached there.
  ServerLink? _mainLink(String peerId) {
    final main = ServerRegistry.instance.defaultUrl;
    final l = _links[main];
    return l != null && l.connected && _candidateUrls(peerId).contains(main) ? l : null;
  }

  /// The best link for sending to [peerId]: a connected one if any candidate is
  /// up, otherwise the first candidate (opened now) so the message can wait.
  ServerLink? _routeFor(String? peerId, {bool open = true}) {
    if (peerId == null) return null;
    final urls = _candidateUrls(peerId);
    for (final u in urls) {
      final l = _links[u];
      if (l != null && l.connected) return l;
    }
    if (!open) return null;
    return _linkFor(urls.first);
  }

  /// Our own speed reading for [url], for the Servers page.
  int? latencyOf(String url) => _links[url]?.rttMs?.round();

  /// For You > Server: which address a server's link is using, whether it is
  /// on the encrypted wire, and how long each address took to answer last time.
  ({String? active, bool encrypted, Map<String, int> race}) linkInfo(String url) {
    final l = _links[url];
    return (active: l?.activeUrl, encrypted: l?.encrypted ?? false, race: Map.of(l?.lastRace ?? const {}));
  }
  bool isLinkUp(String url)  => _links[url]?.connected ?? false;

  // A link dropped: forget who was online through it.
  void _onLinkDown(ServerLink link) {
    var again = false;
    for (final e in _ackLink.entries.where((e) => e.value == link.url).toList()) {
      _ackTimers.remove(e.key)?.cancel();
      _ackLink.remove(e.key);
      // Never answered: it goes again, through whichever server is up.
      final m = _sentOn.remove(e.key);
      if (m != null) {
        _msgQueue.enqueue(PendingMessage(messageId: e.key, to: m.to, envelope: m.envelope, retries: 0));
        again = true;
      }
    }
    _dropOnline(link);
    _connectedController.add(_connected);
    if (again) _flushQueue();
    if (_held.values.any((m) => m.url == link.url)) {
      // Give it a moment: a short drop is not a dead server.
      Timer(const Duration(seconds: 25), () => _resendHeld(link.url));
    }
  }

  final _ackLink = <String, String>{}; // messageId -> server it was sent on

  // Chat messages on their way, and ones a server is holding for someone who
  // is away. If that server dies, they go again through another one; the other
  // phone throws away whatever it gets twice.
  final _sentOn = <String, ({String to, String url, Map<String, dynamic> envelope, DateTime at})>{};
  final _held = <String, ({String to, String url, Map<String, dynamic> envelope, DateTime at})>{};

  /// Only real messages: notes between phones aren't all safe to repeat.
  bool _repeatable(Map<String, dynamic> e) => e['quiet'] != true && e['silent'] != true && e['ring'] != true && e['ringEnd'] == null && e['type'] == 'message';

  void _resendHeld(String url) {
    final down = _links[url];
    if (down != null && down.connected) return; // it came back
    if (!_links.values.any((l) => l.url != url && l.connected)) return; // nowhere else to go
    var again = false;
    for (final e in _held.entries.where((e) => e.value.url == url).toList()) {
      _held.remove(e.key);
      if (DateTime.now().difference(e.value.at) > const Duration(hours: 24)) continue;
      _msgQueue.enqueue(PendingMessage(messageId: e.key, to: e.value.to, envelope: e.value.envelope, retries: 0));
      again = true;
    }
    if (again) _flushQueue();
  }

  void _dropOnline(ServerLink link) {
    for (final id in _onlineVia.keys.toList()) {
      final set = _onlineVia[id]!;
      if (set.remove(link.url) && set.isEmpty) {
        _onlineVia.remove(id);
        _presenceController.add(PresenceEvent(peerId: id, online: false));
      }
    }
  }

  /// First answer from a server: it has accepted us.
  void _onLinkUp(ServerLink link) {
    link.markUp();
    _connectedController.add(true);
    if (!link.guest) {
      syncPrivacy();
      if (!_heldInBackground) _startLastSeenTimer();
      // Small notes to every contact: they wait until the messages that were
      // waiting for me are in, and go one kind at a time, so opening the app
      // stays smooth.
      Timer(const Duration(seconds: 3), () async {
        if (!link.connected) return;
        try {
          await ServerSharing.instance.sendToAll();
          await CallAvailability.instance.sendToAll();
          await WalletService.instance.sendInfoToAll();
        } catch (_) {}
      });
      Timer(const Duration(seconds: 6), () => unawaited(ProfileSharing.instance.sendToAll()));
    }
    _flushQueue();
  }

  // ── Disconnect ────────────────────────────────────────────────────────────

  void disconnect() {
    _intentionalStop = true;
    _cleanup();
    _markAllOffline();
  }

  Timer? _graceTimer;
  static const _native = MethodChannel('peerx/call');

  /// App moved to the background: keep the connection a short while, so a
  /// quick switch back is instant, then close cleanly. On iPhone this uses a
  /// background stay iOS grants, and closes well before it runs out: a
  /// connection left open while the app is frozen would look alive to the
  /// relay and swallow messages instead of letting them come by push.
  Future<void> leaveSoon() async {
    _graceTimer?.cancel();
    var secs = 25;
    if (Platform.isIOS) {
      try {
        secs = (await _native.invokeMethod<int>('graceStart')) ?? 0;
      } catch (_) {
        secs = 0;
      }
      secs = min(secs - 8, 22);
    }
    if (AppLifecycleObserver.isInForeground) return _endGrace(); // back already
    if (secs < 3) return leaveNow();
    _graceTimer = Timer(Duration(seconds: secs), () => unawaited(leaveNow()));
  }

  /// Close now (the background stay ran out, or there was none).
  Future<void> leaveNow() async {
    _graceTimer?.cancel();
    _graceTimer = null;
    if (!AppLifecycleObserver.isInForeground) await suspend();
    _endGrace();
  }

  /// Back in the app before the stay ran out: the connection is still there.
  void stayed() {
    _graceTimer?.cancel();
    _graceTimer = null;
    _endGrace();
    if (_heldInBackground) {
      // Back from sharing location in the background: seen as usual again.
      _heldInBackground = false;
      syncPrivacy();
      if (_connected) _startLastSeenTimer();
    }
  }

  /// Live location stopped while held in the background: close as usual.
  Future<void> locationStopped() async {
    if (!_heldInBackground || AppLifecycleObserver.isInForeground) return;
    _heldInBackground = false;
    await suspend();
  }

  /// Before a live location note in the background: if the connection
  /// dropped (Wi-Fi to mobile data, say), open it again first.
  Future<bool> readyForLocation() async {
    if (_connected) return true;
    if (!holdForLocation()) return false;
    _heldInBackground = !AppLifecycleObserver.isInForeground;
    return ensureLive(timeout: const Duration(seconds: 10));
  }

  void _endGrace() {
    if (!Platform.isIOS) return;
    unawaited(_native.invokeMethod('graceEnd').catchError((_) {}));
  }

  /// Android, sharing live location with PeerX in the background: the
  /// connection stays open (the location notification keeps the app running,
  /// so it isn't frozen), and the relay is told to show me as away.
  @visibleForTesting
  static bool Function() holdForLocation = () => Platform.isAndroid && LiveLocation.instance.sharingNow;
  bool _heldInBackground = false;
  bool get heldInBackground => _heldInBackground;

  /// App moved to the background: close cleanly so the relay marks us offline
  /// immediately and starts pushing to the phone instead of a frozen socket.
  Future<void> suspend() async {
    // A call in progress keeps the link so hanging up still reaches them.
    if (CallService().inCall || CallService().expectingCall) return;
    if (holdForLocation()) {
      _heldInBackground = true;
      _lastSeenTimer?.cancel();
      syncPrivacy();
      return;
    }
    _intentionalStop = true;
    _lastSeenTimer?.cancel();
    // One last "last seen" note, queued silently for contacts who are offline.
    try {
      await _sendLastSeen(everyone: true).timeout(const Duration(milliseconds: 1500));
    } catch (_) {}
    if (!_intentionalStop) return; // the app came back meanwhile
    _cleanup();
    _connectedController.add(false);
    _markAllOffline();
  }

  /// For a call: make sure there is a live connection, opening a fresh one if
  /// the app may have been frozen in the background. Waits up to [timeout].
  Future<bool> ensureLive({bool fresh = false, Duration timeout = const Duration(seconds: 8)}) async {
    final stopped = _intentionalStop || _links.isEmpty;
    _intentionalStop = false;
    _ensureWatchers();
    _syncLinks();
    if (fresh && !stopped) {
      // A link that answers a ping straight away is alive: keep it (a fresh
      // one costs a second or more). One that doesn't may be frozen: replace it.
      final asked = DateTime.now();
      final check = [for (final l in _links.values) if (!l.guest) l];
      for (final l in check) {
        if (l.connected) l.ping();
      }
      await Future.wait(check.map((l) async {
        if (l.connected) {
          final until = DateTime.now().add(const Duration(milliseconds: 800));
          while (DateTime.now().isBefore(until) && !l.heardAt.isAfter(asked)) {
            await Future<void>.delayed(const Duration(milliseconds: 40));
          }
          if (l.heardAt.isAfter(asked)) return;
        }
        l.reconnectNow();
      }));
    }
    final until = DateTime.now().add(timeout);
    while (!_connected && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return _connected;
  }

  /// App is back: reconnect right away, skipping any backoff.
  void resume() {
    _intentionalStop = false;
    _startLastSeenTimer();
    unawaited(_notifiedFirst());
    _ensureWatchers();
    if (_links.isEmpty) {
      _syncLinks(); // closed while in the background: open them again
      return;
    }
    _syncLinks();
    for (final l in List.of(_links.values)) {
      l.restart();
    }
  }

  /// Re-send the handshake so the relay picks up contact-list or push-token
  /// changes without waiting for the next reconnect.
  Future<void> refreshSubscriptions() async {
    for (final l in _links.values) {
      if (l.connected && !l.guest) await _sendHandshake(l);
    }
  }

  void _markAllOffline() {
    final ids = _onlineVia.keys.toList();
    _onlineVia.clear();
    for (final id in ids) {
      _presenceController.add(PresenceEvent(peerId: id, online: false));
    }
  }

  Timer? _lastSeenTimer;

  void _startLastSeenTimer() {
    _lastSeenTimer?.cancel();
    _lastSeenTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_connected && !_intentionalStop && !_heldInBackground) unawaited(_sendLastSeen(everyone: false));
    });
  }

  /// Tells contacts when we were last around, as a normal encrypted message
  /// the relay can't read. [everyone] false: only contacts who are online
  /// right now. True: all contacts, and the relay holds it silently for
  /// those who are offline. Nothing is sent when Last seen is turned off.
  Future<void> _sendLastSeen({required bool everyone}) async {
    if (!_connected || !SettingsService().showLastSeen) return;
    final now  = DateTime.now().millisecondsSinceEpoch;
    final text = lastSeenSignal(now);
    final contacts = await database.contactsDao.getHandshakeContacts();
    for (final c in contacts) {
      if (c.status == 'removed' || c.status == 'blocked') continue;
      if (!everyone && !isOnline(c.deviceId)) continue;
      if (c.publicKey == c.deviceId) continue;
      try {
        final shared = await _crypto.deriveSharedSecret(_identity.keyPair, c.publicKey);
        _send({
          'type':      'message',
          'from':      _identity.deviceId,
          'to':        c.deviceId,
          'messageId': _uuid.v4(),
          'sentAt':    now,
          'silent':    true,
          'payload':   await _crypto.encrypt(text, shared),
        });
      } catch (_) {}
    }
  }

  /// Tells the relay whether to announce us. Sent on connect and on toggle.
  void syncPrivacy() {
    for (final l in _links.values) {
      if (!l.connected || l.guest) continue;
      l.send({
        'type':      'privacy',
        'from':      _identity.deviceId,
        'payload':   SettingsService().showLastSeen && !_heldInBackground ? 'show' : 'hide',
        'messageId': _uuid.v4(),
        'sentAt':    DateTime.now().millisecondsSinceEpoch,
      });
    }
  }

  bool isOnline(String peerId) => _onlineVia[peerId]?.isNotEmpty ?? false;

  /// The person chose to trust the new key for [peerId].
  Future<void> acceptNewKey(String peerId) async {
    final newKey = SettingsService().pendingKey(peerId);
    if (newKey == null) return;
    await database.contactsDao.updatePublicKey(peerId, newKey);
    _keyCache[peerId] = newKey;
    await SettingsService().setPendingKey(peerId, null);
    await SettingsService().setVerified(peerId, null); // must be checked again
    _keySyncController.add(KeySyncEvent(peerId: peerId, publicKey: newKey));
  }

  /// A real public key we've already seen for [peerId], if any.
  String? cachedKey(String peerId) {
    final k = _keyCache[peerId];
    return (k == null || k == peerId) ? null : k;
  }

  void _cleanup() {
    _lastSeenTimer?.cancel();
    _guestSweep?.cancel();
    _guestSweep = null;
    _queueRetry?.cancel();
    _queueRetry = null;
    ServerRegistry.instance.removeListener(_registryChanged);
    // Cancel all pending ack timers
    for (final t in _ackTimers.values) t.cancel();
    _ackTimers.clear();
    _ackLink.clear();
    for (final l in _links.values) {
      l.close();
    }
    _links.clear();
  }

  // ── Handshake ─────────────────────────────────────────────────────────────

  Future<void> _sendHandshake(ServerLink link) async {
    // A guest link only delivers; it asks for no presence and no push.
    List<String> contactIds = const [];
    if (!link.guest) {
      final contacts = await database.contactsDao.getHandshakeContacts();
      // With "hide my contacts" on, the server is told nobody, so it never
      // learns who you would like to see online. Messages still arrive.
      contactIds = SettingsService().hideContactList
          ? <String>[]
          : contacts.map((c) => c.deviceId).toList();
    }
    final fcmToken = link.guest ? null : PushService().fcmToken;

    // Only the first handshake on a connection answers the server's challenge.
    String? proof;
    final nonce     = link.challengeNonce;
    final serverKey = link.challengeServerKey;
    if (nonce != null && serverKey != null) {
      link.challengeNonce     = null;
      link.challengeServerKey = null;
      proof = await _crypto.signChallenge(
        ourKeyPair:   _identity.keyPair,
        serverKeyB64: serverKey,
        nonce:        nonce,
        deviceId:     _identity.deviceId,
      );
    }

    link.send({
      'type':      'handshake',
      'from':      _identity.deviceId,
      'messageId': _uuid.v4(),
      'sentAt':    DateTime.now().millisecondsSinceEpoch,
      'publicKey': _identity.publicKey,
      'payload':   jsonEncode(contactIds),
      'platform':  Platform.isIOS ? 'ios' : 'android',
      if (proof != null)    'proof':     proof,
      if (fcmToken != null) 'pushToken': fcmToken,
      // 'off' tells the relay not to ring this phone at all.
      if (!link.guest) 'voipToken': !AppPrefs.instance.b('allowCalls') ? 'off' : (NativeRing.voipToken ?? 'on'),
    });

    link.startHeartbeat();
  }


  // ── Send ──────────────────────────────────────────────────────────────────

  /// Sends on the best server for the envelope's recipient, or on [via].
  void _send(Map<String, dynamic> data, {ServerLink? via}) {
    final link = via ?? _routeFor(data['to'] as String?, open: false);
    link?.send(data);
  }

  // ── Send Message ──────────────────────────────────────────────────────────

  Future<String> sendMessage({
    required String to,
    required String ciphertext,
    String? messageId,
    bool ring = false,
    String? ringId,
    String? ringEnd,
    bool quiet = false,
    bool nudge = false,
    String? pv,
  }) async {
    messageId ??= _uuid.v4();
    final envelope  = {
      'type':      'message',
      'from':      _identity.deviceId,
      'to':        to,
      'messageId': messageId,
      'sentAt':    DateTime.now().millisecondsSinceEpoch,
      'payload':   ciphertext,
      if (ring) 'ring': true,
      if (ringId != null) 'ringId': ringId,
      if (ringEnd != null) 'ringEnd': ringEnd,
      if (quiet) 'quiet': true,
      // Push it even to a phone that looks connected but isn't listening.
      if (nudge) 'nudge': true,
      // Too big for a push: a short preview for the notification instead.
      if (pv != null && !quiet && ciphertext.length > maxPushCiphertext) 'pv': pv,
    };

    // Pieces of files go through the main server when it is up: a second one
    // may be a small machine with little room.
    final link = ciphertext.length > 100000 ? (_mainLink(to) ?? _routeFor(to)) : _routeFor(to);
    if (link != null && link.connected) {
      link.send(envelope);
      _startAckTimer(
        messageId: messageId,
        to:        to,
        envelope:  envelope,
        link:      link,
      );
    } else {
      _msgQueue.enqueue(PendingMessage(
        messageId: messageId,
        to:        to,
        envelope:  envelope,
        retries:   0,
      ));
    }

    return messageId;
  }

  final _liveKeys = <String, SecretKey>{};

  /// A game note that matters only right now: encrypted like any message, sent
  /// only to a phone that is connected, never queued, stored or notified.
  Future<bool> sendLive(String peerId, String plaintext) async {
    if (!_connected) return false;
    try {
      final key = await _keyForSending(peerId);
      final cached = _liveKeys['$peerId|$key'];
      final shared = cached ?? await _crypto.deriveSharedSecret(_identity.keyPair, key);
      if (cached == null) {
        if (_liveKeys.length > 50) _liveKeys.clear();
        _liveKeys['$peerId|$key'] = shared;
      }
      final link = _routeFor(peerId);
      if (link == null || !link.connected) return false;
      link.send({
        'type':      'message',
        'from':      _identity.deviceId,
        'to':        peerId,
        'messageId': _uuid.v4(),
        'sentAt':    DateTime.now().millisecondsSinceEpoch,
        'payload':   await _crypto.encrypt(plaintext, shared),
        'quiet':     true,
        'live':      true,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Lets [peerId] know we're typing. Encrypted like any message so the relay
  /// sees nothing special. Only sent while they're online, at most every few
  /// seconds, and fire-and-forget: no ack timer, no queue, no retry.
  Future<void> sendTyping(String peerId) async {
    if (!_connected || !isOnline(peerId)) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - (_lastTypingSent[peerId] ?? 0) < 3000) return;
    _lastTypingSent[peerId] = now;
    try {
      final contact = await database.contactsDao.getContact(peerId);
      final key = contact?.publicKey;
      if (key == null || key == peerId) return;
      final shared = await _crypto.deriveSharedSecret(_identity.keyPair, key);
      _send({
        'type':      'message',
        'from':      _identity.deviceId,
        'to':        peerId,
        'messageId': _uuid.v4(),
        'sentAt':    now,
        'payload':   await _crypto.encrypt(typingSignal, shared),
        'quiet':     true, // never a notification
        'live':      true, // only if they are connected right now
      });
    } catch (_) {}
  }

  // ── Who to encrypt to ─────────────────────────────────────────────────────

  /// The key to encrypt to for [peerId]: a contact's pinned key, else the key
  /// the group's owner gave us, else ask the relay.
  Future<String> _keyForSending(String peerId) async {
    final contact = await database.contactsDao.getContact(peerId);
    if (contact != null && contact.publicKey != peerId) return contact.publicKey;
    final member = await database.groupsDao.keyForMember(peerId);
    if (member != null) return member;
    return getPublicKey(peerId);
  }

  /// Encrypts [plaintext] for [peerId] and sends it. Returns the relay id, or
  /// null if it couldn't be sent.
  Future<String?> sendEncryptedText(String peerId, String plaintext,
      {String? messageId, bool ring = false, String? ringId, String? ringEnd}) async {
    try {
      final key    = await _keyForSending(peerId);
      final shared = await _crypto.deriveSharedSecret(_identity.keyPair, key);
      final cipher = await _crypto.encrypt(plaintext, shared);
      final quiet = !ring && ringEnd == null && isControlMessage(plaintext) && !plaintext.startsWith('${controlPrefix}call:') && !wantsAlert(plaintext);
      final pv = !quiet && cipher.length > maxPushCiphertext ? await _crypto.encrypt(pushPreview(plaintext), shared) : null;
      // Notes between phones (reactions, payment IDs, split lists) never buzz.
      return await sendMessage(to: peerId, ciphertext: cipher, messageId: messageId, ring: ring, ringId: ringId, ringEnd: ringEnd, nudge: plaintext.startsWith(gameAlertPrefix), quiet: quiet, pv: pv);
    } catch (_) {
      return null;
    }
  }

  /// Who a conversation's messages go to: the other person, or the group's
  /// members other than us.
  Future<({bool isGroup, List<String> peers})> audienceOf(String conversationId) async {
    // My own notes go to no one.
    if (conversationId == _identity.deviceId) return (isGroup: false, peers: <String>[]);
    final group = await database.groupsDao.getGroup(conversationId);
    if (group == null) return (isGroup: false, peers: [conversationId]);
    final members = await database.groupsDao.members(conversationId);
    return (
      isGroup: true,
      peers: [for (final m in members) if (m.deviceId != _identity.deviceId) m.deviceId],
    );
  }

  // ── Reactions, deleting, read receipts ────────────────────────────────────

  /// Reacts to a message. Choosing the emoji you already used removes it.
  Future<void> reactTo({
    required String conversationId,
    required String messageId,
    required String emoji,
  }) async {
    final me      = _identity.deviceId;
    final current = await database.reactionsDao.emojiOf(messageId, me);
    final next    = current == emoji ? '' : emoji;
    await database.reactionsDao.setReaction(messageId, me, next);

    final audience = await audienceOf(conversationId);
    final note = reactSignal(
      messageId: messageId,
      emoji:     next,
      groupId:   audience.isGroup ? conversationId : null,
    );
    for (final peer in audience.peers) {
      unawaited(sendEncryptedText(peer, note));
    }
  }

  /// Deletes one of your own messages for everyone in the chat.
  Future<void> deleteForEveryone({
    required String conversationId,
    required String messageId,
  }) async {
    final msg = await database.messagesDao.getByMessageId(messageId);
    if (msg == null || msg.fromId != _identity.deviceId) return;

    final audience = await audienceOf(conversationId);
    final note = deleteSignal(
      messageId: messageId,
      groupId:   audience.isGroup ? conversationId : null,
    );
    for (final peer in audience.peers) {
      unawaited(sendEncryptedText(peer, note));
    }
    await database.messagesDao.tombstone(messageId);
  }

  /// Sends my picture and status note to one contact, never alerting them.
  /// [keep]: for someone offline. The server holds it in their queue like a
  /// message (no push), where no other quiet note can replace it.
  Future<bool> sendProfileNote(String peerId, String note, {bool keep = false}) async {
    final link = _routeFor(peerId, open: false);
    if (link == null) return false;
    try {
      final key = await _keyForSending(peerId);
      final shared = await _crypto.deriveSharedSecret(_identity.keyPair, key);
      final cipher = await _crypto.encrypt(note, shared);
      final id = _uuid.v4();
      final envelope = {
        'type': 'message',
        'from': _identity.deviceId,
        'to': peerId,
        'messageId': id,
        'sentAt': DateTime.now().millisecondsSinceEpoch,
        if (keep) 'quiet': true else 'silent': true,
        'payload': cipher,
      };
      link.send(envelope);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _handleCall(String from, CallSignal c) async {
    final contact = await database.contactsDao.getContact(from);
    if (contact == null || contact.status == 'removed' || contact.status == 'blocked') return;
    await CallService().onSignal(from, c);
  }

  /// Sends a phone-to-phone note right now with no retry. If the other phone
  /// isn't connected the relay holds it silently (no notification) and a newer
  /// one replaces it. Used for call connection details.
  Future<void> sendControlLive(String peerId, String text) async {
    if (!_connected) return;
    try {
      final key = await _keyForSending(peerId);
      final shared = await _crypto.deriveSharedSecret(_identity.keyPair, key);
      _send({
        'type':      'message',
        'from':      _identity.deviceId,
        'to':        peerId,
        'messageId': _uuid.v4(),
        'sentAt':    DateTime.now().millisecondsSinceEpoch,
        'silent':    true,
        'payload':   await _crypto.encrypt(text, shared),
      });
    } catch (_) {}
  }

  /// Whether [plaintext] is ordinary text that can be edited (not a photo,
  /// file, deleted note or request card).
  bool _isEditableText(String? plaintext) =>
      plaintext != null &&
      !isDeleted(plaintext) &&
      AttachmentInfo.fromRef(plaintext) == null &&
      parseErase(plaintext) == null &&
      plaintext != '[could not decrypt]';

  /// The stored text for [msg] after its words become [text]: a reply keeps
  /// its quote.
  String _withNewWords(String stored, String text) {
    final r = parseReply(stored);
    if (r == null) return text;
    return encodeReply(
      quotedId:   r.quotedId,
      quote:      r.quote,
      quotedMine: r.quotedMine,
      text:       text,
    );
  }

  /// Changes the words of one of our own messages here and on every phone in
  /// the chat. Returns false if it can't be edited.
  Future<bool> editMessage({
    required String conversationId,
    required String messageId,
    required String text,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty || clean.length > 8000) return false;
    final msg = await database.messagesDao.getByMessageId(messageId);
    if (msg == null || msg.fromId != _identity.deviceId) return false;
    if (msg.conversationId != conversationId || !_isEditableText(msg.plaintext)) return false;
    if (messageBody(msg.plaintext) == clean) return true;

    final audience = await audienceOf(conversationId);
    final note = editSignal(
      messageId: messageId,
      text:      clean,
      groupId:   audience.isGroup ? conversationId : null,
    );
    for (final peer in audience.peers) {
      unawaited(sendEncryptedText(peer, note));
    }
    await database.messagesDao.savePlaintext(messageId, _withNewWords(msg.plaintext!, clean));
    await MessageMarks().markEdited(messageId);
    return true;
  }

  Future<void> _handleEdit(String from, EditSignal e) async {
    if (e.groupId != null && !await database.groupsDao.isMember(e.groupId!, from)) return;
    final msg = await database.messagesDao.getByMessageId(e.messageId);
    // Only the author can edit, and only plain text.
    if (msg == null || msg.conversationId != (e.groupId ?? from) || msg.fromId != from) return;
    if (!_isEditableText(msg.plaintext)) return;
    await database.messagesDao.savePlaintext(e.messageId, _withNewWords(msg.plaintext!, e.text));
    await MessageMarks().markEdited(e.messageId);
    unawaited(LiveLocation.instance.cardArrived(msg.conversationId, from, e.messageId, e.text));
  }

  final _lastSeenSent = <String, String>{}; // peer -> message already reported
  final _pendingSeen  = <String, String>{}; // peer -> message to report when they're online

  /// Tells [peerId] you've read up to their latest message (if read receipts
  /// are on). Receipts only go to someone who is online, so an offline phone
  /// isn't buzzed by a notification for a tick; they're sent when they return.
  Future<void> markSeen(String peerId) async {
    if (!SettingsService().readReceipts) return;
    final latest = await database.messagesDao.latestFromOthers(peerId, _identity.deviceId);
    if (latest == null || _lastSeenSent[peerId] == latest.messageId) return;

    if (_connected && isOnline(peerId)) {
      _lastSeenSent[peerId] = latest.messageId;
      _pendingSeen.remove(peerId);
      unawaited(sendEncryptedText(peerId, seenSignal(latest.messageId)));
    } else {
      _pendingSeen[peerId] = latest.messageId;
    }
  }

  // ── Groups ────────────────────────────────────────────────────────────────

  /// Sends [text] to every member of [group], each copy encrypted for them.
  /// Returns false if nobody could be reached.
  Future<bool> sendGroupText({
    required String groupId,
    required String messageId,
    required String text,
  }) async {
    final audience = await audienceOf(groupId);
    final wrapped  = wrapGroupMessage(groupId: groupId, messageId: messageId, text: text);
    var any = false;
    for (var i = 0; i < audience.peers.length; i++) {
      // The first copy reuses the shared id, so its acknowledgement marks the
      // message as delivered.
      final id = await sendEncryptedText(
        audience.peers[i], wrapped,
        messageId: i == 0 ? messageId : null,
      );
      if (id != null) any = true;
    }
    return any;
  }

  /// A name for [deviceId]: your name for them, else what the group owner
  /// called them, else a short ID.
  Future<String> displayNameOf(String deviceId) async {
    if (deviceId == _identity.deviceId) return 'You';
    final contact = await database.contactsDao.getContact(deviceId);
    if (contact?.nickname?.isNotEmpty == true) return contact!.nickname!;
    final announced = SettingsService().peerName(deviceId);
    if (announced != null) return announced;
    final fromGroups = await database.groupsDao.nameForMember(deviceId);
    return fromGroups ?? deviceId.substring(0, 8).toUpperCase();
  }

  /// The name a person announced for themselves. A nickname you gave someone
  /// stays on your phone and is never put in what group members receive.
  Future<String?> _announcedName(String deviceId) async {
    final s = SettingsService();
    final n = s.peerName(deviceId)?.trim();
    if (n == null || n.isEmpty) return null;
    if (s.peerNameVerified(deviceId)) return n;
    // Saved before names were tracked: only trust one that differs from the
    // nickname, as a name typed by hand is stored the same as the nickname.
    final nick = (await database.contactsDao.getContact(deviceId))?.nickname?.trim();
    return (nick == null || nick.isEmpty || nick != n) ? n : null;
  }

  /// Who to call [id] in a group note on this phone: your nickname, the name
  /// they announced, the group's name for them, or the start of their ID.
  Future<String> _memberLabel(String id, String? fromGroup) async {
    final contact = await database.contactsDao.getContact(id);
    if (contact?.nickname?.isNotEmpty == true) return contact!.nickname!;
    return (await _announcedName(id)) ?? fromGroup ?? id.substring(0, 8).toUpperCase();
  }

  /// A line in the group chat about the group itself.
  Future<void> _groupNote(String groupId, GroupEvent e) async {
    try {
      await database.messagesDao.insertMessage(MessagesCompanion(
        conversationId: Value(groupId),
        fromId:         const Value('system'),
        ciphertext:     const Value(''),
        plaintext:      Value(groupEventMessage(e)),
        sentAt:         Value(DateTime.now().millisecondsSinceEpoch),
        delivered:      const Value(true),
        read:           const Value(true),
        messageId:      Value('gev-${_uuid.v4()}'),
        isQueued:       const Value(false),
      ));
    } catch (_) {}
  }

  /// Creates a group of you and some of your contacts, and tells each of them.
  Future<String> createGroup({required String name, required List<Contact> members}) async {
    final groupId = _uuid.v4();
    final me      = _identity.deviceId;
    final chosen  = members.where((c) => c.publicKey != c.deviceId).toList(); // need a real key

    final list = <GroupMemberInfo>[
      GroupMemberInfo(me, _identity.publicKey, SettingsService().displayName.isEmpty ? null : SettingsService().displayName),
      for (final c in chosen)
        GroupMemberInfo(c.deviceId, c.publicKey, await _announcedName(c.deviceId)),
    ];
    final def = GroupDefinition(
      groupId: groupId, name: name.trim(), ownerId: me, version: 1, members: list,
    );
    await _applyDefinition(def, createdAt: DateTime.now().millisecondsSinceEpoch);

    for (final c in chosen) {
      unawaited(sendEncryptedText(c.deviceId, groupDefinitionSignal(def)));
    }
    return groupId;
  }

  /// Owner only: rename the group and/or change who is in it.
  Future<void> updateGroup({
    required Group group,
    String? name,
    List<Contact> add = const [],
    List<String> remove = const [],
  }) async {
    if (group.ownerId != _identity.deviceId) return;
    final current = await database.groupsDao.members(group.id);

    final next = <GroupMemberInfo>[
      for (final m in current)
        if (!remove.contains(m.deviceId))
          GroupMemberInfo(
            m.deviceId,
            m.publicKey,
            m.deviceId == _identity.deviceId
                ? (SettingsService().displayName.isEmpty ? null : SettingsService().displayName)
                : await _announcedName(m.deviceId),
          ),
      for (final c in add)
        if (c.publicKey != c.deviceId && !current.any((m) => m.deviceId == c.deviceId))
          GroupMemberInfo(c.deviceId, c.publicKey, await _announcedName(c.deviceId)),
    ];
    final def = GroupDefinition(
      groupId: group.id,
      name: (name ?? group.name).trim(),
      ownerId: group.ownerId,
      version: group.version + 1,
      members: next,
    );
    await _applyDefinition(def, createdAt: group.createdAt);

    // Tell everyone who is in it now, and anyone just removed.
    final recipients = {
      ...next.map((m) => m.deviceId),
      ...remove,
    }..remove(_identity.deviceId);
    for (final peer in recipients) {
      unawaited(sendEncryptedText(peer, groupDefinitionSignal(def)));
    }
    // New members get the group's picture too.
    for (final c in add) {
      if (next.any((m) => m.deviceId == c.deviceId)) unawaited(_sendGroupPicture(group.id, to: [c.deviceId]));
    }
  }

  /// Owner only: set the picture every member sees.
  Future<bool> setGroupPicture(Group group, List<int> jpeg) async {
    if (group.ownerId != _identity.deviceId || jpeg.isEmpty || jpeg.length > 250000) return false;
    final version = DateTime.now().millisecondsSinceEpoch;
    if (!await AvatarStore.saveShared(group.id, version, jpeg)) return false;
    await _groupNote(group.id, const GroupEvent(GroupEventKind.picture, ''));
    await _sendGroupPicture(group.id);
    return true;
  }

  Future<void> _sendGroupPicture(String groupId, {List<String>? to}) async {
    final path = AvatarStore.sharedPathFor(groupId);
    if (path == null) return;
    final bytes = await File(path).readAsBytes();
    final note = groupPictureSignal(groupId, AvatarStore.sharedVersion(groupId), base64Encode(bytes));
    final audience = await audienceOf(groupId);
    for (final peer in (to ?? audience.peers)) {
      unawaited(sendEncryptedText(peer, note));
    }
  }

  Future<void> _handleGroupPicture(String from, ({String groupId, int version, String data}) p) async {
    final group = await database.groupsDao.getGroup(p.groupId);
    if (group == null || group.ownerId != from) return; // only the owner sets it
    if (!await database.groupsDao.isMember(p.groupId, from)) return;
    try {
      final bytes = base64Decode(p.data);
      if (bytes.length > 250000) return;
      if (await AvatarStore.saveShared(p.groupId, p.version, bytes)) {
        await _groupNote(p.groupId, const GroupEvent(GroupEventKind.picture, ''));
      }
    } catch (_) {}
  }

  Future<void> leaveGroup(Group group) async {
    final audience = await audienceOf(group.id);
    for (final peer in audience.peers) {
      unawaited(sendEncryptedText(peer, groupLeaveSignal(group.id)));
    }
    await _groupNote(group.id, const GroupEvent(GroupEventKind.youLeft, ''));
    await database.groupsDao.setStatus(group.id, 'left');
  }

  /// Stores a group's name and members. A contact's key we already trust is
  /// used over the one in the list.
  Future<void> _applyDefinition(GroupDefinition def, {required int createdAt, bool active = true}) async {
    final me      = _identity.deviceId;
    final before  = await database.groupsDao.getGroup(def.groupId);
    final oldList = before == null ? <GroupMember>[] : await database.groupsDao.members(def.groupId);
    final events  = <GroupEvent>[];
    if (before == null) {
      events.add(GroupEvent(def.ownerId == me ? GroupEventKind.created : GroupEventKind.youAdded, ''));
    } else {
      if (before.name != def.name) events.add(GroupEvent(GroupEventKind.renamed, def.name));
      for (final m in def.members) {
        if (m.deviceId != me && !oldList.any((o) => o.deviceId == m.deviceId)) {
          events.add(GroupEvent(GroupEventKind.added, await _memberLabel(m.deviceId, m.name)));
        }
      }
      for (final o in oldList) {
        if (o.deviceId != me && !def.members.any((m) => m.deviceId == o.deviceId)) {
          events.add(GroupEvent(GroupEventKind.removed, await _memberLabel(o.deviceId, o.name)));
        }
      }
      if (!active && before.status == 'active') events.add(const GroupEvent(GroupEventKind.youRemoved, ''));
    }
    final members = <GroupMembersCompanion>[];
    for (final m in def.members) {
      final contact = await database.contactsDao.getContact(m.deviceId);
      final key = (contact != null && contact.publicKey != contact.deviceId)
          ? contact.publicKey
          : m.publicKey;
      members.add(GroupMembersCompanion.insert(
        groupId: def.groupId, deviceId: m.deviceId, publicKey: key, name: Value(m.name),
      ));
    }
    await database.groupsDao.upsertGroup(GroupsCompanion.insert(
      id: def.groupId, name: def.name, ownerId: def.ownerId, createdAt: createdAt,
      version: Value(def.version), status: Value(active ? 'active' : 'left'),
    ));
    await database.groupsDao.replaceMembers(def.groupId, members);
    for (final e in events) {
      await _groupNote(def.groupId, e);
    }
  }

  /// Acts on a phone-to-phone note (not-contact, reaction, delete, seen,
  /// group changes). Notes from people who shouldn't be able to do something
  /// are ignored inside each handler.
  /// A note worth a notification (a payment answer, a nudge, a PeerX Split
  /// change that involves me), while the app is in the background.
  Future<void> _alertControl(String from, String plaintext) async {
    final a = controlAlert(plaintext);
    if (a == null) return;
    try {
      final who = await displayNameOf(from);
      final group = a.groupId == null ? null : await database.groupsDao.getGroup(a.groupId!);
      await NotificationService().showMessageNotification(
        conversationId: group?.id ?? from,
        senderName: group?.name ?? who,
        body: group == null ? a.body : '$who: ${a.body}',
      );
    } catch (_) {}
  }

  Future<void> _dispatchControl(String from, String plaintext) async {
    final dropped = parseNotContact(plaintext);
    if (dropped != null) {
      await _handleNotContact(from, dropped);
      return;
    }
    final react = parseReact(plaintext);
    if (react != null) {
      await _handleReact(from, react);
      return;
    }
    final del = parseDelete(plaintext);
    if (del != null) {
      await _handleDelete(from, del);
      return;
    }
    final walletInfo = parseWallet(plaintext);
    if (walletInfo != null) {
      await WalletService.instance.receiveInfo(from, walletInfo);
      return;
    }
    // A balance note from an older app: no longer used, ignored.
    if (parseBalance(plaintext) != null) return;
    final payAns = parsePayAnswer(plaintext);
    if (payAns != null) {
      await WalletService.instance.receiveAnswer(from, payAns.requestId, payAns.status, payAns.tx);
      return;
    }
    if (plaintext.startsWith(quizNotePrefix)) {
      await Games.quizzes.receive(from, plaintext);
      return;
    }
    if (plaintext.startsWith(gameNotePrefix)) {
      await Games.store.receive(from, plaintext);
      return;
    }
    if (plaintext.startsWith(watchNotePrefix)) {
      await WatchHub.instance.receive(from, plaintext);
      return;
    }
    if (plaintext.startsWith(pollNotePrefix)) {
      await Polls.receive(from, plaintext);
      return;
    }
    if (plaintext.startsWith(fakeCallPrefix)) {
      if (from == _identity.deviceId) await FakeCalls.arrived(plaintext);
      return;
    }
    if (plaintext.startsWith(locationNotePrefix)) {
      await LiveLocation.instance.receive(from, plaintext);
      return;
    }
    if (plaintext.startsWith(gameAlertPrefix)) {
      if (AppLifecycleObserver.isInForeground) unawaited(Games.nudged(from, plaintext));
      return;
    }
    // The first PeerZ travelled here; an old app may still send its notes.
    if (plaintext.startsWith('${controlPrefix}pz:')) return;
    if (plaintext.startsWith(pzFindPrefix)) {
      await PeerZ.instance.contactSaid(from, plaintext);
      return;
    }
    if (plaintext.startsWith('${controlPrefix}timer:')) {
      await Disappearing.instance.receive(from, plaintext);
      return;
    }
    if (plaintext.startsWith('${controlPrefix}once:')) {
      await ViewOnce.receive(from, plaintext);
      return;
    }
    if (plaintext.startsWith('${controlPrefix}sxn:')) {
      await SplitStore.instance.receiveNudge(from, plaintext);
      return;
    }
    if (plaintext.startsWith('${controlPrefix}sx:')) {
      await SplitStore.instance.receive(from, plaintext);
      return;
    }
    // PeerX Pay notes from older apps: PeerX Pay is gone, so they're dropped.
    if (plaintext == ppAskSignal || parsePpId(plaintext) != null || parsePpAnswer(plaintext) != null) return;
    final callsOn = parseCalls(plaintext);
    if (callsOn != null) {
      await CallAvailability.instance.receive(from, callsOn);
      return;
    }
    final servers = parseServers(plaintext);
    if (servers != null) {
      await ServerSharing.receive(from, servers);
      return;
    }
    final profile = parseProfile(plaintext);
    if (profile != null) {
      await ProfileSharing.receive(from, profile);
      return;
    }
    final lastSeenMs = parseLastSeen(plaintext);
    if (lastSeenMs != null) {
      final contact = await database.contactsDao.getContact(from);
      if (contact == null || contact.status == 'removed' || contact.status == 'blocked') return;
      final now = DateTime.now().millisecondsSinceEpoch;
      await SettingsService().setLastSeen(from, lastSeenMs > now ? now : lastSeenMs);
      return;
    }
    final call = parseCall(plaintext);
    if (call != null) {
      await _handleCall(from, call);
      return;
    }
    final edit = parseEdit(plaintext);
    if (edit != null) {
      await _handleEdit(from, edit);
      return;
    }
    final eraseAns = parseEraseAnswer(plaintext);
    if (eraseAns != null) {
      await _handleEraseAnswer(from, eraseAns.requestId, eraseAns.accepted);
      return;
    }
    final seen = parseSeen(plaintext);
    if (seen != null) {
      await _handleSeen(from, seen);
      return;
    }
    final def = parseGroupDefinition(plaintext);
    if (def != null) {
      await _handleGroupDefinition(from, def);
      return;
    }
    final gpic = parseGroupPicture(plaintext);
    if (gpic != null) {
      await _handleGroupPicture(from, gpic);
      return;
    }
    final left = parseGroupLeave(plaintext);
    if (left != null) await _handleGroupLeave(from, left);
  }

  /// For tests: run a control note as if it arrived from [from].
  /// A message arrived while the app is open: the app shows a banner.
  void Function({required String conversationId, required String title, required String body, required String avatarId, required String avatarName, required bool group})? onForegroundMessage;

  void _inApp({required String conversationId, required String title, required String body, required String avatarId, required String avatarName, bool group = false}) {
    if (!AppLifecycleObserver.isInForeground) return;
    try {
      onForegroundMessage?.call(conversationId: conversationId, title: title, body: body, avatarId: avatarId, avatarName: avatarName, group: group);
    } catch (_) {}
  }

  /// Feeds raw text to the receive path exactly as a connection would.
  @visibleForTesting
  void debugOnData(String raw) => _onData(
        ServerLink(url: 'wss://test', deviceId: _identity.deviceId, onData: (_, __) {}, onDown: (_) {}, isStopped: () => true),
        raw,
      );

  @visibleForTesting
  Future<void> debugReceiveControl(String from, String plaintext) =>
      _dispatchControl(from, plaintext);

  // ── Erasing a chat on both phones ─────────────────────────────────────────

  /// Asks [peerId] to erase the whole chat with us. They see a card they can
  /// accept or decline; nothing is erased unless they accept.
  Future<void> sendEraseRequest(String peerId) async {
    final text = eraseMessage(EraseState.pending);
    final id   = await sendEncryptedText(peerId, text);
    if (id == null) return;
    await database.messagesDao.insertMessage(MessagesCompanion(
      conversationId: Value(peerId),
      fromId:         Value(_identity.deviceId),
      ciphertext:     const Value(''),
      plaintext:      Value(text),
      sentAt:         Value(DateTime.now().millisecondsSinceEpoch),
      delivered:      const Value(false),
      read:           const Value(true),
      messageId:      Value(id),
      isQueued:       const Value(false),
    ));
  }

  /// Answers a request card from [peerId]. Accepting erases the chat here too.
  Future<void> answerEraseRequest(String peerId, String requestId, bool accept) async {
    final msg = await database.messagesDao.getByMessageId(requestId);
    if (msg == null || msg.conversationId != peerId || msg.fromId != peerId) return;
    if (parseErase(msg.plaintext) != EraseState.pending) return;
    await sendEncryptedText(peerId, eraseAnswerSignal(requestId, accept));
    if (accept) {
      await database.messagesDao.deleteConversation(peerId);
    } else {
      await database.messagesDao
          .savePlaintext(requestId, eraseMessage(EraseState.declined));
    }
  }

  Future<void> _handleEraseAnswer(String from, String requestId, bool accepted) async {
    final msg = await database.messagesDao.getByMessageId(requestId);
    // Only the person we asked can answer, and only a request we sent.
    if (msg == null || msg.conversationId != from) return;
    if (msg.fromId != _identity.deviceId) return;
    if (parseErase(msg.plaintext) != EraseState.pending) return;
    if (accepted) {
      await database.messagesDao.deleteConversation(from);
    } else {
      await database.messagesDao
          .savePlaintext(requestId, eraseMessage(EraseState.declined));
    }
  }

  Future<void> _handleGroupDefinition(String from, GroupDefinition def) async {
    final me       = _identity.deviceId;
    final existing = await database.groupsDao.getGroup(def.groupId);

    if (existing == null) {
      // Only the owner creates a group, and only someone we know can add us.
      if (def.ownerId != from) return;
      final contact = await database.contactsDao.getContact(from);
      if (contact == null || contact.status == 'removed' || contact.status == 'blocked') return;
    } else {
      // Only the owner changes it, and old copies don't override newer ones.
      if (existing.ownerId != from || def.version <= existing.version) return;
    }

    final iAmIn = def.members.any((m) => m.deviceId == me);
    if (existing == null && !iAmIn) return;
    await _applyDefinition(
      def,
      createdAt: existing?.createdAt ?? DateTime.now().millisecondsSinceEpoch,
      active: iAmIn,
    );
  }

  Future<void> _handleGroupLeave(String from, String groupId) async {
    if (!await database.groupsDao.isMember(groupId, from)) return;
    final who = await _memberLabel(from, await database.groupsDao.nameForMember(from));
    await database.groupsDao.removeMember(groupId, from);
    await _groupNote(groupId, GroupEvent(GroupEventKind.left, who));
  }

  // ── Reactions, deletes, seen: receiving ───────────────────────────────────

  Future<void> _handleReact(String from, ReactSignal r) async {
    if (r.groupId != null && !await database.groupsDao.isMember(r.groupId!, from)) return;
    final msg = await database.messagesDao.getByMessageId(r.messageId);
    if (msg == null || msg.conversationId != (r.groupId ?? from)) return;
    await database.reactionsDao.setReaction(r.messageId, from, r.emoji);
  }

  Future<void> _handleDelete(String from, DeleteSignal d) async {
    if (d.groupId != null && !await database.groupsDao.isMember(d.groupId!, from)) return;
    final msg = await database.messagesDao.getByMessageId(d.messageId);
    // Only the author can delete a message for everyone.
    if (msg == null || msg.conversationId != (d.groupId ?? from) || msg.fromId != from) return;
    await database.messagesDao.tombstone(d.messageId);
  }

  Future<void> _handleSeen(String from, String messageId) async {
    final msg = await database.messagesDao.getByMessageId(messageId);
    if (msg == null || msg.fromId != _identity.deviceId || msg.conversationId != from) return;
    await database.messagesDao.markSeenUpTo(from, _identity.deviceId, msg.sentAt);
  }

  // ── Waiting for the relay to confirm ──────────────────────────────────────

  final _ackWaiters   = <String, Completer<void>>{};
  final _recentAcks   = <String>[];
  final _ackDelivered = <String, bool>{};

  /// True once the relay acknowledges [messageId]; false after [timeout].
  Future<bool> waitForAck(String messageId, Duration timeout) async {
    if (_ackDelivered.containsKey(messageId)) return true;
    final c = _ackWaiters.putIfAbsent(messageId, () => Completer<void>());
    try {
      await c.future.timeout(timeout);
      return true;
    } on TimeoutException {
      return false;
    } finally {
      _ackWaiters.remove(messageId);
    }
  }

  void _noteAck(String messageId, bool delivered) {
    _recentAcks.add(messageId);
    _ackDelivered[messageId] = delivered;
    // Enough to cover every piece of the largest attachment.
    if (_recentAcks.length > 400) _ackDelivered.remove(_recentAcks.removeAt(0));
    final w = _ackWaiters[messageId];
    if (w != null && !w.isCompleted) w.complete();
  }

  Future<bool> _waitConnected(Duration timeout) async {
    final end = DateTime.now().add(timeout);
    while (!_connected) {
      if (DateTime.now().isAfter(end)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    return true;
  }

  // ── Sending attachments ───────────────────────────────────────────────────
  // The file is cut into small pieces, each encrypted and sent as a normal
  // message. A few are in flight at a time; each is acknowledged one by one,
  // which is what makes the progress real. A piece that gets no answer (the
  // connection dropped) is sent again.

  static const _chunkWindow = 4;

  final _recvGate = _Gate();
  final _inGate = _Gate();

  static bool _framed = false;
  /// Waits (once, at most 3 s) for the app's first frame, only when it's on
  /// screen. Woken in the background (a call), there is no frame to wait for.
  static Future<void> _afterFirstFrame() async {
    if (_framed) return;
    try {
      final b = WidgetsBinding.instance;
      if (b.lifecycleState != AppLifecycleState.resumed || b.firstFrameRasterized) {
        _framed = b.firstFrameRasterized;
        return;
      }
      await b.waitUntilFirstFrameRasterized.timeout(const Duration(seconds: 3), onTimeout: () {});
    } catch (_) {}
    _framed = true;
  }

  /// Sends [wireData] to [peerId]. [onProgress] gets 0..1 as pieces are
  /// confirmed. `ok` is false if the connection was lost for good;
  /// `delivered` is true if every piece reached an online recipient.
  Future<({bool ok, bool delivered})> sendAttachment({
    required String    peerId,
    required String    transferId,
    required String    kind,
    required String    name,
    required String    mime,
    required Uint8List wireData,
    required bool      compressed,
    required int       originalSize,
    required void Function(double) onProgress,
    String?            groupId,
    int                durationMs = 0,
    String?            album,
  }) async {
    const failed = (ok: false, delivered: false);

    final peerKey = await _keyForSending(peerId);
    final shared  = await _crypto.deriveSharedSecret(_identity.keyPair, peerKey);

    final framed = frameAttachment(
      kind: kind, name: name, mime: mime, data: wireData,
      compressed: compressed, originalSize: originalSize, durationMs: durationMs, album: album,
    );
    final frames = splitIntoChunkFrames(
      transferId: transferId, framed: framed, kind: kind, name: name, groupId: groupId,
    );
    final total = frames.length;

    final inFlight = <_Piece>[];
    var acked = 0;
    var allDelivered = true;

    Future<bool> settle(_Piece p) async {
      for (var attempt = 0; attempt < 4; attempt++) {
        if (await waitForAck(p.id, const Duration(seconds: 45))) {
          if (_ackDelivered[p.id] != true) allDelivered = false;
          _msgQueue.remove(p.id);
          return true;
        }
        // No answer: the connection probably dropped. Wait for it, resend.
        if (!await _waitConnected(const Duration(seconds: 60))) return false;
        await sendMessage(to: peerId, ciphertext: p.ciphertext, messageId: p.id, quiet: true);
      }
      return false;
    }

    // One notification per file: the first piece says what it is, the rest
    // arrive quietly.
    final pv = await _crypto.encrypt(attachmentPushPreview(kind: kind, name: name, groupId: groupId, album: album), shared);
    var first = true;
    for (final frame in frames) {
      while (inFlight.length >= _chunkWindow) {
        if (!await settle(inFlight.removeAt(0))) return failed;
        acked++;
        onProgress(acked / total);
      }
      if (!await _waitConnected(const Duration(seconds: 60))) return failed;
      final ciphertext = await _crypto.encryptBytes(frame, shared);
      final id = await sendMessage(to: peerId, ciphertext: ciphertext, quiet: !first, pv: first ? pv : null);
      first = false;
      inFlight.add(_Piece(id, ciphertext));
    }
    while (inFlight.isNotEmpty) {
      if (!await settle(inFlight.removeAt(0))) return failed;
      acked++;
      onProgress(acked / total);
    }
    return (ok: true, delivered: allDelivered);
  }

  /// Re-sends messages the other side dropped while they had us removed.
  /// Call after they accept our new request. (Attachments aren't re-sent.)
  Future<void> resendPending(String peerId) async {
    final ids = await SettingsService().takePendingResends(peerId);
    for (final id in ids) {
      final m = await database.messagesDao.getByMessageId(id);
      if (m == null || m.ciphertext.isEmpty) continue;
      await sendMessage(to: peerId, ciphertext: m.ciphertext, messageId: m.messageId);
    }
  }

  // ── Ack Timeout ───────────────────────────────────────────────────────────
  // If no ack arrives within _ackTimeout, re-queue the message for retry.
  // This handles the gap window where the recipient just went offline but
  // the server hasn't detected the dead connection yet.

  void _startAckTimer({
    required String messageId,
    required String to,
    required Map<String, dynamic> envelope,
    required ServerLink link,
  }) {
    _ackTimers[messageId]?.cancel();
    _ackLink[messageId] = link.url;
    if (_repeatable(envelope)) _sentOn[messageId] = (to: to, url: link.url, envelope: envelope, at: DateTime.now());
    // Roughly 100 KB/s of headroom, so a big attachment isn't declared lost
    // while it is still uploading.
    final payloadLen = (envelope['payload'] as String?)?.length ?? 0;
    final wait = _ackTimeout + Duration(milliseconds: payloadLen ~/ 100);
    _ackTimers[messageId] = Timer(wait, () {
      _ackTimers.remove(messageId);
      _ackLink.remove(messageId);
      _sentOn.remove(messageId);
      // Only re-queue if we haven't gotten a delivered ack
      // and the server is still connected (if it dropped, _onLinkDown handles it)
      if (link.connected) {
        link.fails++; // a slow server ranks lower next time
        _msgQueue.enqueue(PendingMessage(
          messageId: messageId,
          to:        to,
          envelope:  envelope,
          retries:   0,
        ));
        // Mark as undelivered in DB so UI shows correct state
        database.messagesDao.markUndelivered(messageId);
      }
    });
  }

  // ── Send Add Request ──────────────────────────────────────────────────────

  /// Sends [env] on [link] and waits for the server's answer (an ack or an
  /// error). Null if it never answers, for example an older server.
  Future<Map<String, dynamic>?> askServer(ServerLink link, Map<String, dynamic> env, {Duration timeout = const Duration(seconds: 8)}) async {
    final id = env['messageId'] as String;
    final c = Completer<Map<String, dynamic>>();
    _ctlWaiters[id] = c;
    link.send(env);
    try {
      return await c.future.timeout(timeout);
    } on TimeoutException {
      return null;
    } finally {
      _ctlWaiters.remove(id);
    }
  }

  /// A short-lived Apple Maps token from a server that has maps set up. The
  /// server only signs it; it learns nothing about where anyone is.
  Future<String?> mapToken() async {
    final urls = [ServerRegistry.instance.defaultUrl, ...ServerRegistry.instance.enabledUrls];
    for (final u in {...urls}) {
      final l = await linkReadyForUrl(u);
      if (l == null) continue;
      final r = await askServer(l, {
        'type': 'map_token',
        'from': _identity.deviceId,
        'messageId': _uuid.v4(),
        'sentAt': DateTime.now().millisecondsSinceEpoch,
      });
      final t = r?['mapToken'];
      if (t is String && t.isNotEmpty) return t;
    }
    return null;
  }

  /// A connected link for [peerId] (used to hold a scheduled message).
  Future<ServerLink?> linkReadyFor(String peerId) => _readyLinkFor(peerId);

  /// A connected link to one specific server (to change or cancel what it holds).
  Future<ServerLink?> linkReadyForUrl(String url) async {
    final l = _linkFor(url);
    final end = DateTime.now().add(const Duration(seconds: 8));
    while (!l.connected) {
      if (DateTime.now().isAfter(end)) return null;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    return l;
  }

  /// A text, encrypted for [peerId], ready to hand to the server.
  Future<String?> encryptForPeer(String peerId, String plaintext) async {
    try {
      final key    = await _keyForSending(peerId);
      final shared = await _crypto.deriveSharedSecret(_identity.keyPair, key);
      return await _crypto.encrypt(plaintext, shared);
    } catch (_) {
      return null;
    }
  }

  /// A connected link for [peerId], waiting a little if one is being opened.
  Future<ServerLink?> _readyLinkFor(String peerId, {Duration wait = const Duration(seconds: 10)}) async {
    final end = DateTime.now().add(wait);
    while (true) {
      final l = _routeFor(peerId);
      if (l != null && l.connected) return l;
      if (DateTime.now().isAfter(end)) return null;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }

  Future<void> sendAddRequest(String toDeviceId) async {
    final link = await _readyLinkFor(toDeviceId);
    _send(via: link, {
      'servers':   ServerRegistry.instance.enabledUrls,
      'type':      'add_request',
      'from':      _identity.deviceId,
      'to':        toDeviceId,
      'messageId': _uuid.v4(),
      'requestId': _uuid.v4(),
      'sentAt':    DateTime.now().millisecondsSinceEpoch,
      'publicKey': _identity.publicKey,
      if (SettingsService().displayName.isNotEmpty)
        'displayName': SettingsService().displayName,
    });
  }

  // ── Send Add Response ─────────────────────────────────────────────────────

  Future<void> sendAddResponse({
    required String toDeviceId,
    required String requestId,
    required bool   accepted,
  }) async {
    final link = await _readyLinkFor(toDeviceId);
    _send(via: link, {
      'servers':   ServerRegistry.instance.enabledUrls,
      'type':      'add_response',
      'from':      _identity.deviceId,
      'to':        toDeviceId,
      'messageId': _uuid.v4(),
      'requestId': requestId,
      'accepted':  accepted,
      'sentAt':    DateTime.now().millisecondsSinceEpoch,
      'publicKey': _identity.publicKey,
      if (SettingsService().displayName.isNotEmpty)
        'displayName': SettingsService().displayName,
    });
  }

  // ── Receipt ───────────────────────────────────────────────────────────────
  // Tells the relay we've stored an envelope. Until then the relay keeps it
  // and re-sends on reconnect, so nothing is lost if the connection dies
  // between "delivered" and "saved".

  void _sendReceipt(String messageId, ServerLink? link) {
    // Read from a notification before connecting: the relay's own copy gets
    // its receipt when it arrives (and is seen to be a copy).
    if (link == null) return;
    _send(via: link, {
      'type':      'receipt',
      'from':      _identity.deviceId,
      'messageId': _uuid.v4(),
      'sentAt':    DateTime.now().millisecondsSinceEpoch,
      'payload':   messageId,
    });
  }

  // ── Get Public Key ────────────────────────────────────────────────────────

  Future<String> getPublicKey(String peerId) async {
    if (_keyCache.containsKey(peerId)) return _keyCache[peerId]!;

    // New contacts start with their device ID as a placeholder key.
    final contact = await database.contactsDao.getContact(peerId);
    if (contact != null && contact.publicKey != peerId) {
      _keyCache[peerId] = contact.publicKey;
      return contact.publicKey;
    }

    if (_keyCompleters.containsKey(peerId)) {
      return _keyCompleters[peerId]!.future;
    }

    final completer = Completer<String>();
    _keyCompleters[peerId] = completer;

    final keyLink = await _readyLinkFor(peerId, wait: const Duration(seconds: 8));
    _send(via: keyLink, {
      'type':      'key_request',
      'from':      _identity.deviceId,
      'to':        peerId,
      'messageId': _uuid.v4(),
      'sentAt':    DateTime.now().millisecondsSinceEpoch,
    });

    Future.delayed(const Duration(seconds: 10), () {
      if (!completer.isCompleted) {
        completer.completeError('Key not found for $peerId');
        _keyCompleters.remove(peerId);
      }
    });

    return completer.future;
  }

  // Keys are pinned on first use: once we hold a real key for a contact, a
  // different key from the relay is ignored rather than silently trusted.
  // (New contacts start with their device ID as a placeholder key.)
  Future<void> _cacheKey(String peerId, String publicKey) async {
    final contact = await database.contactsDao.getContact(peerId);
    final cached  = _keyCache[peerId];
    final pinned  = contact?.publicKey ?? cached;
    if (pinned != null && pinned != peerId && pinned != publicKey) {
      // Never switch keys silently. Keep the trusted one, remember the new
      // one, and tell the person: this is what a swapped key looks like.
      if (contact != null && SettingsService().pendingKey(peerId) != publicKey) {
        await SettingsService().setPendingKey(peerId, publicKey);
        _keyChangedController.add(KeyChangedEvent(peerId));
      }
      return;
    }

    _keyCache[peerId] = publicKey;

    if (_keyCompleters.containsKey(peerId)) {
      _keyCompleters[peerId]!.complete(publicKey);
      _keyCompleters.remove(peerId);
    }

    database.contactsDao.updatePublicKey(peerId, publicKey);
    _keySyncController.add(KeySyncEvent(peerId: peerId, publicKey: publicKey));
  }

  // ── Incoming Data ─────────────────────────────────────────────────────────

  void _onData(ServerLink link, dynamic raw) {
    link.lastRx = DateTime.now();
    link.heardAt = link.lastRx;
    // Read here, as it arrives. (Big file pieces are decrypted on a
    // background worker later, in decryptBytes.)
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (e, st) {
      ErrorLog.note('receive-read', e, st);
      return;
    }
    _route(data, link);
  }

  void _route(Map<String, dynamic> data, ServerLink link) {
    try {
      final type = data['type'] as String?;

      switch (type) {
        case 'challenge':    _handleChallenge(data, link);
        case 'ack':          _handleAck(data, link);
        case 'migrate':
          // Only our own servers can move us, and only if signed by the key
          // remembered for that server.
          if (!link.guest) unawaited(ServerMigration.handle(link.url, data));
        case 'message':
          if (data['from'] == _identity.deviceId && data['to'] == _identity.deviceId) {
            _handleSelfMessage(data, link);
          } else {
            // The app's first frame first, then a few at a time with room
            // for frames between: a big catch-up never holds up the screen.
            unawaited(_inGate.run(4, () async {
              await _afterFirstFrame();
              await _handleIncomingMessage(data, link);
              await Future<void>.delayed(Duration.zero);
            }));
          }
        case 'presence':     _handlePresence(data, link);
        case 'key_sync':     _handleKeySync(data);
        case 'add_request':  _handleAddRequest(data, link);
        case 'add_response': _handleAddResponse(data, link);
        case 'pong':         link.onPong(data['messageId'] as String?);
        case 'error':
          final eid = data['messageId'] as String?;
          final ew = eid == null ? null : _ctlWaiters[eid];
          if (ew != null && !ew.isCompleted) ew.complete(data);
        case 'sched_fired':
          ScheduledMessages.instance.onFired(data['messageId'] as String? ?? '', data['delivered'] == true);
        default:             break;
      }
    } catch (e, st) {
      ErrorLog.note('receive-route', e, st);
    }
  }

  /// A contact told us which servers they use.
  void _learnServers(String peerId, dynamic raw) {
    if (raw is! List) return;
    unawaited(ContactServers.instance.set(peerId, raw.whereType<String>()));
  }

  void _handleChallenge(Map<String, dynamic> data, ServerLink link) {
    link.challengeNonce     = data['nonce']     as String?;
    link.challengeServerKey = data['serverKey'] as String?;
    final id = data['serverId'];
    if (id is String && !link.guest) unawaited(ServerKeys.instance.observe(link.url, id));
    if (link.challengeNonce != null && link.challengeServerKey != null) {
      _sendHandshake(link);
    }
  }

  void _handleAck(Map<String, dynamic> data, ServerLink link) {
    final token = data['pzToken'];
    if (token is String && !link.guest) unawaited(AppUpdate.instance.offer(link.url, token));
    if (!link.connected) _onLinkUp(link);
    link.fails = 0;

    final messageId = data['messageId'] as String?;
    final delivered = data['delivered'] as bool? ?? false;

    if (messageId != null && _probeWait.containsKey(messageId)) _probeAck[messageId] = delivered;
    final cw = messageId == null ? null : _ctlWaiters[messageId];
    if (cw != null && !cw.isCompleted) cw.complete(data);
    if (messageId != null) {
      _noteAck(messageId, delivered);
      // Cancel the ack timer, we got a response
      _ackTimers[messageId]?.cancel();
      _ackTimers.remove(messageId);

      // The relay has it either way (delivered now, or queued for later).
      _msgQueue.remove(messageId);
      final sent = _sentOn.remove(messageId);
      if (delivered) {
        _held.remove(messageId);
      } else if (sent != null && (sent.envelope['payload'] as String? ?? '').length < 8192) {
        _held[messageId] = sent;
        if (_held.length > 300) _held.remove(_held.keys.first);
      }
      if (delivered) {
        database.messagesDao.markDelivered(messageId);
      }
      // If delivered: false, message was queued on server side -
      // server will deliver it when recipient reconnects, no retry needed
    }
  }

  // Saves every incoming message to DB immediately, works whether chat
  // screen is open or not. Chat screen StreamBuilder picks it up automatically.
  Future<void> _bigGate = Future.value();

  // Pieces of a file are large; handling many at once (a recipient coming
  // back online gets them all together) would spin up dozens of decryptions at
  // the same time. Take them one at a time.
  Future<void> _handleIncomingMessage(Map<String, dynamic> data, ServerLink link) async {
    // Activity counts at the time it was sent, so a note that waited in the
    // relay's queue doesn't look like it just happened.
    final from = data['from'];
    final sent = data['sentAt'];
    if (from is String && data['queued'] != true) {
      unawaited(ProfileSharing.instance.maybeSend(from));
      unawaited(ServerSharing.instance.maybeSend(from));
      unawaited(CallAvailability.instance.maybeSend(from));
      unawaited(WalletService.instance.maybeSend(from));
    }
    if (from is String && sent is int) {
      final now = DateTime.now().millisecondsSinceEpoch;
      unawaited(SettingsService().setLastSeen(from, sent > now ? now : sent));
    }
    final payload = data['payload'];
    if (payload is String && payload.length > 64 * 1024) {
      final previous = _bigGate;
      final done     = Completer<void>();
      _bigGate = done.future;
      await previous;
      try {
        await _processIncoming(data, link);
      } finally {
        done.complete();
      }
      return;
    }
    await _processIncoming(data, link);
  }

  // ── Receiving files ───────────────────────────────────────────────────────

  final _completing = <String>{};

  Future<void> _handleChunk({
    required String     from,
    required ChunkFrame chunk,
    required Contact?   contact,
    required int        sentAt,
  }) async {
    try {
      final id = chunk.transferId;

      // A PeerZ snap or story: kept by PeerZ, never shown as a PeerX message.
      if (chunk.name.startsWith('pz_') || chunk.name.startsWith('pzs_') || chunk.name.startsWith('pzp_')) {
        // a file from the old PeerZ: not kept
        return;
      }

      // A file sent to a group goes in that group's chat.
      var conversationId = from;
      if (chunk.groupId != null) {
        final g = await database.groupsDao.getGroup(chunk.groupId!);
        if (g == null ||
            g.status != 'active' ||
            !await database.groupsDao.isMember(chunk.groupId!, from)) {
          return;
        }
        conversationId = chunk.groupId!;
      }

      // A piece for a file we already finished (a repeat from the relay).
      final existing = await database.messagesDao.getByMessageId(id);
      if (existing != null &&
          !(AttachmentInfo.fromRef(existing.plaintext)?.pending ?? false)) {
        return;
      }

      final dir = await transferDir(id);
      await saveChunk(dir, chunk);

      // First piece seen: put a placeholder in the chat so progress shows.
      if (existing == null) {
        try {
          await database.messagesDao.insertMessage(MessagesCompanion(
            conversationId: Value(conversationId),
            fromId:         Value(from),
            ciphertext:     const Value(''),
            plaintext:      Value(AttachmentInfo(
              kind: chunk.kind, name: chunk.name,
              mime: guessMime(chunk.name), size: 0, path: '',
            ).toRef()),
            sentAt:         Value(sentAt),
            delivered:      const Value(true),
            read:           const Value(false),
            messageId:      Value(id),
            isQueued:       const Value(false),
          ));
          await SettingsService().addPendingTransfer(id);
          if (contact?.status == 'saved' || contact?.status == 'hidden') {
            await database.contactsDao.setStatus(from, 'active');
          }
        } catch (_) {
          // Another piece created it a moment earlier.
        }
      }

      final have = await countChunks(dir);
      TransferProgress.of(id).value = have / chunk.total;

      if (have >= chunk.total && _completing.add(id)) {
        try {
          // Finished files are put together a few at a time (Settings > Photos and files).
          await _recvGate.run(AppPrefs.instance.recvBatch, () => _completeTransfer(from: from, chunk: chunk, dir: dir, contact: contact, sentAt: sentAt, conversationId: conversationId));
        } finally {
          _completing.remove(id);
        }
      }
    } catch (_) {}
  }

  Future<void> _completeTransfer({
    required String     from,
    required ChunkFrame chunk,
    required Directory  dir,
    required Contact?   contact,
    required int        sentAt,
    required String     conversationId,
  }) async {
    final id = chunk.transferId;
    String ref;
    try {
      final framed = await assembleChunks(dir, chunk.total);
      final att    = parseAttachmentFrame(framed);
      if (att == null) throw const FormatException('not an attachment');
      final fileBytes = await attachmentBytes(att); // unzips if needed
      final path      = await saveAttachmentBytes(att.name, fileBytes);
      ref = AttachmentInfo(
        kind: att.kind, name: att.name, mime: att.mime,
        size: fileBytes.length, path: path, durationMs: att.durationMs, album: att.album,
      ).toRef();
    } catch (_) {
      ref = '[could not receive file]';
    }

    await database.messagesDao.savePlaintext(id, ref);
    await SettingsService().removePendingTransfer(id);
    TransferProgress.finish(id);
    try { await dir.delete(recursive: true); } catch (_) {}

    _messageController.add(RelayMessage(
      from: from, messageId: id, ciphertext: '', sentAt: sentAt, queued: false,
      conversationId: conversationId,
    ));
    BadgeService.sync();

    final att = AttachmentInfo.fromRef(ref);
    if (contact != null && att != null) {
      final name = (contact.nickname?.isNotEmpty == true)
          ? contact.nickname!
          : from.substring(0, 8).toUpperCase();
      final what = attachmentPushPreview(kind: att.kind, name: att.name);
      final group = conversationId == from ? null : await database.groupsDao.getGroup(conversationId);
      final title = group?.name ?? name;
      final body = group == null ? what : '$name: $what';
      if (!AppLifecycleObserver.isInForeground) {
        try {
          await NotificationService().showMessageNotification(conversationId: conversationId, senderName: title, body: body);
        } catch (_) {}
      } else {
        _inApp(conversationId: conversationId, title: title, body: body, avatarId: group?.id ?? from, avatarName: title, group: group != null);
      }
    }
  }

  Future<void> _processIncoming(Map<String, dynamic> data, ServerLink? link) async {
    final from      = data['from']      as String?;
    final messageId = data['messageId'] as String?;
    final payload   = data['payload']   as String?;
    final sentAt    = data['sentAt']    as int?;
    final queued    = data['queued']    as bool? ?? false;

    if (from == null || messageId == null || payload == null || sentAt == null) return;
    // A live game note: only worth anything now. No receipt (the server keeps
    // nothing to resend) and no need to look for a copy already stored.
    final live = data['live'] == true;

    var contact = await database.contactsDao.getContact(from);
    // A message from PeerX itself: its chat is made the first time.
    if (contact == null && isPeerXNews(from)) contact = await ensurePeerXContact(cachedKey(from));
    final status  = contact?.status;

    // Blocked peers get silence. Removed peers get told we're not their
    // contact, so their app can send a new request. Either way, confirm
    // receipt so the relay forgets the message.
    if (status == 'blocked') {
      if (!live) _sendReceipt(messageId, link);
      return;
    }
    if (status == 'removed') {
      if (!live) _sendReceipt(messageId, link);
      _sendNotContact(from, messageId);
      return;
    }

    // Duplicate (relay re-sent it after a reconnect): just confirm again.
    if (!live && await database.messagesDao.messageExists(messageId)) {
      if (!live) _sendReceipt(messageId, link);
      return;
    }

    // Decrypt using stored contact key. The result is either text or an
    // attachment (photo, video, file), which we save to disk.
    String plaintext;
    var isAttachment = false;
    ChunkFrame? chunk;
    try {
      // A note from this phone to itself ("Call me").
      final peerKey = (from == _identity.deviceId ? _identity.publicKey : null) ??
          contact?.publicKey ??
          _keyCache[from] ??
          await database.groupsDao.keyForMember(from);
      if (peerKey == null) {
        plaintext = '[key not available]';
      } else {
        final sharedSecret = await _crypto.deriveSharedSecret(
          _identity.keyPair,
          peerKey,
        );
        final bytes = await _crypto.decryptBytes(payload, sharedSecret);
        chunk = parseChunkFrame(bytes);
        final att = chunk == null ? parseAttachmentFrame(bytes) : null;
        if (chunk != null) {
          plaintext = ''; // handled below
        } else if (att != null) {
          final fileBytes = await attachmentBytes(att); // unzips if needed
          final path = await saveAttachmentBytes(att.name, fileBytes);
          plaintext = AttachmentInfo(
            kind: att.kind,
            name: att.name,
            mime: att.mime,
            size: fileBytes.length,
            path: path,
            album: att.album,
          ).toRef();
          isAttachment = true;
        } else {
          try {
            plaintext = utf8.decode(bytes);
          } on FormatException catch (e, st) {
            // It decrypted, but it is neither text nor a file this app knows:
            // something from a newer app. Not a broken message, so it is not
            // shown in the chat; it is only noted in the error log.
            ErrorLog.note('receive-unknown', e, st);
            if (!live) _sendReceipt(messageId, link);
            return;
          }
        }
      }
    } catch (e, st) {
      ErrorLog.note('receive', e, st);
      plaintext = '[could not decrypt]';
    }

    // One piece of a file being sent to us.
    if (chunk != null) {
      if (!live) _sendReceipt(messageId, link);
      await _handleChunk(from: from, chunk: chunk, contact: contact, sentAt: sentAt);
      return;
    }

    // Phone-to-phone signals ride inside normal messages; act on them and
    // never store them as chat.
    if (isControlMessage(plaintext)) {
      if (!live) _sendReceipt(messageId, link);
      if (isTypingSignal(plaintext)) {
        _typingController.add(TypingEvent(from));
        return;
      }
      await _dispatchControl(from, plaintext);
      if (!AppLifecycleObserver.isInForeground) await _alertControl(from, plaintext);
      return;
    }

    // A message to a group we're in: file it under the group, and use the id
    // every member shares so repeats and replies line up.
    var conversationId = from;
    var logicalId      = messageId;
    Group? group;
    final inGroup = parseGroupMessage(plaintext);
    if (inGroup != null) {
      group = await database.groupsDao.getGroup(inGroup.groupId);
      if (group == null ||
          group.status != 'active' ||
          !await database.groupsDao.isMember(inGroup.groupId, from)) {
        if (!live) _sendReceipt(messageId, link); // not ours to show
        return;
      }
      conversationId = inGroup.groupId;
      logicalId      = inGroup.messageId;
      plaintext      = inGroup.text;
      if (await database.messagesDao.messageExists(logicalId)) {
        if (!live) _sendReceipt(messageId, link);
        return;
      }
    }

    // Save to DB. If this fails we deliberately don't confirm, so the relay
    // sends it again next time.
    try {
      await database.messagesDao.insertMessage(MessagesCompanion(
        conversationId: Value(conversationId),
        fromId:         Value(from),
        // Attachments live on disk; don't also keep megabytes in the database.
        ciphertext:     Value(isAttachment ? '' : payload),
        plaintext:      Value(plaintext),
        sentAt:         Value(sentAt),
        delivered:      Value(true),
        read:           Value(false),
        messageId:      Value(logicalId),
        isQueued:       Value(queued),
      ));
    } catch (_) {
      return;
    }
    if (!live) _sendReceipt(messageId, link);
    unawaited(LiveLocation.instance.cardArrived(conversationId, from, logicalId, plaintext));
    if (group == null) unawaited(ReceivedInvites.arrived(from, plaintext));
    unawaited(WalletService.instance.onIncomingMessage(from, logicalId, plaintext));

    // Let an open chat scroll and mark it read.
    _messageController.add(RelayMessage(
      from:           from,
      messageId:      logicalId,
      ciphertext:     payload,
      sentAt:         sentAt,
      queued:         queued,
      conversationId: conversationId,
    ));

    // A saved contact's chat comes back as soon as they write to you.
    if (group == null && (status == 'saved' || status == 'hidden')) {
      await database.contactsDao.setStatus(from, 'active');
    }

    BadgeService.sync();

    // A group message: the notification is titled with the group.
    if (group != null) {
      if (!plaintext.startsWith('[')) {
        final who = await displayNameOf(from);
        if (!AppLifecycleObserver.isInForeground) {
          try {
            await NotificationService().showMessageNotification(
              conversationId: conversationId,
              senderName:     group.name,
              body:           '$who: ${messagePreview(plaintext)}',
            );
          } catch (_) {}
        } else if (!queued) {
          _inApp(conversationId: conversationId, title: group.name, body: '$who: ${messagePreview(plaintext)}', avatarId: group.id, avatarName: group.name, group: true);
        }
      }
      return;
    }

    // Show a local notification only when the app is in the background
    // A PeerZ invite card, with those turned off in PeerZ settings.
    final quietInvite = plaintext.startsWith(pzNudgePrefix) && (PeerZ.instance.quietKinds.contains('invite') || !PeerZ.instance.enabled || !PeerZ.instance.notifications);
    if (contact != null && !quietInvite) {
      final name = (contact.nickname?.isNotEmpty == true)
          ? contact.nickname!
          : from.substring(0, 8).toUpperCase();
      final readable = !plaintext.startsWith('[');
      final body = readable ? messagePreview(plaintext) : 'New message';
      if (!AppLifecycleObserver.isInForeground) {
        try {
          await NotificationService().showMessageNotification(
            conversationId: from,
            senderName:     name,
            body:           body,
          );
        } catch (_) {}
      } else if (!queued) {
        _inApp(conversationId: from, title: name, body: body, avatarId: from, avatarName: name);
      }
    }
  }

  void _handlePresence(Map<String, dynamic> data, ServerLink link) {
    final peerId    = data['peerId']    as String?;
    final online    = data['online']    as bool?;
    final publicKey = data['publicKey'] as String?;

    if (peerId == null || online == null) return;
    if (publicKey != null) _cacheKey(peerId, publicKey);

    final wasOnline = isOnline(peerId);
    final via = _onlineVia.putIfAbsent(peerId, () => <String>{});
    if (online) {
      via.add(link.url);
    } else {
      via.remove(link.url);
    }
    if (via.isEmpty) _onlineVia.remove(peerId);
    final nowOnline = isOnline(peerId);
    if (!nowOnline && wasOnline) {
      unawaited(SettingsService().setLastSeen(peerId, DateTime.now().millisecondsSinceEpoch));
    }
    if (nowOnline == wasOnline && publicKey == null) return; // another server said the same
    if (online) {
      unawaited(ProfileSharing.instance.maybeSend(peerId));
      unawaited(ServerSharing.instance.maybeSend(peerId));
      unawaited(CallAvailability.instance.maybeSend(peerId));
      unawaited(WalletService.instance.maybeSend(peerId));
      final waiting = _pendingSeen.remove(peerId);
      if (waiting != null) {
        _lastSeenSent[peerId] = waiting;
        unawaited(sendEncryptedText(peerId, seenSignal(waiting)));
      }
    }
    _presenceController.add(PresenceEvent(
      peerId:    peerId,
      online:    nowOnline,
      publicKey: publicKey,
    ));
  }

  void _handleKeySync(Map<String, dynamic> data) {
    final peerId    = data['peerId']    as String?;
    final publicKey = data['publicKey'] as String?;
    if (peerId == null || publicKey == null) return;
    _cacheKey(peerId, publicKey);
  }

  /// Tells [to] (as a normal encrypted message) that we no longer have them
  /// as a contact and dropped [droppedMessageId].
  Future<void> _sendNotContact(String to, String droppedMessageId) async {
    try {
      final contact = await database.contactsDao.getContact(to);
      final key = contact?.publicKey;
      if (key == null || key == to) return; // no real key, can't encrypt
      final shared = await _crypto.deriveSharedSecret(_identity.keyPair, key);
      final ciphertext =
          await _crypto.encrypt(notContactSignal(droppedMessageId), shared);
      await sendMessage(to: to, ciphertext: ciphertext);
    } catch (_) {}
  }

  /// The other side no longer has us as a contact, so they dropped our
  /// message. Remember it, and ask to be added again.
  Future<void> _handleNotContact(String from, String dropped) async {
    final contact = await database.contactsDao.getContact(from);
    if (contact == null ||
        contact.status == 'removed' ||
        contact.status == 'blocked') {
      return;
    }

    await SettingsService().addPendingResend(from, dropped);

    // One fresh request per few minutes is plenty.
    final now  = DateTime.now().millisecondsSinceEpoch;
    final last = _lastReRequest[from] ?? 0;
    if (now - last < 5 * 60 * 1000) return;
    _lastReRequest[from] = now;

    await sendAddRequest(from);
    _reRequestController.add(ReRequestEvent(from));
  }

  /// Names arrive from other devices; keep them short and plain.
  String? _cleanName(dynamic raw) {
    if (raw is! String) return null;
    final n = raw.replaceAll(RegExp(r'[\u0000-\u001F]'), '').trim();
    if (n.isEmpty) return null;
    return n.length > 40 ? n.substring(0, 40) : n;
  }

  void _handleAddRequest(Map<String, dynamic> data, ServerLink link) {
    final from      = data['from']      as String?;
    final requestId = data['requestId'] as String?;
    if (from == null || requestId == null) return;

    final messageId = data['messageId'] as String?;
    if (messageId != null) _sendReceipt(messageId, link);

    final reqKey = data['publicKey'] as String?;
    if (reqKey != null) _cacheKey(from, reqKey);
    _learnServers(from, data['servers']);

    _addRequestController.add(AddRequestEvent(
      fromDeviceId: from,
      requestId:    requestId,
      displayName:  _cleanName(data['displayName']),
    ));
  }

  void _handleAddResponse(Map<String, dynamic> data, ServerLink link) {
    final from      = data['from']      as String?;
    final requestId = data['requestId'] as String?;
    final accepted  = data['accepted']  as bool?;
    final publicKey = data['publicKey'] as String?;

    if (from == null || requestId == null || accepted == null) return;
    if (publicKey != null) _cacheKey(from, publicKey);
    _learnServers(from, data['servers']);

    final messageId = data['messageId'] as String?;
    if (messageId != null) _sendReceipt(messageId, link);

    _addResponseController.add(AddResponseEvent(
      fromDeviceId: from,
      requestId:    requestId,
      accepted:     accepted,
      displayName:  _cleanName(data['displayName']),
    ));
  }

  // ── Flush Queue ───────────────────────────────────────────────────────────

  void _flushQueue() {
    for (final msg in _msgQueue.all) {
      final link = _routeFor(msg.to);
      if (link == null || !link.connected) continue; // waits for its server
      // A message already waiting on an answer is left alone.
      if (_ackTimers.containsKey(msg.messageId)) continue;
      if (msg.retries > 12) continue;
      msg.retries++;
      link.send(msg.envelope);
      _startAckTimer(
        messageId: msg.messageId,
        to:        msg.to,
        envelope:  msg.envelope,
        link:      link,
      );
    }
  }
}

/// A piece of an outgoing file, kept until the relay confirms it so it can be
/// sent again if the connection drops.
class _Piece {
  final String id;
  final String ciphertext;
  _Piece(this.id, this.ciphertext);
}


/// Lets only a few jobs run at once; the rest wait their turn in order.
class _Gate {
  int _active = 0;
  final _waiting = <Completer<void>>[];

  Future<T> run<T>(int limit, Future<T> Function() job) async {
    if (_active >= limit) {
      final c = Completer<void>();
      _waiting.add(c);
      await c.future; // the slot of the job that just finished is handed over
    } else {
      _active++;
    }
    try {
      return await job();
    } finally {
      if (_waiting.isNotEmpty && _active <= AppPrefs.instance.recvBatch) {
        _waiting.removeAt(0).complete();
      } else {
        _active--;
      }
    }
  }
}
