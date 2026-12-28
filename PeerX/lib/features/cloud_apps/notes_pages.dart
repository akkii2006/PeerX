import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/lock/app_lock.dart';
import '../../core/cloud/cloud_apps.dart';
import '../../core/cloud/cloud_records.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/cloud/note_format.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/share/incoming_share.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/drag_select.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../share/share_page.dart';

const _colourNames = ['None', 'Yellow', 'Green', 'Blue', 'Purple', 'Pink', 'Orange'];
const _deletedFolder = '\u0000deleted';

// ── Helpers shared by the list and the note ─────────────────────────────────

/// Moves notes to Recently Deleted.
Future<void> deleteNotes(Iterable<String> ids) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  for (final id in ids) {
    final j = CloudApps.notes.items[id];
    if (j == null) continue;
    await CloudApps.notes.put({...j, 'del': now, 'pin': false});
  }
}

/// Gone for good: the note and its photos and files.
Future<void> eraseNotes(Iterable<String> ids) async {
  final names = <String>{};
  for (final id in ids.toList()) {
    final j = CloudApps.notes.items[id];
    if (j == null) continue;
    names.addAll(Note(j).files.map((f) => f['f'] as String? ?? ''));
    await CloudApps.notes.remove(id);
  }
  final gone = CloudStore.instance.hiddenItems.where((i) => names.contains(i.name)).toList();
  if (gone.isNotEmpty) unawaited(CloudStore.instance.delete(gone));
}

Future<void> _setOn(Iterable<String> ids, String k, Object? v) async {
  for (final id in ids) {
    final j = CloudApps.notes.items[id];
    if (j == null) continue;
    await CloudApps.notes.put({...j, k: v}..removeWhere((key, val) => key == k && val == null));
  }
}

String _when(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  if (d.year == now.year && d.month == now.month && d.day == now.day) {
    return '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }
  final y = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1));
  if (d.year == y.year && d.month == y.month && d.day == y.day) return 'Yesterday';
  return '${d.day}/${d.month}/${d.year % 100}';
}

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// Pinned, then Today, Previous 7 days, Previous 30 days, then by month.
String _group(Note n) {
  if (n.pinned) return 'Pinned';
  final d = DateTime.fromMillisecondsSinceEpoch(n.changed);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  if (!d.isBefore(today)) return 'Today';
  if (d.isAfter(today.subtract(const Duration(days: 7)))) return 'Previous 7 days';
  if (d.isAfter(today.subtract(const Duration(days: 30)))) return 'Previous 30 days';
  return d.year == now.year ? _months[d.month - 1] : '${_months[d.month - 1]} ${d.year}';
}

/// Text with the search words shown in the accent colour.
Widget _hl(String text, String q, TextStyle style, Color hi, {int maxLines = 1}) {
  if (q.isEmpty) return Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis, style: style);
  final lower = text.toLowerCase();
  final spans = <TextSpan>[];
  var i = 0;
  while (true) {
    final at = lower.indexOf(q, i);
    if (at < 0) break;
    if (at > i) spans.add(TextSpan(text: text.substring(i, at)));
    spans.add(TextSpan(text: text.substring(at, at + q.length), style: TextStyle(color: hi, fontWeight: FontWeight.w700)));
    i = at + q.length;
  }
  spans.add(TextSpan(text: text.substring(i)));
  return Text.rich(TextSpan(style: style, children: spans), maxLines: maxLines, overflow: TextOverflow.ellipsis);
}

/// Locked notes open with Face ID (or the phone's code).
Future<bool> _unlock(Note n) async => !n.locked || await confirmUnlessLocked('Open "${n.title}"');

// ── The list ────────────────────────────────────────────────────────────────

/// Cloud › Notes.
class NotesHome extends StatefulWidget {
  final Widget header;
  const NotesHome({super.key, required this.header});
  @override
  State<NotesHome> createState() => _NotesHomeState();
}

class _NotesHomeState extends State<NotesHome> {
  String _query = '';
  String _folder = '';
  final _picked = <String>{};
  final _scroll = ScrollController();
  final _keys = DragSelectKeys();

  bool get _picking => _picked.isNotEmpty;
  bool get _inBin => _folder == _deletedFolder;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _new() async {
    final id = CloudRecords.newId();
    await pushPage(context, NotePage(id: id, folder: _inBin ? '' : _folder), fullscreen: false);
  }

  Future<void> _open(Note n) async {
    if (_picking) {
      setState(() => _picked.contains(n.id) ? _picked.remove(n.id) : _picked.add(n.id));
      return;
    }
    if (n.deleted) {
      await showActions(context, actions: [
        PxAction('Recover', () => _setOn([n.id], 'del', null)),
        PxAction('Delete now', () => _eraseAsk([n.id]), destructive: true),
      ]);
      return;
    }
    if (!await _unlock(n) || !mounted) return;
    await pushPage(context, NotePage(id: n.id));
  }

  Future<void> _eraseAsk(List<String> ids) async {
    final ok = await showConfirm(context, title: ids.length == 1 ? 'Delete this note now?' : 'Delete ${ids.length} notes now?', message: "This can't be undone.", confirm: 'Delete', destructive: true);
    if (ok) await eraseNotes(ids);
  }

