import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../data/db/database.dart';
import '../cloud/cloud_store.dart';
import '../identity/identity_service.dart';
import '../relay/control_messages.dart' show controlPrefix;
import '../relay/relay_service.dart';

/// The card that starts a Watch Together in a chat. Older apps show the text.
const watchPrefix = '\u0017watch:';

/// Play, pause, seek, the queue, reactions: between phones only, never shown,
/// never a notification, end-to-end encrypted like every message.
const watchNotePrefix = '${controlPrefix}watch:';

/// The YouTube video id in a link, if it is one.
String? youTubeId(String text) {
  final m = RegExp(r'(?:youtube\.com/(?:watch\?(?:[^ ]*&)?v=|shorts/|live/|embed/)|youtu\.be/|music\.youtube\.com/watch\?(?:[^ ]*&)?v=)([A-Za-z0-9_-]{11})').firstMatch(text);
  return m?.group(1);
}

class WatchCard {
  final String video;
  final String title;
  const WatchCard(this.video, this.title);

  String get preview => 'Watch together: $title';

  String encode() => '$watchPrefix${jsonEncode({'t': 'Watch together: $title\nhttps://youtu.be/$video', 'v': video, 'ti': title})}';

  static WatchCard? parse(String? text) {
    if (text == null || !text.startsWith(watchPrefix)) return null;
    try {
      final j = jsonDecode(text.substring(watchPrefix.length)) as Map<String, dynamic>;
      final v = j['v'];
      if (v is! String || !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(v)) return null;
      final t = '${j['ti'] ?? ''}'.trim();
      return WatchCard(v, t.isEmpty ? 'YouTube video' : (t.length > 200 ? t.substring(0, 200) : t));
    } catch (_) {
      return null;
    }
  }

