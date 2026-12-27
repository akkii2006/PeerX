import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:battery_plus/battery_plus.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import '../../data/db/database.dart';
import '../identity/identity_service.dart';
import '../people/people.dart';
import '../relay/control_messages.dart';
import '../relay/relay_service.dart';
import '../settings/app_prefs.dart';
import '../settings/settings_service.dart';
import '../share/send_shared.dart';
import 'location_card.dart';

/// A live position update: phone to phone, encrypted, never stored on a
/// server and never queued for later.
final locationNotePrefix = '${controlPrefix}loc:';

class LivePos {
  final double lat;
  final double lon;
  final int at;
  const LivePos(this.lat, this.lon, this.at);
}

class _Share {
  final String messageId;
  final String chat;
  final int until; // 0: until I stop
  final int started;
  int sentAt = 0;
  _Share(this.messageId, this.chat, this.until, this.started);
  Map<String, dynamic> toJson() => {'m': messageId, 'c': chat, 'u': until, 's': started};
}

/// Sharing my location in a chat, and the live locations others share.
///
/// Mine: the first message (the card) goes like any message. After that,
/// position updates go only to phones that are connected right now, and the
/// relay keeps none of them. When it ends, the card is changed to its last
/// spot and marked ended. How often, how exactly and for how long come from
/// You > Privacy > Location.
class LiveLocation extends ChangeNotifier {
  LiveLocation._();
  static final LiveLocation instance = LiveLocation._();

  static const _key = 'live_loc_v1';
  static const _minGap = Duration(seconds: 10);
  static const refreshGap = Duration(seconds: 30);

  final _theirs = <String, LivePos>{}; // card id -> latest position heard
  final _stoppedHere = <String>{}; // cards whose sender said stop
  final _mine = <String, _Share>{};
  final _refreshedBy = <String, int>{}; // "card|peer" -> when they last asked
  final _asked = <String, int>{}; // card -> when I last asked for a refresh
  final _viewing = <String>{}; // cards shown on my Lock Screen
  StreamSubscription<LivePos>? _sub;
  Timer? _tick;
  LivePos? _last;
  bool _loaded = false;
  bool _nativeHooked = false;

  // ── Hooks, replaced in tests ────────────────────────────────────────────

  static Future<LivePos?> Function() here = _here;
  static Stream<LivePos> Function() track = _track;
  static Future<String?> Function(String chat, String text, String id) sendText = (c, t, id) => sendTextTo(c, t, messageId: id);
  static Future<bool> Function(String peer, String text) sendLive = (p, t) => RelayService().sendLive(p, t);

  /// Before sending from the background: reconnects if the line dropped.
  static Future<bool> Function() ready = () => RelayService().readyForLocation();

  /// Sharing my live location right now (in any chat).
  bool get sharingNow {
    _load();
    return _mine.isNotEmpty;
  }
  static Future<int> Function() battery = () async {
    try {
      return await Battery().batteryLevel;
    } catch (_) {
      return 100;
    }
  };

  /// The phone's own side: Lock Screen activities, waking up after a
  /// swipe-away, the Stop button in a notification.
  static Future<Object?> Function(String method, [Object? args]) native = (m, [a]) async {
    try {
      return await const MethodChannel('peerx/place').invokeMethod<Object?>(m, a);
    } catch (_) {
      return null;
    }
  };

  static Future<String> Function(String chat) chatName = (chat) async {
    final g = await database.groupsDao.getGroup(chat);
    return g?.name ?? People.instance.nameOf(chat);
  };

  int _now() => DateTime.now().millisecondsSinceEpoch;

  // ── Settings (You > Privacy > Location) ─────────────────────────────────

  static AppPrefs get _p => AppPrefs.instance;
  static Duration get every => Duration(seconds: _p.d('locEvery').round().clamp(10, 120));
  static double get movedMetres => _p.d('locMoveM').clamp(10, 200);
  static bool get precise => _p.b('locPrecise');
  static int get maxHours => _p.d('locMaxHours').round(); // 0: no limit
  static int get batteryMin => _p.d('locBattery').round(); // 0: never pause
  static bool get keepAlive => _p.b('locKeepAlive');
  static bool get refreshAllowed => _p.b('locRefresh');
  static bool get lockScreen => _p.b('locLiveActivity');
  static bool get lockScreenViewing => _p.b('locViewerActivity');

