import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/messages/marks.dart';
import '../../core/messages/reply.dart';
import '../../data/db/database.dart';
import '../../shared/theme/app_theme.dart';
import '../chat/chat_screen.dart';

/// Every message starred on this phone, newest star first.
class StarredScreen extends StatelessWidget {
  const StarredScreen({super.key});

  Future<List<(StarRef, Message?)>> _load() async {
    final out = <(StarRef, Message?)>[];
    for (final s in MessageMarks().starred.reversed) {
      out.add((s, await database.messagesDao.getByMessageId(s.messageId)));
    }
    return out;
  }

  Future<void> _open(BuildContext context, StarRef ref) async {
    final group = await database.groupsDao.getGroup(ref.conversationId);
    final contact = group == null
        ? await database.contactsDao.getContact(ref.conversationId)
        : null;
    if (!context.mounted) return;
    if (group != null) {
      final stand = Contact(
        deviceId: group.id,
        nickname: group.name,
        publicKey: group.id,
        status: 'active',
        createdAt: group.createdAt,
      );
      Navigator.push(context, MaterialPageRoute(
        builder: (_) => ChatScreen(contact: stand, group: group, focusMessageId: ref.messageId),
      ));
    } else if (contact != null) {
      Navigator.push(context, MaterialPageRoute(
        builder: (_) => ChatScreen(contact: contact, focusMessageId: ref.messageId),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffold,
      appBar: AppBar(backgroundColor: AppTheme.header, title: const Text('Starred messages')),
      body: ListenableBuilder(
        listenable: MessageMarks(),
        builder: (context, _) => FutureBuilder<List<(StarRef, Message?)>>(
          future: _load(),
          builder: (context, snap) {
            final rows = (snap.data ?? const <(StarRef, Message?)>[])
                .where((r) => r.$2 != null && !isDeleted(r.$2!.plaintext))
                .toList();
            if (rows.isEmpty) {
              return const Center(
                child: Text(
                  'Nothing starred yet.\nLong press a message and tap Star.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textMuted),
                ),
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final (ref, m) = rows[i];
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _open(context, ref),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceCard,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.star_rounded, color: Colors.amberAccent, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                quoteSnippet(m!.plaintext),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 14),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                DateFormat('d MMM, HH:mm').format(
                                  DateTime.fromMillisecondsSinceEpoch(m.sentAt),
                                ),
                                style: const TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, color: AppTheme.textMuted, size: 18),
                          onPressed: () => MessageMarks().toggleStar(ref.conversationId, ref.messageId),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
