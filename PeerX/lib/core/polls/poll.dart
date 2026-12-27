import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../relay/control_messages.dart' show controlPrefix;

/// A poll card in a chat. Older apps show it as text, so it starts with
/// what it is.
const pollPrefix = '\u0017poll:';

/// A vote, or the poll being ended, between phones. Never shown, never
/// counted as unread, never a notification.
const pollNotePrefix = '${controlPrefix}poll:';

const pollMaxOptions = 10;
const pollMaxQuestion = 200;
const pollMaxOption = 80;

class Poll {
  final String question;
  final List<String> options;
  final bool multi; // more than one answer allowed
  const Poll(this.question, this.options, {this.multi = false});

  String get preview => 'Poll: $question';

  String encode() {
    final fallback = 'Poll: $question\n${[for (var i = 0; i < options.length; i++) '${i + 1}. ${options[i]}'].join('\n')}\nUpdate PeerX to vote';
    return '$pollPrefix${jsonEncode({'t': fallback, 'q': question, 'o': options, if (multi) 'm': 1})}';
  }

  /// A poll that can be sent: a question and 2 to 10 different choices.
  static Poll? make(String question, List<String> options, {bool multi = false}) {
    final q = question.trim();
    final seen = <String>{};
    final o = <String>[];
    for (final raw in options) {
      final t = raw.trim();
      if (t.isEmpty || !seen.add(t.toLowerCase())) continue;
      o.add(t.length > pollMaxOption ? t.substring(0, pollMaxOption) : t);
    }
    if (q.isEmpty || o.length < 2 || o.length > pollMaxOptions) return null;
    return Poll(q.length > pollMaxQuestion ? q.substring(0, pollMaxQuestion) : q, o, multi: multi);
  }

  static Poll? parse(String? text) {
    if (text == null || !text.startsWith(pollPrefix)) return null;
    try {
      final j = jsonDecode(text.substring(pollPrefix.length)) as Map<String, dynamic>;
      final q = '${j['q'] ?? ''}'.trim();
      final raw = j['o'];
      if (q.isEmpty || raw is! List || raw.length < 2 || raw.length > pollMaxOptions) return null;
      final o = [for (final x in raw) '$x'];
      if (o.any((x) => x.trim().isEmpty)) return null;
      return Poll(
        q.length > pollMaxQuestion ? q.substring(0, pollMaxQuestion) : q,
        [for (final x in o) x.length > pollMaxOption ? x.substring(0, pollMaxOption) : x],
        multi: j['m'] == 1 || j['m'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

/// A vote or an end, as it travels.
class PollNote {
  final String poll; // the poll card's message id
  final List<int>? vote; // null when ending
  final bool end;
  final String? groupId;
  const PollNote(this.poll, {this.vote, this.end = false, this.groupId});

  String encode() => '$pollNotePrefix${jsonEncode({'p': poll, if (vote != null) 'v': vote, if (end) 'e': 1, if (groupId != null) 'g': groupId})}';

  static PollNote? parse(String text) {
    if (!text.startsWith(pollNotePrefix)) return null;
    try {
      final j = jsonDecode(text.substring(pollNotePrefix.length)) as Map<String, dynamic>;
      final p = j['p'];
      if (p is! String || p.isEmpty || p.length > 80) return null;
      final g = j['g'];
      final end = j['e'] == 1;
      final v = j['v'];
      List<int>? vote;
      if (v is List) {
        if (v.length > pollMaxOptions) return null;
        vote = [for (final x in v) if (x is int) x];
        if (vote.length != v.length) return null;
      }
      if (!end && vote == null) return null;
      return PollNote(p, vote: vote, end: end, groupId: g is String && g.isNotEmpty ? g : null);
    } catch (_) {
      return null;
    }
  }
}

/// Who voted for what in one poll, as this phone knows it.
class PollState {
  final Map<String, List<int>> votes; // voter -> chosen options
  final bool ended;
  const PollState(this.votes, this.ended);

  int count(int option) => votes.values.where((v) => v.contains(option)).length;
  int get voters => votes.values.where((v) => v.isNotEmpty).length;
  List<String> votersFor(int option) => [for (final e in votes.entries) if (e.value.contains(option)) e.key];
}

/// Where votes are kept: a small map in the app's own settings (stays on this
/// phone). Tests give a memory one.
abstract class PollBackend {
  String? read();
  Future<void> write(String value);
}

/// Every poll's votes. The phone that votes tells everyone in the chat; each
/// phone counts for itself, so no server is involved.
class PollStore extends ChangeNotifier {
  PollStore(this._backend);

  final PollBackend _backend;
  static const _keep = 400; // the newest polls only

  final _polls = <String, Map<String, List<int>>>{};
  final _ended = <String>{};
  final _order = <String>[];
  bool _loaded = false;

  void _load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = _backend.read();
      if (raw == null || raw.isEmpty) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      for (final e in (j['p'] as Map<String, dynamic>? ?? const {}).entries) {
        _polls[e.key] = {
          for (final v in (e.value as Map<String, dynamic>).entries) v.key: [for (final x in v.value as List) x as int],
        };
      }
      _ended.addAll([for (final x in j['e'] as List? ?? const []) '$x']);
      _order.addAll([for (final x in j['o'] as List? ?? const []) '$x']);
    } catch (_) {}
  }

  Future<void> _save() async {
    while (_order.length > _keep) {
      final old = _order.removeAt(0);
      _polls.remove(old);
      _ended.remove(old);
    }
    notifyListeners();
    await _backend.write(jsonEncode({'p': _polls, 'e': _ended.toList(), 'o': _order}));
  }

  void _touch(String poll) {
    _order.remove(poll);
    _order.add(poll);
  }

  PollState stateOf(String poll) {
    _load();
    return PollState(Map.unmodifiable(_polls[poll] ?? const {}), _ended.contains(poll));
  }

  /// Applies a vote (mine or someone's). Wrong option numbers, a second
  /// answer in a one-answer poll, and votes after the end are refused.
  Future<bool> applyVote(String poll, Poll p, String voter, List<int> chosen) async {
    _load();
    if (_ended.contains(poll)) return false;
    final clean = chosen.toSet().toList()..sort();
    if (clean.any((i) => i < 0 || i >= p.options.length)) return false;
    if (!p.multi && clean.length > 1) return false;
    final votes = _polls.putIfAbsent(poll, () => {});
    if (clean.isEmpty) {
      votes.remove(voter);
    } else {
      votes[voter] = clean;
    }
    _touch(poll);
    await _save();
    return true;
  }

  Future<void> end(String poll) async {
    _load();
    if (!_ended.add(poll)) return;
    _polls.putIfAbsent(poll, () => {});
    _touch(poll);
    await _save();
  }
}
