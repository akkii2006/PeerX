import '../web/web_login_pages.dart';
import '../mail/mail_home.dart';
import '../mail/mail_widgets.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../../core/attachments/attachment.dart' show guessMime;
import '../../core/cloud/cloud_api.dart';
import '../../core/cloud/cloud_invite.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/wallet/wallet_auth.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/drag_select.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import '../../core/cloud/cloud_shares.dart';
import 'shared_folder_page.dart';
import 'short_links_page.dart';

/// Runs a PeerX Cloud action and shows what went wrong, if anything.
Future<bool> cloudTry(BuildContext context, Future<void> Function() fn) async {
  try {
    await fn();
    return true;
  } on CloudError catch (e) {
    if (context.mounted) showToast(context, e.message, icon: CupertinoIcons.exclamationmark_circle);
  } catch (_) {
    if (context.mounted) showToast(context, "Can't reach PeerX Cloud. Check your connection", icon: CupertinoIcons.exclamationmark_circle);
  }
  return false;
}

String _ago(int ms) {
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inDays >= 1) return '${d.inDays}d';
  if (d.inHours >= 1) return '${d.inHours}h';
  if (d.inMinutes >= 1) return '${d.inMinutes}m';
  return 'now';
}

enum _Show { all, media, files }

/// The files in one folder ('' is the top).
class CloudBrowser extends StatefulWidget {
  final String folder;
  /// At the top of the list (the Files · Notes · Calendar · Passwords switch).
  final Widget? header;
  const CloudBrowser({super.key, required this.folder, this.header});
  @override
  State<CloudBrowser> createState() => _CloudBrowserState();
}