  Future<void> _moveTo(List<String> ids, List<String> folders) async {
    String? to;
    await showActions(context, actions: [
      PxAction('No folder', () => to = ''),
      for (final f in folders) PxAction(f, () => to = f),
      PxAction('New folder', () async {
        final v = await showTextInput(context, title: 'New folder', placeholder: 'Name', maxLength: 40);
        if (v != null && v.trim().isNotEmpty) to = v.trim();
      }),
    ]);
    if (to == null) return;
    await _setOn(ids, 'fold', to);
    if (mounted) setState(_picked.clear);
  }

  Widget _bar(PxColors c, List<String> folders) {
    final ids = _picked.toList();
    final allPinned = ids.every((id) => Note(CloudApps.notes.items[id] ?? const {'id': ''}).pinned);
    Widget act(IconData i, String t, VoidCallback f, {Color? col}) => Expanded(
          child: CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: 8),
            onPressed: f,
            child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(i, color: col ?? c.accent), const SizedBox(height: 2), Text(t, style: PxType.caption.copyWith(color: col ?? c.accent))]),
          ),
        );
    return Container(
      decoration: BoxDecoration(color: c.cell, border: Border(top: BorderSide(color: c.separator.withValues(alpha: 0.5), width: 0.5))),
      child: SafeArea(
        top: false,
        child: Row(children: _inBin
            ? [
                act(CupertinoIcons.arrow_uturn_left, 'Recover', () async {
                  await _setOn(ids, 'del', null);
                  setState(_picked.clear);
                }),
                act(CupertinoIcons.trash, 'Delete', () async {
                  await _eraseAsk(ids);
                  if (mounted) setState(_picked.clear);
                }, col: c.destructive),
              ]
            : [
                act(allPinned ? CupertinoIcons.pin_slash : CupertinoIcons.pin, allPinned ? 'Unpin' : 'Pin', () async {
                  await _setOn(ids, 'pin', !allPinned);
                  setState(_picked.clear);
                }),
                act(CupertinoIcons.folder, 'Move', () => _moveTo(ids, folders)),
                act(CupertinoIcons.trash, 'Delete', () async {
                  await deleteNotes(ids);
                  setState(_picked.clear);
                }, col: c.destructive),
              ]),
      ),
    );
  }

  Widget _swipeBg(Color col, IconData icon, String label, bool left) => Container(
        color: col,
        alignment: left ? Alignment.centerRight : Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: Space.xl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: Colors.white, size: 22),
          const SizedBox(height: 3),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
      );

  Widget _row(PxColors c, Note n, String q, {required bool first, required bool last}) {
    final tile = _NoteTile(key: _keys.of(n.id), note: n, query: q, picked: _picked.contains(n.id), picking: _picking, first: first, last: last, onTap: () => _open(n));
    if (_picking) return tile;
    return Dismissible(
      key: ValueKey('note-row-${n.id}'),
      background: _inBin ? _swipeBg(const Color(0xFF34C759), CupertinoIcons.arrow_uturn_left, 'Recover', false) : _swipeBg(const Color(0xFFFF9F0A), n.pinned ? CupertinoIcons.pin_slash_fill : CupertinoIcons.pin_fill, n.pinned ? 'Unpin' : 'Pin', false),
      secondaryBackground: _swipeBg(const Color(0xFFFF3B30), CupertinoIcons.trash_fill, 'Delete', true),
      confirmDismiss: (dir) async {
        Haptics.tick();
        if (dir == DismissDirection.startToEnd) {
          if (_inBin) {
            await _setOn([n.id], 'del', null);
            return true;
          }
          await _setOn([n.id], 'pin', !n.pinned);
          return false;
        }
        if (_inBin) {
          await _eraseAsk([n.id]);
          return false;
        }
        await deleteNotes([n.id]);
        return true;
      },
      child: tile,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: Listenable.merge([CloudApps.notes, AppPrefs.instance]),
      builder: (context, _) {
        final all = [for (final j in CloudApps.notes.items.values) Note(j)];
        final live = all.where((n) => !n.deleted).toList();
        final binCount = all.length - live.length;
        final counts = <String, int>{};
        for (final n in live) {
          if (n.folder.isNotEmpty) counts[n.folder] = (counts[n.folder] ?? 0) + 1;
        }
        final folders = counts.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        if (_inBin && binCount == 0) _folder = '';
        if (_folder.isNotEmpty && !_inBin && !counts.containsKey(_folder)) _folder = '';
        final q = _query.trim().toLowerCase();
        final list = (_inBin ? all.where((n) => n.deleted) : live.where((n) => _folder.isEmpty || n.folder == _folder))
            .where((n) => q.isEmpty || (n.locked ? n.title.toLowerCase().contains(q) : n.searchText.toLowerCase().contains(q)))
            .toList()
          ..sort((a, b) => _inBin ? b.deletedAt.compareTo(a.deletedAt) : (a.pinned != b.pinned ? (a.pinned ? -1 : 1) : b.changed.compareTo(a.changed)));
        _picked.removeWhere((id) => !list.any((n) => n.id == id));
        _keys.keepOnly(list.map((n) => n.id));
        final grid = AppPrefs.instance.b('notesGrid') && !_inBin;

        // Groups, in order.
        final groups = <String, List<Note>>{};
        for (final n in list) {
          groups.putIfAbsent(_inBin ? 'Recently Deleted' : _group(n), () => []).add(n);
        }
        final order = [for (final g in groups.values) for (final n in g) n.id];

        final body = <Widget>[
          widget.header,
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.s),
            child: CupertinoSearchTextField(key: const ValueKey('notes-search'), onChanged: (v) => setState(() => _query = v)),
          ),
          if (folders.isNotEmpty || binCount > 0)
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Space.page), children: [
                _chip(c, 'All', live.length, _folder.isEmpty, () => setState(() {
                  _folder = '';
                  _picked.clear();
                })),
                for (final f in folders) _chip(c, f, counts[f]!, _folder == f, () => setState(() {
                  _folder = f;
                  _picked.clear();
                })),
                if (binCount > 0) _chip(c, 'Recently Deleted', binCount, _inBin, () => setState(() {
                  _folder = _deletedFolder;
                  _picked.clear();
                }), key: const ValueKey('notes-bin')),
              ]),
            ),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 80),
              child: Column(children: [
                Icon(CupertinoIcons.doc_text, size: 48, color: c.tertiaryLabel),
                const SizedBox(height: Space.s),
                Text(q.isNotEmpty ? 'Nothing found' : (_inBin ? 'Nothing here' : 'No notes'), style: PxType.body.copyWith(color: c.secondaryLabel)),
              ]),
            ),
          if (_inBin && list.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page + 4, 4, Space.page, 0),
              child: Text('Notes stay here 30 days', style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            ),
          for (final g in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page + 4, Space.l, Space.page, 6),
              child: Text(g.key, style: PxType.headline.copyWith(color: c.label)),
            ),
            if (grid)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.page),
                child: LayoutBuilder(builder: (context, box) {
                  final cols = box.maxWidth > 700 ? 4 : (box.maxWidth > 480 ? 3 : 2);
                  final w = (box.maxWidth - (cols - 1) * 10) / cols;
                  return Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final n in g.value)
                      SizedBox(width: w, child: _NoteCard(key: _keys.of(n.id), note: n, query: q, picked: _picked.contains(n.id), picking: _picking, onTap: () => _open(n))),
                  ]);
                }),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.page),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Column(children: [
                    for (var i = 0; i < g.value.length; i++) _row(c, g.value[i], q, first: i == 0, last: i == g.value.length - 1),
                  ]),
                ),
              ),
          ],
        ];

        return Scaffold(
          backgroundColor: c.groupedBackground,
          appBar: PxTopBar(
            title: Text(_picking ? '${_picked.length} selected' : (_inBin ? 'Recently Deleted' : 'Notes')),
            back: false,
            leading: _picking ? CupertinoButton(padding: const EdgeInsets.only(left: Space.m), onPressed: () => setState(_picked.clear), child: const Text('Cancel')) : null,
            actions: _picking
                ? [
                    CupertinoButton(
                      padding: const EdgeInsets.only(right: Space.m),
                      onPressed: () => setState(() => _picked.length == order.length ? _picked.clear() : _picked.addAll(order)),
                      child: Text(_picked.length == order.length ? 'None' : 'All'),
                    ),
                  ]
                : [
                    if (!_inBin)
                      CupertinoButton(
                        key: const ValueKey('notes-view'),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        onPressed: () => AppPrefs.instance.set('notesGrid', !AppPrefs.instance.b('notesGrid')),
                        child: Icon(grid ? CupertinoIcons.list_bullet : CupertinoIcons.square_grid_2x2),
                      ),
                    CupertinoButton(key: const ValueKey('notes-new'), padding: const EdgeInsets.only(right: Space.m, left: 6), onPressed: _new, child: const Icon(CupertinoIcons.square_pencil)),
                  ],
          ),
          bottomNavigationBar: _picking ? _bar(c, folders) : null,
          body: RefreshIndicator(
            onRefresh: CloudApps.notes.sync,
            child: DragSelect(
              keys: _keys,
              order: order,
              picked: _picked,
              scroll: _scroll,
              bottomInset: 90,
              onChanged: (s) => setState(() => _picked
                ..clear()
                ..addAll(s)),
              child: ListView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(top: Space.m, bottom: 120),
                children: body,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _chip(PxColors c, String t, int n, bool on, VoidCallback tap, {Key? key}) => Padding(
        key: key,
        padding: const EdgeInsets.only(right: 6, top: 4, bottom: 4),
        child: GestureDetector(
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? c.accent : c.cell, borderRadius: BorderRadius.circular(16)),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: t, style: const TextStyle(fontWeight: FontWeight.w600)),
                TextSpan(text: '  $n', style: TextStyle(color: (on ? c.onAccent : c.secondaryLabel).withValues(alpha: 0.8))),
              ]),
              style: PxType.subhead.copyWith(color: on ? c.onAccent : c.label),
            ),
          ),
        ),
      );
}

