import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/people/people.dart';
import '../../data/db/database.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../chat/chat_page.dart';
import 'add_contact_pages.dart';
import 'contact_picker.dart';
import 'new_group_page.dart';

/// The pencil button on Chats: start a chat, a group, or add someone new.
void showComposeSheet(BuildContext context) {
  Navigator.of(context).push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const NewChatPage()));
}

class NewChatPage extends StatefulWidget {
  const NewChatPage({super.key});

  @override
  State<NewChatPage> createState() => _NewChatPageState();
}

class _NewChatPageState extends State<NewChatPage> {
  String _q = '';

  void _open(Contact x) async {
    // A saved contact's chat comes back to the list once opened.
    if (x.status != 'active') await database.contactsDao.setStatus(x.deviceId, 'active');
    if (!mounted) return;
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(CupertinoPageRoute(builder: (_) => ChatPage(conversationId: x.deviceId)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: CupertinoNavigationBar(
        backgroundColor: c.glassTint,
        middle: Text('New message', style: PxType.headline.copyWith(color: c.label)),
      ),
      body: StreamBuilder<List<Contact>>(
        stream: watchPickableContacts(),
        builder: (context, snap) {
          final all = snap.data ?? const <Contact>[];
          final shown = _q.isEmpty ? all : all.where((x) => People.instance.nameOf(x.deviceId).toLowerCase().contains(_q)).toList();
          return ListView(
            padding: const EdgeInsets.only(top: Space.m, bottom: Space.xxxl),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.l),
                child: PxSearchField(placeholder: 'Search contacts', onChanged: (v) => setState(() => _q = v.trim().toLowerCase())),
              ),
              PxSection(children: [
                PxRow(
                  leading: PxRowIcon(CupertinoIcons.person_3_fill, c.accent),
                  title: 'New group',
                  accentTitle: true,
                  onTap: () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    nav.push(CupertinoPageRoute(builder: (_) => const NewGroupPage()));
                  },
                ),
                PxRow(
                  leading: PxRowIcon(CupertinoIcons.qrcode_viewfinder, const Color(0xFF34C759)),
                  title: 'Scan a code',
                  accentTitle: true,
                  onTap: () => scanToAdd(context),
                ),
                PxRow(
                  leading: PxRowIcon(CupertinoIcons.qrcode, const Color(0xFF5E5CE6)),
                  title: 'Show my code',
                  accentTitle: true,
                  onTap: () => pushPage(context, const MyCodePage()),
                ),
                PxRow(
                  leading: PxRowIcon(CupertinoIcons.number, const Color(0xFFFF9F0A)),
                  title: 'Add by ID',
                  accentTitle: true,
                  onTap: () => pushPage(context, const AddByIdPage()),
                ),
              ]),
              if (shown.isEmpty && snap.hasData)
                Padding(
                  padding: const EdgeInsets.all(Space.xxl),
                  child: Text(all.isEmpty ? 'No contacts yet. Scan someone\'s code to add them.' : 'No matches.',
                      textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
                )
              else
                PxSection(header: 'Contacts', children: [
                  for (final x in shown)
                    PxRow(
                      leading: PxAvatar(id: x.deviceId, name: People.instance.nameOf(x.deviceId), size: 40),
                      title: People.instance.nameOf(x.deviceId),
                      onTap: () => _open(x),
                    ),
                ]),
            ],
          );
        },
      ),
    );
  }
}

/// Alias used by the empty state.
Widget buildAddSomeoneButton(BuildContext context) =>
    PxButton('Add someone', icon: CupertinoIcons.person_badge_plus, expand: false, onPressed: () => showComposeSheet(context));
