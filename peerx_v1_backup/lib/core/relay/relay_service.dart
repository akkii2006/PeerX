import 'dart:async';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'dart:convert';
import 'dart:io'
    show
        ConnectionTask,
        Directory,
        File,
        HttpClient,
        InternetAddress,
        InternetAddressType,
        Platform,
        SecureSocket,
        Socket;
import 'dart:typed_data';
import 'dart:math';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status;
import 'package:drift/drift.dart' show Value;
import '../identity/identity_service.dart';
import '../crypto/crypto_service.dart';
import '../notifications/push_service.dart';
import '../notifications/notification_service.dart';
import '../settings/settings_service.dart';
import '../badge/badge_service.dart';
import '../../data/db/database.dart';
import 'message_queue.dart';
import 'control_messages.dart';
import '../attachments/attachment.dart';
import '../attachments/transfer.dart';
import '../messages/group_protocol.dart';
import '../messages/reply.dart';
import '../messages/erase.dart';
import '../messages/marks.dart';
import '../messages/group_events.dart';
import '../profile/avatar_store.dart';
import '../calls/call_service.dart';
import 'package:peerx/main.dart' show AppLifecycleObserver;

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

  static const relayUrl     = 'wss://peerx-relay.tailef5b81.ts.net';
  static String get httpUrl => relayUrl.replaceFirst('wss://', 'https://');
  static const _ackTimeout  = Duration(seconds: 5);

  final _identity = IdentityService();
  final _crypto   = CryptoService();
  final _msgQueue = MessageQueue();
  final _uuid     = const Uuid();

  WebSocketChannel? _channel;

  // Connection attempts that haven't been heard from yet. The relay's public
  // name points at several entry servers and one is sometimes stuck, so we try
  // them in a staggered race and keep whichever answers first.
  int  _attemptGen = 0;
  final _pending    = <WebSocketChannel>[];
  final _candidates = <InternetAddress?>[];
  Timer? _raceTimer;
  int    _addrRotation = 0;

  Timer?            _reconnectTimer;
  Timer?            _heartbeatTimer;
  Timer?            _connectWatchdog;

  DateTime _lastRx      = DateTime.now();
  final _online         = <String, bool>{};
  final _lastReRequest  = <String, int>{};
  final _lastTypingSent = <String, int>{};

  bool _connected       = false;
  bool _intentionalStop = false;
  int  _reconnectDelay  = 1;

  // Set when the relay's challenge arrives; consumed by the first handshake.
  String? _challengeNonce;
  String? _challengeServerKey;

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
    _tryConnect();
  }

  Future<void> _tryConnect() async {
    if (_intentionalStop) return;
    final gen = ++_attemptGen;
    _closeAttempts();

    // Find every entry server behind the relay's name.
    var addrs = <InternetAddress>[];
    try {
      addrs = await InternetAddress.lookup(Uri.parse(relayUrl).host)
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
    if (gen != _attemptGen || _intentionalStop) return;

    final ordered = [
      ...addrs.where((a) => a.type == InternetAddressType.IPv4),
      ...addrs.where((a) => a.type != InternetAddressType.IPv4),
    ].take(4).toList();
    // Start somewhere different each time, so a bad first entry isn't always
    // the one we wait on.
    if (ordered.length > 1) {
      final r = _addrRotation++ % ordered.length;
      ordered.setAll(0, [...ordered.sublist(r), ...ordered.sublist(0, r)]);
    }
    _candidates
      ..clear()
      ..addAll(ordered.isEmpty ? <InternetAddress?>[null] : ordered);

    _lastRx = DateTime.now();
    _startNextCandidate(gen);

    // If the first doesn't answer promptly, race the next one against it.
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
      if (gen == _attemptGen && !_connected) _forceReconnect();
    });
  }

  void _startNextCandidate(int gen) {
    if (_candidates.isEmpty || gen != _attemptGen) return;
    final ip = _candidates.removeAt(0);
    try {
      final uri = Uri.parse(relayUrl);
      final channel = IOWebSocketChannel.connect(
        uri,
        customClient: ip == null ? null : _clientFor(ip, uri.host),
        connectTimeout: const Duration(seconds: 10),
      );
      _pending.add(channel);

      channel.stream.listen(
        (d) {
          if (gen != _attemptGen) return;
          if (identical(channel, _channel)) {
            _onData(d);
          } else if (_channel == null && _pending.contains(channel)) {
            // First to hear back from the relay wins.
            _promote(channel, ip);
            _onData(d);
          }
        },
        onDone:  () => _attemptEnded(channel, gen),
        onError: (_) => _attemptEnded(channel, gen),
        cancelOnError: false,
      );
      // A connection that fails before any data reports it here.
      channel.ready.catchError((_) => _attemptEnded(channel, gen));
    } catch (_) {
      _attemptFailedToStart(gen);
    }
  }

  void _promote(WebSocketChannel winner, InternetAddress? ip) {
    _channel = winner;
    _lastRx  = DateTime.now();
    _raceTimer?.cancel();
    _candidates.clear();
    for (final other in List.of(_pending)) {
      if (!identical(other, winner)) {
        try { other.sink.close(status.goingAway); } catch (_) {}
      }
    }
    _pending.clear();
    print('[relay] connected via ${ip?.address ?? 'default route'}');
  }

  void _attemptEnded(WebSocketChannel channel, int gen) {
    if (gen != _attemptGen) return;
    if (identical(channel, _channel)) {
      _onDone(); // the live connection closed
      return;
    }
    if (!_pending.remove(channel)) return; // already dealt with
    if (_channel != null) return;          // another attempt already won
    if (_candidates.isNotEmpty) {
      _startNextCandidate(gen);            // try the next one right away
    } else if (_pending.isEmpty) {
      _raceTimer?.cancel();
      _connectWatchdog?.cancel();
      _onDone();                           // all failed: back off and retry
    }
  }

  void _attemptFailedToStart(int gen) {
    if (gen != _attemptGen) return;
    if (_candidates.isNotEmpty) {
      _startNextCandidate(gen);
    } else if (_pending.isEmpty && _channel == null) {
      _scheduleReconnect();
    }
  }

  void _closeAttempts() {
    _raceTimer?.cancel();
    _candidates.clear();
    for (final c in List.of(_pending)) {
      try { c.sink.close(status.goingAway); } catch (_) {}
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
          raw?.destroy(); // a stalled entry server: don't leave it open
          throw TimeoutException('secure connection timed out');
        });
        return Future.value(ConnectionTask.fromSocket(secure, () => raw?.destroy()));
      };
  }

  void _forceReconnect() {
    _attemptGen++; // late callbacks from the old attempts are ignored
    _closeAttempts();
    final ch = _channel;
    _channel = null;
    try { ch?.sink.close(status.goingAway); } catch (_) {}
    _onDone();
  }

  // ── Disconnect ────────────────────────────────────────────────────────────

  void disconnect() {
    _intentionalStop = true;
    _cleanup();
    _markAllOffline();
  }

  /// App moved to the background: close cleanly so the relay marks us offline
  /// immediately and starts pushing to the phone instead of a frozen socket.
  Future<void> suspend() async {
    // A call in progress keeps the link so hanging up still reaches them.
    if (CallService().inCall) return;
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

  /// App is back: reconnect right away, skipping any backoff.
  void resume() {
    _intentionalStop = false;
    _startLastSeenTimer();
    _reconnectDelay  = 1;
    _reconnectTimer?.cancel();
    if (_connected && _channel != null) {
      // Probably still alive; a ping both tests it and refreshes presence.
      _send({
        'type':      'ping',
        'from':      _identity.deviceId,
        'messageId': _uuid.v4(),
        'sentAt':    DateTime.now().millisecondsSinceEpoch,
      });
      _lastRx = DateTime.now().subtract(const Duration(seconds: 20));
      return;
    }
    _cleanup();
    _tryConnect();
  }

  /// Re-send the handshake so the relay picks up contact-list or push-token
  /// changes without waiting for the next reconnect.
  Future<void> refreshSubscriptions() async {
    if (_connected) await _sendHandshake();
  }

  void _markAllOffline() {
    final ids = _online.entries.where((e) => e.value).map((e) => e.key).toList();
    _online.clear();
    for (final id in ids) {
      _presenceController.add(PresenceEvent(peerId: id, online: false));
    }
  }

  Timer? _lastSeenTimer;

  void _startLastSeenTimer() {
    _lastSeenTimer?.cancel();
    _lastSeenTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_connected && !_intentionalStop) unawaited(_sendLastSeen(everyone: false));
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
    if (!_connected) return;
    _send({
      'type':      'privacy',
      'from':      _identity.deviceId,
      'payload':   SettingsService().showLastSeen ? 'show' : 'hide',
      'messageId': _uuid.v4(),
      'sentAt':    DateTime.now().millisecondsSinceEpoch,
    });
  }

  bool isOnline(String peerId) => _online[peerId] ?? false;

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
    _attemptGen++;
    _closeAttempts();
    _reconnectTimer?.cancel();
    _heartbeatTimer?.cancel();
    _lastSeenTimer?.cancel();
    _connectWatchdog?.cancel();
    // Cancel all pending ack timers
    for (final t in _ackTimers.values) t.cancel();
    _ackTimers.clear();
    _channel?.sink.close(status.goingAway);
    _channel   = null;
    _connected = false;
  }

  // ── Handshake ─────────────────────────────────────────────────────────────

  Future<void> _sendHandshake() async {
    final contacts   = await database.contactsDao.getHandshakeContacts();
    final contactIds = contacts.map((c) => c.deviceId).toList();
    final fcmToken   = PushService().fcmToken;

    // Only the first handshake on a connection answers the relay's challenge.
    String? proof;
    final nonce     = _challengeNonce;
    final serverKey = _challengeServerKey;
    if (nonce != null && serverKey != null) {
      _challengeNonce     = null;
      _challengeServerKey = null;
      proof = await _crypto.signChallenge(
        ourKeyPair:   _identity.keyPair,
        serverKeyB64: serverKey,
        nonce:        nonce,
        deviceId:     _identity.deviceId,
      );
    }

    _send({
      'type':      'handshake',
      'from':      _identity.deviceId,
      'messageId': _uuid.v4(),
      'sentAt':    DateTime.now().millisecondsSinceEpoch,
      'publicKey': _identity.publicKey,
      'payload':   jsonEncode(contactIds),
      'platform':  Platform.isIOS ? 'ios' : 'android',
      if (proof != null)    'proof':     proof,
      if (fcmToken != null) 'pushToken': fcmToken,
    });

    _startHeartbeat();
  }

  // ── Heartbeat ─────────────────────────────────────────────────────────────

  void _startHeartbeat() {
    if (_heartbeatTimer?.isActive == true) return;
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      // Every ping is answered; silence this long means the link is dead even
      // though the OS hasn't noticed (wifi switch, tunnel, sleeping radio).
      // Generous on purpose: the tunnel can stall for several seconds, and a
      // needless reconnect costs more than waiting.
      if (_connected &&
          DateTime.now().difference(_lastRx) > const Duration(seconds: 30)) {
        print('[relay] no traffic for 30s, reconnecting');
        _forceReconnect();
        return;
      }
      _send({
        'type':      'ping',
        'from':      _identity.deviceId,
        'messageId': _uuid.v4(),
        'sentAt':    DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  // ── Send ──────────────────────────────────────────────────────────────────

  void _send(Map<String, dynamic> data) {
    try {
      _channel?.sink.add(jsonEncode(data));
    } catch (_) {}
  }

  // ── Send Message ──────────────────────────────────────────────────────────

  Future<String> sendMessage({
    required String to,
    required String ciphertext,
    String? messageId,
    bool ring = false,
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
    };

    if (_connected) {
      _send(envelope);
      _startAckTimer(
        messageId: messageId!,
        to:        to,
        envelope:  envelope,
      );
    } else {
      _msgQueue.enqueue(PendingMessage(
        messageId: messageId!,
        to:        to,
        envelope:  envelope,
        retries:   0,
      ));
    }

    return messageId!;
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
      {String? messageId, bool ring = false}) async {
    try {
      final key    = await _keyForSending(peerId);
      final shared = await _crypto.deriveSharedSecret(_identity.keyPair, key);
      final cipher = await _crypto.encrypt(plaintext, shared);
      return await sendMessage(to: peerId, ciphertext: cipher, messageId: messageId, ring: ring);
    } catch (_) {
      return null;
    }
  }

  /// Who a conversation's messages go to: the other person, or the group's
  /// members other than us.
  Future<({bool isGroup, List<String> peers})> audienceOf(String conversationId) async {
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
  String? _announcedName(String deviceId) {
    final n = SettingsService().peerName(deviceId);
    return (n == null || n.trim().isEmpty) ? null : n.trim();
  }

  /// Who to call [id] in a group note on this phone: your nickname, the name
  /// they announced, the group's name for them, or the start of their ID.
  Future<String> _memberLabel(String id, String? fromGroup) async {
    final contact = await database.contactsDao.getContact(id);
    if (contact?.nickname?.isNotEmpty == true) return contact!.nickname!;
    return _announcedName(id) ?? fromGroup ?? id.substring(0, 8).toUpperCase();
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
        GroupMemberInfo(c.deviceId, c.publicKey, _announcedName(c.deviceId)),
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
                : _announcedName(m.deviceId),
          ),
      for (final c in add)
        if (c.publicKey != c.deviceId && !current.any((m) => m.deviceId == c.deviceId))
          GroupMemberInfo(c.deviceId, c.publicKey, _announcedName(c.deviceId)),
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
  }) async {
    const failed = (ok: false, delivered: false);

    final peerKey = await _keyForSending(peerId);
    final shared  = await _crypto.deriveSharedSecret(_identity.keyPair, peerKey);

    final framed = frameAttachment(
      kind: kind, name: name, mime: mime, data: wireData,
      compressed: compressed, originalSize: originalSize, durationMs: durationMs,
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
        await sendMessage(to: peerId, ciphertext: p.ciphertext, messageId: p.id);
      }
      return false;
    }

    for (final frame in frames) {
      while (inFlight.length >= _chunkWindow) {
        if (!await settle(inFlight.removeAt(0))) return failed;
        acked++;
        onProgress(acked / total);
      }
      if (!await _waitConnected(const Duration(seconds: 60))) return failed;
      final ciphertext = await _crypto.encryptBytes(frame, shared);
      final id = await sendMessage(to: peerId, ciphertext: ciphertext);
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
  }) {
    _ackTimers[messageId]?.cancel();
    // Roughly 100 KB/s of headroom, so a big attachment isn't declared lost
    // while it is still uploading.
    final payloadLen = (envelope['payload'] as String?)?.length ?? 0;
    final wait = _ackTimeout + Duration(milliseconds: payloadLen ~/ 100);
    _ackTimers[messageId] = Timer(wait, () {
      _ackTimers.remove(messageId);
      // Only re-queue if we haven't gotten a delivered ack
      // and we're still connected (if disconnected, _onDone handles it)
      if (_connected) {
        print('[relay] ack timeout for $messageId, re-queuing');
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

  Future<void> sendAddRequest(String toDeviceId) async {
    _send({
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
    _send({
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

  void _sendReceipt(String messageId) {
    _send({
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

    _send({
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
      print('[relay] key for $peerId changed, keeping pinned key');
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

  void _onData(dynamic raw) {
    _lastRx = DateTime.now();
    try {
      final data = jsonDecode(raw as String) as Map<String, dynamic>;
      final type = data['type'] as String?;

      switch (type) {
        case 'challenge':    _handleChallenge(data);
        case 'ack':          _handleAck(data);
        case 'message':      _handleIncomingMessage(data);
        case 'presence':     _handlePresence(data);
        case 'key_sync':     _handleKeySync(data);
        case 'add_request':  _handleAddRequest(data);
        case 'add_response': _handleAddResponse(data);
        case 'pong':         break;
        case 'error':        break;
        default:             break;
      }
    } catch (_) {}
  }

  void _handleChallenge(Map<String, dynamic> data) {
    _challengeNonce     = data['nonce']     as String?;
    _challengeServerKey = data['serverKey'] as String?;
    if (_challengeNonce != null && _challengeServerKey != null) {
      _sendHandshake();
    }
  }

  void _handleAck(Map<String, dynamic> data) {
    if (!_connected) {
      _connectWatchdog?.cancel();
      _connected      = true;
      _reconnectDelay = 1;
      _connectedController.add(true);
      syncPrivacy();
      _startLastSeenTimer();
      _flushQueue();
    }

    final messageId = data['messageId'] as String?;
    final delivered = data['delivered'] as bool? ?? false;

    if (messageId != null) {
      _noteAck(messageId, delivered);
      // Cancel the ack timer, we got a response
      _ackTimers[messageId]?.cancel();
      _ackTimers.remove(messageId);

      // The relay has it either way (delivered now, or queued for later).
      _msgQueue.remove(messageId);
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
  void _handleIncomingMessage(Map<String, dynamic> data) async {
    // Activity counts at the time it was sent, so a note that waited in the
    // relay's queue doesn't look like it just happened.
    final from = data['from'];
    final sent = data['sentAt'];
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
        await _processIncoming(data);
      } finally {
        done.complete();
      }
      return;
    }
    await _processIncoming(data);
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
          await _completeTransfer(from: from, chunk: chunk, dir: dir, contact: contact, sentAt: sentAt, conversationId: conversationId);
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
        size: fileBytes.length, path: path, durationMs: att.durationMs,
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

    if (!AppLifecycleObserver.isInForeground && contact != null && !ref.startsWith('[')) {
      final name = (contact.nickname?.isNotEmpty == true)
          ? contact.nickname!
          : from.substring(0, 8).toUpperCase();
      try {
        await NotificationService().showMessageNotification(
          conversationId: from, senderName: name, body: messagePreview(ref),
        );
      } catch (_) {}
    }
  }

  Future<void> _processIncoming(Map<String, dynamic> data) async {
    final from      = data['from']      as String?;
    final messageId = data['messageId'] as String?;
    final payload   = data['payload']   as String?;
    final sentAt    = data['sentAt']    as int?;
    final queued    = data['queued']    as bool? ?? false;

    if (from == null || messageId == null || payload == null || sentAt == null) return;

    final contact = await database.contactsDao.getContact(from);
    final status  = contact?.status;

    // Blocked peers get silence. Removed peers get told we're not their
    // contact, so their app can send a new request. Either way, confirm
    // receipt so the relay forgets the message.
    if (status == 'blocked') {
      _sendReceipt(messageId);
      return;
    }
    if (status == 'removed') {
      _sendReceipt(messageId);
      _sendNotContact(from, messageId);
      return;
    }

    // Duplicate (relay re-sent it after a reconnect): just confirm again.
    if (await database.messagesDao.messageExists(messageId)) {
      _sendReceipt(messageId);
      return;
    }

    // Decrypt using stored contact key. The result is either text or an
    // attachment (photo, video, file), which we save to disk.
    String plaintext;
    var isAttachment = false;
    ChunkFrame? chunk;
    try {
      final peerKey = contact?.publicKey ??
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
          ).toRef();
          isAttachment = true;
        } else {
          plaintext = utf8.decode(bytes);
        }
      }
    } catch (_) {
      plaintext = '[could not decrypt]';
    }

    // One piece of a file being sent to us.
    if (chunk != null) {
      _sendReceipt(messageId);
      await _handleChunk(from: from, chunk: chunk, contact: contact, sentAt: sentAt);
      return;
    }

    // Phone-to-phone signals ride inside normal messages; act on them and
    // never store them as chat.
    if (isControlMessage(plaintext)) {
      _sendReceipt(messageId);
      if (isTypingSignal(plaintext)) {
        _typingController.add(TypingEvent(from));
        return;
      }
      await _dispatchControl(from, plaintext);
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
        _sendReceipt(messageId); // not ours to show
        return;
      }
      conversationId = inGroup.groupId;
      logicalId      = inGroup.messageId;
      plaintext      = inGroup.text;
      if (await database.messagesDao.messageExists(logicalId)) {
        _sendReceipt(messageId);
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
    _sendReceipt(messageId);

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
      if (!AppLifecycleObserver.isInForeground && !plaintext.startsWith('[')) {
        final who = await displayNameOf(from);
        try {
          await NotificationService().showMessageNotification(
            conversationId: conversationId,
            senderName:     group.name,
            body:           '$who: ${messagePreview(plaintext)}',
          );
        } catch (_) {}
      }
      return;
    }

    // Show a local notification only when the app is in the background
    if (!AppLifecycleObserver.isInForeground && contact != null) {
      final name = (contact.nickname?.isNotEmpty == true)
          ? contact.nickname!
          : from.substring(0, 8).toUpperCase();
      final readable = !plaintext.startsWith('[');
      try {
        await NotificationService().showMessageNotification(
          conversationId: from,
          senderName:     name,
          body:           readable ? messagePreview(plaintext) : 'New message',
        );
      } catch (_) {}
    }
  }

  void _handlePresence(Map<String, dynamic> data) {
    final peerId    = data['peerId']    as String?;
    final online    = data['online']    as bool?;
    final publicKey = data['publicKey'] as String?;

    if (peerId == null || online == null) return;
    if (publicKey != null) _cacheKey(peerId, publicKey);

    final wasOnline = _online[peerId] ?? false;
    _online[peerId] = online;
    if (!online && wasOnline) {
      unawaited(SettingsService().setLastSeen(peerId, DateTime.now().millisecondsSinceEpoch));
    }
    if (online) {
      final waiting = _pendingSeen.remove(peerId);
      if (waiting != null) {
        _lastSeenSent[peerId] = waiting;
        unawaited(sendEncryptedText(peerId, seenSignal(waiting)));
      }
    }
    _presenceController.add(PresenceEvent(
      peerId:    peerId,
      online:    online,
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

  void _handleAddRequest(Map<String, dynamic> data) {
    final from      = data['from']      as String?;
    final requestId = data['requestId'] as String?;
    if (from == null || requestId == null) return;

    final messageId = data['messageId'] as String?;
    if (messageId != null) _sendReceipt(messageId);

    final reqKey = data['publicKey'] as String?;
    if (reqKey != null) _cacheKey(from, reqKey);

    _addRequestController.add(AddRequestEvent(
      fromDeviceId: from,
      requestId:    requestId,
      displayName:  _cleanName(data['displayName']),
    ));
  }

  void _handleAddResponse(Map<String, dynamic> data) {
    final from      = data['from']      as String?;
    final requestId = data['requestId'] as String?;
    final accepted  = data['accepted']  as bool?;
    final publicKey = data['publicKey'] as String?;

    if (from == null || requestId == null || accepted == null) return;
    if (publicKey != null) _cacheKey(from, publicKey);

    final messageId = data['messageId'] as String?;
    if (messageId != null) _sendReceipt(messageId);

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
      _send(msg.envelope);
      // Start ack timer for each flushed message
      _startAckTimer(
        messageId: msg.messageId,
        to:        msg.to,
        envelope:  msg.envelope,
      );
    }
  }

  // ── Reconnect ─────────────────────────────────────────────────────────────

  void _onDone() {
    _connected = false;
    _heartbeatTimer?.cancel();
    _connectWatchdog?.cancel();
    _connectedController.add(false);
    _markAllOffline();

    // Cancel all ack timers, messages will be re-queued via _msgQueue
    // on reconnect since they were already added to the queue
    for (final t in _ackTimers.values) t.cancel();
    _ackTimers.clear();

    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_intentionalStop) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: _reconnectDelay), () {
      // Short cap: the relay is a single cheap endpoint, and a long wait
      // here just looks like "offline" to the user.
      _reconnectDelay = min(_reconnectDelay * 2, 5);
      _tryConnect();
    });
  }
}

/// A piece of an outgoing file, kept until the relay confirms it so it can be
/// sent again if the connection drops.
class _Piece {
  final String id;
  final String ciphertext;
  _Piece(this.id, this.ciphertext);
}
