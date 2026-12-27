import 'dart:async';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/calls/call_service.dart';
import '../../design/widgets/avatar.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/calls/call_availability.dart';
import '../../core/chats/chat_actions.dart';
import '../../core/people/people.dart';
import '../../core/people/presence.dart';
import '../../core/presence/last_seen.dart';
import '../../core/relay/relay_service.dart';
import '../../core/settings/settings_service.dart';
import '../../data/db/database.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../../core/wallet/rates.dart';
import '../../design/widgets/px_mark.dart';
import '../../core/messages/disappearing.dart';
import '../../core/notifications/sounds.dart';
import '../you/sound_page.dart';
import '../../core/wallet/wallet_service.dart';
import '../starred/starred_page.dart';
import 'customize_chat_page.dart';
import 'info_header.dart';
import 'mute_sheet.dart';
import 'safety_number.dart';
import 'shared_media_page.dart';

/// Everything about one contact: call, mute, search, shared media,
/// personalisation, privacy, encryption and the destructive actions.
class ContactInfoPage extends StatefulWidget {
  final String contactId;
  final VoidCallback? onSearch;
  const ContactInfoPage({super.key, required this.contactId, this.onSearch});

  @override
  State<ContactInfoPage> createState() => _ContactInfoPageState();
}

class _ContactInfoPageState extends State<ContactInfoPage> {
  String get _id => widget.contactId;

