import '../web/web_login_pages.dart';
import 'mail_picture_page.dart';
import 'mail_widgets.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/mail/mail_service.dart';
import '../../core/notifications/sounds.dart';
import '../../design/tokens.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import 'mail_home.dart';

const _folderLabels = {'inbox': 'Inbox', 'archive': 'Archive', 'spam': 'Spam', 'trash': 'Trash'};
const _swipeLabels = {'archive': 'Archive', 'delete': 'Delete', 'read': 'Read/Unread', 'spam': 'Spam'};

class MailSettingsPage extends StatelessWidget {
  const MailSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = MailService.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => PxListPage(title: 'Mail', children: [
        PxSection(header: 'Inboxes', children: [
          PxRow(key: const ValueKey('mail-addresses'), title: 'Addresses', value: '${s.mailAddresses.length} of ∞', chevron: true, onTap: () => pushPage(context, const MailAddressesPage())),
          PxRow(
            title: 'Main inbox',
            value: s.mainInbox == MailService.allInboxes ? 'All inboxes' : s.mainInbox,
            chevron: true,
            onTap: () => showActions(context, actions: [
              PxAction('All inboxes', () => s.setMainInbox(MailService.allInboxes)),
              for (final a in s.mailAddresses) PxAction(a.email, () => s.setMainInbox(a.name)),
            ]),
          ),
          PxRow(
            title: 'Send from',
            value: s.sendFrom,
            chevron: true,
            onTap: () => showActions(context, actions: [for (final a in s.mailAddresses) PxAction(a.email, () => s.setSendFrom(a.name))]),
          ),
        ]),
        PxSection(children: [
          PxRow(key: const ValueKey('mail-computers'), title: 'Sign in on a computer', chevron: true, onTap: () => pushPage(context, const WebSessionsPage())),
        ]),
        PxSection(header: 'Reading', children: [
          PxSwitchRow(title: 'Load images', value: s.loadImages, onChanged: s.setLoadImages),
          PxRow(title: 'Swipe left', value: _swipeLabels[s.swipeLeft], chevron: true, onTap: () => showActions(context, actions: [for (final e in _swipeLabels.entries) PxAction(e.value, () => s.setSwipeLeft(e.key))])),
          PxRow(title: 'Swipe right', value: _swipeLabels[s.swipeRight], chevron: true, onTap: () => showActions(context, actions: [for (final e in _swipeLabels.entries) PxAction(e.value, () => s.setSwipeRight(e.key))])),
        ]),
        PxSection(header: 'Sounds', children: [
          PxRow(key: const ValueKey('mail-sound-new'), title: 'New mail', value: soundLabel(s.newSound), chevron: true, onTap: () => pushPage(context, _SoundPage(title: 'New mail', choices: mailSounds, current: () => s.newSound, set: s.setNewSound))),
          PxRow(key: const ValueKey('mail-sound-sent'), title: 'Sent', value: soundLabel(s.sentSound), chevron: true, onTap: () => pushPage(context, _SoundPage(title: 'Sent', choices: sentSounds, current: () => s.sentSound, set: s.setSentSound))),
        ]),
        PxSection(header: 'Storage', children: [
          PxRow(
            key: const ValueKey('mail-storage'),
            title: 'Keep mail',
            value: s.mode == 'cloud' ? 'PeerX Cloud' : 'This device',
            chevron: true,
            onTap: () => showActions(context, actions: [
              PxAction('On this device', () async {
                if (s.mode == 'device') return;
                final ok = await showConfirm(context, title: 'Keep mail on this device only?', message: 'Your other devices sign out of Mail.', confirm: 'Keep here');
                if (!ok) return;
                final err = await s.setMode(false);
                if (err != null && context.mounted) showToast(context, err);
              }),
              PxAction('In PeerX Cloud', () async {
                if (s.mode == 'cloud') return;
                final err = await s.setMode(true);
                if (err != null && context.mounted) showToast(context, err);
              }),
            ]),
          ),
          if (s.mode == 'device')
            PxRow(
              title: 'Switch device',
              chevron: true,
              onTap: () => showToast(context, 'Open Mail on the other device'),
            ),
        ]),
        PxSection(header: 'Extras', children: [
          PxRow(title: 'Away reply', value: s.away['on'] == true ? 'On' : 'Off', chevron: true, onTap: () => pushPage(context, const _AwayPage())),
          PxRow(title: 'Filters', value: s.filters.isEmpty ? null : '${s.filters.length}', chevron: true, onTap: () => pushPage(context, const _FiltersPage())),
          PxRow(title: 'Blocked', value: s.blocked.isEmpty ? null : '${s.blocked.length}', chevron: true, onTap: () => pushPage(context, const _BlockedPage())),
        ]),
        PxSection(children: [
          PxSwitchRow(key: const ValueKey('mail-bar'), title: 'Bottom bar', value: s.inBottomBar, onChanged: s.setInBottomBar),
        ]),
      ]),
    );
  }
}

