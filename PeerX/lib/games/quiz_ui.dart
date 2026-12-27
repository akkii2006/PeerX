import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../core/relay/relay_service.dart';
import '../core/share/send_shared.dart';
import '../data/db/database.dart';
import 'app.dart';
import 'icons.dart';
import 'quizbook.dart';
import 'widgets.dart';

const _bg = Color(0xFF0E0E12), _card = Color(0xFF1C1C22), _green = Color(0xFF30D158);

Widget _dark(Widget child) => Theme(data: ThemeData.dark(useMaterial3: true).copyWith(colorScheme: const ColorScheme.dark(primary: _green)), child: child);

Route<T> _page<T>(Widget child) => CupertinoPageRoute<T>(fullscreenDialog: true, builder: (_) => _dark(child));

/// The name to show for a player (tests put their own here).
Future<String> Function(String id) quizName = _nameOf;

Future<String> _nameOf(String id) async {
  if (id == Games.store.me) return 'You';
  try {
    final nick = (await database.contactsDao.getContact(id))?.nickname?.trim();
    return nick != null && nick.isNotEmpty ? nick : await RelayService().displayNameOf(id);
  } catch (_) {
    return 'Someone';
  }
}

/// Everyone's scores, best first, as (name, score).
Future<List<(String, int, String)>> _board(FriendQuiz q) async {
  final all = Games.quizzes.results[q.id] ?? const <String, List<int>>{};
  final out = [for (final e in all.entries) (await quizName(e.key), q.score(e.value), e.key)];
  out.sort((a, b) => b.$2.compareTo(a.$2));
  return out;
}

/// From a chat's + menu: send a saved quiz, or write a new one.
Future<void> showQuizzes(BuildContext context, String chat) async {
  await Games.quizzes.load();
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(_page<void>(_QuizList(chat: chat)));
}

class _QuizList extends StatelessWidget {
  final String chat;
  const _QuizList({required this.chat});

  Future<void> _send(BuildContext context, FriendQuiz q) async {
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    // A fresh card each time, so every chat has its own scores.
    final card = FriendQuiz(newQuizId(), q.title, q.asks);
    final err = await sendTextTo(chat, card.encode());
    if (err != null) {
      messenger.showSnackBar(SnackBar(content: Text(err)));
    } else {
      nav.pop();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(backgroundColor: _bg, title: const Text('Quizzes', style: TextStyle(fontWeight: FontWeight.w800))),
        body: ListenableBuilder(
          listenable: Games.quizzes,
          builder: (context, _) => ListView(padding: const EdgeInsets.all(16), children: [
            gameButton('New quiz', () async {
              final made = await Navigator.of(context).push<FriendQuiz>(_page(const QuizEditor()));
              if (made == null) return;
              await Games.quizzes.keep(made);
              if (context.mounted) await _send(context, made);
            }),
            const SizedBox(height: 16),
            for (final q in Games.quizzes.saved)
              Card(
                color: _card,
                child: ListTile(
                  title: Text(q.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${q.asks.length} question${q.asks.length == 1 ? '' : 's'}'),
                  onTap: () => _send(context, q),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        icon: const Icon(CupertinoIcons.pencil),
                        onPressed: () async {
                          final made = await Navigator.of(context).push<FriendQuiz>(_page(QuizEditor(start: q)));
                          if (made != null) await Games.quizzes.keep(made);
                        }),
                    IconButton(icon: const Icon(CupertinoIcons.trash, color: Color(0xFFFF453A)), onPressed: () => Games.quizzes.remove(q.id)),
                  ]),
                ),
              ),
            if (Games.quizzes.saved.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Tap a quiz to send it', textAlign: TextAlign.center, style: TextStyle(color: Colors.white38))),
          ]),
        ),
      );
}

/// One question being written.
class _Draft {
  final ask = TextEditingController();
  final options = List.generate(4, (_) => TextEditingController());
  int right = 0;
  void dispose() {
    ask.dispose();
    for (final o in options) {
      o.dispose();
    }
  }

  bool get empty => ask.text.trim().isEmpty && options.every((o) => o.text.trim().isEmpty);

  /// The finished question, or what is missing.
  (Ask?, String) finish() {
    if (ask.text.trim().isEmpty) return (null, 'needs a question');
    final kept = [for (var i = 0; i < 4; i++) if (options[i].text.trim().isNotEmpty) i];
    if (kept.length < 2) return (null, 'needs at least two answers');
    if (!kept.contains(right)) return (null, 'has no right answer marked');
    return (Ask(ask.text.trim(), [for (final i in kept) options[i].text.trim()], kept.indexOf(right)), '');
  }
}

class QuizEditor extends StatefulWidget {
  final FriendQuiz? start;
  const QuizEditor({super.key, this.start});
  @override
  State<QuizEditor> createState() => _QuizEditorState();
}

