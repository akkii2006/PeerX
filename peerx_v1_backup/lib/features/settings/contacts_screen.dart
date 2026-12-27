import 'package:flutter/material.dart';
import '../../data/db/database.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/contact_avatar.dart';
import '../chat/chat_screen.dart';
import '../home/widgets/conversation_actions.dart';

/// Everyone you're paired with. Tap to chat again, even if you deleted the
/// chat. Long-press to remove the contact.
class ContactsScreen extends StatelessWidget {
  const ContactsScreen({super.key});

  static String nameOf(Contact c) => (c.nickname?.isNotEmpty == true)
      ? c.nickname!
      : c.deviceId.substring(0, 8).toUpperCase();

  Future<void> _open(BuildContext context, Contact c) async {
    // Opening a chat puts it back in the Chats list.
    if (c.status != 'active') {
      await database.contactsDao.setStatus(c.deviceId, 'active');
    }
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ChatScreen(contact: c)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffold,
      appBar: AppBar(
        backgroundColor: AppTheme.header,
        title: const Text('Contacts'),
      ),
      body: StreamBuilder<List<Contact>>(
        stream: database.contactsDao.watchContactList(),
        builder: (context, snap) {
          final contacts = [...(snap.data ?? <Contact>[])]
            ..sort((a, b) =>
                nameOf(a).toLowerCase().compareTo(nameOf(b).toLowerCase()));

          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (contacts.isEmpty) {
            return const Center(
              child: Text('No contacts yet',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 15)),
            );
          }

          return ListView.separated(
            padding:          const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemCount:        contacts.length,
            separatorBuilder: (_, __) => const SizedBox(height: 4),
            itemBuilder: (context, i) {
              final c = contacts[i];
              return InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap:        () => _open(context, c),
                onLongPress:  () => confirmRemoveContact(context, c, nameOf(c)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                  child: Row(
                    children: [
                      ContactAvatar(
                        deviceId: c.deviceId,
                        name: nameOf(c),
                        size: 44,
                        radius: 14,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          nameOf(c),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize:   16,
                            fontWeight: FontWeight.w600,
                            color:      Colors.white,
                          ),
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded,
                          color: AppTheme.textMuted),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