class _SoundPage extends StatefulWidget {
  final String title;
  final List<NotifSound> choices;
  final String Function() current;
  final Future<void> Function(String) set;
  const _SoundPage({required this.title, required this.choices, required this.current, required this.set});
  @override
  State<_SoundPage> createState() => _SoundPageState();
}

class _SoundPageState extends State<_SoundPage> {
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final cur = widget.current();
    return PxListPage(title: widget.title, children: [
      PxSection(children: [
        for (final s in widget.choices)
          PxRow(
            title: s.label,
            trailing: s.id == cur ? Icon(CupertinoIcons.checkmark_alt, color: c.accent) : null,
            onTap: () async {
              await widget.set(s.id);
              await Sounds.preview(s.id);
              if (mounted) setState(() {});
            },
          ),
      ]),
    ]);
  }
}

// ── Addresses ───────────────────────────────────────────────────────────────

class MailAddressesPage extends StatelessWidget {
  const MailAddressesPage({super.key});

  Future<void> _new(BuildContext context) async {
    final s = MailService.instance;
    bool? fwd;
    if (s.forwarding == null) {
      await showActions(context, actions: [
        PxAction('Mail', () => fwd = false),
        PxAction('Forwarding', () => fwd = true),
      ]);
      if (fwd == null) return;
    } else {
      fwd = false;
    }
    if (!context.mounted) return;
    final name = await showTextInput(context, title: fwd! ? 'Forwarding address' : 'New address', placeholder: 'name', confirm: 'Next', maxLength: 32);
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    var dest = '';
    if (fwd!) {
      final d = await showTextInput(context, title: 'Forward to', placeholder: 'you@example.com', confirm: 'Create', maxLength: 254);
      if (d == null || d.trim().isEmpty || !context.mounted) return;
      dest = d.trim();
    }
    final err = await s.newAddress(name, forwarding: fwd!, dest: dest);
    if (!context.mounted) return;
    showToast(context, err ?? (fwd! ? 'Check $dest to confirm' : '${name.trim().toLowerCase()}@$mailDomain'));
  }

  @override
  Widget build(BuildContext context) {
    final s = MailService.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => PxListPage(title: 'Addresses', children: [
        PxSection(header: '${s.mailAddresses.length} of ∞', children: [
          for (final a in s.mailAddresses)
            PxRow(key: ValueKey('mail-addr-${a.name}'), title: a.email, value: s.mainInbox == a.name ? '★' : null, chevron: true, onTap: () => pushPage(context, _AddressPage(name: a.name))),
        ]),
        if (s.forwarding != null)
          PxSection(header: 'Forwarding', children: [
            PxRow(key: const ValueKey('mail-fwd'), title: s.forwarding!.email, chevron: true, onTap: () => pushPage(context, _AddressPage(name: s.forwarding!.name))),
          ]),
        PxSection(children: [PxRow(key: const ValueKey('mail-new-address'), title: 'New address', accentTitle: true, onTap: () => _new(context))]),
      ]),
    );
  }
}

