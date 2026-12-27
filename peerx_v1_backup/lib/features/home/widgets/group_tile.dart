import '../../../shared/widgets/app_sheet.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/identity/identity_service.dart';
import '../../../core/messages/reply.dart';
import '../../../core/relay/relay_service.dart';
import '../../../data/db/database.dart';
import '../../../shared/theme/app_theme.dart';
import '../../chat/chat_screen.dart';
import '../../../shared/widgets/contact_avatar.dart';

/// A group in the chat list.
class GroupTile extends StatelessWidget {
  final Group group;
  const GroupTile({super.key, required this.group});

  @override
  Widget build(BuildContext context) {
    final me = IdentityService().deviceId;
    return StreamBuilder<Message?>(
      stream: database.messagesDao.watchLastMessage(group.id),
      builder: (context, lastSnap) {
        final last = lastSnap.data;
        return StreamBuilder<int>(
          stream: database.messagesDao.watchUnreadCount(group.id),
          builder: (context, unreadSnap) {
            final unread = unreadSnap.data ?? 0;
            return Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onLongPress: () => _showActions(context),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => ChatScreen.forGroup(group)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                  child: Row(
                    children: [
                      ContactAvatar(
                        deviceId: group.id,
                        name: group.name,
                        size: 52,
                        radius: 16,
                        icon: Icons.group_rounded,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    group.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                if (last != null)
                                  Text(
                                    _time(last.sentAt),
                                    style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Expanded(
                                  child: last == null
                                      ? const Text('No messages yet',
                                          style: TextStyle(fontSize: 13, color: AppTheme.textSecondary))
                                      : FutureBuilder<String>(
                                          future: last.fromId == me
                                              ? Future.value('You')
                                              : RelayService().displayNameOf(last.fromId),
                                          builder: (_, n) => Text(
                                            '${n.data ?? ''}: ${messagePreview(last.plaintext)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: unread > 0 ? Colors.white : AppTheme.textSecondary,
                                              fontWeight: unread > 0 ? FontWeight.w500 : FontWeight.w400,
                                            ),
                                          ),
                                        ),
                                ),
                                if (unread > 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppTheme.primary,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      unread > 99 ? '99+' : '$unread',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _time(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    if (dt.day == now.day && dt.month == now.month && dt.year == now.year) {
      return DateFormat('HH:mm').format(dt);
    }
    if (now.difference(dt).inDays < 7) return DateFormat('EEE').format(dt);
    return DateFormat('dd/MM').format(dt);
  }

  void _showActions(BuildContext context) {
    showAppSheet(
      context: context,
      backgroundColor: AppTheme.menu,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(group.name,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w600, color: Colors.white)),
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: Colors.orangeAccent),
                title: const Text('Clear messages',
                    style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.w600)),
                onTap: () async {
                  Navigator.pop(sheet);
                  await database.messagesDao.deleteConversation(group.id);
                },
              ),
              ListTile(
                leading: const Icon(Icons.logout_rounded, color: Colors.redAccent),
                title: const Text('Leave group',
                    style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600)),
                onTap: () async {
                  Navigator.pop(sheet);
                  await RelayService().leaveGroup(group);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
