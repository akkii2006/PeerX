import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'core.dart';
import 'quiz.dart' show Quiz;
import 'poker/poker.dart' show Poker;

/// The invite card in a chat.
const gameCardPrefix = '\u0013gm:';

/// A finished game someone chose to share.
const gameResultPrefix = '\u0013gr:';

/// Notes between players, and the small one that says "I'm waiting in a game".
const gameNotePrefix = '\u0001peerx:gm:';
const gameAlertPrefix = '\u0001peerx:gma:';

/// The other side of a game against the computer.
const botId = 'bot';

/// Games whose moves can be watched again. The rest share a score.
const replayable = {'chess', 'checkers', 'reversi', 'ttt', 'connect4', 'dots', 'ludo', 'snakes', 'battleship', 'carrom', 'pool', 'archery', 'darts', 'hoops', 'memory'};

/// Games where the computer can take the other side.
const botGames = {'chess', 'checkers', 'reversi', 'ttt', 'connect4'};

/// Games one person can play for a best score.
/// Live games that can be played alone, against bots.
const soloLive = {'jetpack'};
const soloGames = {'poker', 'archery', 'darts', 'hoops', 'country', 'city', 'flag', 'trivia', 'word', 'memory', 'racing', 'carrom', 'pool'};

/// Whether a lower record is the better one.
bool lowerIsBetter(String game) => game == 'word' || game == 'memory' || game == 'racing' || game == 'carrom' || game == 'pool';

/// What the games need from the app (tests give a memory one).
abstract class GameHost {
  String get me;
  Future<bool> send(String to, String text);
  Future<Directory?> dir();
  Future<String> nameOf(String id);
  /// Right now or not at all (a live game's moment-to-moment notes).
  Future<bool> sendLive(String to, String text) => send(to, text);
}

/// Options from another phone: a few small numbers and nothing else.
Map<String, dynamic> cleanOptions(Object? raw) => raw is Map && raw.length <= 12 ? {for (final e in raw.entries) if (e.key is String && (e.key as String).length <= 4 && e.value is int) e.key as String: e.value} : {};

class GameCard {
  final String match, game, commit, name;
  /// Set for a game with one other person: the game needs no joining.
  final int? seed;
  /// Choices made when starting (mode, map and so on).
  final Map<String, dynamic> options;
  const GameCard(this.match, this.game, this.commit, {this.seed, this.name = '', this.options = const {}});

  // Older versions show the card as text, so it starts with what to do.
  String encode() => '$gameCardPrefix${jsonEncode({'t': 'Game invite. Update PeerX to play', 'm': match, 'g': game, 'n': name, 'h': commit, if (seed != null) 's': seed, if (options.isNotEmpty) 'o': options})}';

  static GameCard? parse(String? text) {
    if (text == null || !text.startsWith(gameCardPrefix)) return null;
    try {
      final j = jsonDecode(text.substring(gameCardPrefix.length)) as Map<String, dynamic>;
      final m = j['m'] as String, g = j['g'] as String;
      if (!RegExp(r'^[a-z0-9]{8,32}$').hasMatch(m) || g.length > 24) return null;
      var name = '${j['n'] ?? ''}';
      if (name.length > 30) name = name.substring(0, 30);
      final seed = asInt(j['s'], -1);
      return GameCard(m, g, '${j['h']}', seed: seed >= 0 ? seed : null, name: name, options: cleanOptions(j['o']));
    } catch (_) {
      return null;
    }
  }
}

/// A finished game, as shared into a chat.
class GameResult {
  final String game, name, title;
  final List<String> players;
  final int seed;
  final List<int> winners;
  /// The moves, in order: who, and what. Empty when there is nothing to watch.
  final List<(int, Map<String, dynamic>)> moves;
  const GameResult(this.game, this.name, this.title, this.players, this.seed, this.winners, this.moves);