/// Keep the old name reserved (true: nobody else can take it), or release
/// it (false). Null: cancelled.
Future<bool?> _keepName(BuildContext context, String email, {required bool deleting}) async {
  bool? keep;
  await showActions(context, title: deleting ? 'Delete $email?' : 'Rename $email?', message: "Released names can be taken by anyone. They'd get mail sent to it.", actions: [
    PxAction(deleting ? 'Delete, keep name reserved' : 'Rename, keep old name', () => keep = true, destructive: deleting),
    PxAction(deleting ? 'Delete and release name' : 'Rename and release old name', () => keep = false, destructive: deleting),
  ]);
  return keep;
}

class _AddressPage extends StatelessWidget {
  final String name;
  const _AddressPage({required this.name});

  Future<void> _newAlias(BuildContext context, MailAddr a) async {
    final s = MailService.instance;
    String? custom;
    await showActions(context, actions: [
      PxAction('Random', () => custom = ''),
      PxAction('Custom', () => custom = null),
    ]);
    if (!context.mounted) return;
    if (custom == null) {
      custom = await showTextInput(context, title: 'New alias', placeholder: 'name', confirm: 'Create', maxLength: 32);
      if (custom == null || custom!.trim().isEmpty) return;
    }
    final (err, created) = await s.newAlias(a.name, name: custom!);
    if (!context.mounted) return;
    if (err != null) {
      showToast(context, err);
    } else {
      await Clipboard.setData(ClipboardData(text: '$created@$mailDomain'));
      if (context.mounted) showToast(context, '$created@$mailDomain copied');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = MailService.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final a = s.addresses.where((x) => x.name == name).firstOrNull;
        if (a == null) return const PxListPage(title: '', children: []);
        final al = s.aliases.where((x) => x.parent == name).toList();
        final c = context.px;
        return PxListPage(title: a.email, children: [
          if (!a.forwarding)
            PxSection(children: [
              s.mainInbox == a.name && s.sendFrom == a.name
                  ? PxRow(key: const ValueKey('mail-main'), title: 'Main address', trailing: Icon(CupertinoIcons.star_fill, size: 18, color: c.warning))
                  : PxRow(
                      key: const ValueKey('mail-make-main'),
                      title: 'Make main',
                      leading: Icon(CupertinoIcons.star, color: c.accent),
                      accentTitle: true,
                      onTap: () async {
                        await s.makeMain(a.name);
                        if (context.mounted) showToast(context, '${a.email} is main');
                      },
                    ),
              PxRow(
                key: const ValueKey('mail-picture'),
                title: 'Picture',
                trailing: MailAvatar(name: s.displayName(a.name).isEmpty ? a.name : s.displayName(a.name), addr: a.email, size: 30),
                chevron: true,
                onTap: () => pushPage(context, MailPicturePage(name: a.name)),
              ),
              PxRow(title: 'Name', value: s.displayName(a.name).isEmpty ? null : s.displayName(a.name), chevron: true, onTap: () async {
                final v = await showTextInput(context, title: 'Name', initial: s.displayName(a.name), maxLength: 60);
                if (v != null) await s.setDisplayName(a.name, v);
              }),
              PxRow(title: 'Signature', value: s.signature(a.name).isEmpty ? null : 'On', chevron: true, onTap: () async {
                final v = await showTextInput(context, title: 'Signature', initial: s.signature(a.name), maxLength: 500);
                if (v != null) await s.setSignature(a.name, v);
              }),
              PxRow(
                title: 'Notifications',
                value: const {'on': 'On', 'quiet': 'Quiet', 'off': 'Off'}[s.notifyFor(a.name)],
                chevron: true,
                onTap: () => showActions(context, actions: [
                  PxAction('On', () => s.setNotifyFor(a.name, 'on')),
                  PxAction('Quiet', () => s.setNotifyFor(a.name, 'quiet')),
                  PxAction('Off', () => s.setNotifyFor(a.name, 'off')),
                ]),
              ),
            ])
          else
            PxSection(children: [
              PxRow(title: 'Forward to', value: a.dest.isEmpty ? null : a.dest, chevron: true, onTap: () async {
                final v = await showTextInput(context, title: 'Forward to', initial: a.dest, placeholder: 'you@example.com', maxLength: 254);
                if (v == null || v.trim().isEmpty) return;
                final err = await s.setForwardDest(v);
                if (context.mounted) showToast(context, err ?? (s.dests.any((d) => d.email == v.trim().toLowerCase() && d.confirmed) ? 'Saved' : 'Check ${v.trim()} to confirm'));
              }),
              for (final d in s.dests)
                PxRow(
                  title: d.email,
                  trailing: Text(d.confirmed ? '✓' : '⏳', style: PxType.body.copyWith(color: d.confirmed ? c.success : c.secondaryLabel)),
                  onTap: () => showActions(context, title: d.email, actions: [
                    if (!d.confirmed)
                      PxAction('Resend', () async {
                        final err = await s.addDest(d.email, resend: true);
                        if (context.mounted) showToast(context, err ?? 'Sent');
                      }),
                    PxAction('Remove', () => s.deleteDest(d.email), destructive: true),
                  ]),
                ),
            ]),
          PxSection(header: 'Aliases', children: [
            for (final x in al)
              a.forwarding
                  ? PxRow(key: ValueKey('mail-alias-${x.name}'), title: x.email, value: x.dest.isEmpty ? a.dest : x.dest, chevron: true, onTap: () => pushPage(context, _ForwardAliasPage(name: x.name)))
                  : PxRow(
                      key: ValueKey('mail-alias-${x.name}'),
                      title: x.email,
                      subtitle: s.aliasNote(x.name).isEmpty ? null : s.aliasNote(x.name),
                      trailing: CupertinoSwitch(value: x.on, onChanged: (v) => s.updateAlias(x.name, on: v)),
                      onTap: () => _aliasMenu(context, x),
                    ),
            PxRow(key: const ValueKey('mail-new-alias'), title: 'Alias', leading: Icon(CupertinoIcons.add, color: c.accent), accentTitle: true, onTap: () => _newAlias(context, a)),
          ]),
          PxSection(children: [
            PxRow(title: 'Rename', onTap: () async {
              final v = await showTextInput(context, title: 'Rename', initial: a.name, confirm: 'Rename', maxLength: 32);
              if (v == null || v.trim().isEmpty || v.trim().toLowerCase() == a.name || !context.mounted) return;
              final keep = await _keepName(context, a.email, deleting: false);
              if (keep == null) return;
              final err = await s.rename(a.name, v, release: !keep);
              if (!context.mounted) return;
              if (err != null) {
                showToast(context, err);
              } else {
                Navigator.pop(context);
              }
            }),
            PxRow(title: 'Delete', destructive: true, onTap: () async {
              final keep = await _keepName(context, a.email, deleting: true);
              if (keep == null) return;
              final err = await s.deleteAddress(a.name, release: !keep);
              if (!context.mounted) return;
              if (err != null) {
                showToast(context, err);
              } else {
                Navigator.pop(context);
              }
            }),
          ]),
        ]);
      },
    );
  }

  Future<void> _aliasMenu(BuildContext context, MailAlias x) {
    final s = MailService.instance;
    return showActions(context, title: x.email, actions: [
      PxAction('Copy', () => Clipboard.setData(ClipboardData(text: x.email))),
      PxAction('Note', () async {
        final v = await showTextInput(context, title: 'Note', initial: s.aliasNote(x.name), maxLength: 40);
        if (v != null) await s.setAliasNote(x.name, v);
      }),
      PxAction('Delete', () async {
        final keep = await _keepName(context, x.email, deleting: true);
        if (keep != null) {
          final err = await s.deleteAlias(x.name, release: !keep);
          if (err != null && context.mounted) showToast(context, err);
        }
      }, destructive: true),
    ]);
  }
}