class _QuizEditorState extends State<QuizEditor> {
  late final _title = TextEditingController(text: widget.start?.title ?? '');
  late final _drafts = <_Draft>[
    for (final a in widget.start?.asks ?? const <Ask>[])
      _Draft()
        ..ask.text = a.ask
        ..right = a.right,
    if (widget.start == null) _Draft(),
  ];

  @override
  void initState() {
    super.initState();
    final asks = widget.start?.asks ?? const <Ask>[];
    for (var i = 0; i < asks.length; i++) {
      for (var k = 0; k < asks[i].options.length; k++) {
        _drafts[i].options[k].text = asks[i].options[k];
      }
    }
  }

  @override
  void dispose() {
    _title.dispose();
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  void _say(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  void _done() {
    if (_title.text.trim().isEmpty) return _say('Give the quiz a name');
    final asks = <Ask>[];
    for (var i = 0; i < _drafts.length; i++) {
      if (_drafts[i].empty) continue;
      final (ask, wrong) = _drafts[i].finish();
      if (ask == null) return _say('Question ${i + 1} $wrong');
      asks.add(ask);
    }
    if (asks.isEmpty) return _say('Add a question');
    Navigator.pop(context, FriendQuiz(widget.start?.id ?? newQuizId(), _title.text.trim(), asks));
  }

  Widget _field(TextEditingController c, String hint, int max) => TextField(
        controller: c,
        maxLength: max,
        minLines: 1,
        maxLines: 3,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: hint, counterText: '', isDense: true, border: const UnderlineInputBorder()),
      );

  Future<void> _close() async {
    if (_title.text.trim().isEmpty && _drafts.every((d) => d.empty)) return Navigator.pop(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(title: const Text('Discard this quiz?'), actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep writing')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Discard', style: TextStyle(color: Color(0xFFFF453A)))),
      ]),
    );
    if (ok == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => _dark(PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) {
          if (!did) _close();
        },
        child: Scaffold(
          backgroundColor: _bg,
          appBar: AppBar(
            backgroundColor: _bg,
            leading: IconButton(icon: const Icon(CupertinoIcons.xmark), onPressed: _close),
            title: const Text('Your quiz', style: TextStyle(fontWeight: FontWeight.w800)),
            actions: [TextButton(onPressed: _done, child: Text(widget.start == null ? 'Send' : 'Save', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)))],
          ),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
            _field(_title, 'Name, such as "How well do you know me?"', maxTitle),
            for (var i = 0; i < _drafts.length; i++)
              Card(
                key: ObjectKey(_drafts[i]),
                color: _card,
                margin: const EdgeInsets.only(top: 14),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                  child: Column(children: [
                    Row(children: [
                      Text('Question ${i + 1}', style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (_drafts.length > 1)
                        IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(CupertinoIcons.xmark_circle, size: 20, color: Colors.white38),
                            onPressed: () {
                              final d = _drafts[i];
                              setState(() => _drafts.removeAt(i));
                              WidgetsBinding.instance.addPostFrameCallback((_) => d.dispose());
                            }),
                    ]),
                    _field(_drafts[i].ask, 'Question', maxAsk),
                    for (var k = 0; k < 4; k++)
                      Row(children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Right answer',
                          icon: Icon(_drafts[i].right == k ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle, color: _drafts[i].right == k ? _green : Colors.white38),
                          onPressed: () => setState(() => _drafts[i].right = k),
                        ),
                        Expanded(child: _field(_drafts[i].options[k], k < 2 ? 'Answer ${k + 1}' : 'Answer ${k + 1} (optional)', maxOption)),
                      ]),
                  ]),
                ),
              ),
            const SizedBox(height: 14),
            if (_drafts.length < maxQuestions) OutlinedButton(onPressed: () => setState(() => _drafts.add(_Draft())), child: const Text('Add a question')),
            const Padding(padding: EdgeInsets.only(top: 8), child: Text('Tap a circle to mark the right answer', textAlign: TextAlign.center, style: TextStyle(color: Colors.white38))),
          ]),
        ),
      ));
}

/// Answering someone's quiz, one question at a time.
class TakeQuizPage extends StatefulWidget {
  final FriendQuiz quiz;
  final String chat;
  const TakeQuizPage({super.key, required this.quiz, required this.chat});
  @override
  State<TakeQuizPage> createState() => _TakeQuizPageState();
}

class _TakeQuizPageState extends State<TakeQuizPage> {
  final _answers = <int>[];
  int? _picked; // shown right or wrong for a moment

