import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:drift/drift.dart' show Value;
import '../identity/identity_service.dart';
import '../messages/group_events.dart';
import '../pay/pay_protocol.dart';
import '../people/people.dart';
import '../settings/settings_service.dart';
import '../relay/control_messages.dart';
import '../relay/relay_service.dart';
import '../../data/db/database.dart';
import 'split_math.dart';

String _cut(String s, int n) => s.length > n ? s.substring(0, n) : s;

class Expense {
  final String id;
  final int ver;
  final bool del;
  final String title, cat, by;
  final int total, ts;
  final String paidBy;
  final Map<String, int> shares; // what each person owes for it (after tax and discount)
  final int sub; // the bill before tax and discount (0: same as total)
  final int taxBp, discBp; // in hundredths of a percent
  final String how; // equal | exact | percent | shares
  final Map<String, int> inputs; // what was typed: paise, hundredths of a percent, or shares
  final String ch; // the chapter it belongs to ('' for none)
  const Expense({
    required this.id, required this.ver, required this.del, required this.title, required this.cat, required this.by,
    required this.total, required this.ts, required this.paidBy, required this.shares,
    this.sub = 0, this.taxBp = 0, this.discBp = 0, this.how = 'exact', this.inputs = const {}, this.ch = '',
  });

  int get subtotal => sub > 0 ? sub : total;

  Expense tombstone(String by) => Expense(
      id: id, ver: ver + 1, del: true, title: title, cat: cat, by: by, total: total,
      ts: DateTime.now().millisecondsSinceEpoch, paidBy: paidBy, shares: shares, ch: ch);

  Map<String, dynamic> toJson() => {
        'i': id, 'v': ver, if (del) 'd': true, 't': title, 'c': cat, 'by': by, 'a': total, 'ts': ts, 'p': paidBy, 'sh': shares,
        if (sub > 0 && sub != total) 'sb': sub,
        if (taxBp > 0) 'tx': taxBp,
        if (discBp > 0) 'dc': discBp,
        if (how != 'exact') 'hw': how,
        if (inputs.isNotEmpty) 'in': inputs,
        if (ch.isNotEmpty) 'ch': ch,
      };

  static Expense? from(dynamic j) {
    try {
      final m = j as Map<String, dynamic>;
      final shares = (m['sh'] as Map).map((k, v) => MapEntry(k as String, (v as num).toInt()));
      final total = (m['a'] as num).toInt();
      final del = m['d'] == true;
      if (!del && (total <= 0 || total > 100000000 || shares.values.any((x) => x < 0) || shares.values.fold<int>(0, (a, b) => a + b) != total)) return null;
      int n(String k, int max) {
        final v = (m[k] as num?)?.toInt() ?? 0;
        return v < 0 || v > max ? 0 : v;
      }
      final how = const ['equal', 'exact', 'percent', 'shares'].contains(m['hw']) ? m['hw'] as String : 'exact';
      final inputs = m['in'] is Map ? (m['in'] as Map).map((k, v) => MapEntry(k as String, (v as num).toInt())) : <String, int>{};
      return Expense(
        id: m['i'] as String, ver: (m['v'] as num).toInt(), del: del,
        title: _cut(((m['t'] as String?) ?? '').trim(), 60), cat: splitCategories.containsKey(m['c']) ? m['c'] as String : 'other',
        by: m['by'] as String? ?? '', total: total, ts: (m['ts'] as num).toInt(), paidBy: m['p'] as String, shares: shares,
        sub: n('sb', 100000000), taxBp: n('tx', 10000), discBp: n('dc', 10000), how: how, inputs: inputs,
        ch: _cut((m['ch'] as String?) ?? '', 64),
      );
    } catch (_) {
      return null;
    }
  }
}

