import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:uuid/uuid.dart';
import '../../data/db/database.dart';
import '../identity/identity_service.dart';
import '../people/people.dart';
import '../relay/control_messages.dart';
import '../relay/relay_service.dart';
import '../settings/settings_service.dart';
import '../attachments/attachment.dart';
import 'group_events.dart';

/// Disappearing messages and view-once photos.
///
/// A chat can have a timer: messages sent or received after it was switched
/// on are deleted from the phone when they are that old. Both phones are told
/// when it changes, and each keeps its own clock.

const _kIndex = 'dm_index';
String _kTimer(String conv) => 'dm_$conv';

/// The choices, in seconds (0 is off).
const disappearChoices = <int, String>{
  0: 'Off',
  3600: '1 hour',
  86400: '24 hours',
  604800: '7 days',
  2592000: '30 days',
};

String disappearLabel(int s) => disappearChoices[s] ?? (s % 3600 == 0 ? '${s ~/ 3600} hours' : '$s seconds');

class Disappearing {
  Disappearing._();
  static final Disappearing instance = Disappearing._();

  Timer? _timer;
  final _uuid = const Uuid();

  /// Starts the clock that deletes old messages.
  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) => sweep());
    unawaited(sweep());
  }

  List<String> _index() {
    try {
      final raw = SettingsService().rawString(_kIndex);
      return raw == null ? [] : (jsonDecode(raw) as List).whereType<String>().toList();
    } catch (_) {
      return [];
    }
  }

  ({int seconds, int since})? _of(String conv) {
    try {
      final raw = SettingsService().rawString(_kTimer(conv));
      if (raw == null) return null;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final s = (j['s'] as num).toInt();
      return s <= 0 ? null : (seconds: s, since: (j['t'] as num).toInt());
    } catch (_) {
      return null;
    }
  }

  /// The timer for a chat, in seconds (0 when off).
  int secondsFor(String conv) => _of(conv)?.seconds ?? 0;

  /// Sets the timer here and tells the others in the chat.
  Future<void> set(String conv, int seconds) async {
    await _store(conv, seconds);
    await _line(conv, seconds == 0 ? 'You turned off disappearing messages' : 'You set messages to disappear after ${disappearLabel(seconds)}');
    try {
      final aud = await RelayService().audienceOf(conv);
      final note = '${controlPrefix}timer:${jsonEncode({'s': seconds, if (aud.isGroup) 'g': conv})}';
      for (final p in aud.peers) {
        await RelayService().sendEncryptedText(p, note);
      }
    } catch (_) {}
  }

  Future<void> _store(String conv, int seconds) async {
    await SettingsService().putString(_kTimer(conv), jsonEncode({'s': seconds, 't': DateTime.now().millisecondsSinceEpoch}));
    final idx = _index();
    if (!idx.contains(conv)) {
      idx.add(conv);
      await SettingsService().putString(_kIndex, jsonEncode(idx));
    }
  }

  /// Another phone changed the timer.
  Future<void> receive(String from, String text) async {
    try {
      final j = jsonDecode(text.substring('${controlPrefix}timer:'.length)) as Map<String, dynamic>;
      final s = (j['s'] as num).toInt();
      if (s < 0 || s > 365 * 86400) return;
      final g = j['g'] as String?;
      if (g != null && !await database.groupsDao.isMember(g, from)) return;
      final conv = g ?? from;
      if (secondsFor(conv) == s) return;
      await _store(conv, s);
      final who = People.instance.nameOf(from);
      await _line(conv, s == 0 ? '$who turned off disappearing messages' : '$who set messages to disappear after ${disappearLabel(s)}');
    } catch (_) {}
  }

  /// Deletes what is older than each chat's timer.
  Future<void> sweep() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final conv in _index()) {
      final t = _of(conv);
      if (t == null) continue;
      try {
        final cutoff = now - t.seconds * 1000;
        final old = await (database.select(database.messages)
              ..where((m) => m.conversationId.equals(conv) & m.sentAt.isBetweenValues(t.since, cutoff) & m.fromId.equals('system').not()))
            .get();
        for (final m in old) {
          await database.messagesDao.deleteMessage(m.messageId);
        }
      } catch (_) {}
    }
  }

  Future<void> _line(String conv, String text) async {
    try {
      await database.messagesDao.insertMessage(MessagesCompanion(
        conversationId: Value(conv),
        fromId: const Value('system'),
        ciphertext: const Value(''),
        plaintext: Value(groupEventMessage(GroupEvent(GroupEventKind.note, text))),
        sentAt: Value(DateTime.now().millisecondsSinceEpoch),
        delivered: const Value(true),
        read: const Value(true),
        messageId: Value('dm-${_uuid.v4()}'),
        isQueued: const Value(false),
      ));
    } catch (_) {}
  }
}

// ── View once ────────────────────────────────────────────────────────────────

/// A photo or video marked to be seen once is sent as an ordinary file with
/// this at the start of its name, so older versions still show it.
const oncePrefix = 'once_';
bool isOnceName(String name) => name.startsWith(oncePrefix);

class ViewOnce {
  /// I opened a view-once photo or video: delete it here and tell the sender.
  static Future<void> opened(String messageId) async {
    try {
      final m = await database.messagesDao.getByMessageId(messageId);
      if (m == null) return;
      final sender = m.fromId;
      final word = await _kindWord(messageId);
      await _replace(messageId, 'You opened a view-once $word');
      if (sender != IdentityService().deviceId) {
        await RelayService().sendEncryptedText(sender, '${controlPrefix}once:${jsonEncode({'m': messageId})}');
      }
    } catch (_) {}
  }

  static Future<String> _kindWord(String messageId) async {
    final a = AttachmentInfo.fromRef((await database.messagesDao.getByMessageId(messageId))?.plaintext);
    return a?.kind == 'video' ? 'video' : 'photo';
  }

  /// Takes the file off the phone and leaves a line in its place.
  static Future<void> _replace(String messageId, String text) async {
    final m = await database.messagesDao.getByMessageId(messageId);
    if (m == null) return;
    await deleteAttachmentFile(m.plaintext);
    await database.messagesDao.savePlaintext(messageId, groupEventMessage(GroupEvent(GroupEventKind.note, text)));
  }

  /// They opened the one I sent.
  static Future<void> receive(String from, String text) async {
    try {
      final j = jsonDecode(text.substring('${controlPrefix}once:'.length)) as Map<String, dynamic>;
      final id = j['m'] as String;
      final m = await database.messagesDao.getByMessageId(id);
      if (m == null || m.fromId != IdentityService().deviceId) return;
      if (AttachmentInfo.fromRef(m.plaintext) == null) return;
      await _replace(id, '${People.instance.nameOf(from)} opened your view-once ${await _kindWord(id)}');
    } catch (_) {}
  }
}