class _Tick extends StatelessWidget {
  final bool on;
  const _Tick(this.on);
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Icon(on ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle, color: on ? c.accent : c.tertiaryLabel, size: 22),
    );
  }
}

class _NoteTile extends StatelessWidget {
  final Note note;
  final String query;
  final bool picked, picking, first, last;
  final VoidCallback onTap;
  const _NoteTile({super.key, required this.note, required this.query, required this.picked, required this.picking, required this.first, required this.last, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final n = note;
    final col = n.color == 0 ? null : Color(noteColors[n.color.clamp(0, noteColors.length - 1)]);
    final sub = n.locked ? 'Locked' : n.preview;
    return Material(
      color: picked ? Color.alphaBlend(c.accent.withValues(alpha: 0.12), c.cell) : c.cell,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(border: col == null ? null : Border(left: BorderSide(color: col, width: 4))),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.m, 11, Space.m, 11),
              child: Row(children: [
                if (picking) _Tick(picked),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      if (n.locked) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(CupertinoIcons.lock_fill, size: 13, color: c.secondaryLabel)),
                      Expanded(child: _hl(n.title, query, PxType.body.copyWith(color: c.label, fontWeight: FontWeight.w600), c.accent)),
                    ]),
                    const SizedBox(height: 2),
                    Row(children: [
                      Text(n.deleted ? _when(n.deletedAt) : _when(n.changed), style: PxType.subhead.copyWith(color: c.label.withValues(alpha: 0.75))),
                      const SizedBox(width: 8),
                      Expanded(child: _hl(sub.isEmpty ? 'No more text' : sub, n.locked ? '' : query, PxType.subhead.copyWith(color: c.secondaryLabel), c.accent)),
                    ]),
                  ]),
                ),
                if (n.files.isNotEmpty && !n.locked) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(CupertinoIcons.paperclip, size: 15, color: c.secondaryLabel)),
              ]),
            ),
            if (!last) Padding(padding: const EdgeInsets.only(left: Space.m), child: Divider(height: 0.5, thickness: 0.5, color: c.separator)),
          ]),
        ),
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  final Note note;
  final String query;
  final bool picked, picking;
  final VoidCallback onTap;
  const _NoteCard({super.key, required this.note, required this.query, required this.picked, required this.picking, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final n = note;
    final col = n.color == 0 ? null : Color(noteColors[n.color.clamp(0, noteColors.length - 1)]);
    return GestureDetector(
      onTap: onTap,
      child: Column(children: [
        AspectRatio(
          aspectRatio: 0.85,
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: col == null ? c.cell : Color.alphaBlend(col.withValues(alpha: 0.18), c.cell),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: picked ? c.accent : c.separator.withValues(alpha: 0.4), width: picked ? 2.5 : 0.5),
            ),
            child: n.locked
                ? Center(child: Icon(CupertinoIcons.lock_fill, color: c.tertiaryLabel, size: 30))
                : Stack(children: [
                    Positioned.fill(
                      child: _hl(n.preview, query, PxType.footnote.copyWith(color: c.secondaryLabel, height: 1.3), c.accent, maxLines: 9),
                    ),
                    if (picking) Positioned(right: -10, bottom: 0, child: _Tick(picked)),
                  ]),
          ),
        ),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (n.pinned) Padding(padding: const EdgeInsets.only(right: 3), child: Icon(CupertinoIcons.pin_fill, size: 11, color: c.warning)),
          Flexible(child: _hl(n.title, query, PxType.footnote.copyWith(color: c.label, fontWeight: FontWeight.w600), c.accent)),
        ]),
        Text(_when(n.changed), style: PxType.caption.copyWith(color: c.secondaryLabel)),
      ]),
    );
  }
}