class _CloudBrowserState extends State<CloudBrowser> {
  final store = CloudStore.instance;
  _Show _show = _Show.all;
  final _picked = <String>{};
  // Hold a file and drag (list view): everything passed is picked.
  final _scroll = ScrollController();
  final _dsKeys = DragSelectKeys();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // After the first frame: loading tells listeners, which can't happen mid-build.
    if (widget.folder.isEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(store.refresh()));
  }

  String get _title => widget.folder.isEmpty ? 'PeerX Cloud' : (store.byId(widget.folder)?.name ?? 'Folder');

  Future<void> _add() async {
    await showActions(context, actions: [
      PxAction('Photos and videos', _pickMedia, icon: CupertinoIcons.photo_on_rectangle),
      PxAction('Files', _pickFiles, icon: CupertinoIcons.doc),
      PxAction('Camera', _camera, icon: CupertinoIcons.camera),
      PxAction('New folder', _newFolder, icon: CupertinoIcons.folder_badge_plus),
      PxAction('New shared folder', _newShared, icon: CupertinoIcons.person_2_square_stack),
      PxAction('Shorten a link', () => showShortenSheet(context), icon: CupertinoIcons.link),
    ]);
  }

  Future<void> _queue(String path, String name) async {
    String? replaces;
    // Same name here already: keep both, or replace it.
    final same = store.items.where((i) => !i.isFolder && i.meta.folder == widget.folder && i.name.toLowerCase() == name.toLowerCase()).firstOrNull;
    final pending = store.uploads.any((u) => u.folder == widget.folder && u.name.toLowerCase() == name.toLowerCase());
    if (same != null || pending) {
      String? choice;
      await showActions(context, title: '$name is already here', actions: [
        PxAction('Keep both', () => choice = 'both', icon: CupertinoIcons.doc_on_doc),
        if (same != null) PxAction('Replace', () => choice = 'replace', icon: CupertinoIcons.arrow_2_squarepath, destructive: true),
      ]);
      if (choice == null || !mounted) return;
      if (choice == 'both') name = keepBothName(store.namesIn(widget.folder), name);
      if (choice == 'replace') replaces = same?.id;
    }
    final err = await store.upload(path, name: name, mime: guessMime(name), folder: widget.folder, replaces: replaces);
    if (err != null && mounted) showToast(context, err, icon: CupertinoIcons.exclamationmark_circle);
  }

  Future<void> _pickMedia() async {
    try {
      final list = await ImagePicker().pickMultipleMedia(requestFullMetadata: false);
      for (final x in list) {
        // Photo_1.jpg, Video_1.mov... instead of the picker's long names.
        final video = guessMime(x.name).startsWith('video/');
        await _queue(x.path, store.nextName(widget.folder, video ? 'Video' : 'Photo', extOf(x.name, fallback: video ? 'mov' : 'jpg')));
      }
    } catch (_) {
      if (mounted) showToast(context, "Couldn't open your photos");
    }
  }

  Future<void> _pickFiles() async {
    try {
      final r = await FilePicker.pickFiles(type: FileType.any, allowMultiple: true);
      for (final f in r?.files ?? <PlatformFile>[]) {
        if (f.path != null) await _queue(f.path!, f.name);
      }
    } catch (_) {
      if (mounted) showToast(context, "Couldn't open that file");
    }
  }

  Future<void> _camera() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.camera);
      if (x != null) await _queue(x.path, store.nextName(widget.folder, 'Photo', extOf(x.name)));
    } catch (_) {
      if (mounted) showToast(context, "Couldn't open the camera");
    }
  }

  Future<void> _newFolder() async {
    final name = await showTextInput(context, title: 'New folder', placeholder: 'Name', confirm: 'Create');
    if (name == null || name.trim().isEmpty || !mounted) return;
    await cloudTry(context, () => store.newFolder(name, widget.folder));
  }

  Future<void> _newShared() async {
    final name = await showTextInput(context, title: 'New shared folder', placeholder: 'Name', confirm: 'Create');
    if (name == null || name.trim().isEmpty || !mounted) return;
    await cloudTry(context, () => CloudShares.instance.create(name, widget.folder));
  }

  /// Opens a folder: a shared one has its own page.
  void _openFolder(CloudItem f) {
    if (f.meta.isShared) {
      pushPage(context, SharedFolderPage(folder: CloudShares.instance.own(f), item: f));
    } else {
      pushPage(context, CloudBrowser(folder: f.id));
    }
  }

  void _toggle(CloudItem i) {
    Haptics.tick();
    setState(() => _picked.contains(i.id) ? _picked.remove(i.id) : _picked.add(i.id));
  }

  List<CloudItem> get _pickedItems => [for (final id in _picked) if (store.byId(id) != null) store.byId(id)!];

  Future<void> _deletePicked() async {
    final list = _pickedItems;
    final folders = list.where((i) => i.isFolder).length;
    final ok = await showConfirm(context,
        title: list.length == 1 ? 'Delete ${list.single.name}?' : 'Delete ${list.length} items?',
        message: folders > 0 ? 'Everything inside the folders goes too. This can\'t be undone.' : "This can't be undone.",
        confirm: 'Delete',
        destructive: true);
    if (!ok || !mounted) return;
    if (await cloudTry(context, () => store.delete(list))) setState(_picked.clear);
  }

  Future<void> _renamePicked() async {
    final list = _pickedItems;
    if (list.length != 1) return;
    final item = list.single;
    final name = await showTextInput(context, title: 'Rename', initial: item.name, confirm: 'Rename', maxLength: 120);
    if (name == null || name.trim().isEmpty || name.trim() == item.name || !mounted) return;
    if (await cloudTry(context, () => store.rename(item, name)) && mounted) setState(_picked.clear);
  }

  Future<void> _movePicked() async {
    final to = await pickCloudFolder(context, exclude: _picked);
    if (to == null || !mounted) return;
    if (await cloudTry(context, () => store.move(_pickedItems, to))) setState(_picked.clear);
  }

  Future<void> _savePicked() async {
    final list = _pickedItems.where((i) => !i.isFolder).toList();
    setState(_picked.clear);
    for (final i in list) {
      if (!mounted) return;
      await saveCloudItem(context, i, quiet: true);
    }
    if (mounted) showToast(context, list.length == 1 ? 'Saved' : 'Saved ${list.length} files');
  }

  bool get _icons => AppPrefs.instance.b('cloudIcons');

  /// One item in icon view. Hold and drag onto a folder to move it there;
  /// hold and let go to select it.
  Widget _iconCell(CloudItem i, bool picking) {
    final cell = _IconTile(item: i, picked: _picked.contains(i.id), count: i.isFolder ? store.inFolder(i.id).length : 0);
    void open() => picking ? _toggle(i) : (i.isFolder ? _openFolder(i) : pushPage(context, CloudFilePage(item: i)));
    Widget body = GestureDetector(behavior: HitTestBehavior.opaque, onTap: open, child: cell);
    body = LongPressDraggable<CloudItem>(
      data: i,
      hapticFeedbackOnStart: true,
      feedback: Material(color: Colors.transparent, child: SizedBox(width: 96, height: 112, child: Opacity(opacity: 0.85, child: _IconTile(item: i, picked: false, count: 0)))),
      childWhenDragging: Opacity(opacity: 0.35, child: cell),
      onDragEnd: (d) {
        if (!d.wasAccepted && mounted) _toggle(i);
      },
      child: body,
    );
    if (!i.isFolder) return body;
    return DragTarget<CloudItem>(
      onWillAcceptWithDetails: (d) => d.data.id != i.id,
      onAcceptWithDetails: (d) async {
        Haptics.tick();
        final moving = _picked.contains(d.data.id) ? _pickedItems.where((x) => x.id != i.id).toList() : [d.data];
        if (await cloudTry(context, () => store.move(moving, i.id)) && mounted) {
          setState(_picked.clear);
          showToast(context, 'Moved to ${i.name}', icon: CupertinoIcons.folder);
        }
      },
      builder: (context, cand, _) => AnimatedScale(
        scale: cand.isEmpty ? 1 : 1.08,
        duration: const Duration(milliseconds: 120),
        child: body,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: Listenable.merge([store, AppPrefs.instance]),
      builder: (context, _) {
        if (!store.loggedIn) return const SizedBox.shrink();
        var list = store.inFolder(widget.folder);
        if (_show == _Show.media) list = list.where((i) => i.isMedia).toList();
        if (_show == _Show.files) list = list.where((i) => !i.isMedia && !i.isFolder).toList();
        final folders = list.where((i) => i.isFolder).toList();
        final media = list.where((i) => i.isMedia).toList();
        final files = list.where((i) => !i.isFolder && !i.isMedia).toList();
        final order = [for (final i in [...folders, ...media, ...files]) i.id];
        _dsKeys.keepOnly(order);
        final picking = _picked.isNotEmpty;
        final ups = store.uploads.where((u) => !u.hidden && (u.folder == widget.folder || widget.folder.isEmpty)).toList();
        return Scaffold(
          backgroundColor: c.groupedBackground,
          appBar: PxTopBar(
            title: Text(picking ? '${_picked.length} selected' : _title),
            leading: picking
                ? CupertinoButton(padding: EdgeInsets.zero, onPressed: () => setState(_picked.clear), child: const Text('Done'))
                : null,
            actions: picking
                ? const []
                : [
                    CupertinoButton(
                      key: const ValueKey('cloud-view'),
                      padding: EdgeInsets.zero,
                      onPressed: () => AppPrefs.instance.set('cloudIcons', !_icons),
                      child: Icon(_icons ? CupertinoIcons.list_bullet : CupertinoIcons.square_grid_2x2),
                    ),
                    if (widget.folder.isEmpty)
                      CupertinoButton(padding: EdgeInsets.zero, onPressed: () => pushPage(context, const CloudAccountPage()), child: const Icon(CupertinoIcons.gear)),
                    if (widget.folder.isEmpty) MailIconButton(onTap: () => pushPage(context, const MailPage())),
                    CupertinoButton(key: const ValueKey('cloud-add'), padding: EdgeInsets.zero, onPressed: _add, child: const Icon(CupertinoIcons.add)),
                  ],
          ),
          body: RefreshIndicator(
            onRefresh: store.refresh,
            child: DragSelect(
             keys: _dsKeys,
             order: order,
             picked: _picked,
             scroll: _scroll,
             bottomInset: 90,
             enabled: !_icons,
             onChanged: (v) => setState(() => _picked
               ..clear()
               ..addAll(v)),
             child: ListView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              // The list starts below the top bar already: just a small gap.
              padding: const EdgeInsets.only(top: Space.m, bottom: 120),
              children: [
                if (widget.header != null) widget.header!,
                if (widget.folder.isEmpty) ...[
                  _StorageBar(used: store.used, quota: store.quota),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.m),
                  child: CupertinoSlidingSegmentedControl<_Show>(
                    groupValue: _show,
                    children: const {_Show.all: Text('All'), _Show.media: Text('Photos'), _Show.files: Text('Files')},
                    onValueChanged: (v) => setState(() => _show = v ?? _Show.all),
                  ),
                ),
                if (widget.folder.isEmpty && !picking) const SharedWithMe(),
                if (store.error.isNotEmpty)
                  Padding(padding: const EdgeInsets.all(Space.page), child: Text(store.error, style: PxType.subhead.copyWith(color: c.destructive))),
                if (list.isEmpty && !store.loading && ups.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 80),
                    child: PxEmptyState(icon: CupertinoIcons.cloud, title: 'Nothing here yet', action: PxButton('Add files', expand: false, onPressed: _add)),
                  ),
                if (_icons && list.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.section),
                    child: GridView.count(
                      key: const ValueKey('cloud-icons'),
                      crossAxisCount: 3,
                      mainAxisSpacing: Space.m,
                      crossAxisSpacing: Space.m,
                      childAspectRatio: 0.82,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [for (final i in [...folders, ...media, ...files]) _iconCell(i, picking)],
                    ),
                  ),
                if (!_icons && folders.isNotEmpty)
                  PxSection(children: [
                    for (final f in folders)
                      _Selectable(
                        key: _dsKeys.of(f.id),
                        picking: picking,
                        picked: _picked.contains(f.id),
                        child: PxRow(
                          leading: PxRowIcon(f.meta.isShared ? CupertinoIcons.person_2_square_stack_fill : CupertinoIcons.folder_fill, f.meta.isShared ? const Color(0xFFFF5C9A) : const Color(0xFF0A84FF)),
                          title: f.name,
                          value: f.meta.isShared ? null : '${store.inFolder(f.id).length}',
                          chevron: !picking,
                          onTap: () => picking ? _toggle(f) : _openFolder(f),
                        ),
                      ),
                  ]),
                if (!_icons && media.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.section),
                    child: GridView.count(
                      crossAxisCount: 4,
                      mainAxisSpacing: 3,
                      crossAxisSpacing: 3,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [for (final m in media) _Tile(key: _dsKeys.of(m.id), item: m, picked: _picked.contains(m.id), onTap: () => picking ? _toggle(m) : pushPage(context, CloudFilePage(item: m)))],
                    ),
                  ),
                if (!_icons && files.isNotEmpty)
                  PxSection(children: [
                    for (final f in files)
                      _Selectable(
                        key: _dsKeys.of(f.id),
                        picking: picking,
                        picked: _picked.contains(f.id),
                        child: PxRow(
                          leading: cloudThumb(f.meta.preview, _iconFor(f.meta.mime)),
                          title: f.name,
                          value: cloudSize(f.meta.size),
                          onTap: () => picking ? _toggle(f) : pushPage(context, CloudFilePage(item: f)),
                        ),
                      ),
                  ]),
              ],
            ),
            ),
          ),
          bottomNavigationBar: picking
              ? _PickBar(onMove: _movePicked, onSave: _savePicked, onDelete: _deletePicked, onRename: _picked.length == 1 ? _renamePicked : null)
              : (ups.isEmpty ? null : _UploadBar(uploads: ups)),
        );
      },
    );
  }
}

