import 'dart:async';
import '../../data/db/database.dart';
import '../identity/identity_service.dart';
import '../relay/relay_service.dart';
import '../settings/settings_service.dart';
import 'poll.dart';

class _SettingsBackend implements PollBackend {
  static const _key = 'polls_v1';
  @override
  String? read() => SettingsService().rawString(_key);
  @override
  Future<void> write(String value) => SettingsService().putString(_key, value);
}

/// Voting in polls and hearing other people's votes.
class Polls {
  Polls._();
  static final store = PollStore(_SettingsBackend());

  static String get _me => IdentityService().deviceId;

  /// My answer to the poll in message [messageId]. An empty list takes my
  /// vote back. Everyone else in the chat is told.
  static Future<void> vote(String conversationId, String messageId, Poll poll, List<int> chosen) async {
    if (!await store.applyVote(messageId, poll, _me, chosen)) return;
    await _tell(conversationId, PollNote(messageId, vote: chosen));
  }

  /// Ends a poll I made: no more votes, the results stay.
  static Future<void> end(String conversationId, Message m) async {
    if (m.fromId != _me || Poll.parse(m.plaintext) == null) return;
    await store.end(m.messageId);
    await _tell(conversationId, PollNote(m.messageId, end: true));
  }

  static Future<void> _tell(String conversationId, PollNote note) async {
    final relay = RelayService();
    final audience = await relay.audienceOf(conversationId);
    final text = PollNote(note.poll, vote: note.vote, end: note.end, groupId: audience.isGroup ? conversationId : null).encode();
    for (final peer in audience.peers) {
      unawaited(relay.sendEncryptedText(peer, text));
    }
  }

  /// A vote or an end from [from]. Only people in the chat can vote, and only
  /// the poll's maker can end it.
  static Future<void> receive(String from, String plaintext) async {
    final n = PollNote.parse(plaintext);
    if (n == null) return;
    final m = await database.messagesDao.getByMessageId(n.poll);
    if (m == null) return;
    final poll = Poll.parse(m.plaintext);
    if (poll == null) return;
    final chat = n.groupId ?? from;
    if (m.conversationId != chat) return;
    if (n.groupId != null && !await database.groupsDao.isMember(n.groupId!, from)) return;
    if (n.end) {
      if (m.fromId == from) await store.end(n.poll);
      return;
    }
    await store.applyVote(n.poll, poll, from, n.vote ?? const []);
  }
}
