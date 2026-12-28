import 'dart:async';
import 'dart:isolate';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../core/share/incoming_share.dart';
import '../core/share/send_shared.dart';
import '../features/share/share_page.dart';
import 'app.dart';
import 'banks.dart';
import 'bot.dart';
import 'core.dart';
import 'icons.dart';
import 'jet_setup.dart';
import 'poker/poker_setup.dart';
import 'quiz_ui.dart' show showQuizzes;
import 'link.dart';
import 'race_turns.dart';
import 'registry.dart';
import 'replay.dart';
import 'store.dart';
import 'widgets.dart';

const gameBg = Color(0xFF0E0E12);
const _sheet = Color(0xFF17171C);

void _toast(BuildContext context, String t) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 2), behavior: SnackBarBehavior.floating));

Future<void> _openMatch(BuildContext context, String id) => Navigator.of(context, rootNavigator: true).push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => MatchPage(match: id)));

/// What a best score reads like.
String recordText(String game, num v) => switch (game) {
      'word' => 'Best: $v ${v == 1 ? 'try' : 'tries'}',
      'memory' => 'Best: $v turns',
      'racing' => 'Best: ${v}s',
      'carrom' || 'pool' => 'Best: $v shots',
      'country' || 'city' || 'flag' || 'trivia' => 'Best: $v/10',
      _ => 'Best: $v',
    };

/// Which trivia: a topic, or a mix. Null if closed.
Future<Map<String, int>?> _pickTopic(BuildContext context) async {
  final topic = await showModalBottomSheet<int>(
    context: context,
    backgroundColor: _sheet,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        for (final (i, name) in ['All topics', ...triviaTopics].indexed)
          ListTile(dense: true, title: Text(name, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)), onTap: () => Navigator.pop(ctx, i - 1)),
      ]),
    ),
  );
  return topic == null ? null : {'tp': topic};
}

/// Starts a game in a chat: invite card, then the game's screen.
Future<void> startGame(BuildContext context, String chat, GameInfo info, {required bool isGroup}) async {
  await Games.ready();
  var options = const <String, int>{};
  if (info.id == 'trivia') {
    if (!context.mounted) return;
    final picked = await _pickTopic(context);
    if (picked == null) return;
    options = picked;
  }
  if (info.id == 'poker') {
    if (!context.mounted) return;
    final picked = await pokerSetup(context, Games.store.lastOptions(info.id), people: isGroup ? 1 : 2, solo: false);
    if (picked == null) return;
    Games.store.keepOptions(info.id, picked);
    options = picked;
  }
  if (info.id == 'jetpack') {
    if (!context.mounted) return;
    final picked = await jetpackSetup(context, Games.store.lastOptions(info.id), people: 2, solo: false);
    if (picked == null) return;
    Games.store.keepOptions(info.id, picked);
    options = picked;
  }
  final card = await Games.store.create(info.id, chat, peer: isGroup ? null : chat, options: options);
  final err = await sendTextTo(chat, card.encode());
  if (!context.mounted) return;
  if (err != null) {
    _toast(context, err);
    return;
  }
  await _openMatch(context, card.match);
}

/// A game on my own or against the computer.
Future<void> startSolo(BuildContext context, GameInfo info, {int bot = 0}) async {
  await Games.ready();
  var options = const <String, int>{};
  if (info.id == 'trivia') {
    if (!context.mounted) return;
    final picked = await _pickTopic(context);
    if (picked == null) return;
    options = picked;
  }
  if (info.id == 'poker') {
    if (!context.mounted) return;
    final picked = await pokerSetup(context, Games.store.lastOptions(info.id), people: 1, solo: true);
    if (picked == null) return;
    Games.store.keepOptions(info.id, picked);
    options = picked;
  }
  if (info.id == 'jetpack') {
    if (!context.mounted) return;
    final picked = await jetpackSetup(context, Games.store.lastOptions(info.id), people: 1, solo: true);
    if (picked == null) return;
    Games.store.keepOptions(info.id, picked);
    options = picked;
  }
  final m = await Games.store.createSolo(info.id, bot: bot, options: options);
  if (context.mounted) await _openMatch(context, m.id);
}

/// The list of games, by category.
class GameList extends StatelessWidget {
  final bool isGroup, solo;
  final void Function(GameInfo g) onPick;
  final ScrollController? scroll;
  /// "Your own quiz", listed with the guessing games in a chat.
  final VoidCallback? onQuiz;
  const GameList({super.key, required this.isGroup, required this.solo, required this.onPick, this.scroll, this.onQuiz});