class Settlement {
  final String id, from, to;
  final int paise, ts, ver;
  final bool del;
  final String ch; // chapter ('' for none)
  /// The one who got the money said "Got it".
  final bool ok;
  const Settlement({required this.id, required this.from, required this.to, required this.paise, required this.ts, this.ver = 1, this.del = false, this.ch = '', this.ok = false});
  Settlement removed() => Settlement(id: id, from: from, to: to, paise: paise, ts: ts, ver: ver + 1, del: true, ch: ch, ok: ok);
  Settlement confirmed() => Settlement(id: id, from: from, to: to, paise: paise, ts: ts, ver: ver + 1, del: del, ch: ch, ok: true);
  Map<String, dynamic> toJson() => {'i': id, 'f': from, 't': to, 'a': paise, 'ts': ts, 'v': ver, if (del) 'd': true, if (ch.isNotEmpty) 'ch': ch, if (ok) 'ok': true};
  static Settlement? from_(dynamic j) {
    try {
      final m = j as Map<String, dynamic>;
      final a = (m['a'] as num).toInt();
      if (a <= 0 || a > 100000000) return null;
      return Settlement(id: m['i'] as String, from: m['f'] as String, to: m['t'] as String, paise: a, ts: (m['ts'] as num).toInt(), ver: (m['v'] as num?)?.toInt() ?? 1, del: m['d'] == true, ch: _cut((m['ch'] as String?) ?? '', 64), ok: m['ok'] == true);
    } catch (_) {
      return null;
    }
  }
}

/// A named group of expenses inside one chat, like a trip.
class Chapter {
  final String id, name;
  final int ver, ts;
  final bool del;
  const Chapter({required this.id, required this.name, required this.ver, required this.ts, this.del = false});
  Map<String, dynamic> toJson() => {'i': id, 'n': name, 'v': ver, 'ts': ts, if (del) 'd': true};
  static Chapter? from(dynamic j) {
    try {
      final m = j as Map<String, dynamic>;
      final n = _cut(((m['n'] as String?) ?? '').trim(), 40);
      if (n.isEmpty) return null;
      return Chapter(id: m['i'] as String, name: n, ver: (m['v'] as num).toInt(), ts: (m['ts'] as num).toInt(), del: m['d'] == true);
    } catch (_) {
      return null;
    }
  }
}

class Ledger {
  final Map<String, Expense> expenses = {};
  final Map<String, Settlement> settlements = {};
  final Map<String, Chapter> chapters = {};
  bool on = false;

  bool putChapter(Chapter c) {
    final old = chapters[c.id];
    if (old != null && old.ver >= c.ver) return false;
    chapters[c.id] = c;
    return true;
  }

  List<Chapter> liveChapters() => chapters.values.where((c) => !c.del).toList()..sort((a, b) => b.ts.compareTo(a.ts));

  /// Newest version wins; a tie goes to the later time, then the larger id.
  bool putExpense(Expense e) {
    final old = expenses[e.id];
    if (old != null && (old.ver > e.ver || (old.ver == e.ver && (old.ts > e.ts || (old.ts == e.ts && old.by.compareTo(e.by) >= 0))))) return false;
    expenses[e.id] = e;
    return true;
  }

  bool putSettlement(Settlement s) {
    final old = settlements[s.id];
    if (old != null && old.ver >= s.ver) return false;
    settlements[s.id] = s;
    return true;
  }

  /// positive: is owed; negative: owes. With [chapter], only that chapter.
  Map<String, int> net({String? chapter}) {
    final n = <String, int>{};
    void add(String k, int v) => n[k] = (n[k] ?? 0) + v;
    for (final e in expenses.values) {
      if (e.del || (chapter != null && e.ch != chapter)) continue;
      add(e.paidBy, e.total);
      e.shares.forEach((k, v) => add(k, -v));
    }
    for (final s in settlements.values) {
      if (s.del || (chapter != null && s.ch != chapter)) continue;
      add(s.from, s.paise);
      add(s.to, -s.paise);
    }
    n.removeWhere((_, v) => v == 0);
    return n;
  }

  List<Expense> liveExpenses({String? chapter}) => (expenses.values.where((e) => !e.del && (chapter == null || e.ch == chapter)).toList()..sort((a, b) => b.ts.compareTo(a.ts)));

  Map<String, dynamic> toJson() => {'on': on, 'x': [for (final e in expenses.values) e.toJson()], 's': [for (final s in settlements.values) s.toJson()], 'c': [for (final c in chapters.values) c.toJson()]};

  static Ledger fromJson(Map<String, dynamic> j) {
    final l = Ledger()..on = j['on'] == true;
    for (final x in (j['x'] as List? ?? [])) {
      final e = Expense.from(x);
      if (e != null) l.putExpense(e);
    }
    for (final s in (j['s'] as List? ?? [])) {
      final t = Settlement.from_(s);
      if (t != null) l.putSettlement(t);
    }
    for (final c in (j['c'] as List? ?? [])) {
      final t = Chapter.from(c);
      if (t != null) l.putChapter(t);
    }
    return l;
  }
}