// ── A note ──────────────────────────────────────────────────────────────────

/// Photos picked on this phone, by stored name, until they're in the Cloud list.
final _localPhotos = <String, String>{};
final _photoFiles = <String, Future<File?>>{};

Future<File?> _photoFile(String name) {
  final local = _localPhotos[name];
  if (local != null && File(local).existsSync()) return Future.value(File(local));
  return _photoFiles.putIfAbsent(name, () async {
    final it = CloudStore.instance.hiddenItems.where((i) => i.name == name).firstOrNull;
    if (it == null) {
      unawaited(Future<void>.delayed(const Duration(seconds: 5), () => _photoFiles.remove(name)));
      return null;
    }
    try {
      return await CloudStore.instance.open(it);
    } catch (_) {
      unawaited(Future<void>.delayed(const Duration(seconds: 5), () => _photoFiles.remove(name)));
      return null;
    }
  });
}

class _PhotoEmbed extends EmbedBuilder {
  const _PhotoEmbed();
  @override
  String get key => 'image';
  @override
  bool get expanded => false;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final src = embedContext.node.value.data;
    final name = src is String && src.startsWith('pxnote:') ? src.substring(7) : '';
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: FutureBuilder<File?>(
          future: _photoFile(name),
          builder: (context, snap) {
            final f = snap.data;
            if (f == null) {
              return Container(
                height: 160,
                color: c.fill,
                alignment: Alignment.center,
                child: snap.connectionState == ConnectionState.done ? Icon(CupertinoIcons.photo, color: c.tertiaryLabel) : const CupertinoActivityIndicator(),
              );
            }
            return GestureDetector(
              onTap: () => OpenFilex.open(f.path),
              child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 420), child: Image.file(f, fit: BoxFit.contain, cacheWidth: 1200)),
            );
          },
        ),
      ),
    );
  }
}