  String _line(GameInfo g) {
    if (solo) {
      if (botGames.contains(g.id)) return 'Against the computer';
      if (soloLive.contains(g.id)) return 'Against bots';
      final best = Games.store.records[g.id]?['v'] as num?;
      return best == null ? 'On your own' : recordText(g.id, best);
    }
    if (!isGroup) return '2 players';
    return '${g.minPlayers} to ${g.maxPlayers} players';
  }

  Widget _row(String id, String kind, String name, String line, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            GameIcon(id, kind, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white38, fontSize: 13)),
              ]),
            ),
            const Icon(CupertinoIcons.chevron_right, color: Colors.white24, size: 16),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final games = [for (final g in gameList) if (solo ? soloGames.contains(g.id) || botGames.contains(g.id) || soloLive.contains(g.id) : (isGroup ? g.maxPlayers > 2 : g.minPlayers <= 2)) g];
    return ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(16, 14, 16, 30), children: [
      const Text('Games', style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
      for (final kind in ['Board', 'Cards', 'Action', 'Aim', 'Guess', 'Party'])
        if (games.any((g) => g.kind == kind)) ...[
          Padding(padding: const EdgeInsets.fromLTRB(4, 20, 4, 8), child: Text(kind, style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.w600, fontSize: 14))),
          Material(
            color: const Color(0xFF1C1C22),
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              if (kind == 'Guess' && !solo && onQuiz != null) ...[
                _row('quiz', 'Guess', 'Your own quiz', 'Write questions for them', onQuiz!),
                const Divider(height: 1, indent: 68, color: Colors.white10),
              ],
              for (final (i, g) in games.where((g) => g.kind == kind).indexed) ...[
                if (i > 0) const Divider(height: 1, indent: 68, color: Colors.white10),
                _row(g.id, g.kind, g.name, _line(g), () => onPick(g)),
              ],
            ]),
          ),
        ],
    ]);
  }
}

/// The sheet of games, from a chat's + menu. In my own notes ([solo]) they
/// are the games one person can play.
Future<void> showGamePicker(BuildContext context, String chat, {required bool isGroup, bool solo = false}) async {
  await Games.ready();
  if (!context.mounted) return;
  var bot = 0;
  var quiz = false;
  final picked = await showModalBottomSheet<GameInfo>(
    context: context,
    backgroundColor: gameBg,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.93,
      builder: (_, scroll) => GameList(
        isGroup: isGroup,
        solo: solo,
        scroll: scroll,
        onQuiz: () {
          quiz = true;
          Navigator.pop(ctx);
        },
        onPick: (g) async {
          if (solo && botGames.contains(g.id)) {
            final level = await showModalBottomSheet<int>(
              context: ctx,
              backgroundColor: _sheet,
              builder: (c) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final (name, v) in const [('Easy', 1), ('Hard', 2)]) ListTile(title: Text(name, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)), onTap: () => Navigator.pop(c, v)),
                ]),
              ),
            );
            if (level == null) return;
            bot = level;
          }
          if (ctx.mounted) Navigator.pop(ctx, g);
        },
      ),
    ),
  );
  if (quiz && context.mounted) return showQuizzes(context, chat);
  if (picked == null || !context.mounted) return;
  if (solo) {
    await startSolo(context, picked, bot: bot);
  } else {
    await startGame(context, chat, picked, isGroup: isGroup);
  }
}

/// The invite in the chat. It shows where the game stands. Double-tap a
/// finished one to clear it away.
class GameCardView extends StatelessWidget {
  final GameCard card;
  final String chat, from;
  final VoidCallback? onClear;
  /// Not the newest game in this chat: shown as one thin line.
  final bool older;
  const GameCardView({super.key, required this.card, required this.chat, required this.from, this.onClear, this.older = false});

  Future<void> _open(BuildContext context) async {
    await Games.ready();
    final m = Games.store.matches[card.match] ?? Games.store.invite(card, chat, from);
    if (!context.mounted) return;
    if (m == null) {
      _toast(context, from == Games.store.me ? 'This game is not on this phone any more' : 'This game can\'t be opened here');
      return;
    }
    await _openMatch(context, m.id);
  }