const _head = '${controlPrefix}sx:';

/// Shared expense lists, kept on each phone and passed around as encrypted
/// notes. Every phone keeps the same list because the newest edit of each
/// expense wins.
class SplitStore extends ChangeNotifier {
  SplitStore._();
  static final SplitStore instance = SplitStore._();

  final _ledgers = <String, Ledger>{};
  Directory? _dir;
  final _uuid = const Uuid();

  Future<Directory> _folder() async {
    if (_dir != null) return _dir!;
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/split');
    if (!await d.exists()) await d.create(recursive: true);
    return _dir = d;
  }

  File _file(Directory d, String conv) => File('${d.path}/${base64Url.encode(utf8.encode(conv)).replaceAll('=', '')}.json');

  /// Every chat's list on this phone that is turned on, by chat id.
  Future<Map<String, Ledger>> all() async {
    final out = <String, Ledger>{};
    try {
      final d = await _folder();
      for (final f in await d.list().toList()) {
        if (f is! File || !f.path.endsWith('.json')) continue;
        var name = f.uri.pathSegments.last.replaceAll('.json', '');
        while (name.length % 4 != 0) {
          name += '=';
        }
        try {
          final conv = utf8.decode(base64Url.decode(name));
          final l = await ledger(conv);
          if (l.on) out[conv] = l;
        } catch (_) {}
      }
    } catch (_) {}
    return out;
  }

  /// The list if it is already loaded.
  Ledger? peek(String conv) => _ledgers[conv];

