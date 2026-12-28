import '../watch/watch.dart';
import '../polls/poll.dart';
import '../cloud/cloud_invite.dart';
import '../location/location_card.dart';
import '../notes/notes.dart';
import '../../games/store.dart' show GameCard, GameResult;
import '../../games/quizbook.dart' show FriendQuiz;
import 'dart:convert';
import '../attachments/attachment.dart';
import 'erase.dart';
import '../wallet/pay_protocol.dart';
import '../pay/pay_protocol.dart';
import '../../peerz/pz_store.dart';
import 'call_log.dart';
import 'group_events.dart';
import '../cloud/cloud_shares.dart' show FolderInvite;

/// A reply travels inside the normal encrypted message text, so the relay
/// sees nothing special. The text starts with a control character that can't
/// be typed into the chat box:
///   <marker>{"id": ..., "q": ..., "m": ..., "t": ...}
const replyPrefix = '\u0005rpl:';

class ReplyInfo {
  /// messageId of the message being replied to.
  final String quotedId;

  /// A short excerpt of it, so the reply still makes sense if it is far away.
  final String quote;

  /// True if the quoted message was written by whoever sent this reply.
  final bool quotedMine;

  /// What the reply itself says.
  final String text;

  const ReplyInfo({
    required this.quotedId,
    required this.quote,
    required this.quotedMine,
    required this.text,
  });
}

String encodeReply({
  required String quotedId,
  required String quote,
  required bool   quotedMine,
  required String text,
}) =>
    replyPrefix +
    jsonEncode({'id': quotedId, 'q': quote, 'm': quotedMine, 't': text});

ReplyInfo? parseReply(String? plaintext) {
  if (plaintext == null || !plaintext.startsWith(replyPrefix)) return null;
  try {
    final j = jsonDecode(plaintext.substring(replyPrefix.length)) as Map<String, dynamic>;
    return ReplyInfo(
      quotedId:   j['id'] as String,
      quote:      j['q'] as String,
      quotedMine: j['m'] as bool,
      text:       j['t'] as String,
    );
  } catch (_) {
    return null;
  }
}

/// The text a person would read: a reply's own words, without the quote.
String messageBody(String? plaintext) => parseReply(plaintext)?.text ?? plaintext ?? '';

/// What a message becomes when its author deletes it for everyone.
const deletedMarker = '\u0007deleted';

bool isDeleted(String? plaintext) => plaintext == deletedMarker;

/// A short line for chat lists, notifications, and quoting: photos and files
/// by type, replies by their own text, plain text as it is.
String messagePreview(String? plaintext) {
  if (isDeleted(plaintext)) return 'This message was deleted';
  final note = Note.parse(plaintext);
  if (note != null) return note.preview;
  final loc = LocationCard.parse(plaintext);
  if (loc != null) return loc.preview;
  if (CloudInvite.parse(plaintext) != null) return CloudInvite.preview;
  if (FolderInvite.parse(plaintext) != null) return FolderInvite.preview;
  if (parseErase(plaintext) != null) return 'Request to erase this chat';
  final pp = parsePp(plaintext);
  if (pp != null) return ppPreview(pp);
  if (parsePzNudge(plaintext) != null) return 'Invited you to PeerZ';
  if (parsePzRequest(plaintext) != null) return 'PeerZ friend request';
  final poll = Poll.parse(plaintext);
  if (poll != null) return poll.preview;
  final watch = WatchCard.parse(plaintext);
  if (watch != null) return watch.preview;
  final game = GameCard.parse(plaintext);
  if (game != null) return game.name.isEmpty ? 'Game invite' : 'Wants to play ${game.name}';
  final quiz = FriendQuiz.parse(plaintext);
  if (quiz != null) return 'Quiz: ${quiz.title}';
  final result = GameResult.parse(plaintext);
  if (result != null) return result.title;
  final pay = parsePay(plaintext);
  if (pay != null) return payPreview(pay);
  final call = parseCallLog(plaintext);
  if (call != null) return call.title;
  final ev = parseGroupEvent(plaintext);
  if (ev != null) return ev.text;
  final att = AttachmentInfo.fromRef(plaintext);
  if (att != null) return att.label;
  return messageBody(plaintext);
}

/// What to show inside a quote box for [plaintext]: short, one piece of text.
String quoteSnippet(String? plaintext) {
  final s = messagePreview(plaintext).replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.length > 140 ? '${s.substring(0, 140)}...' : s;
}
