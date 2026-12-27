import 'package:flutter/material.dart';
import '../../core/identity/identity_service.dart';
import '../../core/messages/group_protocol.dart';
import '../../core/relay/relay_service.dart';
import '../../data/db/database.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/mute_button.dart';
import '../../shared/widgets/contact_avatar.dart';
import '../../core/profile/avatar_store.dart';
import '../../core/settings/settings_service.dart';

/// Who is in a group, and the owner's controls: rename, add, remove.
class GroupInfoScreen extends StatelessWidget {
  final String groupId;
  const GroupInfoScreen({super.key, required this.groupId});

  @override
  Widget build(BuildContext context) {
    final me = IdentityService().deviceId;
    return StreamBuilder<Group?>(
      stream: database.groupsDao.watchGroup(groupId),
      builder: (context, gSnap) {
        final group = gSnap.data;
        if (group == null) {
          return Scaffold(
            backgroundColor: AppTheme.scaffold,
            appBar: AppBar(backgroundColor: AppTheme.header),
          );
        }
        final isOwner = group.ownerId == me;
        final active = group.status == 'active';

        return Scaffold(
          backgroundColor: AppTheme.scaffold,
          appBar: AppBar(backgroundColor: AppTheme.header, title: const Text('Group info')),
          body: StreamBuilder<List<GroupMember>>(
            stream: database.groupsDao.watchMembers(groupId),
            builder: (context, mSnap) {
              final members = mSnap.data ?? const <GroupMember>[];
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  // Picture
                  Center(
                    child: ValueListenableBuilder<int>(
                      valueListenable: AvatarStore.changes,
                      builder: (context, _, __) => Column(
                        children: [
                          ContactAvatar(
                            deviceId: group.id,
                            name: group.name,
                            size: 104,
                            radius: 32,
                            icon: Icons.group_rounded,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            children: [
                              if (isOwner && active)
                                TextButton.icon(
                                  onPressed: () => _setGroupPicture(context, group),
                                  icon: const Icon(Icons.groups_2_rounded, size: 18),
                                  label: const Text('Group picture (everyone)'),
                                ),
                              TextButton.icon(
                                onPressed: () => AvatarStore.choose(group.id),
                                icon: const Icon(Icons.photo_camera_back_outlined, size: 18),
                                label: Text(AvatarStore.pathFor(group.id) == null
                                    ? 'Picture for me only'
                                    : 'Change my picture'),
                              ),
                              if (AvatarStore.pathFor(group.id) != null)
                                TextButton.icon(
                                  onPressed: () => AvatarStore.remove(group.id),
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  label: const Text('Use group\'s picture'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Name
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(group.name,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
                    subtitle: Text('${members.length} members',
                        style: const TextStyle(color: AppTheme.textSecondary)),
                    trailing: (isOwner && active)
                        ? IconButton(
                            icon: const Icon(Icons.edit_rounded, color: AppTheme.textSecondary),
                            onPressed: () => _rename(context, group),
                          )
                        : null,
                  ),
                  const SizedBox(height: 8),
                  MuteButton(conversationId: groupId),
                  const SizedBox(height: 12),

                  if (isOwner && active)
                    OutlinedButton.icon(
                      onPressed: () => _addPeople(context, group, members),
                      icon: const Icon(Icons.person_add_alt_1_rounded),
                      label: const Text('Add people'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(color: AppTheme.border),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  const SizedBox(height: 12),

                  for (final m in members)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: FutureBuilder<String>(
                        future: RelayService().displayNameOf(m.deviceId),
                        builder: (_, n) => ContactAvatar(
                          deviceId: m.deviceId,
                          name: n.data ?? '?',
                          size: 42,
                          radius: 14,
                        ),
                      ),
                      title: FutureBuilder<String>(
                        future: RelayService().displayNameOf(m.deviceId),
                        builder: (_, n) => Text(n.data ?? '',
                            style: const TextStyle(color: Colors.white)),
                      ),
                      subtitle: m.deviceId == group.ownerId
                          ? const Text('Owner', style: TextStyle(color: AppTheme.textMuted))
                          : null,
                      trailing: m.deviceId == me
                          ? null
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _ConnectButton(deviceId: m.deviceId, groupName: m.name),
                                if (isOwner && active)
                                  IconButton(
                                    icon: const Icon(Icons.remove_circle_outline_rounded,
                                        color: Colors.redAccent),
                                    onPressed: () => _confirmRemove(context, group, m),
                                  ),
                              ],
                            ),
                    ),

                  const SizedBox(height: 16),
                  if (active)
                    TextButton.icon(
                      onPressed: () => _confirmLeave(context, group),
                      icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
                      label: const Text('Leave group',
                          style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600)),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _setGroupPicture(BuildContext context, Group group) async {
    final bytes = await AvatarStore.pickSmallJpeg();
    if (bytes == null) return;
    final ok = await RelayService().setGroupPicture(group, bytes);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok ? 'Picture updated for everyone' : 'Could not use that picture'),
      behavior: SnackBarBehavior.floating,
    ));
  }

  Future<void> _rename(BuildContext context, Group group) async {
    final ctrl = TextEditingController(text: group.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: true,
        backgroundColor: AppTheme.menuRaised,
        title: const Text('Rename group'),
        content: TextField(
          controller: ctrl,
          maxLength: 40,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      await RelayService().updateGroup(group: group, name: ctrl.text);
    }
  }

  Future<void> _addPeople(BuildContext context, Group group, List<GroupMember> members) async {
    final all = await database.contactsDao.watchContactList().first;
    final inGroup = members.map((m) => m.deviceId).toSet();
    final candidates = all
        .where((c) => !inGroup.contains(c.deviceId) && c.publicKey != c.deviceId)
        .toList();
    if (!context.mounted) return;
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('No other contacts to add')));
      return;
    }
    if (members.length >= maxGroupMembers) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('This group is full')));
      return;
    }

    final chosen = <String>{};
    final picked = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          backgroundColor: AppTheme.menuRaised,
          title: const Text('Add people'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final c in candidates)
                  CheckboxListTile(
                    value: chosen.contains(c.deviceId),
                    onChanged: (v) => setState(() {
                      v == true ? chosen.add(c.deviceId) : chosen.remove(c.deviceId);
                    }),
                    activeColor: AppTheme.button,
                    title: Text(
                      (c.nickname?.isNotEmpty == true)
                          ? c.nickname!
                          : c.deviceId.substring(0, 8).toUpperCase(),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (picked == true && chosen.isNotEmpty) {
      await RelayService().updateGroup(
        group: group,
        add: candidates.where((c) => chosen.contains(c.deviceId)).toList(),
      );
    }
  }

  Future<void> _confirmRemove(BuildContext context, Group group, GroupMember m) async {
    final name = await RelayService().displayNameOf(m.deviceId);
    if (!context.mounted) return;
    final ok = await _confirm(context, 'Remove $name?', 'They will no longer get messages from this group.', 'Remove');
    if (ok) await RelayService().updateGroup(group: group, remove: [m.deviceId]);
  }

  Future<void> _confirmLeave(BuildContext context, Group group) async {
    final ok = await _confirm(context, 'Leave ${group.name}?', 'You will stop getting its messages. The chat stays on this phone.', 'Leave');
    if (ok) {
      await RelayService().leaveGroup(group);
      if (context.mounted) Navigator.pop(context);
    }
  }

  Future<bool> _confirm(BuildContext context, String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: true,
        backgroundColor: AppTheme.menuRaised,
        title: Text(title),
        content: Text(body, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }
}


/// "Add" next to a group member who isn't one of your contacts yet: sends them
/// a normal request, so you can chat and call directly.
class _ConnectButton extends StatefulWidget {
  final String deviceId;
  final String? groupName;
  const _ConnectButton({required this.deviceId, this.groupName});

  @override
  State<_ConnectButton> createState() => _ConnectButtonState();
}

class _ConnectButtonState extends State<_ConnectButton> {
  bool _sent = false;

  Future<void> _send() async {
    final settings = SettingsService();
    final name = settings.peerName(widget.deviceId) ?? widget.groupName;
    if (name != null && name.isNotEmpty) {
      await settings.setPendingNickname(widget.deviceId, name);
      await settings.rememberPeerName(widget.deviceId, name);
    }
    await RelayService().sendAddRequest(widget.deviceId);
    if (!mounted) return;
    setState(() => _sent = true);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Request sent${name == null ? '' : ' to $name'}'),
      behavior: SnackBarBehavior.floating,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Contact?>(
      future: database.contactsDao.getContact(widget.deviceId),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const SizedBox.shrink();
        final c = snap.data;
        final isContact = c != null &&
            (c.status == 'active' || c.status == 'saved' || c.status == 'hidden');
        if (isContact || c?.status == 'blocked') return const SizedBox.shrink();
        return TextButton.icon(
          onPressed: _sent ? null : _send,
          icon: Icon(_sent ? Icons.check_rounded : Icons.person_add_alt_1_rounded, size: 18),
          label: Text(_sent ? 'Sent' : 'Add'),
        );
      },
    );
  }
}