/// A small preview picture (photo, video frame, first page of a PDF), or the
/// file's icon when there is none.
Widget cloudThumb(Uint8List? preview, IconData icon) => preview == null
    ? PxRowIcon(icon, const Color(0xFF8E8E93))
    : ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Image.memory(preview, width: 30, height: 30, fit: BoxFit.cover, cacheWidth: 90, gaplessPlayback: true),
      );

IconData cloudIconFor(String mime) => _iconFor(mime);

IconData _iconFor(String mime) {
  if (mime.startsWith('audio/')) return CupertinoIcons.music_note;
  if (mime == 'application/pdf') return CupertinoIcons.doc_richtext;
  if (mime.startsWith('text/')) return CupertinoIcons.doc_text;
  if (mime.contains('zip')) return CupertinoIcons.archivebox;
  return CupertinoIcons.doc;
}

class _StorageBar extends StatelessWidget {
  final int used, quota;
  const _StorageBar({required this.used, required this.quota});
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final f = quota == 0 ? 0.0 : (used / quota).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.l),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: LinearProgressIndicator(value: f, minHeight: 10, backgroundColor: c.fill, color: f > 0.9 ? c.destructive : c.accent),
        ),
        const SizedBox(height: 6),
        Text('${cloudSize(used)} of ${cloudSize(quota)}', key: const ValueKey('cloud-usage'), style: PxType.footnote.copyWith(color: c.secondaryLabel)),
      ]),
    );
  }
}