  Future<void> _pick(int i) async {
    if (_picked != null) return;
    setState(() => _picked = i);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    if (!mounted) return;
    setState(() {
      _answers.add(i);
      _picked = null;
    });
    if (_answers.length == widget.quiz.asks.length) {
      var others = <String>[];
      try {
        others = (await RelayService().audienceOf(widget.chat)).peers;
      } catch (_) {}
      await Games.quizzes.answer(widget.quiz.id, _answers, others);
      if (mounted) await Navigator.of(context).pushReplacement(_page<void>(QuizResultsPage(quiz: widget.quiz)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.quiz;
    final i = _answers.length.clamp(0, q.asks.length - 1);
    final a = q.asks[i];
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(backgroundColor: _bg, title: Text(q.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Text('Question ${i + 1} of ${q.asks.length}', style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          Text(a.ask, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 22),
          for (var k = 0; k < a.options.length; k++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: _picked == null ? _card : (k == a.right ? const Color(0xFF1F7A3A) : (k == _picked ? const Color(0xFF8A2F2A) : _card)),
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _pick(k),
                  child: Padding(padding: const EdgeInsets.all(16), child: Text(a.options[k], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The leaderboard, and what each person chose.
class QuizResultsPage extends StatelessWidget {
  final FriendQuiz quiz;
  const QuizResultsPage({super.key, required this.quiz});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(backgroundColor: _bg, title: Text(quiz.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
        body: ListenableBuilder(
          listenable: Games.quizzes,
          builder: (context, _) => FutureBuilder(
            future: _board(quiz),
            builder: (context, snap) {
              final board = snap.data ?? const [];
              final all = Games.quizzes.results[quiz.id] ?? const <String, List<int>>{};
              return ListView(padding: const EdgeInsets.all(16), children: [
                if (board.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Text('No one has taken it yet', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54))),
                for (final (rank, row) in board.indexed)
                  ListTile(
                    leading: Text('${rank + 1}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    title: Text(row.$1, style: const TextStyle(fontWeight: FontWeight.w700)),
                    trailing: Text('${row.$2}/${quiz.asks.length}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _green)),
                  ),
                if (board.isNotEmpty) const Divider(height: 30),
                if (board.isNotEmpty)
                  for (var i = 0; i < quiz.asks.length; i++)
                    Card(
                      color: _card,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(quiz.asks[i].ask, style: const TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(quiz.asks[i].options[quiz.asks[i].right], style: const TextStyle(color: _green, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 8),
                          for (final row in board)
                            if (all[row.$3] case final a? when i < a.length && a[i] < quiz.asks[i].options.length)
                              Text('${row.$1}: ${quiz.asks[i].options[a[i]]}', style: TextStyle(color: a[i] == quiz.asks[i].right ? Colors.white70 : const Color(0xFFFF8A80), fontSize: 13)),
                        ]),
                      ),
                    ),
              ]);
            },
          ),
        ),
      );
}

/// The quiz in the chat, with the scores so far.
class QuizCardView extends StatelessWidget {
  final FriendQuiz quiz;
  final String chat;
  final bool mine; // I wrote it
  final VoidCallback? onClear;
  const QuizCardView({super.key, required this.quiz, required this.chat, required this.mine, this.onClear});

  @override
  Widget build(BuildContext context) {
    unawaited(Games.quizzes.load());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 24),
      child: ListenableBuilder(
        listenable: Games.quizzes,
        builder: (context, _) {
          final taken = Games.quizzes.mine(quiz.id);
          final see = mine || taken != null;
          void open() => Navigator.of(context, rootNavigator: true).push(_page<void>(see ? QuizResultsPage(quiz: quiz) : TakeQuizPage(quiz: quiz, chat: chat)));
          // Once I've taken it, one thin line; tapping it shows the scores.
          if (!mine && taken != null) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: open,
              onDoubleTap: onClear,
              child: Container(
                padding: const EdgeInsets.fromLTRB(5, 4, 10, 4),
                decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(100)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const GameIcon('quiz', 'Guess', size: 18),
                  const SizedBox(width: 6),
                  Flexible(child: Text('${quiz.title} · ${quiz.score(taken)}/${quiz.asks.length}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 12, decoration: TextDecoration.none))),
                ]),
              ),
            );
          }
          return GestureDetector(
            onDoubleTap: onClear,
            child: Container(
              width: 250,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white12)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  const GameIcon('quiz', 'Guess', size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(quiz.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                      Text('${quiz.asks.length} question${quiz.asks.length == 1 ? '' : 's'}', style: const TextStyle(color: Colors.white60, fontSize: 13)),
                    ]),
                  ),
                ]),
                if (mine)
                  FutureBuilder(
                    future: _board(quiz),
                    builder: (context, snap) => Column(children: [
                      for (final row in (snap.data ?? const <(String, int, String)>[]).take(5))
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(children: [
                            Expanded(child: Text(row.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13))),
                            Text('${row.$2}/${quiz.asks.length}', style: const TextStyle(color: _green, fontSize: 13, fontWeight: FontWeight.w800)),
                          ]),
                        ),
                    ]),
                  ),
                const SizedBox(height: 12),
                SizedBox(width: double.infinity, child: gameButton(see ? 'Results' : 'Take it', open)),
              ]),
            ),
          );
        },
      ),
    );
  }
}
