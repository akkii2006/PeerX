import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_compress/video_compress.dart';
import '../../core/library/media_library.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/overlays.dart';

const _cutout = MethodChannel('peerx/cutout');

/// GIFs, stickers and clips kept on this phone. Tap one to send it.
Future<void> showMediaPanel(BuildContext context, {required Future<void> Function(File file, LibKind kind) onSend, LibKind start = LibKind.sticker}) {
  return showPxSheet<void>(context, builder: (ctx) => _Panel(onSend: onSend, start: start));
}

class _Panel extends StatefulWidget {
  final Future<void> Function(File, LibKind) onSend;
  final LibKind start;
  const _Panel({required this.onSend, required this.start});
  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> {
  late LibKind _kind = widget.start;
  List<File> _files = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final f = await MediaLibrary.instance.list(_kind);
    if (mounted) setState(() => _files = f);
  }

  Future<void> _run(Future<void> Function() job, String failed) async {
    setState(() => _busy = true);
    try {
      await job();
    } catch (_) {
      if (mounted) showToast(context, failed);
    }
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  Future<void> _add() async {
    switch (_kind) {
      case LibKind.gif:
        final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['gif', 'webp']);
        final p = r?.files.single.path;
        if (p == null) return;
        await _run(() async {
          await MediaLibrary.instance.add(LibKind.gif, await File(p).readAsBytes(), MediaLibrary.extOf(p));
        }, 'Could not add that');
      case LibKind.sticker:
        final sources = <PxAction>[
          if (Platform.isIOS)
            PxAction('Cut out from a photo', () async {
              final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
              if (picked == null) return;
              await _run(() async {
                final out = await _cutout.invokeMethod<String>('cutout', picked.path);
                if (out == null) throw Exception('none');
                await MediaLibrary.instance.add(LibKind.sticker, await File(out).readAsBytes(), 'png');
                try { await File(out).delete(); } catch (_) {}
              }, 'Could not find anything to cut out');
            }),
          PxAction('Add an image (PNG, WebP, GIF)', () async {
            final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['png', 'webp', 'gif']);
            final p = r?.files.single.path;
            if (p == null) return;
            await _run(() async {
              await MediaLibrary.instance.add(LibKind.sticker, await File(p).readAsBytes(), MediaLibrary.extOf(p));
            }, 'Could not add that');
          }),
        ];
        await showActions(context, title: 'New sticker', actions: sources);
      case LibKind.clip:
        final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
        if (picked == null) return;
        await _run(() async {
          final f = await MediaLibrary.instance.makeClip(picked.path);
          if (f == null) throw Exception('none');
        }, 'Could not make a clip from that');
    }
  }

  Future<void> _send(File f) async {
    Haptics.tap();
    Navigator.pop(context);
    await widget.onSend(f, _kind);
  }

  Future<void> _delete(File f) async {
    if (await showConfirm(context, title: 'Remove this?', message: 'It is deleted from this phone.', confirm: 'Remove', destructive: true)) {
      await MediaLibrary.instance.remove(f);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.6,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.l),
        child: Column(children: [
          CupertinoSlidingSegmentedControl<LibKind>(
            groupValue: _kind,
            children: {for (final k in LibKind.values) k: Padding(padding: const EdgeInsets.symmetric(horizontal: Space.m), child: Text(k.label))},
            onValueChanged: (v) {
              if (v == null) return;
              setState(() => _kind = v);
              _load();
            },
          ),
          const SizedBox(height: Space.m),
          Expanded(
            child: _files.isEmpty
                ? Center(
                    child: Text(
                      switch (_kind) {
                        LibKind.gif => 'No GIFs yet. Add one, or save one from a chat by pressing and holding it.',
                        LibKind.sticker => 'No stickers yet. Make one from a photo, or save one from a chat.',
                        LibKind.clip => 'No clips yet. Turn a short video into a looping clip.',
                      },
                      textAlign: TextAlign.center,
                      style: PxType.subhead.copyWith(color: c.secondaryLabel),
                    ),
                  )
                : GridView.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 110, mainAxisSpacing: Space.s, crossAxisSpacing: Space.s),
                    itemCount: _files.length,
                    itemBuilder: (_, i) => GestureDetector(
                      onTap: () => _send(_files[i]),
                      onLongPress: () => _delete(_files[i]),
                      child: ClipRRect(borderRadius: BorderRadius.circular(12), child: ColoredBox(color: c.fill, child: _Thumb(file: _files[i], kind: _kind))),
                    ),
                  ),
          ),
          const SizedBox(height: Space.m),
          PxButton(switch (_kind) { LibKind.gif => 'Add a GIF', LibKind.sticker => 'New sticker', LibKind.clip => 'New clip from video' }, icon: CupertinoIcons.add, busy: _busy, onPressed: _add),
        ]),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  final File file;
  final LibKind kind;
  const _Thumb({required this.file, required this.kind});

  @override
  Widget build(BuildContext context) {
    if (kind == LibKind.clip) {
      return FutureBuilder<File?>(
        future: VideoCompress.getFileThumbnail(file.path, quality: 50, position: -1).then<File?>((x) => x).catchError((_) => null),
        builder: (_, s) => s.data == null ? const SizedBox() : Image.file(s.data!, fit: BoxFit.cover),
      );
    }
    return Image.file(file, fit: BoxFit.contain, cacheWidth: 300, errorBuilder: (_, __, ___) => const SizedBox());
  }
}
