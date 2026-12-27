import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/people/people.dart';
import '../../data/db/database.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../info/contact_info_page.dart';
import 'compose_sheet.dart';

/// Everyone you're connected with, A to Z.
class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key});

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      body: StreamBuilder<List<Contact>>(
        stream: database.contactsDao.watchContactList(),
        builder: (context, snap) {
          final all = [...(snap.data ?? const <Contact>[])]
            ..sort((a, b) => People.instance.nameOf(a.deviceId).toLowerCase().compareTo(People.instance.nameOf(b.deviceId).toLowerCase()));
          final shown = _q.isEmpty ? all : all.where((x) => People.instance.nameOf(x.deviceId).toLowerCase().contains(_q)).toList();
          return CustomScrollView(slivers: [
            PxLargeTitleBar(
              title: 'Contacts',
              previousTitle: 'You',
              trailing: PxIconButton(CupertinoIcons.person_badge_plus, onPressed: () => showComposeSheet(context)),
              bottomHeight: 52,
              bottom: Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, Space.xs, Space.page, Space.s),
                child: PxSearchField(onChanged: (v) => setState(() => _q = v.trim().toLowerCase())),
              ),
            ),
            if (snap.hasData && all.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: PxEmptyState(icon: CupertinoIcons.person_2, title: 'No contacts yet', message: 'Scan someone\'s code to connect.'),
              )
            else
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: Space.l, bottom: Space.xxxl),
                  child: PxSection(children: [
                    for (final x in shown)
                      PxRow(
                        leading: PxAvatar(id: x.deviceId, name: People.instance.nameOf(x.deviceId), size: 40),
                        title: People.instance.nameOf(x.deviceId),
                        chevron: true,
                        onTap: () => pushPage(context, ContactInfoPage(contactId: x.deviceId)),
                      ),
                  ]),
                ),
              ),
          ]);
        },
      ),
    );
  }
}
