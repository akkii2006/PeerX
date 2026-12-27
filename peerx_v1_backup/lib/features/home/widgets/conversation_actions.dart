import '../../../shared/widgets/app_sheet.dart';
import 'package:flutter/material.dart';
import '../../../core/badge/badge_service.dart';
import '../../../core/relay/relay_service.dart';
import '../../../data/db/database.dart';
import '../../../shared/theme/app_theme.dart';

/// Long-press menu for a conversation:
///  - Delete chat: deletes the messages and leaves the Chats list. The person
///    stays in Settings > Contacts and can be messaged again from there.
/// Removing a contact lives on the Contacts page (long-press a contact).
Future<void> showConversationActions(
  BuildContext context,
  Contact contact,
  String name,
) {
  return showAppSheet(
    context:         context,
    backgroundColor: AppTheme.menu,
    shape:           const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
        child:   Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width:      40,
              height:     4,
              decoration: BoxDecoration(
                color:        AppTheme.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child:   Text(
                name,
                style: const TextStyle(
                  fontSize:   17,
                  fontWeight: FontWeight.w600,
                  color:      Colors.white,
                ),
              ),
            ),
            _Action(
              icon:    Icons.delete_outline_rounded,
              title:   'Delete chat',
              color:   Colors.orangeAccent,
              onTap:   () async {
                Navigator.pop(sheetContext);
                final ok = await _confirm(
                  context,
                  title:   'Delete chat with $name?',
                  body:    'The messages are deleted from this device. '
                           'They stay in your contacts.',
                  action:  'Delete',
                  color:   Colors.orangeAccent,
                );
                if (ok) {
                  await database.messagesDao.deleteConversation(contact.deviceId);
                  await database.contactsDao.setStatus(contact.deviceId, 'saved');
                  BadgeService.sync();
                }
              },
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> confirmRemoveContact(
  BuildContext context,
  Contact contact,
  String name,
) async {
  final ok = await _confirm(
    context,
    title:   'Remove $name?',
    body:    'This deletes the chat and the contact.',
    action:  'Remove',
    color:   Colors.redAccent,
  );
  if (!ok) return;
  await database.messagesDao.deleteConversation(contact.deviceId);
  await database.contactsDao.setStatus(contact.deviceId, 'removed');
  RelayService().refreshSubscriptions();
  BadgeService.sync();
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  required Color  color,
}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
        scrollable: true,
      backgroundColor: AppTheme.menuRaised,
      title:           Text(title),
      content:         Text(body, style: const TextStyle(color: Colors.white70)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child:     const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          style:     FilledButton.styleFrom(backgroundColor: color),
          child:     Text(action),
        ),
      ],
    ),
  );
  return res == true;
}

class _Action extends StatelessWidget {
  final IconData     icon;
  final String       title;
  final Color        color;
  final VoidCallback onTap;

  const _Action({
    required this.icon,
    required this.title,
    required this.onTap,
    this.color = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading:  Icon(icon, color: color),
      title:    Text(title, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      onTap: onTap,
    );
  }
}