  /// With "Precise location" off, my own position is rounded to about 1 km.
  static LivePos fuzz(LivePos p) => precise
      ? p
      : LivePos((p.lat * 100).roundToDouble() / 100, (p.lon * 100).roundToDouble() / 100, p.at);

  // ── Reading ─────────────────────────────────────────────────────────────

  /// The latest position for a card: what was heard live, else the card's own.
  LivePos positionOf(String messageId, LocationCard card) {
    final mine = _mine.containsKey(messageId) && _last != null ? fuzz(_last!) : null;
    final heard = _theirs[messageId];
    final cardPos = LivePos(card.lat, card.lon, card.at);
    final best = [cardPos, if (heard != null) heard, if (mine != null) mine]..sort((a, b) => b.at.compareTo(a.at));
    return best.first;
  }

  bool isMine(String messageId) => _mine.containsKey(messageId);

  /// Whether a live card is still going, as far as this phone knows.
  bool isActive(String messageId, LocationCard card) => card.activeAt(_now()) && !_stoppedHere.contains(messageId);

  /// The chats I'm sharing my location in right now.
  Set<String> get sharingIn => {for (final s in _mine.values) s.chat};

  /// My shares going now: card id and chat.
  List<({String messageId, String chat, int until})> get myShares => [
        for (final s in _mine.values) (messageId: s.messageId, chat: s.chat, until: s.until),
      ];

  String? mySessionIn(String chat) {
    for (final s in _mine.values) {
      if (s.chat == chat) return s.messageId;
    }
    return null;
  }

  // ── Permission and position ─────────────────────────────────────────────

  /// Asks for location if needed. Returns a line to show, or null if allowed.
  static Future<String?> Function() allow = _allow;