  @override
  void initState() {
    super.initState();
    // What someone holds shows in rupees, even when I have no wallet myself.
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: const PxTopBar(),
      body: StreamBuilder<ChatPref?>(
        stream: database.chatPrefsDao.watch(_id),
        builder: (context, snap) {
          final p = snap.data;
          return ListenableBuilder(
            listenable: Listenable.merge([People.instance, Presence.instance, CallAvailability.instance, WalletService.instance, Rates.instance]),
            builder: (context, _) {
              final name = People.instance.nameOf(_id);
              final muted = ChatActions.isMuted(_id);
              final verified = SettingsService().verifiedKey(_id) != null &&
                  SettingsService().verifiedKey(_id) == People.instance.contact(_id)?.publicKey;
              String status;
              if (Presence.instance.isOnline(_id)) {
                status = 'online';
              } else {
                final ms = SettingsService().showLastSeen ? SettingsService().lastSeenOf(_id) : null;
                status = ms == null ? 'End-to-end encrypted' : formatLastSeen(DateTime.fromMillisecondsSinceEpoch(ms));
              }
              final mood = SettingsService().moodOf(_id);
              if (mood != null && mood.isNotEmpty) status = '$mood\n$status';
              return ListView(
                padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52, bottom: Space.xxxl),
                children: [
                  InfoHeader(
                    id: _id,
                    name: name,
                    subtitle: status,
                    onAvatarTap: () => showAvatarPicture(context, _id, name),
                    actions: [
                      if (AppPrefs.instance.b('allowCalls') && CallAvailability.instance.takesCalls(_id)) ...[
                        InfoAction(CupertinoIcons.phone_fill, 'Call', () => _call()),
                        InfoAction(CupertinoIcons.video_camera_solid, 'Video', () => _call(video: true)),
                      ],
                      InfoAction(muted ? CupertinoIcons.bell_slash_fill : CupertinoIcons.bell_fill, muted ? 'Muted' : 'Mute',
                          () => showMuteOptions(context, _id).then((_) => setState(() {})),
                          active: muted),
                      InfoAction(CupertinoIcons.search, 'Search', widget.onSearch == null ? null : () {
                        Navigator.pop(context);
                        widget.onSearch!();
                      }),
                    ],
                  ),
                  PxSection(children: [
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
                  ]),
                  PxSection(children: [
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.paintbrush_fill, const Color(0xFFAF52DE)),
                      title: 'Customise',
                      chevron: true,
                      onTap: () => pushPage(context, CustomizeChatPage(id: _id)),
                    ),
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.heart_fill, const Color(0xFFFF375F)),
                      title: 'Favourite',
                      trailing: _Switch(value: p?.favourite ?? false, onChanged: (v) => ChatActions.setFavourite(_id, v)),
                    ),
                  ]),
                  PxSection(header: 'Notifications', children: [
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.bell_slash_fill, const Color(0xFF5E5CE6)),
                      title: 'Mute',
                      value: muteLabel(_id, SettingsService().muteUntil(_id)),
                      chevron: true,
                      onTap: () => showMuteOptions(context, _id).then((_) => setState(() {})),
                    ),
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.bell_circle_fill, const Color(0xFFFF3B30)),
                      title: 'Always notify',
                      trailing: _Switch(
                        value: p?.alwaysNotify ?? false,
                        onChanged: (v) => database.chatPrefsDao.change(_id, ChatPrefsCompanion(alwaysNotify: Value(v))),
                      ),
                    ),
                  ]),
                  PxSection(header: 'Privacy with $name', children: [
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
                      leading: PxRowIcon(CupertinoIcons.eye_slash_fill, const Color(0xFF8E8E93)),
                      title: 'Hide my last seen',
                      trailing: _Switch(
                        value: p?.hideLastSeen ?? false,
                        onChanged: (v) => database.chatPrefsDao.change(_id, ChatPrefsCompanion(hideLastSeen: Value(v))),
                      ),
                    ),
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.checkmark_alt_circle_fill, const Color(0xFF30B0C7)),
                      title: 'Send read receipts',
                      trailing: _Switch(
                        value: !(p?.noReadReceipts ?? false),
                        onChanged: (v) => database.chatPrefsDao.change(_id, ChatPrefsCompanion(noReadReceipts: Value(!v))),
                      ),
                    ),
                  ]),
                  PxSection(
                    header: 'Encryption',
                    children: [
                      PxRow(
                        leading: PxRowIcon(CupertinoIcons.lock_shield_fill, const Color(0xFF34C759)),
                        title: 'Safety number',
                        value: verified ? 'Verified' : null,
                        chevron: true,
                        onTap: () => showSafetyNumber(context, peerId: _id, name: name).then((_) => setState(() {})),
                      ),
                      PxRow(
                        leading: PxRowIcon(CupertinoIcons.number, const Color(0xFF8E8E93)),
                        title: 'Device ID',
                        subtitle: _id,
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: _id));
                          showToast(context, 'ID copied', icon: CupertinoIcons.doc_on_doc);
                        },
                      ),
                    ],
                  ),
                  PxSection(children: [
                    PxRow(
                      title: 'Ask to erase chat for both',
                      destructive: true,
                      onTap: () async {
                        final ok = await showConfirm(context,
                            title: 'Erase for both?',
                            message: 'This asks $name to erase every message between you. Nothing is erased unless they accept.',
                            confirm: 'Send request');
                        if (!ok) return;
                        await RelayService().sendEraseRequest(_id);
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                    PxRow(
                      title: 'Clear chat',
                      destructive: true,
                      onTap: () async {
                        final ok = await showConfirm(context, title: 'Clear this chat?', message: 'Every message is deleted from this phone.', confirm: 'Clear', destructive: true);
                        if (ok) await ChatActions.clearChat(_id);
                      },
                    ),
                    PxRow(
                      title: 'Remove contact',
                      destructive: true,
                      onTap: () async {
                        final ok = await showConfirm(context, title: 'Remove $name?', message: 'This deletes the chat and the contact.', confirm: 'Remove', destructive: true);
                        if (!ok) return;
                        await ChatActions.removeContact(_id);
                        if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                      },
                    ),
                    PxRow(
                      title: 'Block $name',
                      destructive: true,
                      onTap: () async {
                        final ok = await showConfirm(context, title: 'Block $name?', message: 'They will not be able to message or call you.', confirm: 'Block', destructive: true);
                        if (!ok) return;
                        await ChatActions.blockContact(_id);
                        if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                      },
                    ),
                  ]),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _call({bool video = false}) async {
    final err = await CallService().startCall(_id, video: video);
    if (err != null && mounted) showToast(context, err);
  }
}

class _Switch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const _Switch({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => PxSwitch(value: value, onChanged: onChanged);
}
