import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../core/identity/identity_service.dart';
import '../core/relay/relay_service.dart';
import '../core/settings/app_prefs.dart';
import '../core/settings/settings_service.dart';
import '../data/db/database.dart';
import 'quiz.dart';
import 'quizbook.dart';
import 'registry.dart';
import 'store.dart';
import 'poker/poker_driver.dart';

/// The games on this phone, over PeerX's own encrypted notes.
class _AppHost extends GameHost {
  @override
  String get me => IdentityService().deviceId;
  @override
  Future<bool> send(String to, String text) async => await RelayService().sendEncryptedText(to, text) != null;
  @override
  Future<bool> sendLive(String to, String text) => RelayService().sendLive(to, text);
  @override
  Future<Directory?> dir() async => Directory('${(await getApplicationDocumentsDirectory()).path}/games').create(recursive: true);
  @override
  Future<String> nameOf(String id) async {
    if (id != me) return RelayService().displayNameOf(id);
    final n = SettingsService().displayName.trim();
    return n.isEmpty ? id.substring(0, 6).toUpperCase() : n;
  }
}

/// How long a finished (or forgotten) game card stays, when clearing is on.
const gameCardLife = Duration(hours: 2);

/// Whether a game card should go now. [sent] is when the card arrived.
bool gameCardIsStale(GameMatch? m, int sent, int now) {
  final last = m == null || m.updated < sent ? sent : m.updated;
  return now - last > gameCardLife.inMilliseconds;
}

class Games {
  static GameStore store = GameStore(_AppHost(), gamesById); // tests put their own here
  static QuizBook quizzes = QuizBook(_AppHost());

  static Future<void> ready() async {
    await store.load();
    PokerDriver.instance.start();
    try {
      await Countries.load();
    } catch (_) {}
  }

  /// What to call a player here: my own name for them if I have one, else
  /// what they call themselves.
  static Future<List<String>> names(GameMatch m) async {
    final out = <String>[];
    for (final id in m.players) {
      if (id == store.me) {
        out.add('You');
        continue;
      }
      if (id == botId) {
        out.add('Computer');
        continue;
      }
      String? name;
      try {
        final nick = (await database.contactsDao.getContact(id))?.nickname?.trim();
        name = nick != null && nick.isNotEmpty ? nick : (m.names[id] ?? await RelayService().displayNameOf(id));
      } catch (_) {
        name = m.names[id];
      }
      out.add(name ?? 'Player');
    }
    return out;
  }

  /// Names as they go into a shared result: mine by name, not "You".
  static Future<List<String>> publicNames(GameMatch m) async {
    final n = await names(m);
    final mine = store.myPlace(m);
    if (mine >= 0) n[mine] = await store.host.nameOf(store.me);
    return n;
  }

  /// "Sam is waiting in Chess", shown inside the app. Set by the screens.
  static void Function(String from, String game, String match)? showNudge;

  static Future<void> nudged(String from, String text) async {
    try {
      await ready();
      final j = jsonDecode(text.substring(gameAlertPrefix.length)) as Map<String, dynamic>;
      final match = '${j['m']}';
      var game = '${j['g']}';
      if (game.length > 30) game = game.substring(0, 30);
      if (store.onScreen != match) showNudge?.call(from, game, match);
    } catch (_) {}
  }

  /// Takes old game cards out of a chat, if that is switched on.
  static Future<void> sweep(String chat) async {
    if (!AppPrefs.instance.b('gameAutoClear')) return;
    await ready();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final row in await database.messagesDao.recentForBrowsing(chat)) {
      final card = GameCard.parse(row.plaintext);
      if (card != null && gameCardIsStale(store.matches[card.match], row.sentAt, now)) {
        await database.messagesDao.deleteMessage(row.messageId);
      }
    }
  }
}