/// One note: a title, then the note, written in the phone's own editor.
class NotePage extends StatefulWidget {
  final String id;
  final String folder;
  const NotePage({super.key, required this.id, this.folder = ''});
  @override
  State<NotePage> createState() => _NotePageState();
}

class _NotePageState extends State<NotePage> {
  late Map<String, dynamic> _j;
  late final QuillController _q;
  final _title = TextEditingController();
  final _titleFocus = FocusNode();
  final _bodyFocus = FocusNode();
  final _scroll = ScrollController();
  bool _format = false;
  bool _dirty = false;
  bool _gone = false;
  Timer? _save;
  StreamSubscription<DocChange>? _changes;

  @override
  void initState() {
    super.initState();
    final had = CloudApps.notes.items[widget.id];
    _j = had == null ? {'id': widget.id, 'ti': '', 'html': '', 'text': '', 'fold': widget.folder, 'files': <Object>[]} : Map<String, dynamic>.from(had);
    List<NoteLine> body;
    if (_j['ti'] is String) {
      _title.text = _j['ti'] as String;
      body = noteLinesFromHtml(_j['html'] as String? ?? '');
    } else {
      // From before titles had their own field: the first line becomes it.
      final s = noteSplitLegacy(_j['html'] as String? ?? '');
      _title.text = s.title;
      body = s.body;
    }
    _q = QuillController(document: Document.fromDelta(noteLinesToDelta(body)), selection: const TextSelection.collapsed(offset: 0));
    _changes = _q.document.changes.listen((_) => _changed());
    _title.addListener(() {
      if (_title.text != (_j['ti'] ?? '')) _changed();
    });
    _q.addListener(_onSelection);
    _bodyFocus.addListener(() => setState(() {}));
    _titleFocus.addListener(() => setState(() {}));
    if (had == null) WidgetsBinding.instance.addPostFrameCallback((_) => _titleFocus.requestFocus());
  }

  void _onSelection() {
    if (mounted && _format) setState(() {});
  }