  String encode() {
    String make(List<(int, Map<String, dynamic>)> l) => '$gameResultPrefix${jsonEncode({
          't': '$title. Update PeerX to watch',
          'g': game,
          'n': name,
          'h': title,
          'p': players,
          's': seed,
          'w': winners,
          'm': [for (final x in l) [x.$1, x.$2]],
        })}';
    final full = make(moves);
    return full.length > 60000 ? make(const []) : full;
  }

  static GameResult? parse(String? text) {
    if (text == null || !text.startsWith(gameResultPrefix) || text.length > 70000) return null;
    try {
      final j = jsonDecode(text.substring(gameResultPrefix.length)) as Map<String, dynamic>;
      String short(Object? v, int n) {
        final t = '${v ?? ''}';
        return t.length > n ? t.substring(0, n) : t;
      }

      final players = [for (final x in (j['p'] as List).take(10)) short(x, 24)];
      final moves = [for (final x in (j['m'] as List).take(2000)) (asInt((x as List)[0]), Map<String, dynamic>.from(x[1] as Map))];
      if (players.isEmpty) return null;
      return GameResult(short(j['g'], 24), short(j['n'], 30), short(j['h'], 80), players, asInt(j['s'], 0), [for (final w in (j['w'] as List).take(10)) asInt(w)], moves);
    } catch (_) {
      return null;
    }
  }
}

class GameMatch {
  final String id, game, host;
  String chat; // the PeerX conversation it belongs to
  String commit;
  /// Against the computer: 0 none, 1 easy, 2 hard.
  int bot = 0;
  /// Choices made when starting.
  Map<String, dynamic> options = {};
  /// Who ended it early: a player's id, or 'new' when another game took over.
  String quit = '';
  /// The rematch: its card, and who made it.
  String next = '', nextFrom = '';
  /// Whether everyone has been here at once.
  bool met = false;
  List<String> players;
  Map<String, String> names = {};
  String status = 'lobby'; // lobby | play | done
  int seed = 0, updated;
  String hostNonce = '';
  final nonces = <String, String>{};
  final log = <Map<String, dynamic>>[]; // applied moves, in order
  final pending = <Map<String, dynamic>>[];
  final seenIds = <String>{};
  List<int>? winners;
  GameState? state;
  /// On my own (from my own chat) or against the computer. A group game with
  /// only its maker in it so far is not one of these.
  bool get solo => bot > 0 || (players.length == 1 && chat == host);
  GameMatch({required this.id, required this.game, required this.host, required this.chat, required this.players, this.commit = '', int? at}) : updated = at ?? DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {
        'i': id, 'g': game, 'h': host, 'c': chat, 'k': commit, 'b': bot, 'mt': met, 'o': options, 'q': quit, 'nx': next, 'nf': nextFrom, 'p': players, 'n': names, 's': status, 'sd': seed, 'u': updated,
        'hn': hostNonce, 'no': nonces, 'log': log, 'pd': pending, if (winners != null) 'w': winners,
      };

  static GameMatch? from(dynamic j) {
    try {
      final m = j as Map<String, dynamic>;
      final g = GameMatch(id: m['i'] as String, game: m['g'] as String, host: m['h'] as String, chat: m['c'] as String, players: (m['p'] as List).cast<String>(), commit: '${m['k']}', at: asInt(m['u'], 0))
        ..names = (m['n'] as Map).map((k, v) => MapEntry('$k', '$v'))
        ..status = '${m['s']}'
        ..bot = asInt(m['b'], 0)
        ..met = m['mt'] == true
        ..options = cleanOptions(m['o'])
        ..quit = '${m['q'] ?? ''}'
        ..next = '${m['nx'] ?? ''}'
        ..nextFrom = '${m['nf'] ?? ''}'
        ..seed = asInt(m['sd'], 0)
        ..hostNonce = '${m['hn'] ?? ''}'
        ..winners = (m['w'] as List?)?.cast<int>();
      g.nonces.addAll(((m['no'] as Map?) ?? {}).map((k, v) => MapEntry('$k', '$v')));
      g.log.addAll([for (final x in (m['log'] as List? ?? [])) Map<String, dynamic>.from(x as Map)]);
      g.pending.addAll([for (final x in (m['pd'] as List? ?? [])) Map<String, dynamic>.from(x as Map)]);
      g.seenIds.addAll([for (final x in [...g.log, ...g.pending]) '${x['i']}']);
      return g;
    } catch (_) {
      return null;
    }
  }
}

