import '../../core/shield/shield.dart';
import '../vpn/vpn_page.dart';
import '../../app/bar_prefs.dart';
import '../auth/authenticator_page.dart';
import 'package:flutter/cupertino.dart';
import '../../peerz/pz_theme.dart' show PzLogo;
import 'peerz_settings_entry.dart';
import 'package:flutter/material.dart';
import '../../core/identity/identity_service.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/cloud/cloud_invite.dart';
import '../../core/cloud/cloud_store.dart';
import '../cloud/cloud_setup.dart';
import '../../core/notes/notes.dart';
import '../../core/settings/settings_service.dart';
import '../../data/db/database.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../money/money_page.dart';
import '../../peery/peery_pages.dart';
import 'beta_page.dart';
import '../../design/widgets/px_mark.dart';
import '../contacts/add_contact_pages.dart';
import '../contacts/contacts_page.dart';
import '../contacts/requests_page.dart';
import '../starred/starred_page.dart';
import '../chat/chat_page.dart';
import '../chat/notes_ui.dart';
import 'settings_pages.dart';
import '../cloud/cloud_admin.dart';
import '../chatlinks/chat_links_page.dart';

/// You: your profile, and every setting, grouped the way people expect.
class YouTab extends StatelessWidget {
  final double bottomInset;
  const YouTab({super.key, this.bottomInset = 0});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final me = IdentityService().deviceId;
    return ColoredBox(
      color: c.groupedBackground,
      child: ListenableBuilder(
        listenable: Listenable.merge([AppPrefs.instance, Shield.instance.shown, BarPrefs.instance]),
        builder: (context, _) => CustomScrollView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            const PxLargeTitleBar(title: 'You'),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: Space.l),
                child: Column(children: [
                  // Profile card
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.section),
                    child: Pressable(
                      scale: 0.98,
                      onTap: () => pushPage(context, const ProfilePage()),
                      child: Container(
                        padding: const EdgeInsets.all(Space.l),
                        decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card - 6)),
                        child: Row(children: [
                          PxAvatar(id: me, name: SettingsService().displayName.isEmpty ? 'Me' : SettingsService().displayName, size: 64),
                          const SizedBox(width: Space.l),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(SettingsService().displayName.isEmpty ? 'Set your name' : SettingsService().displayName,
                                  style: PxType.title3.copyWith(color: c.label)),
                              const SizedBox(height: 2),
                              Text(AppPrefs.instance.mood.isEmpty ? 'Add a status' : AppPrefs.instance.mood,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
                            ]),
                          ),
                          PxIconButton(CupertinoIcons.qrcode, onPressed: () => pushPage(context, const MyCodePage())),
                        ]),
                      ),
                    ),
                  ),
                  PxSection(children: [
                    if (Shield.instance.shown.value && !BarPrefs.instance.vpnTab)
                      PxRow(
                        key: const ValueKey('you-vpn'),
                        leading: Container(
                          width: 30,
                          height: 30,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: const Color(0xFF0A84FF), borderRadius: BorderRadius.circular(7)),
                          child: const Text('VPN', style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
                        ),
                        title: 'VPN',
                        chevron: true,
                        onTap: () => pushPage(context, const VpnPage()),
                      ),
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.star_fill, const Color(0xFFFFCC00)),
                      title: 'Starred messages',
                      chevron: true,
                      onTap: () => pushPage(context, const StarredPage()),
                    ),
                    ListenableBuilder(
                      listenable: Listenable.merge([AppPrefs.instance, CloudStore.instance]),
                      // In the tab bar instead: not here as well.
                      builder: (context, _) => !AppPrefs.instance.b('cloudBeta') || AppPrefs.instance.b('cloudTab')
                          ? const SizedBox.shrink()
                          : PxRow(
                              key: const ValueKey('you-cloud'),
                              leading: PxRowIcon(CupertinoIcons.cloud_fill, const Color(0xFF0A84FF)),
                              title: 'PeerX Cloud',
                              value: CloudStore.instance.loggedIn && CloudStore.instance.quota > 0 ? '${cloudSize(CloudStore.instance.used)} of ${cloudSize(CloudStore.instance.quota)}' : null,
                              chevron: true,
                              onTap: () => pushPage(context, const CloudPage()),
                            ),
                    ),
                    // Only the PeerX Cloud admin sees this.
                    ListenableBuilder(
                      listenable: CloudStore.instance,
                      builder: (context, _) => !CloudStore.instance.admin
                          ? const SizedBox.shrink()
                          : PxRow(
                              key: const ValueKey('you-admin'),
                              leading: PxRowIcon(CupertinoIcons.shield_lefthalf_fill, const Color(0xFF8E8E93)),
                              title: 'Admin',
                              chevron: true,
                              onTap: () => pushPage(context, const AdminPage()),
                            ),
                    ),
                    ListenableBuilder(
                      listenable: AppPrefs.instance,
                      builder: (context, _) => !Notes.available
                          ? const SizedBox.shrink()
                          : PxRow(
                              leading: PxRowIcon(CupertinoIcons.bell_fill, const Color(0xFFFF9500)),
                              title: 'Reminders',
                              chevron: true,
                              onTap: () => pushPage(
                                context,
                                RemindersPage(onOpen: (id) => pushPage(context, ChatPage(conversationId: IdentityService().deviceId, focusMessageId: id))),
                              ),
                            ),
                    ),
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.person_2_fill, const Color(0xFF34C759)),
                      title: 'Contacts',
                      chevron: true,
                      onTap: () => pushPage(context, const ContactsPage()),
                    ),
                    StreamBuilder<List<PeerRequest>>(
                      stream: database.requestsDao.watchPendingRequests(),
                      builder: (context, s) {
                        final n = s.data?.length ?? 0;
                        return PxRow(
                          leading: PxRowIcon(CupertinoIcons.person_crop_circle_badge_plus, const Color(0xFF30B0C7)),
                          title: 'Contact requests',
                          trailing: n > 0 ? PxBadge(n) : null,
                          chevron: true,
                          onTap: () => pushPage(context, const RequestsPage()),
                        );
                      },
                    ),
                  ]),
                  PxSection(children: [
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.paintbrush_fill, const Color(0xFF5E5CE6)),
                      title: 'Appearance',
                      chevron: true,
                      onTap: () => pushPage(context, const AppearancePage()),
                    ),
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.lock_fill, const Color(0xFF3D7BFF)),
                      title: 'Privacy',
                      chevron: true,
                      onTap: () => pushPage(context, const PrivacyPage()),
                    ),
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.bell_fill, const Color(0xFFFF3B30)),
                      title: 'Notifications and haptics',
                      chevron: true,
                      onTap: () => pushPage(context, const FeelPage()),
                    ),
                    PxRow(
                      key: const ValueKey('you-authenticator'),
                      leading: PxRowIcon(CupertinoIcons.lock_shield_fill, const Color(0xFF0A84FF)),
                      title: 'Authenticator',
                      chevron: true,
                      onTap: () => openAuthenticator(context),
                    ),
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.photo_on_rectangle, const Color(0xFF34C759)),
                      title: 'Photos and files',
                      chevron: true,
                      onTap: () => pushPage(context, const TransfersPage()),
                    ),
                    if (AppPrefs.instance.b('peeryOn'))
                      PxRow(
                        leading: PxRowIcon(CupertinoIcons.qrcode, const Color(0xFF00B8A9)),
                        title: 'PeerY',
                        chevron: true,
                        onTap: () => pushPage(context, const PeerYHomePage()),
                      ),
                  ]),
                  PxSection(children: [
                    PxRow(
                      key: const ValueKey('you-chatlinks'),
                      leading: PxRowIcon(CupertinoIcons.link, const Color(0xFFFF5C9A)),
                      title: 'Chat links',
                      chevron: true,
                      onTap: () => pushPage(context, const ChatLinksPage()),
                    ),
                    PxRow(
                      key: const ValueKey('you-peerz'),
                      leading: const PzLogo(size: 30),
                      title: 'PeerZ',
                      chevron: true,
                      onTap: () => pushPage(context, const PeerZEntryPage()),
                    ),
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.sparkles, const Color(0xFFFF9500)),
                      title: 'Beta features',
                      chevron: true,
                      onTap: () => pushPage(context, const BetaFeaturesPage()),
                    ),
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.money_dollar_circle_fill, const Color(0xFFF7931A)),
                      title: 'Money',
                      chevron: true,
                      onTap: () => pushPage(context, const MoneyPage()),
                    ),
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.antenna_radiowaves_left_right, const Color(0xFF8E8E93)),
                      title: 'Server',
                      chevron: true,
                      onTap: () => pushPage(context, const ServerPage()),
                    ),
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.info, const Color(0xFF8E8E93)),
                      title: 'About PeerX',
                      chevron: true,
                      onTap: () => pushPage(context, const AboutPage()),
                    ),
                  ]),
                  SizedBox(height: bottomInset + Space.l),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

