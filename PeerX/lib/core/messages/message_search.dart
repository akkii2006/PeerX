import 'dart:async';
import 'package:drift/drift.dart' show OrderingTerm;
import '../../data/db/database.dart';
import '../crypto/local_crypt.dart';
import '../attachments/attachment.dart';
import 'reply.dart';

class MessageHit {
  final String conversationId, messageId, text;
  final int sentAt;
  final bool mine;
  const MessageHit(this.conversationId, this.messageId, this.text, this.sentAt, this.mine);
}

/// Searches the words of every chat on this phone. Text is stored encrypted,
/// so the messages are read back a few hundred at a time and compared here;
/// nothing is indexed or kept anywhere.
class MessageSearch {
  /// Newest first. Stops after [limit] matches. [stale] lets a newer search
  /// cancel an older one.
  static Future<List<MessageHit>> search(String query, String me, {int limit = 60, bool Function()? stale, AppDatabase? db}) async {
    final d = db ?? database;
    final q = query.trim().toLowerCase();
    if (q.length < 2) return const [];
    final rows = await (d.select(d.messages)
          ..where((m) => m.plaintext.isNotNull())
          ..orderBy([(m) => OrderingTerm.desc(m.sentAt)])
          ..limit(30000))
        .get();
    final out = <MessageHit>[];
    for (var i = 0; i < rows.length && out.length < limit; i += 200) {
      if (stale?.call() == true) return out;
      final chunk = rows.skip(i).take(200).toList();
      final plain = await Future.wait(chunk.map((m) => LocalCrypt().decrypt(m.plaintext)));
      for (var k = 0; k < chunk.length && out.length < limit; k++) {
        final text = _searchable(plain[k]);
        if (text == null || !text.toLowerCase().contains(q)) continue;
        final m = chunk[k];
        out.add(MessageHit(m.conversationId, m.messageId, text, m.sentAt, m.fromId == me));
      }
      await Future<void>.delayed(Duration.zero); // let the screen breathe
    }
    return out;
  }

  /// The words of a message, or null for things that are not words (calls,
  /// payments, group notes, files, deleted messages).
  static String? _searchable(String? plain) {
    if (plain == null || plain.isEmpty) return null;
    if (plain.codeUnitAt(0) < 32 && !plain.startsWith('\u0005')) return null; // markers
    if (AttachmentInfo.fromRef(plain) != null) return null;
    if (isDeleted(plain)) return null;
    final body = messageBody(plain).trim();
    return body.isEmpty ? null : body;
  }
}