  static Future<String?> _allow() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return 'Turn on Location Services first';
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied) return 'Allow location to share it';
      if (p == LocationPermission.deniedForever) return 'Allow location for PeerX in Settings';
      return null;
    } catch (_) {
      return 'Could not get your location';
    }
  }

  /// iPhone: asks to upgrade to "Always", so sharing goes on when PeerX is
  /// closed. Returns always, whenInUse, denied or notDetermined.
  static Future<String> Function() askAlways = () async {
    if (!Platform.isIOS) return 'always';
    return (await native('askAlways')) as String? ?? 'whenInUse';
  };

  static Future<LivePos?> _here() async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
      return LivePos(p.latitude, p.longitude, p.timestamp.millisecondsSinceEpoch);
    } catch (_) {
      final p = await Geolocator.getLastKnownPosition();
      return p == null ? null : LivePos(p.latitude, p.longitude, DateTime.now().millisecondsSinceEpoch);
    }
  }

  static Stream<LivePos> _track() {
    final LocationSettings settings;
    if (Platform.isAndroid) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        intervalDuration: const Duration(seconds: 10),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Sharing location',
          notificationText: 'PeerX is sharing your live location',
          notificationChannelName: 'Live location',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    } else if (Platform.isIOS) {
      settings = AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        activityType: ActivityType.other,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: true,
      );
    } else {
      settings = const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 10);
    }
    return Geolocator.getPositionStream(locationSettings: settings)
        .map((p) => LivePos(p.latitude, p.longitude, p.timestamp.millisecondsSinceEpoch));
  }

  // ── Sending a spot or a place ───────────────────────────────────────────

  /// Sends a spot or a place (a restaurant, an address). Returns an error to
  /// show, or null. [mine] marks my own position, which "Precise location"
  /// off rounds.
  Future<String?> sendPlace(String chat, {required double lat, required double lon, String name = '', String address = '', bool mine = false}) async {
    final p = mine ? fuzz(LivePos(lat, lon, _now())) : LivePos(lat, lon, _now());
    final card = LocationCard(live: false, lat: p.lat, lon: p.lon, name: name, address: address, at: _now());
    return _sendCard(chat, card, const Uuid().v4());
  }

  Future<String?> _sendCard(String chat, LocationCard card, String id) async {
    final me = IdentityService().deviceId;
    if (chat == me) {
      // My own chat: kept on this phone only.
      await database.messagesDao.insertMessage(MessagesCompanion(
        conversationId: Value(chat),
        fromId: Value(me),
        ciphertext: const Value(''),
        plaintext: Value(card.encode()),
        sentAt: Value(_now()),
        delivered: const Value(true),
        read: const Value(true),
        messageId: Value(id),
        isQueued: const Value(false),
      ));
      return null;
    }
    return sendText(chat, card.encode(), id);
  }

  // ── Sharing live ────────────────────────────────────────────────────────

  /// Starts sharing my live location in [chat] for [length] (null: until I
  /// stop). One at a time per chat: a new one ends the old one.
  Future<String?> share(String chat, Duration? length) async {
    _load();
    _hookNative();
    final denied = await allow();
    if (denied != null) return denied;
    final pos = await here();
    if (pos == null) return 'Could not get your location';
    final old = mySessionIn(chat);
    if (old != null) await stop(old);
    final id = const Uuid().v4();
    final until = length == null ? 0 : _now() + length.inMilliseconds;
    final shown = fuzz(pos);
    final card = LocationCard(live: true, lat: shown.lat, lon: shown.lon, until: until, at: pos.at);
    _last = pos;
    final err = await _sendCard(chat, card, id);
    if (err != null) return err;
    _mine[id] = _Share(id, chat, until, _now())..sentAt = _now();
    await _save();
    _run();
    if (lockScreen) unawaited(native('liveStart', {'kind': 'share', 'id': id, 'name': await chatName(chat), 'until': until}));
    notifyListeners();
    return null;
  }

  /// Stops one of mine. The card keeps the last spot and says it ended.
  Future<void> stop(String messageId) async {
    _load();
    final s = _mine.remove(messageId);
    await _save();
    if (_mine.isEmpty) _halt();
    unawaited(native('liveEnd', {'id': messageId}));
    notifyListeners();
    if (s == null) return;
    final m = await database.messagesDao.getByMessageId(messageId);
    final card = LocationCard.parse(m?.plaintext);
    if (m == null || card == null) return;
    final last = _last == null ? LivePos(card.lat, card.lon, card.at) : fuzz(_last!);
    final ended = card.copy(lat: last.lat, lon: last.lon, at: last.at, stopped: true).encode();
    if (s.chat == IdentityService().deviceId) {
      await database.messagesDao.savePlaintext(messageId, ended);
      return;
    }
    // Phones that are connected hear it at once; the rest get the changed
    // card when they come back, like any edit.
    unawaited(_tell(s.chat, jsonEncode({'m': messageId, 's': 1})));
    await RelayService().editMessage(conversationId: s.chat, messageId: messageId, text: ended);
  }

  Future<void> stopAll() async {
    for (final s in List.of(_mine.values)) {
      await stop(s.messageId);
    }
  }

  void _run() {
    _sub ??= track().listen(_moveTo, onError: (_) {});
    _tick ??= Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_beat()));
    unawaited(native('keepAlive', {'on': keepAlive}));
  }

  void _halt() {
    _sub?.cancel();
    _sub = null;
    _tick?.cancel();
    _tick = null;
    unawaited(native('keepAlive', {'on': false}));
    // Held open in the background only for this: close it as usual now.
    unawaited(RelayService().locationStopped().catchError((_) {}));
  }

  /// "Keep sharing after closing PeerX" changed.
  void keepAliveChanged() {
    if (_mine.isNotEmpty) unawaited(native('keepAlive', {'on': keepAlive}));
  }

  void _moveTo(LivePos p) {
    final prev = _last;
    _last = p;
    notifyListeners();
    final far = prev == null || Geolocator.distanceBetween(prev.lat, prev.lon, p.lat, p.lon) >= movedMetres;
    if (!far) return;
    for (final s in _mine.values) {
      if (_now() - s.sentAt >= _minGap.inMilliseconds) unawaited(_send(s));
    }
  }

  Future<void> _beat() async {
    final now = _now();
    for (final s in List.of(_mine.values)) {
      final cap = maxHours > 0 && s.until == 0 && now - s.started >= maxHours * 3600 * 1000;
      if ((s.until > 0 && now >= s.until) || cap) {
        await stop(s.messageId);
      } else if (now - s.sentAt >= every.inMilliseconds - 2000) {
        await _send(s);
      }
    }
  }

  Future<bool> _lowBattery() async {
    final min = batteryMin;
    if (min <= 0) return false;
    return await battery() < min;
  }

  Future<void> _send(_Share s, {bool force = false}) async {
    final p = _last;
    if (p == null) return;
    if (!force && await _lowBattery()) return;
    // The position stream reports any move of 10 m or more, so with nothing
    // new from it I'm still here, as of now.
    final stamp = _now();
    s.sentAt = stamp;
    _last = LivePos(p.lat, p.lon, stamp);
    notifyListeners();
    final shown = fuzz(_last!);
    await _tell(s.chat, jsonEncode({'m': s.messageId, 'a': shown.lat, 'o': shown.lon, 't': stamp}));
    if (lockScreen) unawaited(native('liveUpdate', {'id': s.messageId, 'at': stamp}));
  }

  Future<void> _tell(String chat, String body) async {
    await ready().catchError((_) => false);
    final audience = await RelayService().audienceOf(chat);
    for (final peer in audience.peers) {
      unawaited(sendLive(peer, '$locationNotePrefix$body'));
    }
  }

  // ── Refresh ─────────────────────────────────────────────────────────────

  /// Asks the sender of a live card for where they are now. Returns false if
  /// asked too recently.
  Future<bool> askRefresh(Message m) async {
    final last = _asked[m.messageId] ?? 0;
    if (_now() - last < refreshGap.inMilliseconds) return false;
    _asked[m.messageId] = _now();
    await sendLive(m.fromId, '$locationNotePrefix${jsonEncode({'m': m.messageId, 'r': 1})}');
    return true;
  }

  bool canAskRefresh(String messageId) => _now() - (_asked[messageId] ?? 0) >= refreshGap.inMilliseconds;

  Future<void> _answerRefresh(String from, String id) async {
    final s = _mine[id];
    if (s == null || !refreshAllowed) return;
    // Only someone in that chat, and not more than once every 30 seconds.
    final audience = await RelayService().audienceOf(s.chat);
    if (!audience.peers.contains(from)) return;
    final k = '$id|$from';
    if (_now() - (_refreshedBy[k] ?? 0) < refreshGap.inMilliseconds) return;
    _refreshedBy[k] = _now();
    final fresh = await here();
    if (fresh != null) _last = fresh;
    await _send(s, force: true);
  }

  // ── Hearing others ──────────────────────────────────────────────────────

  /// A live note from [from]: a position, a stop, or (for my own card) a
  /// request to refresh. Only the card's own sender can move it.
  Future<void> receive(String from, String plaintext) async {
    try {
      final j = jsonDecode(plaintext.substring(locationNotePrefix.length)) as Map<String, dynamic>;
      final id = j['m'] as String;
      if (j['r'] == 1) {
        await _answerRefresh(from, id);
        return;
      }
      final m = await database.messagesDao.getByMessageId(id);
      final card = LocationCard.parse(m?.plaintext);
      if (m == null || card == null || !card.live || m.fromId != from) return;
      if (j['s'] == 1) {
        _stoppedHere.add(id);
        _endViewing(id);
      } else {
        final lat = (j['a'] as num).toDouble(), lon = (j['o'] as num).toDouble();
        if (lat.abs() > 90 || lon.abs() > 180) return;
        final at = (j['t'] as num?)?.toInt() ?? _now();
        // Never trust a time from the future.
        _theirs[id] = LivePos(lat, lon, at > _now() ? _now() : at);
        _asked.remove(id);
        if (_viewing.contains(id)) unawaited(native('liveUpdate', {'id': id, 'at': _theirs[id]!.at}));
      }
      notifyListeners();
    } catch (_) {}
  }

  /// A message arrived or changed: a live card from someone else goes on my
  /// Lock Screen while it lasts.
  Future<void> cardArrived(String chat, String from, String messageId, String plaintext) async {
    final card = LocationCard.parse(plaintext);
    if (card == null || !card.live || from == IdentityService().deviceId) return;
    if (!card.activeAt(_now())) {
      _endViewing(messageId);
      return;
    }
    if (!lockScreenViewing || _viewing.contains(messageId)) return;
    _viewing.add(messageId);
    await native('liveStart', {'kind': 'view', 'id': messageId, 'name': People.instance.nameOf(from), 'until': card.until});
  }

  void _endViewing(String id) {
    if (_viewing.remove(id)) unawaited(native('liveEnd', {'id': id}));
  }

  // ── The phone's side ────────────────────────────────────────────────────

  /// Calls from the phone: woken after a swipe-away (iPhone), or Stop tapped
  /// on the Lock Screen or in the notification.
  void _hookNative() {
    if (_nativeHooked || !(Platform.isIOS || Platform.isAndroid)) return;
    _nativeHooked = true;
    try {
      const MethodChannel('peerx/place').setMethodCallHandler((call) async {
        switch (call.method) {
          case 'woke':
            await woke();
          case 'stop':
            final id = (call.arguments as Map?)?['id'] as String?;
            if (id == null || id == 'all') {
              await stopAll();
            } else {
              await stop(id);
            }
        }
        return null;
      });
    } catch (_) {}
  }

  /// iPhone moved about 500 m with PeerX closed: send a fresh spot now.
  Future<void> woke() async {
    _load();
    await _takeStops();
    if (_mine.isEmpty) return;
    final fresh = await here();
    if (fresh != null) _last = fresh;
    final now = _now();
    for (final s in List.of(_mine.values)) {
      if (s.until > 0 && now >= s.until) {
        await stop(s.messageId);
      } else {
        await _send(s);
      }
    }
  }

  /// Stops asked for from the Lock Screen while PeerX wasn't running.
  Future<void> _takeStops() async {
    final ids = await native('takeStops');
    if (ids is List) {
      for (final id in ids) {
        if (id == 'all') {
          await stopAll();
        } else if (id is String) {
          await stop(id);
        }
      }
    }
  }

  // ── Keeping it across restarts ──────────────────────────────────────────

  void _load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = SettingsService().rawString(_key);
      if (raw == null) return;
      for (final e in jsonDecode(raw) as List) {
        final j = e as Map;
        final s = _Share(j['m'] as String, j['c'] as String, (j['u'] as num).toInt(), (j['s'] as num?)?.toInt() ?? _now());
        _mine[s.messageId] = s;
      }
    } catch (_) {}
  }

  Future<void> _save() => SettingsService().putString(_key, jsonEncode([for (final s in _mine.values) s.toJson()]));

  /// At start: carries on sharing what was still going, and ends what ran
  /// out while the app was closed.
  Future<void> resume() async {
    _load();
    _hookNative();
    await _takeStops();
    if (_mine.isEmpty) {
      unawaited(native('keepAlive', {'on': false}));
      return;
    }
    final now = _now();
    for (final s in List.of(_mine.values)) {
      final cap = maxHours > 0 && s.until == 0 && now - s.started >= maxHours * 3600 * 1000;
      if ((s.until > 0 && now >= s.until) || cap) await stop(s.messageId);
    }
    if (_mine.isEmpty) return;
    if (await allow() != null) return;
    _last ??= await here();
    _run();
    await _beat();
    notifyListeners();
  }

  @visibleForTesting
  void debugBackdate(String messageId) => _mine[messageId]?.sentAt = 0;

  @visibleForTesting
  Future<void> debugBeat() => _beat();

  @visibleForTesting
  void debugStartedAgo(String messageId, Duration d) {
    final s = _mine[messageId];
    if (s == null) return;
    _mine[messageId] = _Share(s.messageId, s.chat, s.until, _now() - d.inMilliseconds)..sentAt = s.sentAt;
  }

  @visibleForTesting
  void debugForgetLoaded() {
    _mine.clear();
    _loaded = false;
  }

  @visibleForTesting
  void resetForTests() {
    _halt();
    _mine.clear();
    _theirs.clear();
    _stoppedHere.clear();
    _refreshedBy.clear();
    _asked.clear();
    _viewing.clear();
    _last = null;
    _loaded = true;
  }
}
