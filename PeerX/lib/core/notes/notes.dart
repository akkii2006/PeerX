import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../data/db/database.dart';
import '../identity/identity_service.dart';
import '../notifications/notification_service.dart';
import '../settings/app_prefs.dart';

/// Marks a reminder or a checklist in my own chat. These never leave the
/// phone: they are rows in my own chat, and a reminder's alert is a
/// notification the phone itself schedules.
const notePrefix = '\u0014note:';

class NoteItem {
  final String text;
  final bool done;
  const NoteItem(this.text, {this.done = false});
  NoteItem toggled() => NoteItem(text, done: !done);
}

/// A reminder (a title and a time) or a checklist (a title and items, and a
/// time if it should remind me too).
class Note {
  final String kind; // 'r' reminder, 'c' checklist
  final String title;
  final int at; // when to remind, ms since epoch; 0 for none
  final bool done;
  final List<NoteItem> items;

  const Note({
    required this.kind,
    required this.title,
    this.at = 0,
    this.done = false,
    this.items = const [],
  });

  bool get isReminder => kind == 'r';
  bool get isCall => kind == 'k'; // "Call me": title is the caller's name
  bool get isChecklist => kind == 'c';
  DateTime? get when =>
      at == 0 ? null : DateTime.fromMillisecondsSinceEpoch(at);
  int get ticked => items.where((i) => i.done).length;

  /// A checklist with every item ticked counts as done.
  bool get finished => isChecklist
      ? (done || (items.isNotEmpty && ticked == items.length))
      : (done || (isCall && at <= DateTime.now().millisecondsSinceEpoch));

  /// Still waiting to go off.
  bool get pending => at > 0 && !finished;

  Note copy({String? title, int? at, bool? done, List<NoteItem>? items}) =>
      Note(
        kind: kind,
        title: title ?? this.title,
        at: at ?? this.at,
        done: done ?? this.done,
        items: items ?? this.items,
      );

  String encode() =>
      notePrefix +
      jsonEncode({
        'k': kind,
        't': title,
        if (at > 0) 'a': at,
        if (done) 'd': 1,
        if (items.isNotEmpty)
          'i': [
            for (final i in items) [i.text, i.done ? 1 : 0],
          ],
      });

  static Note? parse(String? plaintext) {
    if (plaintext == null || !plaintext.startsWith(notePrefix)) return null;
    try {
      final j =
          jsonDecode(plaintext.substring(notePrefix.length))
              as Map<String, dynamic>;
      return Note(
        kind: j['k'] as String? ?? 'r',
        title: j['t'] as String? ?? '',
        at: (j['a'] as num?)?.toInt() ?? 0,
        done: j['d'] == 1,
        items: [
          for (final e in (j['i'] as List? ?? const []))
            NoteItem((e as List)[0] as String, done: e.length > 1 && e[1] == 1),
        ],
      );
    } catch (_) {
      return null;
    }
  }

  /// Short text for the chat list and quotes.
  String get preview {
    if (isChecklist) return '☑︎ ${title.isEmpty ? 'Checklist' : title}';
    if (isCall) return '📞 Call from $title';
    return '⏰ $title';
  }
}

/// Keeps the phone's scheduled alerts in step with the reminders in my chat.
class Notes {
  Notes._();

  static String get me => IdentityService().deviceId;

  /// Reminders, checklists and Call me: always on iPhone, a beta on Android.
  static bool get available =>
      defaultTargetPlatform != TargetPlatform.android || AppPrefs.instance.b('notesBeta');

  /// Notification id for a note. Kept positive, as Android wants.
  static int alertId(String messageId) =>
      ('note:$messageId').hashCode & 0x7fffffff;

  /// Adds a reminder or checklist to my chat, and schedules its alert.
  static Future<String> add(Note n) => addWithId(const Uuid().v4(), n);

  /// Adds a note under a given id ("Call me" uses the call's id).
  static Future<String> addWithId(String id, Note n) async {
    await database.messagesDao.insertMessage(
      MessagesCompanion(
        conversationId: Value(me),
        fromId: Value(me),
        ciphertext: const Value(''),
        plaintext: Value(n.encode()),
        sentAt: Value(DateTime.now().millisecondsSinceEpoch),
        delivered: const Value(true),
        read: const Value(true),
        messageId: Value(id),
        isQueued: const Value(false),
      ),
    );
    await _schedule(id, n);
    return id;
  }

  /// Saves a changed note and moves (or removes) its alert.
  static Future<void> save(String messageId, Note n) async {
    await database.messagesDao.savePlaintext(messageId, n.encode());
    await _schedule(messageId, n);
  }

  /// Before a note's message is deleted: its alert goes too.
  static Future<void> forget(String messageId) =>
      cancelAlert(alertId(messageId));

  /// The phone's scheduled alerts. Replaced in tests.
  static Future<void> Function({
    required int id,
    required String title,
    required String body,
    required DateTime at,
    required String messageId,
  })
  setAlert = NotificationService().scheduleNote;
  static Future<void> Function(int id) cancelAlert =
      NotificationService().cancelNote;

  static Future<void> _schedule(String messageId, Note n) async {
    await cancelAlert(alertId(messageId));
    if (n.isCall || !n.pending || n.at <= DateTime.now().millisecondsSinceEpoch) return;
    final body = n.isChecklist
        ? (n.items.isEmpty
              ? 'Checklist'
              : '${n.items.length - n.ticked} left: ${n.items.where((i) => !i.done).map((i) => i.text).take(4).join(', ')}')
        : 'Reminder';
    try {
      await setAlert(
        id: alertId(messageId),
        title: n.title.isEmpty
            ? (n.isChecklist ? 'Checklist' : 'Reminder')
            : n.title,
        body: body,
        at: DateTime.fromMillisecondsSinceEpoch(n.at),
        messageId: messageId,
      );
    } catch (e) {
      debugPrint('reminder alert: $e');
    }
  }

  /// Every reminder and checklist in my chat, newest first.
  static Future<List<(Message, Note)>> all() async {
    final rows = await database.messagesDao.recentForBrowsing(
      me,
      limit: 100000,
    );
    return [
      for (final m in rows.reversed)
        if (Note.parse(m.plaintext) case final n?) (m, n),
    ];
  }

  static bool _synced = false;

  /// At start: every alert that should be set is set, and only those. An
  /// update or a restore can drop the phone's scheduled alerts.
  static Future<void> sync() async {
    if (_synced) return;
    _synced = true;
    try {
      final want = <int>{};
      for (final (m, n) in await all()) {
        if (n.pending && n.at > DateTime.now().millisecondsSinceEpoch) {
          want.add(alertId(m.messageId));
          await _schedule(m.messageId, n);
        }
      }
      await NotificationService().dropNotesExcept(want);
    } catch (e) {
      debugPrint('notes sync: $e');
    }
  }
}