/// A list row that can be picked: while picking, a circle on the left (never
/// over the size on the right).
class _Selectable extends StatelessWidget {
  final bool picked, picking;
  final Widget child;
  const _Selectable({super.key, required this.picked, required this.child, this.picking = false});
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Container(
      child: !picking
          ? child
          : Row(children: [
              Padding(
                padding: const EdgeInsets.only(left: Space.l),
                child: Icon(picked ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle, key: ValueKey('pick-$picked'), color: picked ? c.accent : c.tertiaryLabel, size: 22),
              ),
              Expanded(child: child),
            ]),
    );
  }
}

/// An item in icon view: a folder, a preview or a file icon, its name below.
class _IconTile extends StatelessWidget {
  final CloudItem item;
  final bool picked;
  final int count;
  const _IconTile({required this.item, required this.picked, required this.count});
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final p = item.meta.preview;
    Widget art;
    if (item.isFolder) {
      art = Icon(item.meta.isShared ? CupertinoIcons.person_2_square_stack_fill : CupertinoIcons.folder_fill, size: 56, color: item.meta.isShared ? const Color(0xFFFF5C9A) : const Color(0xFF0A84FF));
    } else if (p != null) {
      art = ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(p, fit: BoxFit.cover, width: double.infinity, height: double.infinity, gaplessPlayback: true, cacheWidth: 240));
    } else {
      art = Icon(item.isVideo ? CupertinoIcons.film : (item.isImage ? CupertinoIcons.photo : _iconFor(item.meta.mime)), size: 44, color: c.secondaryLabel);
    }
    return Column(children: [
      Expanded(
        child: Stack(fit: StackFit.expand, children: [
          Container(
            decoration: BoxDecoration(color: item.isFolder || p != null ? Colors.transparent : c.fill, borderRadius: BorderRadius.circular(10)),
            alignment: Alignment.center,
            child: art,
          ),
          if (item.isVideo) const Positioned(left: 6, bottom: 6, child: Icon(CupertinoIcons.play_fill, size: 16, color: Colors.white)),
          if (picked)
            Positioned(right: 4, top: 4, child: Icon(CupertinoIcons.checkmark_circle_fill, color: c.accent, size: 22)),
        ]),
      ),
      const SizedBox(height: 4),
      Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: PxType.caption.copyWith(color: c.label)),
      Text(item.isFolder ? '$count' : cloudSize(item.meta.size), maxLines: 1, style: PxType.caption2.copyWith(color: c.secondaryLabel)),
    ]);
  }
}