  @override
  Widget build(BuildContext context) {
    unawaited(Games.ready());
    final info = gamesById[card.game];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 24),
      child: ListenableBuilder(
        listenable: Games.store,
        builder: (context, _) {
          final m = Games.store.matches[card.match];
          final me = Games.store.me;
          var line = from == me ? 'Waiting for them' : 'Tap to play';
          var button = from == me ? 'Open' : 'Play';
          final done = m?.status == 'done';
          final endedBy = m?.quit ?? Games.store.ended[card.match] ?? '';
          if (older || done || endedBy.isNotEmpty) {
            return _ThinCard(
              game: info,
              text: '${info?.name ?? card.name} · ${endedBy.isNotEmpty ? _endedLine(endedBy, m, me) : _thinLine(m, me)}',
              onTap: done && info != null ? () => _open(context) : null,
              onDoubleTap: onClear,
            );
          }
          VoidCallback? press;
          if (m != null && m.status == 'lobby' && info != null && info.maxPlayers > 2) {
            final n = m.players.length;
            final mine = m.host == me || Games.store.joined(m);
            line = n < 2 ? (mine ? 'Waiting for someone to join' : 'Tap to join') : '$n joined';
            if (Games.store.canStart(m)) {
              button = 'Start';
              press = () async {
                await Games.store.askStart(m);
                if (context.mounted) await _open(context);
              };
            } else {
              button = mine ? 'Open' : 'Join';
            }
          } else if (m != null && m.status == 'play') {
            line = m.players.contains(me) ? (m.log.isEmpty && from != me ? 'Tap to play' : 'In progress') : 'Being played';
          }
          final wins = Games.store.wins(chat, card.game);
          final mine = wins[me] ?? 0, theirs = wins.entries.where((e) => e.key != me).fold<int>(0, (a, e) => a + e.value);
          return GestureDetector(
            onDoubleTap: onClear,
            child: _Card(
              game: info,
              title: info?.name ?? (card.name.isEmpty ? 'A newer game' : card.name),
              line: line,
              foot: mine + theirs > 0 ? 'Wins: you $mine · them $theirs' : null,
              button: button,
              onTap: info == null ? null : (press ?? () => _open(context)),
            ),
          );
        },
      ),
    );
  }
}

String _endedLine(String by, GameMatch? m, String me) {
  if (by == 'new') return 'Ended';
  if (by == me) return m != null && m.log.isNotEmpty ? 'You left' : 'Cancelled';
  final who = m?.names[by] ?? 'They';
  return m != null && m.log.isNotEmpty ? '$who left' : 'Declined or cancelled';
}

/// How an older game turned out, in a few words.
String _thinLine(GameMatch? m, String me) {
  if (m == null || m.status != 'done' || m.quit.isNotEmpty) return 'Ended';
  final w = m.winners ?? const <int>[];
  if (w.isEmpty) return 'Draw';
  return w.contains(m.players.indexOf(me)) ? 'You won' : 'You lost';
}

class _ThinCard extends StatelessWidget {
  final GameInfo? game;
  final String text;
  final VoidCallback? onTap, onDoubleTap;
  const _ThinCard({required this.game, required this.text, this.onTap, this.onDoubleTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onDoubleTap: onDoubleTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(5, 4, 10, 4),
          decoration: BoxDecoration(color: gameBg, borderRadius: BorderRadius.circular(100)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            GameIcon(game?.id ?? '', game?.kind ?? '', size: 18),
            const SizedBox(width: 6),
            Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 12, decoration: TextDecoration.none))),
          ]),
        ),
      );
}

class _Card extends StatelessWidget {
  final GameInfo? game;
  final String title, line, button;
  final String? foot;
  final VoidCallback? onTap;
  const _Card({required this.game, required this.title, required this.line, required this.button, this.foot, this.onTap});

  @override
  Widget build(BuildContext context) => Container(
        width: 250,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: gameBg, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white12)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            GameIcon(game?.id ?? '', game?.kind ?? '', size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700, decoration: TextDecoration.none)),
                Text(line, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 13)),
              ]),
            ),
          ]),
          if (foot != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(foot!, style: const TextStyle(color: Colors.white38, fontSize: 12))),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: gameButton(button, onTap)),
        ]),
      );
}

/// A game someone shared, in the chat. Tapping watches it.
class GameResultView extends StatelessWidget {
  final GameResult result;
  const GameResultView({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final info = gamesById[result.game];
    final watch = info?.view != null && replayable.contains(result.game) && result.moves.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 24),
      child: _Card(
        game: info,
        title: info?.name ?? result.name,
        line: result.title,
        button: watch ? 'Watch' : 'Result',
        onTap: !watch
            ? null
            : () async {
                await Games.ready();
                if (context.mounted) await Navigator.of(context, rootNavigator: true).push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => ReplayPage(result: result)));
              },
      ),
    );
  }
}