class _ForwardAliasPage extends StatelessWidget {
  final String name;
  const _ForwardAliasPage({required this.name});

  @override
  Widget build(BuildContext context) {
    final s = MailService.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final x = s.aliases.where((a) => a.name == name).firstOrNull;
        if (x == null) return const PxListPage(title: '', children: []);
        final c = context.px;
        return PxListPage(title: x.email, children: [
          PxSection(children: [
            PxRow(title: 'Forward to', value: x.dest.isEmpty ? s.forwarding?.dest : x.dest, chevron: true, onTap: () async {
              final v = await showTextInput(context, title: 'Forward to', initial: x.dest, placeholder: 'you@example.com', maxLength: 254);
              if (v == null || v.trim().isEmpty) return;
              final err = await s.updateAlias(x.name, dest: v);
              if (context.mounted) showToast(context, err ?? (s.dests.any((d) => d.email == v.trim().toLowerCase() && d.confirmed) ? 'Saved' : 'Check ${v.trim()} to confirm'));
            }),
            PxRow(
              key: const ValueKey('mail-private'),
              title: 'Replies stay private',
              leading: GestureDetector(
                key: const ValueKey('mail-private-info'),
                onTap: () => showConfirm(
                  context,
                  title: 'Replies stay private',
                  message: 'Replies from your inbox go out from this alias, so the sender never sees your real email. To do this, PeerX keeps the sender\'s address, encrypted, until you delete it. Anything you type, like your name, still shows.',
                  confirm: 'OK',
                  cancel: 'Close',
                ),
                child: Icon(CupertinoIcons.info_circle, color: c.accent, size: 20),
              ),
              trailing: CupertinoSwitch(value: x.private, onChanged: (v) => s.updateAlias(x.name, private: v)),
            ),
            if (x.saved > 0 || x.private)
              PxRow(title: 'Delete saved senders', value: '${x.saved}', destructive: true, onTap: () async {
                final ok = await showConfirm(context, title: 'Delete saved senders?', confirm: 'Delete', destructive: true);
                if (ok) await s.forgetSenders(x.name);
              }),
          ]),
          PxSection(children: [
            PxRow(title: 'Note', value: s.aliasNote(x.name).isEmpty ? null : s.aliasNote(x.name), chevron: true, onTap: () async {
              final v = await showTextInput(context, title: 'Note', initial: s.aliasNote(x.name), maxLength: 40);
              if (v != null) await s.setAliasNote(x.name, v);
            }),
            PxSwitchRow(title: 'On', value: x.on, onChanged: (v) => s.updateAlias(x.name, on: v)),
            PxRow(title: 'Copy', onTap: () async {
              await Clipboard.setData(ClipboardData(text: x.email));
              if (context.mounted) showToast(context, 'Copied');
            }),
            PxRow(title: 'Delete', destructive: true, onTap: () async {
              final keep = await _keepName(context, x.email, deleting: true);
              if (keep == null) return;
              await s.deleteAlias(x.name, release: !keep);
              if (context.mounted) Navigator.pop(context);
            }),
          ]),
        ]);
      },
    );
  }
}

