import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import '../../core/chats/chat_actions.dart';
import '../../core/chats/formatting.dart';
import '../../core/identity/identity_service.dart';
import '../../core/people/people.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/people/presence.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/overlays.dart';
import 'chat_list_data.dart';

/// One chat in the list: picture, name, time, the last message and an unread
/// badge. Swipe right for read/pin, left for mute, archive and delete.
class ChatRow extends StatelessWidget {
  final ChatItem item;
  final VoidCallback onOpen;
  const ChatRow({super.key, required this.item, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final muted = ChatActions.isMuted(item.id);
    if (item.isSelf) return _SelfRow(item: item, onOpen: onOpen);
    if (item.isSelf || !AppPrefs.instance.b('swipeActions')) return _Body(item: item, muted: muted, onOpen: onOpen);
    return Slidable(
      key: ValueKey('row-${item.id}'),
      groupTag: 'chats',
      startActionPane: ActionPane(
        motion: const StretchMotion(),
        extentRatio: 0.34,
        children: [
          _action(
            context,
            icon: item.unread > 0 ? CupertinoIcons.chat_bubble_text_fill : CupertinoIcons.chat_bubble_fill,
            label: item.unread > 0 ? 'Read' : 'Unread',
            color: c.accent,
            onTap: () => item.unread > 0 ? ChatActions.markRead(item.id, isGroup: item.isGroup) : ChatActions.markUnread(item.id),
          ),
          _action(
            context,
            icon: item.pinned ? CupertinoIcons.pin_slash_fill : CupertinoIcons.pin_fill,
            label: item.pinned ? 'Unpin' : 'Pin',
            color: const Color(0xFFFF9F0A),
            onTap: () => ChatActions.setPinned(item.id, !item.pinned),
          ),
        ],
      ),
      endActionPane: ActionPane(
        motion: const StretchMotion(),
        extentRatio: 0.48,
        children: [
          _action(
            context,
            icon: muted ? CupertinoIcons.bell_fill : CupertinoIcons.bell_slash_fill,
            label: muted ? 'Unmute' : 'Mute',
            color: const Color(0xFF5E5CE6),
            onTap: () => ChatActions.mute(item.id, muted ? null : -1),
          ),
          _action(
            context,
            icon: CupertinoIcons.archivebox_fill,
            label: item.archived ? 'Unarchive' : 'Archive',
            color: const Color(0xFF8E8E93),
            onTap: () => ChatActions.setArchived(item.id, !item.archived),
          ),
          _action(
            context,
            icon: CupertinoIcons.trash_fill,
            label: 'Delete',
            color: c.destructive,
            onTap: () async {
              final ok = await showConfirm(
                context,
                title: 'Delete this chat?',
                message: item.isGroup
                    ? 'Messages are deleted from this phone. You stay in the group.'
                    : 'Messages are deleted from this phone. ${item.name} stays in your contacts.',
                confirm: 'Delete',
                destructive: true,
              );
              if (ok) ChatActions.deleteChat(item.id, isGroup: item.isGroup);
            },
          ),
        ],
      ),
      child: _Body(item: item, muted: muted, onOpen: onOpen),
    );
  }

  Widget _action(BuildContext context, {required IconData icon, required String label, required Color color, required VoidCallback onTap}) {
    return CustomSlidableAction(
      onPressed: (_) {
        Haptics.tick();
        onTap();
      },
      backgroundColor: color,
      foregroundColor: Colors.white,
      padding: EdgeInsets.zero,
      child: Icon(icon, size: 24, semanticLabel: label),
    );
  }
}

class _Body extends StatefulWidget {
  final ChatItem item;
  final bool muted;
  final VoidCallback onOpen;
  const _Body({required this.item, required this.muted, required this.onOpen});

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final item = widget.item;
    final me = IdentityService().deviceId;
    final last = item.last;
    String preview;
    if (last == null) {
      preview = item.isGroup ? 'Group created' : (item.isSelf ? 'Notes, links and reminders for yourself' : 'Say hello');
    } else {
      preview = previewLine(last.plaintext);
      if (item.isGroup && last.fromId != 'system' && AppPrefs.instance.b('groupPrefix')) {
        preview = '${last.fromId == me ? 'You' : People.instance.nameOf(last.fromId)}: $preview';
      } else if (!item.isGroup && last.fromId == me && last.fromId != 'system' && AppPrefs.instance.b('youPrefix')) {
        preview = 'You: $preview';
      }
    }
    final draft = item.prefs?.draft;
    final unread = item.unread > 0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: () {
        Haptics.tap();
        widget.onOpen();
      },
      child: AnimatedContainer(
        duration: _down ? Duration.zero : Motion.fast,
        decoration: BoxDecoration(
          color: _down ? c.fill : c.background,
          border: AppPrefs.instance.b('listDividerFull') ? Border(bottom: BorderSide(color: c.separator.withOpacity(0.5), width: 0.5)) : null,
        ),
        padding: const EdgeInsets.only(left: Space.page),
        child: Row(
          children: [
            ListenableBuilder(
              listenable: Presence.instance,
              builder: (context, _) => PxAvatar(
                id: item.id,
                name: item.name,
                size: const [44.0, 56.0, 68.0][AppPrefs.instance.avatarSize],
                group: item.isGroup,
                online: AppPrefs.instance.showOnlineDots && !item.isGroup && !item.isSelf && Presence.instance.isOnline(item.id),
              ),
            ),
            const SizedBox(width: Space.m),
            Expanded(
              child: Container(
                padding: const EdgeInsets.fromLTRB(0, Space.m, Space.page, Space.m),
                decoration: BoxDecoration(
                  border: AppPrefs.instance.b('listDividerFull') ? null : Border(bottom: BorderSide(color: c.separator.withOpacity(0.5), width: 0.5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            shortName(item.name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PxType.headline.copyWith(color: c.label, fontSize: AppPrefs.instance.d('listNameSize'), fontWeight: unread && AppPrefs.instance.b('unreadBold') ? FontWeight.w700 : FontWeight.w600),
                          ),
                        ),
                        if (widget.muted && AppPrefs.instance.b('showMuteIcon'))
                          Padding(
                            padding: const EdgeInsets.only(right: Space.xs),
                            child: Icon(CupertinoIcons.bell_slash_fill, size: 13, color: c.tertiaryLabel),
                          ),
                        if (last != null && AppPrefs.instance.b('listTime'))
                          Text(
                            listTime(context, last.sentAt),
                            style: PxType.subhead.copyWith(color: unread ? c.accent : c.secondaryLabel),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: ListenableBuilder(
                            listenable: Presence.instance,
                            builder: (context, _) {
                              if (!item.isGroup && AppPrefs.instance.b('typingInList') && Presence.instance.isTyping(item.id)) {
                                return Text('typing...', style: PxType.subhead.copyWith(color: c.accent, fontStyle: FontStyle.italic));
                              }
                              if (draft != null && draft.isNotEmpty) {
                                return Text.rich(
                                  TextSpan(children: [
                                    if (AppPrefs.instance.b('draftLabel')) TextSpan(text: 'Draft: ', style: TextStyle(color: c.destructive)),
                                    TextSpan(text: draft),
                                  ]),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: PxType.subhead.copyWith(color: c.secondaryLabel),
                                );
                              }
                              if (!AppPrefs.instance.showPreviews) return const SizedBox.shrink();
                              return Text(
                                preview,
                                maxLines: AppPrefs.instance.previewLines,
                                overflow: TextOverflow.ellipsis,
                                style: PxType.subhead.copyWith(
                                  fontSize: AppPrefs.instance.d('listPreviewSize'),
                                  color: unread ? c.label : c.secondaryLabel,
                                  fontWeight: unread ? FontWeight.w500 : FontWeight.w400,
                                ),
                              );
                            },
                          ),
                        ),
                        if (unread)
                          Padding(
                            padding: const EdgeInsets.only(left: Space.s, top: 1),
                            child: AppPrefs.instance.b('badgeDot')
                                ? Container(width: 12, height: 12, decoration: BoxDecoration(color: widget.muted ? c.tertiaryLabel : c.accent, shape: BoxShape.circle))
                                : PxBadge(item.unread, muted: widget.muted),
                          )
                        else if (item.pinned && AppPrefs.instance.b('showPinIcon'))
                          Padding(
                            padding: const EdgeInsets.only(left: Space.s, top: 2),
                            child: Icon(CupertinoIcons.pin_fill, size: 14, color: c.tertiaryLabel),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A pinned chat as a big round picture with its name, like in Messages.
class PinnedTile extends StatelessWidget {
  final ChatItem item;
  final VoidCallback onOpen;
  final VoidCallback onLongPress;
  const PinnedTile({super.key, required this.item, required this.onOpen, required this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Pressable(
      onTap: onOpen,
      onLongPress: () {
        Haptics.lift();
        onLongPress();
      },
      scale: 0.92,
      child: SizedBox(
        width: 92,
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                ListenableBuilder(
                  listenable: Presence.instance,
                  builder: (context, _) => PxAvatar(
                    id: item.id,
                    name: item.name,
                    size: 76,
                    group: item.isGroup,
                    online: AppPrefs.instance.showOnlineDots && !item.isGroup && Presence.instance.isOnline(item.id),
                  ),
                ),
                if (item.unread > 0)
                  Positioned(top: -2, right: -2, child: PxBadge(item.unread)),
              ],
            ),
            const SizedBox(height: Space.s - 2),
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PxType.footnote.copyWith(
                color: item.unread > 0 ? c.label : c.secondaryLabel,
                fontWeight: item.unread > 0 ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// The chat with yourself: a slim, quiet line with no picture, so it does not
/// look like a conversation with another person.
class _SelfRow extends StatelessWidget {
  final ChatItem item;
  final VoidCallback onOpen;
  const _SelfRow({required this.item, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final last = item.last;
    final preview = last == null ? '' : previewLine(last.plaintext);
    return Pressable(
      onTap: onOpen,
      scale: 0.99,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.s + 2),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.separator.withOpacity(0.5), width: 0.5))),
        child: Row(children: [
          Icon(CupertinoIcons.pencil_circle, size: 16, color: c.tertiaryLabel),
          const SizedBox(width: Space.s),
          Text(item.name, style: PxType.subhead.copyWith(color: c.secondaryLabel, fontWeight: FontWeight.w600)),
          if (preview.isNotEmpty) ...[
            const SizedBox(width: Space.s),
            Expanded(child: Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: c.tertiaryLabel))),
          ] else
            const Spacer(),
          Icon(CupertinoIcons.chevron_forward, size: 13, color: c.tertiaryLabel),
        ]),
      ),
    );
  }
}
