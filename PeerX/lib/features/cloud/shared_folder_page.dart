import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/attachments/attachment.dart' show guessMime;
import '../../core/cloud/cloud_api.dart';
import '../../core/cloud/cloud_invite.dart';
import '../../core/cloud/cloud_shares.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/people/people.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/share/send_shared.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import '../contacts/contact_picker.dart';
import 'cloud_browser.dart' show cloudTry, cloudThumb, cloudIconFor;
import 'cloud_setup.dart';
import '../../data/db/database.dart';

/// Inside a shared folder: mine, or one I joined.
class SharedFolderPage extends StatefulWidget {
  final SharedFolder folder;
  /// My own entry for it (to delete it), if it's mine.
  final CloudItem? item;
  const SharedFolderPage({super.key, required this.folder, this.item});
  @override
  State<SharedFolderPage> createState() => _SharedFolderPageState();
}

class _SharedFolderPageState extends State<SharedFolderPage> {
  final shares = CloudShares.instance;
  List<SharedItem>? _items;
  String _here = '';
  String _error = '';
  double? _progress;

  SharedFolder get f => widget.folder;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await shares.list(f);
      if (mounted) setState(() {
        _items = r.items;
        _error = '';
      });
    } on CloudError catch (e) {
      // Deleted by its owner, or I was removed: it goes from my list.
      if (!f.mine && (e.status == 404 || e.status == 401 || e.status == 403)) {
        await shares.forget(f);
        if (mounted) setState(() => _error = 'This shared folder is gone');
        return;
      }
      if (mounted) setState(() => _error = e.toString());
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  String get _title {
    if (_here.isEmpty) return f.name;
    return _items?.where((i) => i.id == _here).firstOrNull?.name ?? f.name;
  }

  List<SharedItem> get _shown {
    final l = (_items ?? []).where((i) => i.meta.folder == _here).toList();
    l.sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return l;
  }

  Set<String> get _names => {for (final i in _items ?? <SharedItem>[]) if (i.meta.folder == _here) i.name.toLowerCase()};

  Future<void> _upload(String path, String name) async {
    SharedItem? replaces;
    final same = (_items ?? []).where((i) => !i.isFolder && i.meta.folder == _here && i.name.toLowerCase() == name.toLowerCase()).firstOrNull;
    if (same != null) {
      String? choice;
      await showActions(context, title: '$name is already here', actions: [
        PxAction('Keep both', () => choice = 'both', icon: CupertinoIcons.doc_on_doc),
        if (same.mine || f.mine) PxAction('Replace', () => choice = 'replace', icon: CupertinoIcons.arrow_2_squarepath, destructive: true),
      ]);
      if (choice == null || !mounted) return;
      if (choice == 'both') name = keepBothName(_names, name);
      if (choice == 'replace') replaces = same;
    }
    setState(() => _progress = 0);
    await cloudTry(context, () => shares.upload(f, path, name: name, mime: guessMime(name), parent: _here, progress: (p) {
          if (mounted) setState(() => _progress = p);
        }));
    if (replaces != null) {
      try {
        await shares.delete(f, _items ?? [], replaces);
      } catch (_) {}
    }
    if (mounted) setState(() => _progress = null);
    await _load();
  }

  Future<void> _add() async {
    if (_error == 'This shared folder is gone') return;
    await showActions(context, actions: [
      PxAction('Photos and videos', () async {
        try {
          final list = await ImagePicker().pickMultipleMedia(requestFullMetadata: false);
          for (final x in list) {
            final video = guessMime(x.name).startsWith('video/');
            await _upload(x.path, nextFreeName(_names, video ? 'Video' : 'Photo', extOf(x.name, fallback: video ? 'mov' : 'jpg')));
          }
        } catch (_) {}
      }, icon: CupertinoIcons.photo_on_rectangle),
      PxAction('Files', () async {
        try {
          final r = await FilePicker.pickFiles(type: FileType.any, allowMultiple: true);
          for (final x in r?.files ?? <PlatformFile>[]) {
            if (x.path != null) await _upload(x.path!, x.name);
          }
        } catch (_) {}
      }, icon: CupertinoIcons.doc),
      PxAction('New folder', () async {
        final name = await showTextInput(context, title: 'New folder', placeholder: 'Name', confirm: 'Create');
        if (name == null || name.trim().isEmpty || !mounted) return;
        await cloudTry(context, () => shares.newFolder(f, name, _here));
        await _load();
      }, icon: CupertinoIcons.folder_badge_plus),
    ]);
  }

  Future<void> _open(SharedItem i) async {
    if (i.isFolder) {
      setState(() => _here = i.id);
      return;
    }
    setState(() => _progress = 0);
    await cloudTry(context, () async {
      final file = await shares.open(f, i, progress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      await OpenFilex.open(file.path);
    });
    if (mounted) setState(() => _progress = null);
  }

  Future<void> _itemMenu(SharedItem i) async {
    await showActions(context, title: i.name, message: i.meta.by.isEmpty ? null : 'Added by ${i.meta.by}', actions: [
      if (!i.isFolder) PxAction('Open', () => _open(i), icon: CupertinoIcons.doc),
      if (i.mine || f.mine)
        PxAction('Rename', () async {
          final name = await showTextInput(context, title: 'Rename', initial: i.name, confirm: 'Rename', maxLength: 120);
          if (name == null || name.trim().isEmpty || name.trim() == i.name || !mounted) return;
          await cloudTry(context, () => shares.rename(f, i, name));
          await _load();
        }, icon: CupertinoIcons.pencil),
      if (i.mine || f.mine)
        PxAction('Delete', () async {
          final ok = await showConfirm(context, title: 'Delete ${i.name}?', message: "This can't be undone.", confirm: 'Delete', destructive: true);
          if (!ok || !mounted) return;
          await cloudTry(context, () => shares.delete(f, _items ?? [], i));
          await _load();
        }, icon: CupertinoIcons.trash, destructive: true),
    ]);
  }

  Future<void> _menu() async {
    await showActions(context, title: f.name, actions: [
      if (f.mine) ...[
        PxAction('Send in a chat', _sendCard, icon: CupertinoIcons.chat_bubble),
        PxAction('Invite link', _linkInvite, icon: CupertinoIcons.link),
        PxAction('People', () => pushPage(context, _PeoplePage(folder: f)), icon: CupertinoIcons.person_2),
        if (widget.item != null)
          PxAction('Delete shared folder', () async {
            final ok = await showConfirm(context, title: 'Delete ${f.name}?', message: 'Everything in it goes, for everyone.', confirm: 'Delete', destructive: true);
            if (!ok || !mounted) return;
            if (await cloudTry(context, () => shares.deleteShare(widget.item!)) && mounted) Navigator.of(context).pop();
          }, icon: CupertinoIcons.trash, destructive: true),
      ] else
        PxAction('Leave', () async {
          final ok = await showConfirm(context, title: 'Leave ${f.name}?', confirm: 'Leave', destructive: true);
          if (!ok || !mounted) return;
          await shares.leave(f);
          if (mounted) Navigator.of(context).pop();
        }, icon: CupertinoIcons.square_arrow_left, destructive: true),
    ]);
  }

  Future<void> _sendCard() async {
    final r = await pickContacts(context, title: 'Send to', max: 1, done: 'Send');
    if (r == null || r.isEmpty || !mounted) return;
    final to = r.first;
    await cloudTry(context, () async {
      final inv = await shares.invite(f, expires: DateTime.now().add(const Duration(days: 30)));
      final err = await sendTextTo(to.deviceId, FolderInvite(inv, f.key, f.name).encode());
      if (err != null) throw Exception(err);
      if (mounted) showToast(context, 'Sent to ${People.instance.nameOf(to.deviceId)}');
    });
  }

  Future<void> _linkInvite() async {
    var days = 7, people = 5;
    final go = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: context.px.groupedBackground,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Space.xl),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Invite link', style: PxType.title3.copyWith(color: ctx.px.label)),
              const SizedBox(height: Space.l),
              Text('Works for', style: PxType.headline.copyWith(color: ctx.px.label)),
              const SizedBox(height: Space.s),
              CupertinoSlidingSegmentedControl<int>(
                groupValue: days,
                children: const {1: Text('1 day'), 7: Text('7 days'), 30: Text('30 days')},
                onValueChanged: (v) => set(() => days = v ?? 7),
              ),
              const SizedBox(height: Space.l),
              Text('People', style: PxType.headline.copyWith(color: ctx.px.label)),
              const SizedBox(height: Space.s),
              CupertinoSlidingSegmentedControl<int>(
                groupValue: people,
                children: const {1: Text('1'), 5: Text('5'), 20: Text('20'), 100: Text('100')},
                onValueChanged: (v) => set(() => people = v ?? 5),
              ),
              const SizedBox(height: Space.xl),
              PxButton('Make link', onPressed: () => Navigator.of(ctx).pop(true)),
            ]),
          ),
        ),
      ),
    );
    if (go != true || !mounted) return;
    await cloudTry(context, () async {
      final inv = await shares.invite(f, expires: DateTime.now().add(Duration(days: days)), max: people);
      final link = shares.inviteLink(f, inv);
      await Clipboard.setData(ClipboardData(text: link));
      if (mounted) showToast(context, 'Link copied');
      unawaited(SharePlus.instance.share(ShareParams(text: link)));
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final items = _items;
    return PopScope(
      canPop: _here.isEmpty,
      onPopInvokedWithResult: (did, _) {
        if (!did && _here.isNotEmpty) setState(() => _here = _items?.where((i) => i.id == _here).firstOrNull?.meta.folder ?? '');
      },
      child: Scaffold(
        backgroundColor: c.groupedBackground,
        appBar: PxTopBar(
          title: Text(_title),
          actions: [
            CupertinoButton(padding: EdgeInsets.zero, onPressed: _menu, child: const Icon(CupertinoIcons.ellipsis_circle)),
            CupertinoButton(padding: EdgeInsets.zero, onPressed: _add, child: const Icon(CupertinoIcons.add)),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.only(top: Space.m, bottom: 120), children: [
            if (f.owner.isNotEmpty && !f.mine)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.m),
                child: Text('From ${f.owner}', style: PxType.footnote.copyWith(color: c.secondaryLabel)),
              ),
            if (_progress != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.m),
                child: LinearProgressIndicator(value: _progress, color: c.accent, backgroundColor: c.fill),
              ),
            if (_error.isNotEmpty) Padding(padding: const EdgeInsets.all(Space.page), child: Text(_error, style: PxType.subhead.copyWith(color: c.destructive))),
            if (items == null && _error.isEmpty) const Padding(padding: EdgeInsets.only(top: 80), child: Center(child: CupertinoActivityIndicator())),
            if (items != null && _shown.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 80),
                child: PxEmptyState(icon: CupertinoIcons.folder, title: 'Nothing here yet', action: PxButton('Add files', expand: false, onPressed: _add)),
              ),
            if (items != null && _shown.isNotEmpty)
              PxSection(children: [
                for (final i in _shown)
                  GestureDetector(
                    onLongPress: () => _itemMenu(i),
                    child: PxRow(
                    leading: i.isFolder ? PxRowIcon(CupertinoIcons.folder_fill, const Color(0xFF0A84FF)) : cloudThumb(i.meta.preview, cloudIconFor(i.meta.mime)),
                    title: i.name,
                    subtitle: i.meta.by.isEmpty ? null : i.meta.by,
                    value: i.isFolder ? null : cloudSize(i.meta.size),
                    chevron: i.isFolder,
                    onTap: () => _open(i),
                  ),
                  ),
              ]),
          ]),
        ),
      ),
    );
  }
}