// ── Extras ──────────────────────────────────────────────────────────────────

class _AwayPage extends StatefulWidget {
  const _AwayPage();
  @override
  State<_AwayPage> createState() => _AwayPageState();
}

class _AwayPageState extends State<_AwayPage> {
  late Map<String, dynamic> _a = {...MailService.instance.away};

  Future<void> _save() => MailService.instance.setAway(_a);

  Future<void> _pickDate(String key) async {
    final now = DateTime.now();
    final cur = (_a[key] as num?)?.toInt() ?? 0;
    final d = await showDatePicker(context: context, firstDate: now.subtract(const Duration(days: 1)), lastDate: now.add(const Duration(days: 730)), initialDate: cur > 0 ? DateTime.fromMillisecondsSinceEpoch(cur) : now);
    if (d == null) return;
    setState(() => _a = {..._a, key: (key == 'to' ? DateTime(d.year, d.month, d.day, 23, 59) : d).millisecondsSinceEpoch});
    await _save();
  }

  String _date(String key) {
    final v = (_a[key] as num?)?.toInt() ?? 0;
    if (v == 0) return key == 'from' ? 'Now' : 'Until I stop';
    final d = DateTime.fromMillisecondsSinceEpoch(v);
    return '${d.day}/${d.month}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    return PxListPage(title: 'Away reply', children: [
      PxSection(children: [
        PxSwitchRow(title: 'On', value: _a['on'] == true, onChanged: (v) async {
          setState(() => _a = {..._a, 'on': v});
          await _save();
        }),
        PxRow(title: 'From', value: _date('from'), chevron: true, onTap: () => _pickDate('from')),
        PxRow(title: 'Until', value: _date('to'), chevron: true, onTap: () => _pickDate('to')),
      ]),
      PxSection(children: [
        PxRow(title: 'Subject', value: '${_a['subject'] ?? ''}'.isEmpty ? null : '${_a['subject']}', chevron: true, onTap: () async {
          final v = await showTextInput(context, title: 'Subject', initial: '${_a['subject'] ?? ''}', maxLength: 120);
          if (v == null) return;
          setState(() => _a = {..._a, 'subject': v});
          await _save();
        }),
        PxRow(title: 'Message', value: '${_a['text'] ?? ''}'.isEmpty ? null : 'Set', chevron: true, onTap: () async {
          final v = await showTextInput(context, title: 'Message', initial: '${_a['text'] ?? ''}', maxLength: 2000);
          if (v == null) return;
          setState(() => _a = {..._a, 'text': v});
          await _save();
        }),
      ]),
    ]);
  }
}