  Future<Ledger> ledger(String conv) async {
    final have = _ledgers[conv];
    if (have != null) return have;
    final f = _file(await _folder(), conv);
    Ledger l;
    try {
      l = await f.exists() ? Ledger.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>) : Ledger();
    } catch (_) {
      l = Ledger();
    }
    return _ledgers[conv] = l;
  }

  Future<void> _save(String conv) async {
    final l = _ledgers[conv];
    if (l == null) return;
    try {
      await _file(await _folder(), conv).writeAsString(jsonEncode(l.toJson()));
    } catch (_) {}
    notifyListeners();
  }

  String get me => IdentityService().deviceId;

  /// Sends a change to everyone in the chat. People in [alert] get a
  /// notification for it; everyone else gets it silently.
  Future<void> _broadcast(String conv, Map<String, dynamic> ev, {Set<String> alert = const {}}) async {
    final aud = await RelayService().audienceOf(conv);
    final body = {if (aud.isGroup) 'g': conv, ...ev};
    final quiet = '$_head${jsonEncode(body)}';
    final loud = '$_head${jsonEncode({...body, 'nt': true})}';
    for (final p in aud.peers) {
      await RelayService().sendEncryptedText(p, alert.contains(p) ? loud : quiet);
    }
  }

  Future<void> turnOn(String conv) async {
    final l = await ledger(conv);
    l.on = true;
    await _save(conv);
    await sync(conv);
  }

  /// Local only: the shared list stays on the other phones.
  Future<void> turnOff(String conv) async {
    final l = await ledger(conv);
    l.on = false;
    await _save(conv);
  }

  /// Sends everything I have, so a phone that missed something catches up.
  Future<void> sync(String conv) async {
    final l = await ledger(conv);
    await _broadcast(conv, {'k': 'snap', 'x': [for (final e in l.expenses.values) e.toJson()], 's': [for (final s in l.settlements.values) s.toJson()], 'c': [for (final c in l.chapters.values) c.toJson()]});
  }

  String newId() => _uuid.v4();

  Future<void> saveExpense(String conv, Expense e) async {
    final l = await ledger(conv);
    final isNew = !l.expenses.containsKey(e.id);
    l.putExpense(e);
    await _save(conv);
    // Everyone who paid or owes on a new expense hears about it.
    final alert = isNew && !e.del ? {e.paidBy, ...e.shares.entries.where((x) => x.value > 0).map((x) => x.key)} : <String>{};
    await _broadcast(conv, {'k': 'x', 'e': e.toJson()}, alert: alert);
  }

  // ── Chapters ──────────────────────────────────────────────────────────────

  Future<Chapter> saveChapter(String conv, String name, {Chapter? old}) async {
    final l = await ledger(conv);
    final c = Chapter(id: old?.id ?? newId(), name: name.trim(), ver: (old?.ver ?? 0) + 1, ts: old?.ts ?? DateTime.now().millisecondsSinceEpoch);
    l.putChapter(c);
    await _save(conv);
    await _broadcast(conv, {'k': 'c', 'c': c.toJson()});
    return c;
  }

  /// Removes a chapter and everything in it, for everyone.
  Future<void> deleteChapter(String conv, Chapter c) async {
    final l = await ledger(conv);
    l.putChapter(Chapter(id: c.id, name: c.name, ver: c.ver + 1, ts: c.ts, del: true));
    for (final e in l.liveExpenses(chapter: c.id)) {
      l.putExpense(e.tombstone(me));
    }
    for (final s in l.settlements.values.where((s) => !s.del && s.ch == c.id).toList()) {
      l.putSettlement(s.removed());
    }
    await _save(conv);
    await sync(conv);
  }

  Future<void> deleteExpense(String conv, Expense e) => saveExpense(conv, e.tombstone(me));

  Future<void> addSettlement(String conv, String from, String to, int paise, {String? id, bool tell = true, String ch = ''}) async {
    final l = await ledger(conv);
    final s = Settlement(id: id ?? newId(), from: from, to: to, paise: paise, ts: DateTime.now().millisecondsSinceEpoch, ch: ch);
    if (!l.putSettlement(s)) return;
    await _save(conv);
    if (tell) await _broadcast(conv, {'k': 's', 's': s.toJson()}, alert: {from, to});
  }

  Future<void> undoSettlement(String conv, Settlement s) async {
    final l = await ledger(conv);
    final u = s.removed();
    l.putSettlement(u);
    await _save(conv);
    await _broadcast(conv, {'k': 's', 's': u.toJson()});
  }

  /// A note from another phone.
  Future<void> receive(String from, String text) async {
    if (!text.startsWith(_head)) return;
    try {
      final j = jsonDecode(text.substring(_head.length)) as Map<String, dynamic>;
      final g = j['g'] as String?;
      final conv = g ?? from;
      if (g != null && !await database.groupsDao.isMember(g, from)) return;
      if (g == null && !await _isContact(from)) return;
      final l = await ledger(conv);
      var changed = false;
      switch (j['k']) {
        case 'x':
          final e = Expense.from(j['e']);
          if (e != null && _inMembers(e)) {
            final isNew = !l.expenses.containsKey(e.id);
            changed = l.putExpense(e);
            if (changed && isNew && !e.del) await _tellChat(conv, e, from);
          }
        case 's':
          final s = Settlement.from_(j['s']);
          if (s != null) {
            final isNew = !l.settlements.containsKey(s.id);
            changed = l.putSettlement(s);
            if (changed && isNew && !s.del && s.to == me) {
              await _line(conv, '${People.instance.nameOf(s.from)} settled ${rupees(s.paise)} · PeerX Split', read: false);
            }
          }
        case 'c':
          final ch = Chapter.from(j['c']);
          if (ch != null) changed = l.putChapter(ch);
        case 'snap':
          for (final x in (j['c'] as List? ?? []).take(500)) {
            final ch = Chapter.from(x);
            if (ch != null && l.putChapter(ch)) changed = true;
          }
          for (final x in (j['x'] as List? ?? []).take(2000)) {
            final e = Expense.from(x);
            if (e != null && l.putExpense(e)) changed = true;
          }
          for (final x in (j['s'] as List? ?? []).take(2000)) {
            final s = Settlement.from_(x);
            if (s != null && l.putSettlement(s)) changed = true;
          }
      }
      if (changed) {
        l.on = true;
        await _save(conv);
      }
    } catch (_) {}
  }

  bool _inMembers(Expense e) => true;

  Future<bool> _isContact(String id) async {
    final c = await database.contactsDao.getContact(id);
    return c != null && const ['active', 'saved', 'hidden'].contains(c.status);
  }

  /// I paid someone outside the app: recorded for everyone, and a line in the
  /// chat. They can say "Got it".
  Future<void> markPaid(String conv, String to, int paise, {String ch = ''}) async {
    await addSettlement(conv, me, to, paise, ch: ch);
    await _line(conv, 'You settled ${rupees(paise)} with ${People.instance.nameOf(to)} · PeerX Split');
  }

  /// Someone paid me: recorded, and already confirmed (I'm the one who got it).
  Future<void> theyPaid(String conv, String from, int paise, {String ch = ''}) async {
    final l = await ledger(conv);
    final s = Settlement(id: newId(), from: from, to: me, paise: paise, ts: DateTime.now().millisecondsSinceEpoch, ch: ch, ok: true);
    if (!l.putSettlement(s)) return;
    await _save(conv);
    await _broadcast(conv, {'k': 's', 's': s.toJson()}, alert: {from});
  }

  /// "Got it": I received a payment someone marked as paid to me.
  Future<void> confirm(String conv, Settlement s) async {
    if (s.to != me || s.ok || s.del) return;
    final l = await ledger(conv);
    final c = s.confirmed();
    l.putSettlement(c);
    await _save(conv);
    await _broadcast(conv, {'k': 's', 's': c.toJson()});
  }

  /// A line in the chat when someone adds an expense that involves me.
  Future<void> _tellChat(String conv, Expense e, String from) async {
    final mine = e.shares[me] ?? 0;
    if (mine <= 0 && e.paidBy != me) return;
    final who = People.instance.nameOf(from);
    final text = e.paidBy == me
        ? 'PeerX Split: $who added "${e.title}" ${rupees(e.total)}. Others owe you ${rupees(e.total - mine)}'
        : 'PeerX Split: "${e.title}" ${rupees(e.total)}. You owe ${rupees(mine)}';
    await _line(conv, text);
  }

  Future<void> _line(String conv, String text, {bool read = true}) async {
    try {
      await database.messagesDao.insertMessage(MessagesCompanion(
        conversationId: Value(conv),
        fromId: const Value('system'),
        ciphertext: const Value(''),
        plaintext: Value(groupEventMessage(GroupEvent(GroupEventKind.note, text))),
        sentAt: Value(DateTime.now().millisecondsSinceEpoch),
        delivered: const Value(true),
        read: Value(read),
        messageId: Value('sx-${_uuid.v4()}'),
        isQueued: const Value(false),
      ));
    } catch (_) {}
  }

  /// A small reminder line in the 1:1 chat with someone who owes me, not a
  /// message. Once every 12 hours per person.
  Future<String?> nudge(String peerId, int paise, String where) async {
    final key = 'sx_nudge_$peerId';
    final last = int.tryParse(SettingsService().rawString(key) ?? '') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - last < 12 * 3600 * 1000) return 'You already nudged them recently';
    final id = await RelayService().sendEncryptedText(peerId, '${controlPrefix}sxn:${jsonEncode({'a': paise, 'w': where})}');
    if (id == null) return 'Could not send';
    await _line(peerId, 'You nudged ${People.instance.nameOf(peerId)} for ${rupees(paise)}', read: true);
    await SettingsService().putString(key, '$now');
    return null;
  }

  Future<void> receiveNudge(String from, String text) async {
    if (!await _isContact(from)) return;
    try {
      final j = jsonDecode(text.substring('${controlPrefix}sxn:'.length)) as Map<String, dynamic>;
      final a = (j['a'] as num).toInt();
      if (a <= 0 || a > 100000000) return;
      final w = (j['w'] as String? ?? '');
      await _line(from, '${People.instance.nameOf(from)} nudged you: you owe ${rupees(a)}${w.isEmpty ? '' : ' ($w)'}', read: false);
    } catch (_) {}
  }

  /// Takes expenses off the list for everyone.
  Future<void> deleteMany(String conv, Iterable<Expense> list) async {
    final l = await ledger(conv);
    for (final e in list) {
      l.putExpense(e.tombstone(me));
    }
    await _save(conv);
    await sync(conv);
  }

  /// Wipes the whole list (expenses and payments) for everyone.
  Future<void> clearAll(String conv, {String? chapter}) async {
    final l = await ledger(conv);
    for (final s in l.settlements.values.where((s) => !s.del && (chapter == null || s.ch == chapter)).toList()) {
      l.putSettlement(s.removed());
    }
    await deleteMany(conv, l.liveExpenses(chapter: chapter));
  }

  /// Records every outstanding balance (in [chapter], if given) as paid.
  Future<void> settleAll(String conv, {String? chapter}) async {
    final l = await ledger(conv);
    for (final d in simplify(l.net(chapter: chapter))) {
      await addSettlement(conv, d.from, d.to, d.paise, ch: chapter ?? '');
    }
  }

}