class _Tile extends StatelessWidget {
  final CloudItem item;
  final bool picked;
  final VoidCallback onTap;
  const _Tile({super.key, required this.item, required this.picked, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final p = item.meta.preview;
    return GestureDetector(
      onTap: onTap,
      child: Stack(fit: StackFit.expand, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: p != null
              ? Image.memory(p, fit: BoxFit.cover, gaplessPlayback: true)
              : Container(color: c.fill, child: Icon(item.isVideo ? CupertinoIcons.film : CupertinoIcons.photo, color: c.secondaryLabel)),
        ),
        if (item.isVideo) const Positioned(left: 4, bottom: 4, child: Icon(CupertinoIcons.play_fill, size: 16, color: Colors.white)),
        if (picked)
          Container(
            decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(6)),
            child: Icon(CupertinoIcons.checkmark_circle_fill, color: c.accent),
          ),
      ]),
    );
  }
}

class _PickBar extends StatelessWidget {
  final VoidCallback onMove, onSave, onDelete;
  /// Only when one thing is picked.
  final VoidCallback? onRename;
  const _PickBar({required this.onMove, required this.onSave, required this.onDelete, this.onRename});
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    Widget b(String label, IconData icon, VoidCallback f, {bool red = false}) => Expanded(
          child: CupertinoButton(
            onPressed: f,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: red ? c.destructive : c.accent),
              Text(label, style: PxType.caption.copyWith(color: red ? c.destructive : c.accent)),
            ]),
          ),
        );
    return Container(
      color: c.cell,
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
      child: Row(children: [
        if (onRename != null) b('Rename', CupertinoIcons.pencil, onRename!),
        b('Move', CupertinoIcons.folder, onMove),
        b('Save', CupertinoIcons.square_arrow_down, onSave),
        b('Delete', CupertinoIcons.trash, onDelete, red: true),
      ]),
    );
  }
}

class _UploadBar extends StatelessWidget {
  final List<CloudUpload> uploads;
  const _UploadBar({required this.uploads});
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final store = CloudStore.instance;
    final running = uploads.where((u) => u.state == UploadState.running).firstOrNull;
    final failed = uploads.where((u) => u.state == UploadState.failed).toList();
    final paused = uploads.isNotEmpty && uploads.every((u) => u.state == UploadState.paused);
    final total = uploads.fold<double>(0, (a, u) => a + u.progress) / uploads.length;
    final text = failed.isNotEmpty
        ? (failed.first.error.isEmpty ? 'Upload stopped' : failed.first.error)
        : paused
            ? 'Paused · ${uploads.length} left'
            : 'Uploading ${uploads.length == 1 ? uploads.single.name : '${uploads.length} files'} · ${(total * 100).round()}%';
    return Container(
      color: c.cell,
      padding: EdgeInsets.fromLTRB(Space.page, Space.s, Space.s, Space.s + MediaQuery.of(context).padding.bottom),
      child: Row(children: [
        Icon(failed.isNotEmpty ? CupertinoIcons.exclamationmark_circle : CupertinoIcons.arrow_up_circle, color: failed.isNotEmpty ? c.destructive : c.accent),
        const SizedBox(width: Space.s),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(text, key: const ValueKey('cloud-upload-text'), maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.label)),
            const SizedBox(height: 4),
            LinearProgressIndicator(value: total, minHeight: 3, backgroundColor: c.fill, color: c.accent),
          ]),
        ),
        if (failed.isNotEmpty)
          CupertinoButton(onPressed: () => failed.forEach(store.resume), child: const Text('Retry'))
        else if (paused)
          CupertinoButton(onPressed: () => uploads.forEach(store.resume), child: const Icon(CupertinoIcons.play_fill))
        else if (running != null)
          CupertinoButton(onPressed: () => uploads.forEach(store.pause), child: const Icon(CupertinoIcons.pause_fill)),
        CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => showActions(context, title: 'Uploads', actions: [
            for (final u in uploads) PxAction('Cancel ${u.name}', () => store.cancel(u), destructive: true),
          ]),
          child: const Icon(CupertinoIcons.xmark_circle),
        ),
      ]),
    );
  }
}

