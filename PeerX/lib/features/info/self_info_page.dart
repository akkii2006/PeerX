import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/chats/chat_actions.dart';
import '../../core/identity/identity_service.dart';
import '../../core/settings/settings_service.dart';
import '../../design/tokens.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../starred/starred_page.dart';
import 'customize_chat_page.dart';
import 'info_header.dart';
import 'shared_media_page.dart';

/// Settings for the chat with yourself: look, shared items, and clearing it.
class SelfInfoPage extends StatelessWidget {
  final VoidCallback? onSearch;
  const SelfInfoPage({super.key, this.onSearch});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final me = IdentityService().deviceId;
    final n = SettingsService().displayName.trim();
    final name = '${n.isEmpty ? 'Me' : n} (You)';
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: const PxTopBar(),
      body: ListView(
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52, bottom: Space.xxxl),
        children: [
          InfoHeader(
            id: me,
            name: name,
            subtitle: 'Only on this phone',
            actions: [
              InfoAction(CupertinoIcons.search, 'Search', onSearch == null ? null : () {
                Navigator.pop(context);
                onSearch!();
              }),
              InfoAction(CupertinoIcons.paintbrush_fill, 'Customise', () => pushPage(context, CustomizeChatPage(id: me, isGroup: true))),
            ],
          ),
          PxSection(children: [
            PxRow(
              leading: PxRowIcon(CupertinoIcons.paintbrush_fill, const Color(0xFFAF52DE)),
              title: 'Customise',
              chevron: true,
              onTap: () => pushPage(context, CustomizeChatPage(id: me, isGroup: true)),
            ),
            PxRow(
              leading: PxRowIcon(CupertinoIcons.photo_on_rectangle, const Color(0xFF34C759)),
              title: 'Media, links and docs',
              chevron: true,
              onTap: () => pushPage(context, SharedMediaPage(conversationId: me)),
            ),
            PxRow(
              leading: PxRowIcon(CupertinoIcons.star_fill, const Color(0xFFFFCC00)),
              title: 'Starred messages',
              chevron: true,
              onTap: () => pushPage(context, StarredPage(conversationId: me)),
            ),
          ]),
          PxSection(children: [
            PxRow(
              title: 'Clear chat',
              destructive: true,
              onTap: () async {
                final ok = await showConfirm(context, title: 'Clear this chat?', message: 'Every note is deleted from this phone.', confirm: 'Clear', destructive: true);
                if (ok) await ChatActions.clearChat(me);
              },
            ),
          ]),
        ],
      ),
    );
  }
}