/// The computer thinks away from the screen's thread.
Future<Map<String, dynamic>?> _think(GameState state, bool hard) => Isolate.run(() => botMove(state, hard: hard));

GameState _copyOf(GameState s) => (s as dynamic).copy() as GameState;

/// One game, full screen: waiting, playing, or over.
class MatchPage extends StatefulWidget {
  final String match;
  const MatchPage({super.key, required this.match});
  @override
  State<MatchPage> createState() => _MatchPageState();
}

class _MatchPageState extends State<MatchPage> {
  List<String> _names = const [];
  String _namesFor = '';
  GameLink? _link;
  bool _linked = false; // the live game has connected at least once
  Timer? _beat;
  int _ticks = 0;
  bool _entered = false, _thinking = false, _joining = false;
  DateTime? _called;

  GameStore get store => Games.store;
  GameMatch? get m => store.matches[widget.match];
  bool _isLive(GameMatch match) => gamesById[match.game]?.live != null && (!match.solo || soloLive.contains(match.game));

  @override
  void initState() {
    super.initState();
    store.addListener(_changed);
    Games.ready().then((_) {
      final match = m;
      if (match != null && match.status == 'play') store.resync(match);
      _changed();
    });
    _beat = Timer.periodic(const Duration(seconds: 8), (_) {
      final match = m;
      if (match == null || match.solo) return;
      _ticks++;
      store.beat(match);
      if (match.status == 'play' && !_isLive(match) && _ticks.isEven) store.resync(match);
      // Nudge whoever is missing, once, a little after opening.
      if (_ticks == 2 && match.status == 'play' && !store.allHere(match) && match.log.isNotEmpty) _call(asked: false);
      if (mounted) setState(() {}); // presence runs out by itself
    });
  }

  Future<void> _call({bool asked = true}) async {
    final match = m;
    if (match == null) return;
    if (_called != null && DateTime.now().difference(_called!) < const Duration(seconds: 15)) {
      if (asked && mounted) _toast(context, 'Already sent. Try again in a moment');
      return;
    }
    _called = DateTime.now();
    final told = await store.callOver(match);
    if (asked && mounted) _toast(context, told > 0 ? 'Notification sent' : 'Could not send. Check your connection');
  }

  @override
  void dispose() {
    _beat?.cancel();
    store.removeListener(_changed);
    _link?.close();
    final match = m;
    if (match != null && !match.solo) store.leave(match);
    super.dispose();
  }