/// Who is in my shared folder, and its open invites.
class _PeoplePage extends StatefulWidget {
  final SharedFolder folder;
  const _PeoplePage({required this.folder});
  @override
  State<_PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<_PeoplePage> {
  Map<String, dynamic>? _j;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await cloudTry(context, () async {
      final j = await CloudShares.instance.people(widget.folder);
      if (mounted) setState(() => _j = j);
    });
  }

  String _date(int ms) => DateTime.fromMillisecondsSinceEpoch(ms).toString().substring(0, 10);

  @override
  Widget build(BuildContext context) {
    final j = _j;
    final members = (j?['members'] as List? ?? []).cast<Map>();
    final now = DateTime.now().millisecondsSinceEpoch;
    final invites = (j?['invites'] as List? ?? []).cast<Map>().where((i) => (i['expires'] as num) > now && (i['joined'] as num) < (i['max'] as num)).toList();
    return PxListPage(title: 'People', children: [
      if (j == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator())),
      if (j != null)
        PxSection(header: '${members.length} in this folder', children: [
          if (members.isEmpty) const PxRow(title: 'Nobody yet'),
          for (var n = 0; n < members.length; n++)
            PxRow(
              leading: PxRowIcon(members[n]['web'] == true ? CupertinoIcons.globe : CupertinoIcons.person_fill, const Color(0xFF30B0C7)),
              title: 'Person ${n + 1}',
              subtitle: '${members[n]['web'] == true ? 'Browser' : 'PeerX'} · joined ${_date((members[n]['at'] as num).toInt())}',
              onTap: () async {
                final ok = await showConfirm(context, title: 'Remove them?', message: 'They lose access to this folder.', confirm: 'Remove', destructive: true);
                if (!ok || !context.mounted) return;
                await cloudTry(context, () => CloudShares.instance.removeMember(widget.folder, members[n]['id'] as String));
                await _load();
              },
            ),
        ]),
      if (invites.isNotEmpty)
        PxSection(header: 'Open invites', children: [
          for (final i in invites)
            PxRow(
              title: '${i['joined']} of ${i['max']} joined',
              subtitle: 'Ends ${_date((i['expires'] as num).toInt())}',
              trailing: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () async {
                  await cloudTry(context, () => CloudShares.instance.cancelInvite(widget.folder, i['id'] as String));
                  await _load();
                },
                child: Text('End', style: PxType.body.copyWith(color: context.px.destructive)),
              ),
            ),
        ]),
    ]);
  }
}

