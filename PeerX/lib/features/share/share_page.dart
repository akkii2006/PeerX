import '../../core/watch/watch.dart';
import 'dart:async';
import '../../core/identity/identity_service.dart';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/attachments/attachment.dart';
import '../../core/messages/reply.dart';
import '../../core/attachments/prepare_attachment.dart';
import '../../core/people/people.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/share/incoming_share.dart';
import '../../core/share/send_shared.dart';
import '../../data/db/database.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/overlays.dart';
import '../chat/chat_page.dart';
import '../contacts/contact_picker.dart';

const _maxShared = 100;

/// Slides up over everything, like the share sheet does.
class ShareSheetRoute extends PageRouteBuilder<void> {
  ShareSheetRoute(IncomingShare share)
      : super(
          fullscreenDialog: true,
          transitionDuration: Motion.normal,
          reverseTransitionDuration: Motion.fast,
          pageBuilder: (_, __, ___) => SharePage(share: share),
          transitionsBuilder: (_, anim, __, child) => SlideTransition(
            position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: anim, curve: Motion.ease)),
            child: child,
          ),
        );
}

class _Target {
  final String id;
  final String name;
  final bool isGroup;
  final bool needsActivating; // a saved contact: chat opens once sent to
  const _Target(this.id, this.name, this.isGroup, this.needsActivating);
}

/// "Send to": what another app shared, and who to send it to.
class SharePage extends StatefulWidget {
  final IncomingShare share;
  const SharePage({super.key, required this.share});

  @override
  State<SharePage> createState() => _SharePageState();
}

class _SharePageState extends State<SharePage> {
  final _picked = <String>{};
  bool _hd = false; // photos as they are, no compression
  bool _once = false; // photos and videos as view once (off every time)

  bool get _hasMedia => _files.any((f) {
        final k = kindForMime(f.mime.isEmpty ? guessMime(f.name) : f.mime);
        return k == 'image' || k == 'video';
      });
  List<_Target> _targets = const [];
  String _q = '';
  bool _sending = false;
  String _label = '';
  double _progress = 0;