  void _changed() {
    final match = m;
    if (match == null || !mounted) return;
    final key = match.players.join(',');
    final moved = store.replacedBy[match.id];
    if (moved != null && store.matches[moved] != null) {
      Navigator.of(context).pushReplacement(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => MatchPage(match: moved)));
      return;
    }
    if (_namesFor != key) {
      if (_namesFor.isNotEmpty && !match.solo) store.enter(match); // tell the newcomers I'm here
      _namesFor = key;
      Games.names(match).then((n) {
        if (mounted) setState(() => _names = n);
      });
    }
    if (!match.solo) {
      // Say I'm here as soon as there is someone to tell.
      if (!_entered) {
        _entered = true;
        store.enter(match);
      }
      // Opening an invite is joining it.
      if (match.status == 'lobby' && match.host != store.me && !store.joined(match) && !_joining) {
        _joining = true;
        store.join(match).then((ok) {
          _joining = false;
          if (!ok && mounted) _toast(context, 'Could not join. Check your connection');
        });
      }
    }
    if (match.status == 'play' && !match.solo && _isLive(match) && _link == null && store.myPlace(match) >= 0) {
      final link = GameLink(store, match);
      _link = link;
      link.ready.addListener(() {
        if (!mounted) return;
        setState(() => _linked = _linked || link.ready.value);
      });
      link.open();
    }
    _botPlays(match);
    setState(() {});
  }

  Future<void> _botPlays(GameMatch match) async {
    final s = match.state;
    if (match.bot == 0 || s == null || _thinking || match.status != 'play' || !s.canMove(1)) return;
    _thinking = true;
    var moved = false;
    try {
      final copy = _copyOf(s);
      final wait = Future<void>.delayed(const Duration(milliseconds: 450));
      final move = await _think(copy, match.bot > 1);
      await wait;
      if (mounted && move != null && identical(m, match)) moved = await store.move(match, move, as: 1);
    } finally {
      _thinking = false;
    }
    // The same side may go again.
    if (moved && mounted && match.status == 'play') unawaited(_botPlays(match));
  }

  /// A two-player game stops while the other is away, once both have been in it.
  bool _away(GameMatch match) => !match.solo && match.players.length == 2 && match.met && !store.allHere(match);

  Widget _waiting(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CupertinoActivityIndicator(color: Colors.white, radius: 16),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            TextButton(onPressed: _call, child: const Text('Notify them')),
          ]),
        ),
      );

  Widget _banner(String text) => Material(
        color: const Color(0xFF26262E),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          child: Row(children: [
            const CupertinoActivityIndicator(color: Colors.white, radius: 8),
            const SizedBox(width: 10),
            Expanded(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13))),
            TextButton(onPressed: _call, child: const Text('Notify')),
          ]),
        ),
      );

  String _others(GameMatch match) {
    final out = [for (var i = 0; i < match.players.length; i++) if (match.players[i] != store.me && !store.isHere(match, match.players[i])) i < _names.length ? _names[i] : 'them'];
    return out.join(', ');
  }

  Widget _lobby(GameMatch match, GameInfo info) {
    final host = match.host == store.me;
    final enough = match.players.length >= info.minPlayers;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          GameIcon(info.id, info.kind, size: 92),
          const SizedBox(height: 14),
          Text(info.name, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(info.maxPlayers == 2 ? '2 players' : '${info.minPlayers} to ${info.maxPlayers} players', style: const TextStyle(color: Colors.white54)),
          const SizedBox(height: 20),
          for (var i = 0; i < match.players.length; i++) Text(i < _names.length ? _names[i] : '…', style: TextStyle(color: playerColors[i % playerColors.length], fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 20),
          if (store.full.contains(match.id) && !store.joined(match))
            const Text('This game is already full', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54))
          else if (info.maxPlayers > 2 && (host || store.joined(match)))
            gameButton(enough ? 'Start' : 'Waiting for players', enough ? () => store.askStart(match) : null)
          else
            Text(host ? 'Waiting for someone to tap the card' : 'Joining', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54)),
        ]),
      ),
    );
  }

  Widget _alone(GameMatch match, GameInfo info) => info.live!(RtCtx(
        me: 0,
        players: 1,
        seed: match.seed,
        names: const ['You'],
        send: (_) {},
        inbox: const Stream.empty(),
        finish: (w) => store.finishLive(match, w),
        options: match.options,
      ));

  Widget _live(GameMatch match, GameInfo info) {
    if (match.solo) return _alone(match, info);
    final link = _link;
    if (link == null) return const SizedBox.shrink();
    final who = _others(match);
    if (!_linked) {
      return _waiting(store.allHere(match) ? 'Connecting' : 'Waiting for ${who.isEmpty ? 'the others' : who}');
    }
    return Column(children: [
      if (!link.ready.value && match.status == 'play') _banner('Paused. Waiting for ${who.isEmpty ? 'the connection' : who}'),
      Expanded(
        child: info.live!(RtCtx(
          me: store.myPlace(match),
          players: match.players.length,
          seed: match.seed,
          names: _names.length == match.players.length ? _names : List.filled(match.players.length, 'Player'),
          send: link.send,
          inbox: link.inbox,
          finish: (w) => store.finishLive(match, w),
          connected: () => link.ready.value || match.status == 'done',
          options: match.options,
        )),
      ),
    ]);
  }

  Widget _turns(GameMatch match, GameInfo info) {
    final state = match.state!;
    if (state is RaceTurns && match.solo) state.ghost = ((store.records['racing']?['path'] as List?) ?? const []).cast<int>();
    final names = _names.length == match.players.length ? _names : List.filled(match.players.length, 'Player');
    final away = match.status == 'play' && _away(match);
    final two = match.players.length == 2;
    final clock = match.solo || !two || (match.met && store.allHere(match));
    final view = info.view!(GameCtx<GameState>(state, store.myPlace(match), names, (move) => store.move(match, move), running: !away, clock: clock));
    final missing = !match.solo && match.status == 'play' && two && !store.allHere(match);
    return Column(children: [
      if (missing) _banner(away ? 'Paused. Waiting for ${_others(match)}' : '${_others(match)} isn\'t here yet'),
      Expanded(child: view),
    ]);
  }

  Future<void> _share(GameMatch match) async {
    final result = store.resultOf(match, await Games.publicNames(match));
    if (result == null || !mounted) return;
    await Navigator.of(context, rootNavigator: true).push(ShareSheetRoute(IncomingShare('game-${match.id}', result.encode(), const [])));
  }

  Future<void> _again(GameMatch match, GameInfo info) async {
    final nav = Navigator.of(context);
    if (match.solo) {
      final next = await store.createSolo(info.id, bot: match.bot, options: match.options);
      await nav.pushReplacement(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => MatchPage(match: next.id)));
      return;
    }
    // One rematch for everyone: theirs if they asked first, else a new one.
    final r = await store.rematch(match);
    if (r == null) return;
    final (card, fresh) = r;
    if (fresh) {
      final err = await sendTextTo(match.chat, card.encode());
      if (err != null) {
        if (mounted) _toast(context, err);
        return;
      }
    }
    await nav.pushReplacement(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => MatchPage(match: store.replacedBy[card.match] ?? card.match)));
  }

  Future<void> _leaveGame(GameMatch match) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave the game?'),
        content: Text(match.solo ? 'This game ends.' : 'It ends for everyone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Leave', style: TextStyle(color: Color(0xFFFF453A)))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await store.quit(match);
    if (mounted) Navigator.pop(context);
  }

  Widget _overBar(GameMatch match, GameInfo info) {
    if (match.quit.isNotEmpty) {
      return SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: Text(_endedLine(match.quit, match, store.me), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700))));
    }
    final alone = match.solo && match.bot == 0;
    final best = alone ? (store.records[info.id]?['v'] as num?) : null;
    final mine = alone ? store.soloScore(match) : null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (mine != null || best != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text([if (mine != null) recordText(info.id, mine).replaceFirst('Best', 'You'), if (best != null) recordText(info.id, best)].join('   '), style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
            ),
          if (match.next.isNotEmpty && match.nextFrom != store.me && !match.solo)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('${match.names[match.nextFrom] ?? 'They'} wants a rematch', style: const TextStyle(color: Color(0xFF30D158), fontWeight: FontWeight.w800))),
          Row(children: [
            Expanded(child: gameButton('Share', () => _share(match), color: Colors.white)),
            const SizedBox(width: 10),
            Expanded(child: gameButton(match.next.isNotEmpty && match.nextFrom != store.me ? 'Join rematch' : 'Play again', () => _again(match, info))),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final match = m;
    final info = match == null ? null : gamesById[match.game];
    Widget body;
    if (match == null || info == null) {
      body = const Center(child: Text('This game is gone', style: TextStyle(color: Colors.white54)));
    } else if (match.status == 'lobby') {
      body = _lobby(match, info);
    } else if (match.quit.isNotEmpty && _isLive(match)) {
      body = const Center(child: Text('Game over', style: TextStyle(color: Colors.white, fontSize: 22)));
    } else if (_isLive(match)) {
      // Stays on screen when it ends, so the last moment can be seen.
      body = _link == null && (!match.solo || match.quit.isNotEmpty) ? const Center(child: Text('Game over', style: TextStyle(color: Colors.white, fontSize: 22))) : _live(match, info);
    } else if (match.state == null) {
      body = const Center(child: CupertinoActivityIndicator(color: Colors.white));
    } else {
      body = _turns(match, info);
    }
    return Theme(
      data: ThemeData.dark(useMaterial3: true),
      child: Scaffold(
        backgroundColor: gameBg,
        appBar: AppBar(
          backgroundColor: gameBg,
          foregroundColor: Colors.white,
          leading: IconButton(icon: const Icon(CupertinoIcons.xmark), onPressed: () => Navigator.pop(context)),
          title: Text(info?.name ?? 'Game', style: const TextStyle(fontWeight: FontWeight.w800)),
          actions: [
            if (match != null && match.status != 'done' && (match.solo || match.host == store.me || store.joined(match)))
              TextButton(onPressed: () => _leaveGame(match), child: const Text('Leave', style: TextStyle(color: Color(0xFFFF453A), fontWeight: FontWeight.w700))),
          ],
        ),
        body: SafeArea(child: body),
        bottomNavigationBar: match != null && info != null && match.status == 'done' ? _overBar(match, info) : null,
      ),
    );
  }
}