/// A shared folder invite in a chat: Open joins it (no PeerX Cloud account needed).
class FolderInviteCard extends StatefulWidget {
  final FolderInvite invite;
  final bool mine;
  final String from;
  /// The chat message it came in (double tap removes it).
  final String? messageId;
  const FolderInviteCard({super.key, required this.invite, required this.mine, required this.from, this.messageId});
  @override
  State<FolderInviteCard> createState() => _FolderInviteCardState();
}

class _FolderInviteCardState extends State<FolderInviteCard> {
  bool _busy = false;

  /// Double tap: decline it (the card goes from this chat).
  Future<void> _remove() async {
    final id = widget.messageId;
    if (widget.mine || id == null) return;
    final ok = await showConfirm(context, title: 'Decline this invite?', confirm: 'Decline', destructive: true);
    if (ok) await database.messagesDao.deleteMessage(id);
  }

  Future<void> _open() async {
    final shares = CloudShares.instance;
    await shares.load();
    setState(() => _busy = true);
    // Opened before: straight in.
    SharedFolder? f;
    for (final x in shares.joined) {
      if (x.key.length == widget.invite.key.length && List.generate(32, (i) => x.key[i] == widget.invite.key[i]).every((b) => b)) f = x;
    }
    if (f == null && mounted) {
      await cloudTry(context, () async => f = await shares.join(widget.invite.invite, widget.invite.key));
    }
    if (mounted) setState(() => _busy = false);
    if (f != null && mounted) {
      if (!AppPrefs.instance.b('cloudBeta')) AppPrefs.instance.set('cloudBeta', true);
      pushPage(context, SharedFolderPage(folder: f!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final fg = widget.mine ? c.onSent : c.onReceived;
    return Align(
      alignment: widget.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onDoubleTap: widget.mine ? null : _remove,
        child: Container(
        width: 250,
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(Space.m),
        decoration: BoxDecoration(color: widget.mine ? c.sent : c.received, borderRadius: BorderRadius.circular(Radii.bubble)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Icon(CupertinoIcons.folder_fill, color: widget.mine ? fg : c.accent),
            const SizedBox(width: Space.s),
            Expanded(child: Text(widget.invite.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: PxType.headline.copyWith(color: fg))),
          ]),
          const SizedBox(height: 4),
          Text(widget.mine ? 'Shared folder' : 'Shared folder from ${People.instance.nameOf(widget.from)}', style: PxType.subhead.copyWith(color: fg.withValues(alpha: 0.8))),
          if (!widget.mine) ...[
            const SizedBox(height: Space.s),
            SizedBox(
              width: double.infinity,
              child: CupertinoButton.filled(
                key: const ValueKey('folder-card-open'),
                padding: const EdgeInsets.symmetric(vertical: 10),
                onPressed: _busy ? null : _open,
                child: _busy ? const CupertinoActivityIndicator(color: Colors.white) : const Text('Open'),
              ),
            ),
          ],
        ]),
      ),
      ),
    );
  }
}

/// Shared folders I joined, for the PeerX Cloud screens.
class SharedWithMe extends StatefulWidget {
  const SharedWithMe({super.key});
  @override
  State<SharedWithMe> createState() => _SharedWithMeState();
}

class _SharedWithMeState extends State<SharedWithMe> {
  @override
  void initState() {
    super.initState();
    CloudShares.instance.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: CloudShares.instance,
        builder: (context, _) {
          final l = CloudShares.instance.joined;
          if (l.isEmpty) return const SizedBox.shrink();
          return PxSection(header: 'Shared with me', children: [
            for (final f in l)
              PxRow(
                leading: PxRowIcon(CupertinoIcons.folder_fill, const Color(0xFFFF5C9A)),
                title: f.name,
                subtitle: f.owner.isEmpty ? null : f.owner,
                chevron: true,
                onTap: () => pushPage(context, SharedFolderPage(folder: f)),
              ),
          ]);
        },
      );
}

/// Opens PeerX Cloud for someone without an account who has shared folders.
Widget cloudHomeFor(BuildContext context) => const CloudPage();