String _random([int n = 8]) {
  final r = math.Random.secure();
  return List.generate(n, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

String _hash(String s) => sha256.convert(utf8.encode(s)).toString();

class GameStore extends ChangeNotifier {
  final GameHost host;
  final Map<String, GameInfo> games;
  GameStore(this.host, this.games);

  final matches = <String, GameMatch>{};
  /// My best at each game played alone: {'v': score, 'path': [...]}.
  final records = <String, Map<String, dynamic>>{};
  /// The match on screen, and when each other player was last heard in it.
  String? _open;
  final _seenHere = <String, DateTime>{};
  /// Matches I tried to join after the seats were taken.
  final full = <String>{};
  /// Games ended before I ever opened them: id to who ended it.
  final ended = <String, String>{};
  /// A game given up for another (two rematches at once): where to go instead.
  final replacedBy = <String, String>{};
  Future<void>? _loading;
  Future<void> _writing = Future.value();

  /// Signals for real-time games, handed to whoever is on screen.
  final signals = StreamController<({String match, String from, Map<String, dynamic> data})>.broadcast();

  String get me => host.me;
  /// The match on screen now, if any.
  String? get onScreen => _open;

  Future<void> load() => _loading ??= _load();

  Future<File?> _file() async {
    final d = await host.dir();
    return d == null ? null : File('${d.path}/matches.json');
  }

  Future<void> _load() async {
    try {
      final f = await _file();
      if (f == null || !await f.exists()) return;
      final all = jsonDecode(await f.readAsString());
      if (all is Map) {
        records.addAll(((all['r'] as Map?) ?? {}).map((k, v) => MapEntry('$k', Map<String, dynamic>.from(v as Map))));
        ended.addAll(((all['e'] as Map?) ?? {}).map((k, v) => MapEntry('$k', '$v')));
      }
      for (final x in (all is Map ? all['m'] : all) as List) {
        final m = GameMatch.from(x);
        if (m == null || !games.containsKey(m.game)) continue;
        _rebuild(m);
        matches[m.id] = m;
      }
      // Cards already on screen need to hear what was read.
      notifyListeners();
    } catch (_) {}
  }

  void _changed() {
    notifyListeners();
    _writing = _writing.then((_) async {
      try {
        final f = await _file();
        if (f == null) return;
        final list = matches.values.toList()..sort((a, b) => b.updated.compareTo(a.updated));
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(jsonEncode({'m': [for (final m in list.take(200)) m.toJson()], 'r': records, 'e': ended}), flush: true);
        await tmp.rename(f.path);
      } catch (_) {}
    });
  }

  Future<void> flush() => _writing;

  // ── Replaying ─────────────────────────────────────────────────────────────

  void _rebuild(GameMatch m) {
    final info = games[m.game];
    if (m.status == 'lobby' || info?.create == null) return;
    final s = info!.create!(m.players.length, m.seed);
    if (s is Quiz) s.topic = asInt(m.options['tp'], -1);
    if (s is Poker) s.configure(m.options);
    for (final move in m.log) {
      s.apply(asInt(move['p']), Map<String, dynamic>.from(move['d'] as Map));
    }
    m.state = s;
  }

  /// Applies whatever is waiting that now fits.
  void _drain(GameMatch m) {
    final s = m.state;
    if (s == null) return;
    var moved = true;
    while (moved && s.winners == null) {
      moved = false;
      for (final move in List.of(m.pending)) {
        if (s.ordered && asInt(move['n']) != m.log.length) {
          if (asInt(move['n']) < m.log.length) m.pending.remove(move); // too late
          continue;
        }
        final ok = _apply(s, move);
        if (ok || s.ordered) m.pending.remove(move);
        if (ok) {
          m.log.add(move);
          moved = true;
        }
      }
    }
    _compact(m);
    if (s.winners != null) {
      if (m.status != 'done' && m.solo && m.bot == 0) _record(m);
      m.status = 'done';
      m.winners = s.winners;
      m.pending.clear();
    }
  }

  /// Poker between hands: the table written down whole, its moves let go
  /// (a long game stays small and quick to open).
  void _compact(GameMatch m) {
    final s = m.state;
    if (s is! Poker || !s.compactable || m.log.length < 30) return;
    m.log
      ..clear()
      ..add({'i': _random(), 'p': -1, 'n': 0, 'd': {'k': 'snap', 'v': s.snapshot()}});
  }

  bool _apply(GameState s, Map<String, dynamic> move) {
    try {
      return s.apply(asInt(move['p']), Map<String, dynamic>.from(move['d'] as Map));
    } catch (_) {
      return false; // a move that makes no sense changes nothing
    }
  }

  // ── Starting ──────────────────────────────────────────────────────────────

  /// Makes a match I host. With [peer] (a chat with one person) it starts at
  /// once; otherwise (a group) people join by tapping the card.
  Future<GameCard> create(String gameId, String chat, {String? peer, Map<String, dynamic> options = const {}}) async {
    await load();
    // One open game to a chat: a new one ends whatever was going.
    for (final old in matches.values.where((m) => m.chat == chat && !m.solo && m.status != 'done').toList()) {
      await quit(old, replaced: true);
    }
    final nonce = _random(16);
    final seed = math.Random.secure().nextInt(0x7FFFFFF);
    final m = GameMatch(id: _random(), game: gameId, host: me, chat: chat, players: [me, if (peer != null) peer], commit: peer == null ? _hash(nonce) : '')..hostNonce = nonce;
    m.names[me] = await host.nameOf(me);
    m.options = cleanOptions(options);
    if (peer != null) {
      m
        ..seed = seed
        ..status = 'play';
      _rebuild(m);
    }
    matches[m.id] = m;
    _changed();
    return GameCard(m.id, gameId, m.commit, seed: peer == null ? null : seed, name: games[gameId]!.name, options: m.options);
  }

  /// A game on my own, or against the computer ([bot] 1 easy, 2 hard).
  Future<GameMatch> createSolo(String gameId, {int bot = 0, Map<String, dynamic> options = const {}}) async {
    await load();
    // Only the latest few solo games are kept.
    final old = matches.values.where((m) => m.solo && m.game == gameId).toList()..sort((a, b) => b.updated.compareTo(a.updated));
    for (final m in old.skip(3)) {
      matches.remove(m.id);
    }
    final m = GameMatch(id: _random(), game: gameId, host: me, chat: me, players: [me, if (bot > 0) botId])
      ..options = cleanOptions(options)
      ..bot = bot
      ..met = true
      ..seed = math.Random.secure().nextInt(0x7FFFFFF)
      ..status = 'play';
    m.names[me] = await host.nameOf(me);
    if (bot > 0) m.names[botId] = 'Computer';
    _rebuild(m);
    matches[m.id] = m;
    _changed();
    return m;
  }

  /// Someone's invite, as seen in [chat], sent by [from].
  GameMatch? invite(GameCard card, String chat, String from) {
    final have = matches[card.match];
    if (have != null) return have;
    if (!games.containsKey(card.game) || from == me) return null;
    final direct = card.seed != null;
    if (direct && chat != from) return null; // a card passed on to another chat
    final m = GameMatch(id: card.match, game: card.game, host: from, chat: chat, players: [from, if (direct) me], commit: direct ? '' : card.commit);
    m.options = card.options;
    if (direct) {
      m
        ..seed = card.seed!
        ..status = 'play';
      _rebuild(m);
    }
    final by = ended[card.match];
    if (by != null) {
      m
        ..status = 'done'
        ..quit = by
        ..winners = const [];
    } else {
      // The newest invite in a chat is the open one.
      for (final old in matches.values.where((o) => o.chat == chat && !o.solo && o.status != 'done').toList()) {
        _end(old, 'new');
      }
    }
    matches[m.id] = m;
    _changed();
    return m;
  }

  Future<void> _send(String to, Map<String, dynamic> j) async {
    await host.send(to, '$gameNotePrefix${jsonEncode(j)}');
  }

  Future<bool> join(GameMatch m) async {
    if (m.status != 'lobby' || m.host == me) return false;
    final nonce = m.nonces[me] ??= _random(16);
    _changed();
    return host.send(m.host, '$gameNotePrefix${jsonEncode({'m': m.id, 'k': 'join', 'n': nonce, 'nm': await host.nameOf(me)})}');
  }

  bool joined(GameMatch m) => m.players.contains(me) || m.nonces.containsKey(me);

  Map<String, dynamic> _startNote(GameMatch m) => {'m': m.id, 'k': 'start', 'g': m.game, 'p': m.players, 'nm': m.names, 'hn': m.commit.isEmpty ? '' : m.hostNonce, 'no': m.nonces, 'o': m.options};

  /// The host begins, once enough have joined.
  Future<void> start(GameMatch m) async {
    final info = games[m.game]!;
    if (m.host != me || m.status != 'lobby' || m.players.length < info.minPlayers) return;
    m.seed = _seedOf(m);
    m.status = 'play';
    _rebuild(m);
    m.updated = DateTime.now().millisecondsSinceEpoch;
    _changed();
    for (final p in m.players) {
      if (p != me) await _send(p, _startNote(m));
    }
  }

  /// Anyone in the game can start it once there are enough; the host's phone
  /// does the starting, even with the game closed.
  bool canStart(GameMatch m) => m.status == 'lobby' && (m.host == me || joined(m)) && m.players.length >= (games[m.game]?.minPlayers ?? 2);

  Future<void> askStart(GameMatch m) async {
    if (!canStart(m)) return;
    if (m.host == me) return start(m);
    await _send(m.host, {'m': m.id, 'k': 'go'});
  }

  /// The host tells those who joined who else has.
  Future<void> _tellLobby(GameMatch m) async {
    for (final id in _others(m).toList()) {
      await _send(id, {'m': m.id, 'k': 'lobby', 'p': m.players, 'nm': m.names});
    }
  }

  /// Nobody can pick the numbers: the host's part was promised before anyone
  /// joined, and theirs came after.
  int _seedOf(GameMatch m) {
    final parts = [m.hostNonce, for (final p in m.players) if (p != m.host) m.nonces[p] ?? ''];
    return int.parse(_hash(parts.join('|')).substring(0, 7), radix: 16);
  }

  // ── Playing ───────────────────────────────────────────────────────────────

  int myPlace(GameMatch m) => m.players.indexOf(me);

  Future<bool> move(GameMatch m, Map<String, dynamic> data, {int? as}) async {
    final s = m.state;
    final p = as ?? myPlace(m);
    if (s == null || p < 0 || m.status != 'play') return false;
    final move = {'i': _random(), 'p': p, 'n': m.log.length, 'd': data};
    if (!_apply(s, move)) return false;
    m.log.add(move);
    m.seenIds.add('${move['i']}');
    m.updated = DateTime.now().millisecondsSinceEpoch;
    _drain(m);
    _compact(m);
    _changed();
    for (final id in m.players) {
      if (id != me && id != botId) await _send(id, {'m': m.id, 'k': 'mv', 'mv': move});
    }
    return true;
  }

  void _end(GameMatch m, String by) {
    if (m.status == 'done') return;
    m
      ..status = 'done'
      ..quit = by
      ..winners = const []
      ..updated = DateTime.now().millisecondsSinceEpoch;
    m.pending.clear();
  }

  /// I leave, cancel or turn down a game: it ends for everyone in it.
  Future<void> quit(GameMatch m, {bool replaced = false}) async {
    if (m.status == 'done') return;
    // Someone else's group game I never joined: only mine to forget.
    final mine = m.host == me || m.players.contains(me) || m.nonces.containsKey(me);
    final others = <String>{..._others(m), if (m.host != me) m.host};
    _end(m, replaced ? 'new' : me);
    _changed();
    if (!mine) return;
    for (final id in others) {
      await _send(id, {'m': m.id, 'k': 'quit', if (replaced) 'r': 1});
    }
  }

  // ── Who is here ───────────────────────────────────────────────────────────

  Iterable<String> _others(GameMatch m) => m.players.where((p) => p != me && p != botId);

  bool isHere(GameMatch m, String id) {
    final at = _seenHere['${m.id}/$id'];
    return at != null && DateTime.now().difference(at) < const Duration(seconds: 25);
  }

  /// Everyone else has this game on screen right now.
  bool allHere(GameMatch m) => _others(m).every((p) => isHere(m, p));

  Map<String, dynamic> _hereNote(GameMatch m, bool answer) => {'m': m.id, 'k': 'here', 't': DateTime.now().millisecondsSinceEpoch, if (answer) 'r': 1};

  /// This game is now on screen.
  Future<void> enter(GameMatch m) async {
    _open = m.id;
    for (final id in _others(m).toList()) {
      await _send(id, _hereNote(m, true));
    }
  }

  /// Called every few seconds while it stays on screen.
  Future<void> beat(GameMatch m) async {
    if (_open != m.id) return;
    for (final id in _others(m).toList()) {
      await _send(id, _hereNote(m, !isHere(m, id)));
    }
  }

  Future<void> leave(GameMatch m) async {
    if (_open == m.id) _open = null;
    for (final id in _others(m).toList()) {
      if (isHere(m, id)) await _send(id, {'m': m.id, 'k': 'bye'});
    }
    _seenHere.removeWhere((k, _) => k.startsWith('${m.id}/'));
  }

  void _noteHere(GameMatch m, String from) {
    _seenHere['${m.id}/$from'] = DateTime.now();
    if (!m.met && m.status == 'play' && allHere(m)) m.met = true;
    _changed();
  }

  /// Nudges whoever isn't here: "waiting for you". Says how many were told.
  Future<int> callOver(GameMatch m) async {
    var told = 0;
    for (final id in _others(m).toList()) {
      if (isHere(m, id)) continue;
      if (await host.send(id, '$gameAlertPrefix${jsonEncode({'g': games[m.game]!.name, 'k': 'wait', 'm': m.id})}')) told++;
    }
    return told;
  }

  /// The choices made last time, for [game].
  Map<String, dynamic> lastOptions(String game) => cleanOptions(records['$game.o']);
  void keepOptions(String game, Map<String, dynamic> o) {
    records['$game.o'] = Map<String, dynamic>.from(o);
    _changed();
  }

  // ── Rematch ──

  /// The rematch of [old]: the one someone already started, or a new one. The
  /// second is true when it is new (its card still has to go in the chat).
  Future<(GameCard, bool)?> rematch(GameMatch old) async {
    final have = GameCard.parse(old.next);
    if (have != null) {
      if (old.nextFrom != me) invite(have, old.chat, old.nextFrom);
      return (have, false);
    }
    final info = games[old.game];
    if (info == null) return null;
    final group = !old.players.contains(old.chat);
    final peer = group ? null : old.chat;
    final card = await create(old.game, old.chat, peer: peer, options: old.options);
    old
      ..next = card.encode()
      ..nextFrom = me;
    _changed();
    for (final id in _others(old).toList()) {
      await _send(id, {'m': old.id, 'k': 'again', 'c': card.encode()});
    }
    return (card, true);
  }

  Future<void> _onAgain(GameMatch old, String from, Map<String, dynamic> j) async {
    if (!old.players.contains(from) || from == me) return;
    final card = GameCard.parse('${j['c']}');
    if (card == null || card.game != old.game) return;
    final mine = GameCard.parse(old.next);
    if (mine != null && old.nextFrom == me) {
      // Both asked at once: the smaller id is kept on both phones.
      if (mine.match.compareTo(card.match) <= 0) return;
      final made = matches[mine.match];
      if (made != null) _end(made, 'new');
      replacedBy[mine.match] = card.match;
    } else if (mine != null) {
      return; // already have one
    }
    old
      ..next = card.encode()
      ..nextFrom = from;
    if (replacedBy.containsKey(mine?.match)) invite(card, old.chat, from);
    _changed();
  }

  // ── Records ───────────────────────────────────────────────────────────────

  /// What this finished solo game is worth, or null if it doesn't count.
  num? soloScore(GameMatch m) {
    final s = m.state as dynamic;
    if (s == null) return null;
    try {
      switch (m.game) {
        case 'archery' || 'darts' || 'hoops':
          return s.points[0] as int;
        case 'country' || 'city' || 'flag' || 'trivia':
          return (s.score[0] as int) ~/ 10;
        case 'word':
          return s.found(0) as bool ? (s.guesses[0] as List).length : null;
        case 'memory':
          return m.log.length;
        case 'racing':
          return (s.times[0] as int) / 1000;
        case 'carrom' || 'pool':
          return (s.winners as List).isEmpty ? null : s.shots as int;
      }
    } catch (_) {}
    return null;
  }

  void _record(GameMatch m) {
    final v = soloScore(m);
    if (v == null) return;
    final old = records[m.game]?['v'] as num?;
    if (old != null && (lowerIsBetter(m.game) ? v >= old : v <= old)) return;
    records[m.game] = {'v': v, if (m.game == 'racing') 'path': (m.log.last['d'] as Map)['path']};
  }

  /// What would be shared about a finished game.
  GameResult? resultOf(GameMatch m, List<String> names) {
    final info = games[m.game];
    if (info == null || m.status != 'done') return null;
    final w = m.winners ?? const <int>[];
    final watch = replayable.contains(m.game);
    final String title;
    if (m.solo && soloLive.contains(m.game)) {
      title = w.contains(0) ? '${names[0]} won at ${info.name}' : '${names[0]} lost to the bots at ${info.name}';
    } else if (m.bot > 0) {
      title = w.contains(0) ? '${names[0]} beat the computer at ${info.name}' : (w.isEmpty ? '${names[0]} drew with the computer at ${info.name}' : 'The computer beat ${names[0]} at ${info.name}');
    } else if (m.players.length == 1) {
      final v = soloScore(m);
      final what = switch (m.game) {
        'word' => v == null ? 'missed the word' : 'found the word in $v',
        'memory' => 'cleared it in $v turns',
        'racing' => 'drove ${v}s',
        'carrom' || 'pool' => v == null ? 'did not clear the table' : 'cleared it in $v shots',
        'country' || 'city' || 'flag' || 'trivia' => 'got $v out of 10',
        _ => 'scored $v',
      };
      title = '${names[0]} $what at ${info.name}';
    } else {
      title = w.isEmpty ? '${info.name} ended in a draw' : '${w.map((i) => i >= 0 && i < names.length ? names[i] : 'a bot').toSet().join(' and ')} won at ${info.name}';
    }
    return GameResult(m.game, info.name, title, names, m.seed, w, [if (watch) for (final x in m.log) (asInt(x['p']), Map<String, dynamic>.from(x['d'] as Map))]);
  }

  /// A real-time match is over (the host says).
  Future<void> finishLive(GameMatch m, List<int> winners) async {
    if (m.host != me || m.status != 'play') return;
    m.status = 'done';
    m.winners = winners;
    m.updated = DateTime.now().millisecondsSinceEpoch;
    _changed();
    for (final id in m.players) {
      if (id != me) await _send(id, {'m': m.id, 'k': 'end', 'w': winners});
    }
  }

  Future<void> signal(GameMatch m, String to, Map<String, dynamic> data) => _send(to, {'m': m.id, 'k': 'sig', 'd': data});

  Future<void> liveSignal(GameMatch m, String to, Map<String, dynamic> data) async {
    await host.sendLive(to, '$gameNotePrefix${jsonEncode({'m': m.id, 'k': 'sig', 'd': data})}');
  }

  /// Asks the others for anything missed (opening a game, coming back).
  Future<void> resync(GameMatch m) async {
    if (m.host == me || m.solo) return;
    await _send(m.host, {'m': m.id, 'k': 'ask'});
  }

  // ── Arriving ──────────────────────────────────────────────────────────────

  Future<void> receive(String from, String text) async {
    await load();
    try {
      final j = jsonDecode(text.substring(gameNotePrefix.length)) as Map<String, dynamic>;
      final m = matches['${j['m']}'];
      final k = j['k'];
      if (k == 'start') {
        _onStart(from, j, m);
        return;
      }
      if (m == null) {
        // It ended before I opened the card: remember that for when I do.
        if (k == 'quit' && '${j['m']}'.length <= 32) {
          ended['${j['m']}'] = j['r'] == 1 ? 'new' : from;
          while (ended.length > 200) {
            ended.remove(ended.keys.first);
          }
          _changed();
        }
        return;
      }
      final inGame = m.players.contains(from);
      switch (k) {
        case 'join':
          if (m.host != me || m.status != 'lobby' || inGame) {
            if (m.host == me && inGame && m.status != 'lobby') await _send(from, _startNote(m));
            if (m.host == me && !inGame) await _send(from, {'m': m.id, 'k': 'full'});
            return;
          }
          final info = games[m.game]!;
          if (m.players.length >= info.maxPlayers) {
            await _send(from, {'m': m.id, 'k': 'full'});
            return;
          }
          final nonce = '${j['n']}';
          if (nonce.length < 16 || nonce.length > 64) return;
          m.nonces[from] = nonce;
          m.players.add(from);
          var said = '${j['nm'] ?? ''}'.trim();
          if (said.length > 24) said = said.substring(0, 24);
          m.names[from] = said.isEmpty ? 'Player ${m.players.length}' : said;
          _changed();
          // Two can play and two are here, or it's full: no need to wait.
          if (info.maxPlayers == 2 || m.players.length == info.maxPlayers) {
            await start(m);
          } else {
            await _tellLobby(m);
          }
        case 'mv':
          final mv = Map<String, dynamic>.from(j['mv'] as Map);
          if (!inGame || asInt(mv['p']) != m.players.indexOf(from) || !m.seenIds.add('${mv['i']}')) return;
          m.pending.add(mv);
          if (m.pending.length > 500) m.pending.removeAt(0);
          m.updated = DateTime.now().millisecondsSinceEpoch;
          _drain(m);
          // Something is waiting on a move I never got.
          if (m.pending.isNotEmpty && (m.state?.ordered ?? false)) await _send(from, {'m': m.id, 'k': 'ask'});
          _changed();
        case 'here':
          if (!inGame || _open != m.id || (DateTime.now().millisecondsSinceEpoch - asInt(j['t'], 0)).abs() > 90000) return;
          _noteHere(m, from);
          if (j['r'] == 1) await _send(from, _hereNote(m, false));
        case 'go':
          if (m.host == me && inGame) await askStart(m);
        case 'lobby':
          if (from != m.host || m.status != 'lobby' || !joined(m)) return;
          final ps = (j['p'] as List).whereType<String>().toList();
          if (ps.isEmpty || ps.first != m.host || ps.length > (games[m.game]?.maxPlayers ?? 2)) return;
          m.players = ps;
          m.names = {for (final e in ((j['nm'] as Map?) ?? {}).entries) '${e.key}': '${e.value}'};
          _changed();
        case 'again':
          await _onAgain(m, from, j);
        case 'quit':
          if (!inGame && from != m.host) return;
          _end(m, j['r'] == 1 ? 'new' : from);
          _changed();
        case 'full':
          if (from != m.host || inGame && m.status != 'lobby') return;
          full.add(m.id);
          _changed();
        case 'bye':
          _seenHere.remove('${m.id}/$from');
          _changed();
        case 'ask':
          if (!inGame || m.status == 'lobby') return;
          await _send(from, {..._startNote(m), 'log': m.log, if (m.winners != null) 'w': m.winners});
        case 'sig':
          if (inGame) signals.add((match: m.id, from: from, data: Map<String, dynamic>.from(j['d'] as Map)));
        case 'end':
          if (from != m.host) return;
          m.status = 'done';
          m.winners = (j['w'] as List).map((e) => asInt(e)).toList();
          _changed();
      }
    } catch (_) {}
  }

  void _onStart(String from, Map<String, dynamic> j, GameMatch? m) {
    // A start can be an answer to "what did I miss" from the host or a player.
    if (m == null || !games.containsKey(m.game) || j['g'] != m.game) return;
    final players = (j['p'] as List).cast<String>();
    if (!players.contains(from) || players.isEmpty || players.first != m.host || !players.contains(me) || players.length > games[m.game]!.maxPlayers) return;
    final hn = '${j['hn']}';
    if (m.commit.isNotEmpty && _hash(hn) != m.commit) return; // not what was promised
    final nonces = ((j['no'] as Map?) ?? {}).map((k, v) => MapEntry('$k', '$v'));
    if (m.nonces[me] != null && nonces[me] != m.nonces[me]) return;
    if (m.status == 'lobby') {
      m
        ..players = players
        ..names = (j['nm'] as Map).map((k, v) => MapEntry('$k', '$v'))
        ..hostNonce = hn
        ..options = cleanOptions(j['o']);
      m.nonces
        ..clear()
        ..addAll(nonces);
      m.seed = _seedOf(m);
      m.status = 'play';
      _rebuild(m);
    }
    for (final raw in (j['log'] as List?) ?? []) {
      final mv = Map<String, dynamic>.from(raw as Map);
      if (m.seenIds.add('${mv['i']}')) m.pending.add(mv);
    }
    m.pending.sort((a, b) => asInt(a['n']).compareTo(asInt(b['n'])));
    _drain(m);
    if (j['w'] != null && m.state == null) {
      m.status = 'done';
      m.winners = (j['w'] as List).map((e) => asInt(e)).toList();
    }
    m.updated = DateTime.now().millisecondsSinceEpoch;
    _changed();
  }

  /// Games won in a chat, per player id.
  Map<String, int> wins(String chat, String gameId) {
    final out = <String, int>{};
    for (final m in matches.values) {
      if (m.chat != chat || m.game != gameId || m.status != 'done') continue;
      for (final w in m.winners ?? const <int>[]) {
        if (w >= 0 && w < m.players.length) out[m.players[w]] = (out[m.players[w]] ?? 0) + 1;
      }
    }
    return out;
  }

  Future<void> forgetChat(String chat) async {
    matches.removeWhere((_, m) => m.chat == chat);
    _changed();
  }
}