/// Picks a folder to move into. Returns '' for the top, null if cancelled.
Future<String?> pickCloudFolder(BuildContext context, {Set<String> exclude = const {}}) {
  final store = CloudStore.instance;
  final folders = store.items.where((i) => i.isFolder && i.done && !exclude.contains(i.id)).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  final completer = Completer<String?>();
  showActions(context, title: 'Move to', actions: [
    PxAction('PeerX Cloud (top)', () => completer.complete(''), icon: CupertinoIcons.cloud),
    for (final f in folders) PxAction(f.name, () => completer.complete(f.id), icon: CupertinoIcons.folder),
  ]).then((_) {
    if (!completer.isCompleted) completer.complete(null);
  });
  return completer.future;
}

/// Saves a file to Photos (photos and videos) or offers it to other apps.
Future<void> saveCloudItem(BuildContext context, CloudItem item, {bool quiet = false}) async {
  await cloudTry(context, () async {
    final f = await CloudStore.instance.open(item);
    if (item.isMedia) {
      try {
        item.isVideo ? await Gal.putVideo(f.path) : await Gal.putImage(f.path);
        if (!quiet && context.mounted) showToast(context, 'Saved to Photos', icon: CupertinoIcons.checkmark_circle);
        return;
      } catch (_) {}
    }
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path)]));
  });
}

// ── One file ────────────────────────────────────────────────────────────────

class CloudFilePage extends StatefulWidget {
  final CloudItem item;
  const CloudFilePage({super.key, required this.item});
  @override
  State<CloudFilePage> createState() => _CloudFilePageState();
}

class _CloudFilePageState extends State<CloudFilePage> {
  File? _file;
  String _error = '';
  VideoPlayerController? _video;

  CloudItem get item => CloudStore.instance.byId(widget.item.id) ?? widget.item;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final f = await CloudStore.instance.open(item);
      if (!mounted) return;
      if (item.isVideo) {
        final v = VideoPlayerController.file(f);
        await v.initialize();
        _video = v;
      }
      setState(() => _file = f);
      // A PDF or other file opens straight away (photos and videos show here).
      if (!item.isImage && !item.isVideo) unawaited(OpenFilex.open(f.path));
    } on CloudError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't open that");
    }
  }

  Future<void> _rename() async {
    final name = await showTextInput(context, title: 'Rename', initial: item.name, confirm: 'Rename', maxLength: 120);
    if (name == null || name.trim().isEmpty || !mounted) return;
    await cloudTry(context, () => CloudStore.instance.rename(item, name));
    if (mounted) setState(() {});
  }

  Future<void> _move() async {
    final to = await pickCloudFolder(context);
    if (to == null || !mounted) return;
    await cloudTry(context, () => CloudStore.instance.move([item], to));
  }

  Future<void> _delete() async {
    final ok = await showConfirm(context, title: 'Delete ${item.name}?', message: "This can't be undone.", confirm: 'Delete', destructive: true);
    if (!ok || !mounted) return;
    if (await cloudTry(context, () => CloudStore.instance.delete([item])) && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final store = CloudStore.instance;
    Widget body;
    if (_error.isNotEmpty) {
      body = PxEmptyState(icon: CupertinoIcons.exclamationmark_circle, title: _error, action: PxButton('Try again', expand: false, onPressed: () {
        setState(() => _error = '');
        _load();
      }));
    } else if (_file == null) {
      final p = store.downloading[item.id];
      body = Center(
        child: SizedBox(
          width: 200,
          child: p == null
              ? const CupertinoActivityIndicator()
              : ValueListenableBuilder<double>(valueListenable: p, builder: (_, v, __) => LinearProgressIndicator(value: v, backgroundColor: c.fill, color: c.accent)),
        ),
      );
    } else if (item.isImage) {
      body = InteractiveViewer(maxScale: 5, child: Center(child: Image.file(_file!)));
    } else if (_video != null) {
      body = Center(
        child: AspectRatio(
          aspectRatio: _video!.value.aspectRatio,
          child: GestureDetector(
            onTap: () => setState(() => _video!.value.isPlaying ? _video!.pause() : _video!.play()),
            child: Stack(alignment: Alignment.center, children: [
              VideoPlayer(_video!),
              if (!_video!.value.isPlaying) const Icon(CupertinoIcons.play_circle_fill, size: 64, color: Colors.white),
            ]),
          ),
        ),
      );
    } else {
      body = PxEmptyState(
        icon: _iconFor(item.meta.mime),
        title: item.name,
        message: cloudSize(item.meta.size),
        action: PxButton('Open', expand: false, onPressed: () => OpenFilex.open(_file!.path)),
      );
    }
    return Scaffold(
      backgroundColor: item.isMedia ? Colors.black : c.groupedBackground,
      appBar: PxTopBar(title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: SafeArea(child: body),
      bottomNavigationBar: Container(
        color: c.cell,
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          CupertinoButton(onPressed: _file == null ? null : () => SharePlus.instance.share(ShareParams(files: [XFile(_file!.path)])), child: const Icon(CupertinoIcons.share)),
          CupertinoButton(onPressed: () => saveCloudItem(context, item), child: const Icon(CupertinoIcons.square_arrow_down)),
          CupertinoButton(key: const ValueKey('cloud-link'), onPressed: () => showShareLinkSheet(context, item), child: const Icon(CupertinoIcons.link)),
          CupertinoButton(key: const ValueKey('cloud-rename'), onPressed: _rename, child: const Icon(CupertinoIcons.pencil)),
          CupertinoButton(
            onPressed: () => showActions(context, actions: [
              PxAction('Move', _move, icon: CupertinoIcons.folder),
              PxAction('Delete', _delete, icon: CupertinoIcons.trash, destructive: true),
            ]),
            child: const Icon(CupertinoIcons.ellipsis_circle),
          ),
        ]),
      ),
    );
  }
}

