// Quizzes people write for each other. The quiz travels as a card in the chat;
// each person's answers go back to everyone in it as an encrypted note.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'store.dart';

/// The card in a chat, and the note with someone's answers.
const quizCardPrefix = '\u0013qz:';
const quizNotePrefix = '\u0001peerx:qz:';

const maxQuestions = 20, maxTitle = 60, maxAsk = 200, maxOption = 80;

class Ask {
  final String ask;
  final List<String> options;
  final int right;
  const Ask(this.ask, this.options, this.right);
  List<Object> toJson() => [ask, options, right];
}

class FriendQuiz {
  final String id, title;
  final List<Ask> asks;
  const FriendQuiz(this.id, this.title, this.asks);

  Map<String, dynamic> toJson() => {'i': id, 'h': title, 'q': [for (final a in asks) a.toJson()]};

  /// Older versions show the card as text, so it starts with what to do.
  String encode() => '$quizCardPrefix${jsonEncode({'t': 'Quiz. Update PeerX to take it', ...toJson()})}';

  /// A quiz from another phone or from disk, or null if it makes no sense.
  static FriendQuiz? from(Object? raw) {
    try {
      final j = raw as Map;
      final id = j['i'] as String, title = (j['h'] as String).trim(), q = j['q'] as List;
      if (!RegExp(r'^[a-z0-9]{8,32}$').hasMatch(id) || title.isEmpty || title.length > maxTitle || q.isEmpty || q.length > maxQuestions) return null;
      final asks = <Ask>[];
      for (final x in q) {
        final l = x as List;
        final ask = l[0] as String, options = (l[1] as List).cast<String>().toList(), right = l[2] as int;
        if (ask.isEmpty || ask.length > maxAsk || options.length < 2 || options.length > 4 || options.any((o) => o.isEmpty || o.length > maxOption) || right < 0 || right >= options.length) return null;
        asks.add(Ask(ask, options, right));
      }
      return FriendQuiz(id, title, asks);
    } catch (_) {
      return null;
    }
  }

  static FriendQuiz? parse(String? text) {
    if (text == null || !text.startsWith(quizCardPrefix) || text.length > 40000) return null;
    try {
      return from(jsonDecode(text.substring(quizCardPrefix.length)));
    } catch (_) {
      return null;
    }
  }

  int score(List<int> answers) => [for (var i = 0; i < asks.length && i < answers.length; i++) if (answers[i] == asks[i].right) 1].length;
}

String newQuizId() {
  final r = math.Random.secure();
  return List.generate(8, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// My own quizzes, and everyone's answers to the ones that have been sent.
class QuizBook extends ChangeNotifier {
  final GameHost host;
  QuizBook(this.host);

  final saved = <FriendQuiz>[];
  /// Card id to who answered to what they chose.
  final results = <String, Map<String, List<int>>>{};
  Future<void>? _loading;
  Future<void> _writing = Future.value();

  Future<void> load() => _loading ??= _load();

  Future<File?> _file() async {
    final d = await host.dir();
    return d == null ? null : File('${d.path}/quizzes.json');
  }

  Future<void> _load() async {
    try {
      final f = await _file();
      if (f == null || !await f.exists()) return;
      final j = jsonDecode(await f.readAsString()) as Map;
      for (final x in j['s'] as List) {
        final q = FriendQuiz.from(x);
        if (q != null) saved.add(q);
      }
      for (final e in (j['r'] as Map).entries) {
        results['${e.key}'] = {for (final p in (e.value as Map).entries) '${p.key}': (p.value as List).cast<int>().toList()};
      }
      notifyListeners();
    } catch (_) {}
  }

  void _changed() {
    notifyListeners();
    _writing = _writing.then((_) async {
      try {
        final f = await _file();
        if (f == null) return;
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(jsonEncode({'s': [for (final q in saved) q.toJson()], 'r': results}), flush: true);
        await tmp.rename(f.path);
      } catch (_) {}
    });
  }

  Future<void> flush() => _writing;

  Future<void> keep(FriendQuiz q) async {
    await load();
    saved.removeWhere((x) => x.id == q.id);
    saved.insert(0, q);
    if (saved.length > 100) saved.removeLast();
    _changed();
  }

  Future<void> remove(String id) async {
    await load();
    saved.removeWhere((x) => x.id == id);
    _changed();
  }

  List<int>? mine(String card) => results[card]?[host.me];

  /// My answers, told to [others]. Only the first go counts.
  Future<void> answer(String card, List<int> answers, List<String> others) async {
    await load();
    if (mine(card) != null) return;
    _put(card, host.me, answers);
    for (final id in others) {
      if (id != host.me) await host.send(id, '$quizNotePrefix${jsonEncode({'i': card, 'a': answers})}');
    }
  }

  void _put(String card, String who, List<int> answers) {
    final m = results[card] ??= {};
    if (m.containsKey(who) || m.length >= 300) return;
    m[who] = answers;
    while (results.length > 300) {
      results.remove(results.keys.first);
    }
    _changed();
  }

  Future<void> receive(String from, String text) async {
    await load();
    try {
      final j = jsonDecode(text.substring(quizNotePrefix.length)) as Map;
      final id = j['i'] as String, a = (j['a'] as List).cast<int>().toList();
      if (!RegExp(r'^[a-z0-9]{8,32}$').hasMatch(id) || a.isEmpty || a.length > maxQuestions || a.any((x) => x < 0 || x > 3)) return;
      _put(id, from, a);
    } catch (_) {}
  }
}