  late final List<SharedItem> _files = widget.share.files.take(_maxShared).toList();

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.share.files.length > _maxShared) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showToast(context, 'Only the first $_maxShared files are shared');
      });
    }
  }

  Future<void> _load() async {
    final active = await database.groupsDao.watchChatList().first;
    final contacts = await watchPickableContacts().first;
    final byId = {for (final c in contacts) c.deviceId: c};
    final out = <_Target>[];
    final seen = <String>{};
    for (final e in active) {
      if (e.isGroup) {
        final g = await database.groupsDao.getGroup(e.id);
        if (g == null) continue;
        out.add(_Target(g.id, g.name, true, false));
        seen.add(g.id);
      } else {
        final c = byId[e.id];
        if (c == null) continue;
        out.add(_Target(c.deviceId, People.instance.nameOf(c.deviceId), false, false));
        seen.add(c.deviceId);
      }
    }
    for (final c in contacts) {
      if (seen.contains(c.deviceId)) continue;
      out.add(_Target(c.deviceId, People.instance.nameOf(c.deviceId), false, c.status != 'active'));
    }
    if (mounted) setState(() => _targets = out);
  }

  bool get _hasText => widget.share.text.trim().isNotEmpty;

  void _toggle(_Target t) {
    if (_sending) return;
    Haptics.tick();
    setState(() {
      if (!_picked.add(t.id)) _picked.remove(t.id);
    });
  }

  Future<bool> _confirmLarge(String message) => showConfirm(context, title: 'Large file', message: message, confirm: 'Send anyway');

  Future<void> _send() async {
    if (_picked.isEmpty || _sending) return;
    // A YouTube link on its own: watch it together, or just send the link.
    var watch = false;
    if (_hasText && widget.share.files.isEmpty && youTubeId(widget.share.text) != null) {
      bool? pick;
      await showActions(context, actions: [
        PxAction('Watch together', () => pick = true),
        PxAction('Send link', () => pick = false),
      ]);
      if (pick == null || !mounted) return;
      watch = pick!;
    }
    Haptics.send();
    final chosen = [for (final t in _targets) if (_picked.contains(t.id)) t];
    setState(() {
      _sending = true;
      _label = 'Preparing';
      _progress = 0;
    });

    for (final f in _files) {
      if (f.tooBig) {
        setState(() => _sending = false);
        showToast(context, '${f.name} is ${formatSize(f.size)}. The limit is ${formatSize(hardMaxBytes)}.');
        return;
      }
    }

    // A batch is made ready, sent to every chat, then let go before the next
    // one (Settings > Photos and files). Holding every file at once ran out
    // of memory with many HD photos.
    final images = _files.where((f) => kindForMime(f.mime.isEmpty ? guessMime(f.name) : f.mime) == 'image').length;
    final album = !_once && images > 1 ? 'a${DateTime.now().microsecondsSinceEpoch}' : null;
    final me = IdentityService().deviceId;
    final n = _files.length;
    final steps = chosen.length * (n + (_hasText ? 1 : 0));
    var done = 0;
    final failed = <String>{};
    final batch = _hd ? AppPrefs.instance.sendBatchHd : AppPrefs.instance.sendBatch;
    for (final t in chosen) {
      if (t.needsActivating) await database.contactsDao.setStatus(t.id, 'active');
    }
    void step() {
      done++;
      if (mounted && steps > 0) setState(() => _progress = done / steps);
    }

    for (var i = 0; i < n; i += batch) {
      final end = (i + batch < n) ? i + batch : n;
      List<PreparedAttachment> group;
      try {
        if (mounted) setState(() => _label = n > 1 ? 'Preparing ${i + 1} to $end of $n' : 'Preparing');
        group = await Future.wait([for (var k = i; k < end; k++) _prepare(_files[k], (label, v) {})]);
      } on AttachmentRefused catch (e) {
        if (mounted) {
          setState(() => _sending = false);
          if (e.message != 'Cancelled') showToast(context, e.message);
        }
        return;
      } catch (_) {
        if (mounted) {
          setState(() => _sending = false);
          showToast(context, 'Could not use that file');
        }
        return;
      }
      for (final t in chosen) {
        if (failed.contains(t.name)) {
          for (var k = 0; k < group.length; k++) {
            step();
          }
          continue;
        }
        if (mounted) setState(() => _label = chosen.length > 1 ? 'Sending to ${t.name}' : (n > 1 ? 'Sending ${i + 1} to $end of $n' : 'Sending'));
        // The pieces of a batch go at the same time.
        final results = await Future.wait([
          for (final p in group)
            sendPreparedTo(
              t.id,
              // View once, but never in my own chat.
              _once && t.id != me ? toViewOnce(p) : p,
              album: p.kind == 'image' && !(_once && t.id != me) ? album : null,
              onProgress: (v) {},
            ).then((err) {
              step();
              return err;
            }),
        ]);
        if (results.any((e) => e != null)) failed.add(t.name);
      }
    }
    if (_hasText) {
      for (final t in chosen) {
        if (failed.contains(t.name)) continue;
        final err = watch ? await WatchHub.start(t.id, widget.share.text.trim(), sendTextTo) : await sendTextTo(t.id, widget.share.text.trim());
        step();
        if (err != null) failed.add(t.name);
      }
    }
    if (!mounted) return;
    final nav = Navigator.of(context);
    final messenger = nav.context;
    nav.pop();
    if (failed.isEmpty && chosen.length == 1) {
      // Take them to the chat they sent to.
      final t = chosen.first;
      unawaited(Navigator.of(messenger).push(CupertinoPageRoute(builder: (_) => ChatPage(conversationId: t.id, isGroup: t.isGroup))));
    } else if (messenger.mounted) {
      showToast(messenger, failed.isEmpty ? 'Sent' : 'Could not send to ${failed.join(', ')}');
    }
  }

  Future<PreparedAttachment> _prepare(SharedItem f, ProgressCallback progress) async {
    final kind = kindForMime(f.mime.isEmpty ? guessMime(f.name) : f.mime);
    if (kind == 'video') {
      try {
        return await prepareVideo(path: f.path, name: f.name, onProgress: progress);
      } on AttachmentRefused {
        rethrow;
      } catch (_) {
        // Could not shrink it: send it as it is.
      }
    }
    return prepareAttachment(path: f.path, name: f.name, onProgress: progress, confirmLarge: _confirmLarge, original: _hd);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final q = _q.trim().toLowerCase();
    final shown = q.isEmpty ? _targets : [for (final t in _targets) if (t.name.toLowerCase().contains(q)) t];
    final bottom = MediaQuery.of(context).padding.bottom;
    return PopScope(
      canPop: !_sending,
      child: Scaffold(
        backgroundColor: c.groupedBackground,
        appBar: CupertinoNavigationBar(
          backgroundColor: c.glassTint,
          automaticallyImplyLeading: false,
          leading: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: _sending ? null : () => Navigator.of(context).pop(),
            child: Text('Cancel', style: PxType.body.copyWith(color: c.accent)),
          ),
          middle: Text('Send to', style: PxType.headline.copyWith(color: c.label)),
        ),
        body: Stack(children: [
          Column(children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.only(top: Space.m, bottom: 96 + bottom),
                children: [
                  _Preview(share: widget.share, files: _files),
                  if (_files.any((f) => kindForMime(f.mime.isEmpty ? guessMime(f.name) : f.mime) == 'image'))
                    Padding(
                      padding: const EdgeInsets.only(top: Space.m),
                      child: PxSection(children: [
                        PxRow(
                          title: 'Send photos in HD',
                          trailing: CupertinoSwitch(value: _hd, onChanged: _sending ? null : (v) => setState(() => _hd = v)),
                        ),
                      ]),
                    ),
                  if (_hasMedia)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.m),
                      child: PxSection(children: [
                        PxRow(
                          key: const ValueKey('share-once'),
                          title: 'View once',
                          trailing: CupertinoSwitch(value: _once, onChanged: _sending ? null : (v) => setState(() => _once = v)),
                        ),
                      ]),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.m, Space.page, Space.s),
                    child: PxSearchField(onChanged: (v) => setState(() => _q = v), placeholder: 'Search'),
                  ),
                  if (_targets.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(Space.xxl),
                      child: Text('No chats yet. Add someone in PeerX first.', textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
                    )
                  else
                    PxSection(children: [
                      for (final t in shown)
                        PxRow(
                          leading: PxAvatar(id: t.id, name: t.name, size: 40, group: t.isGroup),
                          title: t.name,
                          trailing: Icon(
                            _picked.contains(t.id) ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                            color: _picked.contains(t.id) ? c.accent : c.tertiaryLabel,
                            size: 26,
                          ),
                          onTap: () => _toggle(t),
                        ),
                    ]),
                ],
              ),
            ),
          ]),
          Positioned(
            left: Space.page,
            right: Space.page,
            bottom: bottom + Space.m,
            child: PxButton(
              _picked.isEmpty ? 'Choose who to send to' : (_picked.length == 1 ? 'Send' : 'Send to ${_picked.length} chats'),
              icon: CupertinoIcons.paperplane_fill,
              onPressed: _picked.isEmpty ? null : _send,
            ),
          ),
          if (_sending)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.35),
                child: Center(
                  child: Container(
                    width: 260,
                    padding: const EdgeInsets.all(Space.xl),
                    decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card)),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_label, style: PxType.headline.copyWith(color: c.label), textAlign: TextAlign.center),
                      const SizedBox(height: Space.l),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(100),
                        child: LinearProgressIndicator(value: _progress.clamp(0.0, 1.0), minHeight: 6, backgroundColor: c.fill, color: c.accent),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// A small look at what is being shared.