// ── Shared links ────────────────────────────────────────────────────────────

Future<void> showShareLinkSheet(BuildContext context, CloudItem item) async {
  if (CloudStore.instance.linksOff) {
    showToast(context, 'Shared links are turned off for this account');
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.px.groupedBackground,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet))),
    builder: (_) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom), child: _LinkSheet(item: item)),
  );
}

class _LinkSheet extends StatefulWidget {
  final CloudItem item;
  const _LinkSheet({required this.item});
  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  static const _times = {'1 day': Duration(days: 1), '7 days': Duration(days: 7), '30 days': Duration(days: 30), 'Never': null};
  static const _limits = {'No limit': 0, '1': 1, '10': 10};
  String _time = '7 days';
  String _limit = 'No limit';
  final _password = TextEditingController();
  bool _busy = false;
  String? _url;

  Future<void> _make() async {
    setState(() => _busy = true);
    await cloudTry(context, () async {
      final url = await CloudStore.instance.share(widget.item, expiresIn: _times[_time], maxDownloads: _limits[_limit]!, password: _password.text);
      if (mounted) setState(() => _url = url);
    });
    if (mounted) setState(() => _busy = false);
  }

  Widget _chips(Iterable<String> options, String value, ValueChanged<String> on) {
    final c = context.px;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final o in options)
        ChoiceChip(
          label: Text(o),
          selected: o == value,
          onSelected: (_) => setState(() => on(o)),
          selectedColor: c.accent.withValues(alpha: 0.2),
          labelStyle: PxType.subhead.copyWith(color: o == value ? c.accent : c.label),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Share link', style: PxType.title3.copyWith(color: c.label)),
          const SizedBox(height: 4),
          Text(widget.item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
          const SizedBox(height: Space.l),
          if (_url == null) ...[
            Text('Expires', style: PxType.headline.copyWith(color: c.label)),
            const SizedBox(height: Space.s),
            _chips(_times.keys, _time, (v) => _time = v),
            const SizedBox(height: Space.l),
            Text('Downloads', style: PxType.headline.copyWith(color: c.label)),
            const SizedBox(height: Space.s),
            _chips(_limits.keys, _limit, (v) => _limit = v),
            const SizedBox(height: Space.l),
            Text('Password', style: PxType.headline.copyWith(color: c.label)),
            const SizedBox(height: Space.s),
            CupertinoTextField(controller: _password, placeholder: 'None', obscureText: true, padding: const EdgeInsets.all(14)),
            const SizedBox(height: Space.xl),
            PxButton('Create link', key: const ValueKey('cloud-make-link'), busy: _busy, onPressed: _busy ? null : _make),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(Space.m),
              decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.row)),
              child: SelectableText(_url!, style: PxType.footnote.copyWith(color: c.label)),
            ),
            const SizedBox(height: Space.m),
            Center(child: Container(color: Colors.white, padding: const EdgeInsets.all(6), child: QrImageView(data: _url!, size: 150))),
            const SizedBox(height: Space.m),
            if (_password.text.isNotEmpty) Text('They also need the password.', style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            const SizedBox(height: Space.m),
            Row(children: [
              Expanded(
                child: PxButton('Copy', icon: CupertinoIcons.doc_on_doc, style: PxButtonStyle.tinted, onPressed: () {
                  Clipboard.setData(ClipboardData(text: _url!));
                  showToast(context, 'Link copied');
                }),
              ),
              const SizedBox(width: Space.m),
              Expanded(child: PxButton('Share', icon: CupertinoIcons.share, onPressed: () => SharePlus.instance.share(ShareParams(text: _url!)))),
            ]),
          ],
        ]),
      ),
    );
  }
}

class CloudLinksPage extends StatefulWidget {
  const CloudLinksPage({super.key});
  @override
  State<CloudLinksPage> createState() => _CloudLinksPageState();
}