  @override
  void dispose() {
    _save?.cancel();
    unawaited(_flush());
    unawaited(_changes?.cancel());
    _q.removeListener(_onSelection);
    _q.dispose();
    _title.dispose();
    _titleFocus.dispose();
    _bodyFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    _dirty = true;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 700), () => unawaited(_flush()));
  }

  /// Writes the note (title, body as HTML and plain text) and tidies photos
  /// that were taken out of it.
  Future<void> _flush() async {
    if (!_dirty || _gone) return;
    _dirty = false;
    final lines = noteLinesFromDelta(_q.document.toDelta());
    _j['ti'] = _title.text.trim().isEmpty ? '' : _title.text;
    _j['html'] = noteLinesToHtml(lines);
    _j['text'] = noteLinesToText(lines);
    final inNote = {for (final l in lines) for (final s in l.segs) if (s.photo != null) s.photo!};
    final files = Note(_j).files;
    final dropped = files.where((f) => f['img'] == true && !inNote.contains(f['f'])).toList();
    if (dropped.isNotEmpty) {
      _j['files'] = files.where((f) => !dropped.contains(f)).toList();
      final names = dropped.map((f) => f['f']).toSet();
      final it = CloudStore.instance.hiddenItems.where((i) => names.contains(i.name)).toList();
      if (it.isNotEmpty) unawaited(CloudStore.instance.delete(it));
    }
    if (Note(_j).isEmpty) {
      if (CloudApps.notes.items.containsKey(widget.id)) await CloudApps.notes.remove(widget.id);
      return;
    }
    await CloudApps.notes.put(_j);
  }

  Future<void> _set(String k, Object? v) async {
    setState(() => v == null ? _j.remove(k) : _j[k] = v);
    _dirty = true;
    await _flush();
  }

  void _done() {
    Haptics.tick();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _format = false);
    unawaited(_flush());
  }

  // ── Formatting ──

  Map<String, Attribute> get _attrs => _q.getSelectionStyle().attributes;
  bool _has(Attribute a) => _attrs[a.key]?.value == a.value;

  void _toggle(Attribute a) {
    Haptics.tick();
    _q.formatSelection(_has(a) ? Attribute.clone(a, null) : a);
    setState(() {});
  }

  void _checklist() {
    Haptics.tick();
    final l = _attrs[Attribute.list.key]?.value;
    _q.formatSelection(l == 'checked' || l == 'unchecked' ? Attribute.clone(Attribute.list, null) : Attribute.unchecked);
    if (!_bodyFocus.hasFocus) _bodyFocus.requestFocus();
    setState(() {});
  }

  Future<void> _link() async {
    final v = await showTextInput(context, title: 'Link', placeholder: 'https://', maxLength: 500);
    if (v == null || v.trim().length < 4) return;
    final url = RegExp(r'^[a-z]+:', caseSensitive: false).hasMatch(v.trim()) ? v.trim() : 'https://${v.trim()}';
    final sel = _q.selection;
    if (sel.isCollapsed) {
      _q.replaceText(sel.start, 0, url, TextSelection.collapsed(offset: sel.start + url.length));
      _q.formatText(sel.start, url.length, LinkAttribute(url));
    } else {
      _q.formatSelection(LinkAttribute(url));
    }
  }

  /// Ticked checklist items move below the unticked ones.
  void _tickedDown() {
    final lines = noteLinesFromDelta(_q.document.toDelta());
    final out = <NoteLine>[];
    var i = 0;
    var moved = false;
    while (i < lines.length) {
      final l = lines[i].block['list'];
      if (l != 'checked' && l != 'unchecked') {
        out.add(lines[i++]);
        continue;
      }
      final run = <NoteLine>[];
      while (i < lines.length && (lines[i].block['list'] == 'checked' || lines[i].block['list'] == 'unchecked')) {
        run.add(lines[i++]);
      }
      final sorted = [...run.where((x) => x.block['list'] == 'unchecked'), ...run.where((x) => x.block['list'] == 'checked')];
      for (var k = 0; k < run.length; k++) {
        if (!identical(run[k], sorted[k])) moved = true;
      }
      out.addAll(sorted);
    }
    if (!moved) return;
    _q.document = Document.fromDelta(noteLinesToDelta(out));
    unawaited(_changes?.cancel());
    _changes = _q.document.changes.listen((_) => _changed());
    _changed();
    setState(() {});
  }

  // ── Photos and files ──

  Future<void> _photo(ImageSource from) async {
    final x = await ImagePicker().pickImage(source: from);
    if (x == null || !mounted) return;
    var path = x.path;
    try {
      final dir = await getTemporaryDirectory();
      final out = await FlutterImageCompress.compressAndGetFile(x.path, '${dir.path}/note-${DateTime.now().microsecondsSinceEpoch}.jpg', minWidth: 2048, minHeight: 2048, quality: 85);
      if (out != null) path = out.path;
    } catch (_) {}
    final stored = 'nf-${CloudRecords.newId()}-photo.jpg';
    _localPhotos[stored] = path;
    // In the note at once; it goes up to the Cloud behind.
    final at = _q.selection.isValid ? _q.selection.baseOffset : _q.document.length - 1;
    final index = at.clamp(0, _q.document.length - 1);
    _q.replaceText(index, 0, BlockEmbed.image('pxnote:$stored'), TextSelection.collapsed(offset: index + 1));
    _j['files'] = [...Note(_j).files, {'n': 'Photo', 'f': stored, 'img': true}];
    _changed();
    final err = await CloudStore.instance.upload(path, name: stored, mime: 'image/jpeg', hidden: true);
    if (err != null && mounted) showToast(context, err);
  }

  Future<void> _file() async {
    final r = await FilePicker.pickFiles(type: FileType.any);
    final path = r?.files.firstOrNull?.path, name = r?.files.firstOrNull?.name;
    if (path == null || name == null || !mounted) return;
    final stored = 'nf-${CloudRecords.newId()}-$name';
    final err = await CloudStore.instance.upload(path, name: stored, mime: _mime(name), hidden: true);
    if (!mounted) return;
    if (err != null) {
      showToast(context, err);
      return;
    }
    await _set('files', [...Note(_j).files, {'n': name, 'f': stored}]);
  }

  Future<void> _add() async {
    await showActions(context, actions: [
      PxAction('Take photo', () => _photo(ImageSource.camera)),
      PxAction('Choose photo', () => _photo(ImageSource.gallery)),
      PxAction('Attach file', _file),
    ]);
  }

  static String _mime(String n) {
    final e = n.split('.').last.toLowerCase();
    return const {'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'heic': 'image/heic', 'pdf': 'application/pdf', 'mp4': 'video/mp4', 'mov': 'video/quicktime'}[e] ?? 'application/octet-stream';
  }

  Future<void> _openFile(Map<String, dynamic> f) async {
    final it = CloudStore.instance.hiddenItems.where((i) => i.name == f['f']).firstOrNull;
    if (it == null) {
      showToast(context, 'Still uploading');
      return;
    }
    try {
      final file = await CloudStore.instance.open(it);
      await OpenFilex.open(file.path);
    } catch (_) {
      if (mounted) showToast(context, "Couldn't open that");
    }
  }

  String get _plain {
    final t = _title.text.trim();
    final b = noteLinesToText(noteLinesFromDelta(_q.document.toDelta()));
    return [if (t.isNotEmpty) t, if (b.isNotEmpty) b].join('\n\n');
  }

  Future<void> _more() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final n = Note(_j);
    await showActions(context, actions: [
      PxAction(n.pinned ? 'Unpin' : 'Pin', () => _set('pin', !n.pinned)),
      PxAction(n.locked ? 'Remove lock' : 'Lock', () async {
        if (!await confirmUnlessLocked(n.locked ? 'Remove the lock' : 'Lock this note')) return;
        await _set('lock', n.locked ? null : true);
      }),
      PxAction('Colour', () => showActions(context, actions: [
            for (var i = 0; i < noteColors.length; i++) PxAction(_colourNames[i], () => _set('col', i)),
          ])),
      PxAction(n.folder.isEmpty ? 'Move to folder' : 'Folder: ${n.folder}', () async {
        final v = await showTextInput(context, title: 'Folder', initial: n.folder, placeholder: 'Name', maxLength: 40);
        if (v != null) await _set('fold', v.trim());
      }),
      PxAction('Move ticked items down', _tickedDown),
      PxAction('Send in a chat', () {
        final t = _plain;
        if (t.isEmpty) return;
        Navigator.of(context).push(ShareSheetRoute(IncomingShare('note-${DateTime.now().microsecondsSinceEpoch}', t, const [])));
      }),
      PxAction('Share', () {
        final t = _plain;
        if (t.isNotEmpty) SharePlus.instance.share(ShareParams(text: t));
      }),
      PxAction('Copy text', () {
        Clipboard.setData(ClipboardData(text: _plain));
        showToast(context, 'Copied');
      }),
      PxAction('Delete', () async {
        _save?.cancel();
        await _flush();
        _gone = true;
        if (CloudApps.notes.items.containsKey(widget.id)) await deleteNotes([widget.id]);
        if (mounted) Navigator.pop(context);
      }, destructive: true),
    ]);
  }

  // ── Building ──

  Widget _btn(PxColors c, Widget child, VoidCallback onTap, {bool on = false, Key? key}) => CupertinoButton(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        minimumSize: const Size(38, 40),
        onPressed: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(color: on ? c.accent.withValues(alpha: 0.15) : null, borderRadius: BorderRadius.circular(7)),
          child: IconTheme(data: IconThemeData(color: on ? c.accent : c.label, size: 21), child: DefaultTextStyle(style: TextStyle(color: on ? c.accent : c.label, fontSize: 16), child: child)),
        ),
      );

  Widget _formatBar(PxColors c) {
    final h = _attrs[Attribute.header.key]?.value;
    final list = _attrs[Attribute.list.key]?.value;
    Widget style(String label, int? level, TextStyle s) => _btn(c, Text(label, style: s), () {
          Haptics.tick();
          _q.formatSelection(level == null ? Attribute.clone(Attribute.header, null) : HeaderAttribute(level: level));
          setState(() {});
        }, on: h == level);
    return SizedBox(
      height: 46,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 4), children: [
        style('Title', 1, const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
        style('Heading', 2, const TextStyle(fontWeight: FontWeight.w600)),
        style('Subheading', 3, const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        style('Body', null, const TextStyle()),
        Container(width: 0.5, margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 4), color: c.separator),
        _btn(c, const Text('B', style: TextStyle(fontWeight: FontWeight.w800)), () => _toggle(Attribute.bold), on: _has(Attribute.bold)),
        _btn(c, const Text('I', style: TextStyle(fontStyle: FontStyle.italic, fontWeight: FontWeight.w600)), () => _toggle(Attribute.italic), on: _has(Attribute.italic)),
        _btn(c, const Text('U', style: TextStyle(decoration: TextDecoration.underline, fontWeight: FontWeight.w600)), () => _toggle(Attribute.underline), on: _has(Attribute.underline)),
        _btn(c, const Text('S', style: TextStyle(decoration: TextDecoration.lineThrough, fontWeight: FontWeight.w600)), () => _toggle(Attribute.strikeThrough), on: _has(Attribute.strikeThrough)),
        Container(width: 0.5, margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 4), color: c.separator),
        _btn(c, const Icon(CupertinoIcons.list_bullet), () => _toggle(Attribute.ul), on: list == 'bullet'),
        _btn(c, const Icon(CupertinoIcons.list_number), () => _toggle(Attribute.ol), on: list == 'ordered'),
        _btn(c, const Icon(CupertinoIcons.text_quote), () => _toggle(Attribute.blockQuote), on: _attrs[Attribute.blockQuote.key] != null),
        _btn(c, const Icon(CupertinoIcons.link), _link, on: _attrs[Attribute.link.key] != null),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final n = Note(_j);
    final typing = _bodyFocus.hasFocus || _titleFocus.hasFocus;
    final list = _attrs[Attribute.list.key]?.value;
    final otherFiles = n.files.where((f) => f['img'] != true).toList();
    final base = Theme.of(context).textTheme.bodyLarge ?? const TextStyle(fontSize: 17);
    final bodyStyle = base.copyWith(fontSize: 17, height: 1.4, color: c.label);
    return Localizations.override(
      context: context,
      delegates: const [FlutterQuillLocalizations.delegate],
      child: Scaffold(
        backgroundColor: c.background,
        appBar: PxTopBar(actions: [
          if (n.locked) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(CupertinoIcons.lock_fill, size: 17, color: c.secondaryLabel)),
          if (n.pinned) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(CupertinoIcons.pin_fill, size: 17, color: c.warning)),
          if (typing)
            CupertinoButton(key: const ValueKey('note-done'), padding: const EdgeInsets.only(right: Space.m, left: 6), onPressed: _done, child: Text('Done', style: TextStyle(color: c.accent, fontWeight: FontWeight.w600)))
          else
            CupertinoButton(key: const ValueKey('note-more'), padding: const EdgeInsets.only(right: Space.m), onPressed: _more, child: const Icon(CupertinoIcons.ellipsis_circle)),
        ]),
        body: SafeArea(
          bottom: false,
          child: Column(children: [
            Expanded(
              // Swiping down puts the keyboard away.
              child: NotificationListener<ScrollUpdateNotification>(
                onNotification: (s) {
                  final d = s.dragDetails?.delta.dy ?? 0;
                  if (d > 8 && typing) FocusManager.instance.primaryFocus?.unfocus();
                  return false;
                },
                child: NotificationListener<OverscrollNotification>(
                  onNotification: (s) {
                    final d = s.dragDetails?.delta.dy ?? 0;
                    if (d > 8 && typing) FocusManager.instance.primaryFocus?.unfocus();
                    return false;
                  },
                  child: SingleChildScrollView(
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(Space.page + 4, Space.s, Space.page + 4, 0),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      TextField(
                        key: const ValueKey('note-title'),
                        controller: _title,
                        focusNode: _titleFocus,
                        maxLines: null,
                        textInputAction: TextInputAction.next,
                        textCapitalization: TextCapitalization.sentences,
                        onSubmitted: (_) => _bodyFocus.requestFocus(),
                        style: PxType.title2.copyWith(color: c.label, fontWeight: FontWeight.w700),
                        decoration: InputDecoration(
                          isCollapsed: true,
                          border: InputBorder.none,
                          hintText: 'Title',
                          hintStyle: PxType.title2.copyWith(color: c.tertiaryLabel, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(height: 10),
                      QuillEditor(
                        key: const ValueKey('note-body'),
                        controller: _q,
                        focusNode: _bodyFocus,
                        scrollController: _scroll,
                        config: QuillEditorConfig(
                          scrollable: false,
                          placeholder: 'Note',
                          embedBuilders: const [_PhotoEmbed()],
                          textCapitalization: TextCapitalization.sentences,
                          keyboardAppearance: Theme.of(context).brightness,
                          customStyles: DefaultStyles(
                            paragraph: DefaultTextBlockStyle(bodyStyle, HorizontalSpacing.zero, const VerticalSpacing(2, 2), VerticalSpacing.zero, null),
                            placeHolder: DefaultTextBlockStyle(bodyStyle.copyWith(color: c.tertiaryLabel), HorizontalSpacing.zero, const VerticalSpacing(2, 2), VerticalSpacing.zero, null),
                            link: TextStyle(color: c.accent, decoration: TextDecoration.underline),
                          ),
                        ),
                      ),
                      // Tapping below the note writes at its end.
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          _q.updateSelection(TextSelection.collapsed(offset: _q.document.length - 1), ChangeSource.local);
                          _bodyFocus.requestFocus();
                        },
                        child: const SizedBox(height: 260),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
            if (otherFiles.isNotEmpty)
              SizedBox(
                height: 46,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 4), children: [
                  for (final f in otherFiles)
                    GestureDetector(
                      onTap: () => _openFile(f),
                      onLongPress: () async {
                        final ok = await showConfirm(context, title: 'Remove ${f['n']}?', confirm: 'Remove', destructive: true);
                        if (!ok) return;
                        await _set('files', [...n.files]..removeWhere((x) => x['f'] == f['f']));
                        final it = CloudStore.instance.hiddenItems.where((i) => i.name == f['f']).toList();
                        if (it.isNotEmpty) unawaited(CloudStore.instance.delete(it));
                      },
                      child: Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(10)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(CupertinoIcons.doc, size: 15, color: c.secondaryLabel),
                          const SizedBox(width: 5),
                          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 170), child: Text('${f['n']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: c.label))),
                        ]),
                      ),
                    ),
                ]),
              ),
            Container(
              decoration: BoxDecoration(color: c.background, border: Border(top: BorderSide(color: c.separator.withValues(alpha: 0.5), width: 0.5))),
              child: SafeArea(
                top: false,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (_format) _formatBar(c),
                  SizedBox(
                    height: 46,
                    child: Row(children: [
                      _btn(c, const Text('Aa', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)), () {
                        Haptics.tick();
                        if (!_bodyFocus.hasFocus) _bodyFocus.requestFocus();
                        setState(() => _format = !_format);
                      }, on: _format, key: const ValueKey('note-format')),
                      _btn(c, const Icon(CupertinoIcons.checkmark_circle), _checklist, on: list == 'checked' || list == 'unchecked', key: const ValueKey('note-check')),
                      _btn(c, const Icon(CupertinoIcons.camera), _add, key: const ValueKey('note-add')),
                      const Spacer(),
                      if (typing)
                        _btn(c, const Icon(CupertinoIcons.keyboard_chevron_compact_down), _done)
                      else
                        _btn(c, const Icon(CupertinoIcons.square_pencil), () {
                          _q.updateSelection(TextSelection.collapsed(offset: _q.document.length - 1), ChangeSource.local);
                          _bodyFocus.requestFocus();
                        }),
                    ]),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
