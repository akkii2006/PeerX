import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/chats/chat_actions.dart';
import '../../core/identity/identity_service.dart';
import '../../core/messages/group_protocol.dart';
import '../../core/people/people.dart';
import '../../core/profile/avatar_store.dart';
import '../../core/relay/relay_service.dart';
import '../../core/settings/settings_service.dart';
import '../../data/db/database.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../contacts/contact_picker.dart';
import '../starred/starred_page.dart';
import 'customize_chat_page.dart';
import 'info_header.dart';
import '../../core/messages/disappearing.dart';
import '../../core/notifications/sounds.dart';
import '../you/sound_page.dart';
import 'mute_sheet.dart';
import 'shared_media_page.dart';

/// A group: its picture and name, members, and the owner's controls.
class GroupInfoPage extends StatefulWidget {
  final String groupId;
  final VoidCallback? onSearch;
  const GroupInfoPage({super.key, required this.groupId, this.onSearch});

  @override
  State<GroupInfoPage> createState() => _GroupInfoPageState();
}

class _GroupInfoPageState extends State<GroupInfoPage> {
  String get _id => widget.groupId;
  final _me = IdentityService().deviceId;

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: const PxTopBar(),
      body: StreamBuilder<Group?>(
        stream: database.groupsDao.watchGroup(_id),
        builder: (context, gSnap) {
          final g = gSnap.data;
          if (g == null) return const Center(child: CupertinoActivityIndicator());
          final owner = g.ownerId == _me;
          final active = g.status == 'active';
          return StreamBuilder<List<GroupMember>>(
            stream: database.groupsDao.watchMembers(_id),
            builder: (context, mSnap) {
              final members = [...(mSnap.data ?? const <GroupMember>[])]
                ..sort((a, b) {
                  if (a.deviceId == g.ownerId) return -1;
                  if (b.deviceId == g.ownerId) return 1;
                  return People.instance.nameOf(a.deviceId).compareTo(People.instance.nameOf(b.deviceId));
                });
              final muted = ChatActions.isMuted(_id);
              return ListenableBuilder(
                listenable: Listenable.merge([People.instance, AvatarStore.changes]),
                builder: (context, _) => ListView(
                  padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52, bottom: Space.xxxl),
                  children: [
                    InfoHeader(
                      id: _id,
                      name: g.name,
                      group: true,
                      subtitle: '${members.length} members',
                      onAvatarTap: () => _pictureOptions(g, owner && active),
                      actions: [
                        InfoAction(muted ? CupertinoIcons.bell_slash_fill : CupertinoIcons.bell_fill, muted ? 'Muted' : 'Mute',
                            () => showMuteOptions(context, _id).then((_) => setState(() {})),
                            active: muted),
                        InfoAction(CupertinoIcons.search, 'Search', widget.onSearch == null ? null : () {
                          Navigator.pop(context);
                          widget.onSearch!();
                        }),
                        if (owner && active) InfoAction(CupertinoIcons.person_badge_plus_fill, 'Add', () => _addPeople(g, members)),
                      ],
                    ),
                    PxSection(children: [
                      PxRow(
                        leading: PxRowIcon(CupertinoIcons.music_note_2, const Color(0xFFFF9500)),
                        title: 'Notification sound',
                        value: Sounds.chatChoice(_id).isEmpty ? 'Same as the app' : soundLabel(Sounds.chatChoice(_id)),
                        chevron: true,
                        onTap: () => pushPage(context, SoundPage(title: 'Notification sound', chat: _id)).then((_) {
                          if (mounted) setState(() {});
                        }),
                      ),
                      PxRow(
                        leading: PxRowIcon(CupertinoIcons.timer, const Color(0xFFFF9500)),
                        title: 'Disappearing messages',
                        value: disappearLabel(Disappearing.instance.secondsFor(_id)),
                        chevron: true,
                        onTap: () => showActions(context, title: 'Disappearing messages', actions: [
                          for (final e in disappearChoices.entries)
                            PxAction(e.value, () async {
                              await Disappearing.instance.set(_id, e.key);
                              if (mounted) setState(() {});
                            }),
                        ]),
                      ),
                      PxRow(
                        leading: PxRowIcon(CupertinoIcons.photo_on_rectangle, const Color(0xFF34C759)),
                        title: 'Media, links and docs',
                        chevron: true,
                        onTap: () => pushPage(context, SharedMediaPage(conversationId: _id)),
                      ),
                      PxRow(
                        leading: PxRowIcon(CupertinoIcons.star_fill, const Color(0xFFFFCC00)),
                        title: 'Starred messages',
                        chevron: true,
                        onTap: () => pushPage(context, StarredPage(conversationId: _id)),
                      ),
                      PxRow(
                        leading: PxRowIcon(CupertinoIcons.paintbrush_fill, const Color(0xFFAF52DE)),
                        title: 'Customise',
                        chevron: true,
                        onTap: () => pushPage(context, CustomizeChatPage(id: _id, isGroup: true)),
                      ),
                      if (owner && active)
                        PxRow(
                          leading: PxRowIcon(CupertinoIcons.pencil, c.accent),
                          title: 'Group name',
                          value: g.name,
                          chevron: true,
                          onTap: () async {
                            final v = await showTextInput(context, title: 'Group name', initial: g.name, maxLength: 40);
                            if (v != null && v.trim().isNotEmpty) await RelayService().updateGroup(group: g, name: v);
                          },
                        ),
                    ]),
                    PxSection(header: '${members.length} members', children: [
                      for (final m in members) _MemberRow(group: g, member: m, canRemove: owner && active && m.deviceId != _me),
                    ]),
                    PxSection(children: [
                      PxRow(
                        title: 'Clear chat',
                        destructive: true,
                        onTap: () async {
                          final ok = await showConfirm(context, title: 'Clear this chat?', message: 'Messages are deleted from this phone.', confirm: 'Clear', destructive: true);
                          if (ok) await ChatActions.clearChat(_id);
                        },
                      ),
                      if (active)
                        PxRow(
                          title: 'Leave group',
                          destructive: true,
                          onTap: () async {
                            final ok = await showConfirm(context, title: 'Leave "${g.name}"?', message: "You won't get new messages from this group.", confirm: 'Leave', destructive: true);
                            if (!ok) return;
                            await RelayService().leaveGroup(g);
                            if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                          },
                        ),
                    ]),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  void _pictureOptions(Group g, bool owner) {
    showActions(context, title: 'Group picture', actions: [
      if (owner)
        PxAction('Set picture for everyone', () async {
          final bytes = await AvatarStore.pickSmallJpeg();
          if (bytes == null) return;
          final ok = await RelayService().setGroupPicture(g, bytes);
          if (mounted) showToast(context, ok ? 'Picture updated for everyone' : 'Could not use that picture');
        }, icon: CupertinoIcons.person_3_fill),
      PxAction('Set picture just for me', () => AvatarStore.choose(_id), icon: CupertinoIcons.person_fill),
      if (AvatarStore.pathFor(_id) != null)
        PxAction("Use the group's picture", () => AvatarStore.remove(_id), icon: CupertinoIcons.arrow_counterclockwise),
    ]);
  }

  Future<void> _addPeople(Group g, List<GroupMember> members) async {
    if (members.length >= maxGroupMembers) {
      showToast(context, 'This group is full');
      return;
    }
    final inGroup = members.map((m) => m.deviceId).toSet();
    final picked = await pickContacts(context, title: 'Add people', exclude: inGroup, max: maxGroupMembers - members.length);
    if (picked == null || picked.isEmpty) return;
    await RelayService().updateGroup(group: g, add: picked);
  }
}

class _MemberRow extends StatefulWidget {
  final Group group;
  final GroupMember member;
  final bool canRemove;
  const _MemberRow({required this.group, required this.member, required this.canRemove});

  @override
  State<_MemberRow> createState() => _MemberRowState();
}

class _MemberRowState extends State<_MemberRow> {
  bool _sent = false;

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final id = widget.member.deviceId;
    final me = id == IdentityService().deviceId;
    final name = me ? 'You' : People.instance.nameOf(id);
    final contact = People.instance.contact(id);
    final isContact = contact != null && ['active', 'saved', 'hidden'].contains(contact.status);
    return PxRow(
      leading: PxAvatar(id: id, name: name, size: 36),
      title: name,
      subtitle: id == widget.group.ownerId ? 'Owner' : null,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (!me && !isContact && contact?.status != 'blocked')
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: Space.s),
            minSize: 30,
            onPressed: _sent ? null : _connect,
            child: Text(_sent ? 'Sent' : 'Add', style: PxType.subhead.copyWith(color: _sent ? c.tertiaryLabel : c.accent, fontWeight: FontWeight.w600)),
          ),
      ]),
      onTap: widget.canRemove
          ? () => showActions(context, title: name, actions: [
                PxAction('Remove from group', () async {
                  final ok = await showConfirm(context, title: 'Remove $name?', message: 'They will no longer get messages from this group.', confirm: 'Remove', destructive: true);
                  if (ok) await RelayService().updateGroup(group: widget.group, remove: [id]);
                }, icon: CupertinoIcons.person_crop_circle_badge_minus, destructive: true),
              ])
          : null,
    );
  }

  Future<void> _connect() async {
    final s = SettingsService();
    final id = widget.member.deviceId;
    final name = s.peerName(id) ?? widget.member.name;
    if (name != null && name.isNotEmpty) {
      await s.setPendingNickname(id, name);
      // Secondhand: shown, but not passed on as theirs until they answer.
      await s.rememberPeerName(id, name, verified: false);
    }
    await RelayService().sendAddRequest(id);
    if (!mounted) return;
    setState(() => _sent = true);
    showToast(context, 'Request sent${name == null ? '' : ' to $name'}', icon: CupertinoIcons.paperplane_fill);
  }
}