  /// The video's title, from YouTube.
  static Future<String> titleOf(String video) async {
    try {
      final r = await http.get(Uri.parse('https://www.youtube.com/oembed?format=json&url=${Uri.encodeQueryComponent('https://www.youtube.com/watch?v=$video')}')).timeout(const Duration(seconds: 8));
      final t = (jsonDecode(r.body) as Map)['title'];
      if (t is String && t.trim().isNotEmpty) return t.trim();
    } catch (_) {}
    return 'YouTube video';
  }
}

class QueuedVideo {
  final String video, title, by;
  const QueuedVideo(this.video, this.title, this.by);
  Map<String, dynamic> toJson() => {'v': video, 't': title, 'b': by};
  static QueuedVideo? fromJson(Object? j) {
    if (j is! Map) return null;
    final v = j['v'];
    if (v is! String || !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(v)) return null;
    return QueuedVideo(v, '${j['t'] ?? 'YouTube video'}', '${j['b'] ?? ''}');
  }
}

/// What everyone in a Watch Together should be seeing. Shared whole on every
/// change; the newest (higher rev, then sender id) wins.
class WatchState {
  final String video, title;
  final bool playing;
  final double pos; // seconds, at [at]
  final int at; // server time (ms)
  final List<QueuedVideo> queue;
  final String host;
  final bool hostOnly;
  final int rev;
  final String by;
  const WatchState({required this.video, required this.title, required this.playing, required this.pos, required this.at, this.queue = const [], required this.host, this.hostOnly = false, this.rev = 0, this.by = ''});

  /// Where the video should be now.
  double posAt(int serverNow) => playing ? pos + (serverNow - at) / 1000.0 : pos;

  WatchState copy({String? video, String? title, bool? playing, double? pos, int? at, List<QueuedVideo>? queue, String? host, bool? hostOnly, int? rev, String? by}) => WatchState(
        video: video ?? this.video, title: title ?? this.title, playing: playing ?? this.playing, pos: pos ?? this.pos, at: at ?? this.at,
        queue: queue ?? this.queue, host: host ?? this.host, hostOnly: hostOnly ?? this.hostOnly, rev: rev ?? this.rev, by: by ?? this.by);

  Map<String, dynamic> toJson() => {'v': video, 'ti': title, 'pl': playing, 'p': pos, 't': at, 'q': [for (final x in queue) x.toJson()], 'h': host, 'ho': hostOnly, 'r': rev, 'by': by};

  static WatchState? fromJson(Object? o) {
    if (o is! Map) return null;
    final v = o['v'];
    if (v is! String || !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(v)) return null;
    return WatchState(
      video: v,
      title: '${o['ti'] ?? 'YouTube video'}',
      playing: o['pl'] == true,
      pos: ((o['p'] as num?) ?? 0).toDouble().clamp(0, 86400 * 2).toDouble(),
      at: (o['t'] as num?)?.toInt() ?? 0,
      queue: [for (final x in (o['q'] as List? ?? const []).take(50)) QueuedVideo.fromJson(x)].whereType<QueuedVideo>().toList(),
      host: '${o['h'] ?? ''}',
      hostOnly: o['ho'] == true,
      rev: (o['r'] as num?)?.toInt() ?? 0,
      by: '${o['by'] ?? ''}',
    );
  }

  /// Whether [other] replaces this one.
  bool olderThan(WatchState other) => other.rev > rev || (other.rev == rev && other.by.compareTo(by) > 0);
}

/// The server's clock, so everyone agrees on "now".
class ServerClock {
  static int _offset = 0;
  static int _synced = 0;
  static int now() => DateTime.now().millisecondsSinceEpoch + _offset;

  static Future<void> sync() async {
    if (DateTime.now().millisecondsSinceEpoch - _synced < 5 * 60000) return;
    var best = 1 << 30;
    for (var i = 0; i < 3; i++) {
      try {
        final t0 = DateTime.now().millisecondsSinceEpoch;
        final r = await http.get(Uri.parse('${CloudStore.baseUrl()}/health')).timeout(const Duration(seconds: 6));
        final t1 = DateTime.now().millisecondsSinceEpoch;
        final ts = ((jsonDecode(r.body) as Map)['ts'] as num).toInt();
        // The quickest round trip is the most accurate.
        if (t1 - t0 < best) {
          best = t1 - t0;
          _offset = ts - (t0 + t1) ~/ 2;
        }
      } catch (_) {}
    }
    if (best < (1 << 30)) _synced = DateTime.now().millisecondsSinceEpoch;
  }

  @visibleForTesting
  static void setOffset(int ms) => _offset = ms;
}

/// One Watch Together (one card): what's playing, who's watching.
class WatchSession extends ChangeNotifier {
  WatchSession(this.chat, this.card, this.state);
  final String chat;
  final String card; // the card's message id
  WatchState state;
  final watchers = <String, int>{}; // id -> last heard (ms)
  final waiting = <String>{}; // in an ad, or loading
  final reactions = StreamController<(String from, String emoji)>.broadcast();
  bool open = false;

  List<String> get watching {
    final now = DateTime.now().millisecondsSinceEpoch;
    watchers.removeWhere((_, t) => now - t > 50000);
    return watchers.keys.toList();
  }

  bool canControl(String who) => !state.hostOnly || who == state.host;

  void changed() => notifyListeners();
}

/// Every Watch Together on this phone, and the messages between phones.
class WatchHub {
  WatchHub._();
  static final instance = WatchHub._();

  final _sessions = <String, WatchSession>{};
  String get me => IdentityService().deviceId;

  /// Sends a note to everyone in the chat (and nobody else).
  @visibleForTesting
  static Future<void> Function(String chat, String text) send = (chat, text) async {
    final relay = RelayService();
    final audience = await relay.audienceOf(chat);
    for (final peer in audience.peers) {
      unawaited(relay.sendEncryptedText(peer, text));
    }
  };

  /// The session for a card, made fresh (from the start) if nobody's told us more.
  WatchSession session(String chat, String card, WatchCard c, {String host = ''}) => _sessions.putIfAbsent(
        card,
        () => WatchSession(chat, card, WatchState(video: c.video, title: c.title, playing: false, pos: 0, at: ServerClock.now(), host: host)),
      );

  WatchSession? existing(String card) => _sessions[card];

  Future<bool> _isGroup(String chat) async => (await RelayService().audienceOf(chat)).isGroup;

  Future<void> _note(WatchSession s, Map<String, dynamic> body) async {
    final g = await _isGroup(s.chat);
    await send(s.chat, '$watchNotePrefix${jsonEncode({'c': s.card, if (g) 'g': s.chat, ...body})}');
  }

  /// I opened it: say so, ask for where things are.
  Future<void> join(WatchSession s) async {
    s.open = true;
    s.watchers[me] = DateTime.now().millisecondsSinceEpoch;
    s.changed();
    await _note(s, {'a': 'join'});
  }

  Future<void> here(WatchSession s) async {
    s.watchers[me] = DateTime.now().millisecondsSinceEpoch;
    await _note(s, {'a': 'here'});
  }

  Future<void> leave(WatchSession s) async {
    s.open = false;
    s.watchers.remove(me);
    s.waiting.remove(me);
    s.changed();
    await _note(s, {'a': 'leave'});
  }

  /// A change I made (if I may). Everyone gets the whole new state.
  Future<bool> change(WatchSession s, WatchState Function(WatchState) f) async {
    if (!s.canControl(me)) return false;
    s.state = f(s.state).copy(rev: s.state.rev + 1, by: me);
    s.changed();
    await _note(s, {'a': 'st', 's': s.state.toJson()});
    return true;
  }

  Future<void> react(WatchSession s, String emoji) async {
    s.reactions.add((me, emoji));
    await _note(s, {'a': 'rx', 'e': emoji});
  }

  /// I'm in an ad (or still loading): the others wait for me.
  Future<void> wait(WatchSession s, bool waiting) async {
    final had = s.waiting.contains(me);
    if (had == waiting) return;
    waiting ? s.waiting.add(me) : s.waiting.remove(me);
    s.changed();
    await _note(s, {'a': waiting ? 'wait' : 'ready'});
  }

  /// A note from [from]. Only people in the chat count.
  Future<void> receive(String from, String plaintext) async {
    if (!plaintext.startsWith(watchNotePrefix)) return;
    Map<String, dynamic> j;
    try {
      j = jsonDecode(plaintext.substring(watchNotePrefix.length)) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final card = j['c'];
    if (card is! String || card.length > 80) return;
    final m = await database.messagesDao.getByMessageId(card);
    if (m == null) return;
    final c = WatchCard.parse(m.plaintext);
    if (c == null) return;
    final chat = (j['g'] as String?) ?? from;
    if (m.conversationId != chat) return;
    if (j['g'] != null && !await database.groupsDao.isMember(chat, from)) return;
    final s = session(chat, card, c, host: m.fromId);
    if (s.state.host.isEmpty) s.state = s.state.copy(host: m.fromId);
    apply(s, from, j);
  }

  @visibleForTesting
  void apply(WatchSession s, String from, Map<String, dynamic> j) {
    final now = DateTime.now().millisecondsSinceEpoch;
    switch (j['a']) {
      case 'join':
        s.watchers[from] = now;
        // Whoever is watching tells the newcomer where things are.
        if (s.open) unawaited(_note(s, {'a': 'st', 's': s.state.toJson()}));
      case 'here':
        s.watchers[from] = now;
      case 'leave':
        s.watchers.remove(from);
        s.waiting.remove(from);
      case 'st':
        final st = WatchState.fromJson(j['s']);
        if (st == null) break;
        s.watchers[from] = now;
        // Only the host's changes count while "Only I control" is on (and
        // only the host can turn that on or off).
        final allowed = !s.state.hostOnly || from == s.state.host;
        final keepsHost = st.host == s.state.host || s.state.host.isEmpty;
        if (allowed && keepsHost && s.state.olderThan(st)) s.state = st;
      case 'rx':
        final e = j['e'];
        if (e is String && e.runes.length <= 4) s.reactions.add((from, e));
      case 'wait':
        s.waiting.add(from);
      case 'ready':
        s.waiting.remove(from);
    }
    s.changed();
  }

  /// Starts a Watch Together in [chat] with this video. Returns an error.
  static Future<String?> start(String chat, String link, Future<String?> Function(String chat, String text) sendText) async {
    final id = youTubeId(link);
    if (id == null) return "That isn't a YouTube link";
    final title = await WatchCard.titleOf(id);
    return sendText(chat, WatchCard(id, title).encode());
  }
}