class _Preview extends StatelessWidget {
  final IncomingShare share;
  final List<SharedItem> files;
  const _Preview({required this.share, required this.files});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final images = [for (final f in files) if (!f.tooBig && f.path.isNotEmpty && kindForMime(f.mime.isEmpty ? guessMime(f.name) : f.mime) == 'image') f];
    final others = [for (final f in files) if (!images.contains(f)) f];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.page),
      child: Container(
        padding: const EdgeInsets.all(Space.m),
        decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (images.isNotEmpty)
            SizedBox(
              height: 76,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final f in images.take(8))
                    Padding(
                      padding: const EdgeInsets.only(right: Space.s),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(File(f.path), width: 76, height: 76, fit: BoxFit.cover, cacheWidth: 228, errorBuilder: (_, __, ___) => Container(width: 76, height: 76, color: c.fill)),
                      ),
                    ),
                  if (images.length > 8)
                    Container(width: 76, height: 76, alignment: Alignment.center, decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(10)), child: Text('+${images.length - 8}', style: PxType.headline.copyWith(color: c.label))),
                ],
              ),
            ),
          for (final f in others)
            Padding(
              padding: EdgeInsets.only(top: images.isNotEmpty || f != others.first ? Space.s : 0),
              child: Row(children: [
                Icon(f.tooBig ? CupertinoIcons.exclamationmark_triangle_fill : CupertinoIcons.doc_fill, color: f.tooBig ? c.warning : c.accent, size: 26),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.body.copyWith(color: c.label)),
                    Text(f.tooBig ? 'Too big: ${formatSize(f.size)} (limit ${formatSize(hardMaxBytes)})' : formatSize(f.size), style: PxType.footnote.copyWith(color: f.tooBig ? c.warning : c.secondaryLabel)),
                  ]),
                ),
              ]),
            ),
          if (share.text.trim().isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: files.isEmpty ? 0 : Space.m),
              child: Text(messagePreview(share.text.trim()), maxLines: 6, overflow: TextOverflow.ellipsis, style: PxType.body.copyWith(color: c.label)),
            ),
        ]),
      ),
    );
  }
}