class _FiltersPage extends StatelessWidget {
  const _FiltersPage();

  Future<void> _add(BuildContext context) async {
    final s = MailService.instance;
    String? field;
    await showActions(context, title: 'When', actions: [
      PxAction('From contains', () => field = 'from'),
      PxAction('Subject contains', () => field = 'subject'),
      PxAction('Sent to contains', () => field = 'to'),
    ]);
    if (field == null || !context.mounted) return;
    final text = await showTextInput(context, title: 'Contains', confirm: 'Next', maxLength: 120);
    if (text == null || text.trim().isEmpty || !context.mounted) return;
    String? folder;
    await showActions(context, title: 'Move to', actions: [for (final e in _folderLabels.entries) PxAction(e.value, () => folder = e.key)]);
    if (folder == null) return;
    await s.setFilters([...s.filters, {'f': field, 'c': text.trim(), 'd': folder}]);
  }

  @override
  Widget build(BuildContext context) {
    final s = MailService.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => PxListPage(title: 'Filters', children: [
        PxSection(children: [
          for (final (i, f) in s.filters.indexed)
            PxRow(
              title: '${const {'from': 'From', 'subject': 'Subject', 'to': 'Sent to'}[f['f']] ?? 'From'} · ${f['c']}',
              value: _folderLabels[f['d']],
              onTap: () => showActions(context, actions: [PxAction('Delete', () => s.setFilters([...s.filters]..removeAt(i)), destructive: true)]),
            ),
          PxRow(title: 'New filter', accentTitle: true, onTap: () => _add(context)),
        ]),
      ]),
    );
  }
}

class _BlockedPage extends StatelessWidget {
  const _BlockedPage();

  @override
  Widget build(BuildContext context) {
    final s = MailService.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => PxListPage(title: 'Blocked', children: [
        PxSection(children: [
          for (final b in s.blocked)
            PxRow(title: b, onTap: () => showActions(context, actions: [PxAction('Unblock', () => s.setBlocked([...s.blocked]..remove(b)))])),
          PxRow(title: 'Block', accentTitle: true, onTap: () async {
            final v = await showTextInput(context, title: 'Block', placeholder: 'name@example.com or @example.com', confirm: 'Block', maxLength: 254);
            if (v != null && v.trim().isNotEmpty) await s.setBlocked([...s.blocked, v.trim()]);
          }),
        ]),
      ]),
    );
  }
}

/// For the "Use here" sheet from elsewhere.
Future<bool?> askSwitch(BuildContext context) => showMailSwitchSheet(context);
