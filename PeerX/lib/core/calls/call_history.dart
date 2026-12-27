import 'package:drift/drift.dart' show Value;
import '../../data/db/database.dart';
import '../messages/call_log.dart';
import '../settings/settings_service.dart';

/// Calls made before the Calls tab existed only live as lines in chats. The
/// first time, copy them into the call history once.
Future<void> backfillCallHistory() async {
  if (SettingsService().rawString('calls_backfilled') == '1') return;
  try {
    final rows = await database.select(database.messages).get();
    for (final r in rows) {
      if (!r.messageId.startsWith('call-')) continue;
      final m = await database.messagesDao.getByMessageId(r.messageId);
      final log = parseCallLog(m?.plaintext);
      if (m == null || log == null) continue;
      await database.callsDao.add(CallRecordsCompanion.insert(
        id: m.messageId,
        peerId: m.conversationId,
        outgoing: log.outgoing,
        result: log.result.name,
        seconds: Value(log.seconds),
        at: m.sentAt,
      ));
    }
    await SettingsService().putString('calls_backfilled', '1');
  } catch (_) {}
}
