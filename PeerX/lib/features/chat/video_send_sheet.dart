import 'dart:typed_data';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:video_compress/video_compress.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/overlays.dart';

/// Before a video goes: a look at it, and whether to send it as view once.
/// Returns null if cancelled, else whether it is view once.
Future<bool?> showVideoSendSheet(BuildContext context, String path, {bool allowOnce = true}) =>
    showPxSheet<bool>(context, builder: (_) => _VideoSheet(path: path, allowOnce: allowOnce));

/// Replaced in tests (no video plugin there).
Future<Uint8List?> Function(String path) videoThumb = (path) async {
  try {
    return await VideoCompress.getByteThumbnail(path, quality: 50);
  } catch (_) {
    return null;
  }
};

class _VideoSheet extends StatefulWidget {
  final String path;
  final bool allowOnce;
  const _VideoSheet({required this.path, required this.allowOnce});
  @override
  State<_VideoSheet> createState() => _VideoSheetState();
}

class _VideoSheetState extends State<_VideoSheet> {
  bool _once = false;
  Uint8List? _thumb;

  @override
  void initState() {
    super.initState();
    videoThumb(widget.path).then((t) {
      if (mounted) setState(() => _thumb = t);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xxl),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Send video', style: PxType.title3.copyWith(color: c.label)),
        const SizedBox(height: Space.l),
        ClipRRect(
          borderRadius: BorderRadius.circular(Radii.card),
          child: SizedBox(
            height: 200,
            child: Stack(fit: StackFit.expand, children: [
              _thumb == null ? Container(color: c.fill) : Image.memory(_thumb!, fit: BoxFit.cover),
              const Center(child: Icon(CupertinoIcons.play_circle_fill, size: 56, color: Colors.white)),
            ]),
          ),
        ),
        if (widget.allowOnce) ...[
          const SizedBox(height: Space.m),
          PxSection(margin: EdgeInsets.zero, children: [
            PxSwitchRow(key: const ValueKey('video-once'), title: 'View once', value: _once, onChanged: (v) => setState(() => _once = v)),
          ]),
        ],
        const SizedBox(height: Space.l),
        PxButton(_once ? 'Send view once' : 'Send', key: const ValueKey('video-send'), icon: CupertinoIcons.arrow_up, onPressed: () => Navigator.pop(context, _once)),
      ]),
    );
  }
}