class _CloudLinksPageState extends State<CloudLinksPage> {
  List<CloudLink>? _links;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await cloudTry(context, () async {
      final l = await CloudStore.instance.links();
      if (mounted) setState(() => _links = l);
    });
  }

  String _status(CloudLink l) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final parts = <String>[];
    if (l.expires > 0) {
      parts.add(l.expires < now ? 'Expired' : 'Expires in ${Duration(milliseconds: l.expires - now).inDays}d');
    } else {
      parts.add('Never expires');
    }
    parts.add(l.max > 0 ? '${l.downloads} of ${l.max} downloads' : '${l.downloads} downloads');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final store = CloudStore.instance;
    final links = _links;
    return PxListPage(title: 'Shared links', children: [
      if (links == null) const Padding(padding: EdgeInsets.all(40), child: CupertinoActivityIndicator()),
      if (links != null && links.isEmpty) const PxEmptyState(icon: CupertinoIcons.link, title: 'No shared links'),
      if (links != null && links.isNotEmpty)
        PxSection(children: [
          for (final l in links)
            PxRow(
              leading: PxRowIcon(CupertinoIcons.link, const Color(0xFF30D158)),
              title: store.byId(l.file)?.name ?? 'File',
              subtitle: _status(l),
              onTap: () => showActions(context, actions: [
                if (l.url != null)
                  PxAction('Copy link', () {
                    Clipboard.setData(ClipboardData(text: l.url!));
                    showToast(context, 'Link copied');
                  }, icon: CupertinoIcons.doc_on_doc),
                PxAction('Turn off link', () async {
                  if (await cloudTry(context, () => store.unshare(l.id))) _load();
                }, icon: CupertinoIcons.nosign, destructive: true),
              ]),
            ),
        ]),
    ]);
  }
}

// ── Account ─────────────────────────────────────────────────────────────────

class CloudAccountPage extends StatelessWidget {
  const CloudAccountPage({super.key});

  Future<void> _showKey(BuildContext context) async {
    if (!await WalletAuth.confirm('Show your Cloud key')) return;
    final text = await CloudStore.instance.keys!.toText();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.px.groupedBackground,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SelectableText(text, textAlign: TextAlign.center, style: PxType.callout.copyWith(color: ctx.px.label, fontFamily: 'monospace', height: 1.5)),
            const SizedBox(height: Space.l),
            Container(color: Colors.white, padding: const EdgeInsets.all(8), child: QrImageView(data: text, size: 170)),
            const SizedBox(height: Space.l),
            PxButton('Copy', icon: CupertinoIcons.doc_on_doc, style: PxButtonStyle.tinted, onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              showToast(ctx, 'Key copied');
            }),
          ]),
        ),
      ),
    );
  }

  Future<void> _logout(BuildContext context) async {
    final ok = await showConfirm(context,
        title: 'Log out of PeerX Cloud?', message: 'Your files stay. You need your Cloud ID and private key to log back in.', confirm: 'Log out', destructive: true);
    if (!ok || !context.mounted) return;
    await CloudStore.instance.logout();
    if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showConfirm(context,
        title: 'Delete your Cloud account?', message: "Every file in it is deleted from the server. This can't be undone.", confirm: 'Delete everything', destructive: true);
    if (!ok || !context.mounted) return;
    if (await cloudTry(context, CloudStore.instance.deleteAccount) && context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final store = CloudStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => PxListPage(title: 'Cloud account', children: [
        PxSection(footer: 'Save your private key to log in on another phone.', children: [
          PxRow(
            title: 'Cloud ID',
            value: store.id,
            onTap: () {
              Clipboard.setData(ClipboardData(text: store.id));
              showToast(context, 'Cloud ID copied');
            },
          ),
          PxRow(title: 'Private key', value: 'Show', chevron: true, onTap: () => _showKey(context)),
          PxRow(title: 'Storage', value: '${cloudSize(store.used)} of ${cloudSize(store.quota)}'),
        ]),
        PxSection(children: [
          PxRow(key: const ValueKey('cloud-computers'), leading: PxRowIcon(CupertinoIcons.desktopcomputer, const Color(0xFF5E5CE6)), title: 'Sign in on a computer', chevron: true, onTap: () => pushPage(context, const WebSessionsPage())),
          PxRow(leading: PxRowIcon(CupertinoIcons.link, const Color(0xFF30D158)), title: 'Shared links', chevron: true, onTap: () => pushPage(context, const CloudLinksPage())),
          PxRow(key: const ValueKey('cloud-shorts'), leading: PxRowIcon(CupertinoIcons.scissors, const Color(0xFFFF5C9A)), title: 'Short links', chevron: true, onTap: () => pushPage(context, const ShortLinksPage())),
        ]),
        PxSection(children: [
          PxRow(title: 'Log out on this phone', destructive: true, onTap: () => _logout(context)),
          PxRow(title: 'Delete account', destructive: true, onTap: () => _delete(context)),
        ]),
      ]),
    );
  }
}

/// How long ago, short: 3d, 5h, now.
String cloudAgo(int ms) => _ago(ms);
