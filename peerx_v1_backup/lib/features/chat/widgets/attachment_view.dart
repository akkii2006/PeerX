import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:open_filex/open_filex.dart';
import '../../../core/attachments/attachment.dart';
import '../../../core/attachments/transfer.dart';
import '../../../shared/theme/app_theme.dart';

/// What a photo, video or file looks like inside a chat bubble.
class AttachmentView extends StatelessWidget {
  final AttachmentInfo info;
  final bool           isMe;
  final String         messageId; // for a file that is still arriving
  const AttachmentView({
    super.key,
    required this.info,
    required this.isMe,
    required this.messageId,
  });

  @override
  Widget build(BuildContext context) {
    if (info.pending) return _Receiving(info: info, transferId: messageId);
    if (info.kind == 'audio') return VoiceTile(info: info, isMe: isMe);
    if (info.kind == 'image') {
      return GestureDetector(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ImageViewer(info: info)),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.file(
            File(info.path),
            width:      220,
            fit:        BoxFit.cover,
            // Decode small: a 2 MB photo shouldn't sit in memory at full size.
            cacheWidth: 660,
            errorBuilder: (_, __, ___) => _FileTile(info: info, isMe: isMe, missing: true),
          ),
        ),
      );
    }
    return _FileTile(info: info, isMe: isMe);
  }
}

class _FileTile extends StatelessWidget {
  final AttachmentInfo info;
  final bool           isMe;
  final bool           missing;
  const _FileTile({required this.info, required this.isMe, this.missing = false});

  IconData get _icon {
    if (missing) return Icons.broken_image_outlined;
    if (info.kind == 'video') return Icons.videocam_rounded;
    if (info.mime == 'application/pdf') return Icons.picture_as_pdf_rounded;
    return Icons.insert_drive_file_rounded;
  }

  Future<void> _open(BuildContext context) async {
    final result = await OpenFilex.open(info.path);
    if (result.type != ResultType.done && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No app found to open this file')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: missing ? null : () => _open(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40, height: 40,
              decoration: BoxDecoration(
                color:        Colors.white.withOpacity(isMe ? 0.2 : 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(_icon, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    info.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    missing ? 'File unavailable' : formatSize(info.size),
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withOpacity(0.7),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ImageViewer extends StatelessWidget {
  final AttachmentInfo info;
  const ImageViewer({super.key, required this.info});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Center(
        child: InteractiveViewer(
          maxScale: 5,
          child: Image.file(
            File(info.path),
            errorBuilder: (_, __, ___) => const Text(
              'Photo unavailable',
              style: TextStyle(color: AppTheme.textSecondary),
            ),
          ),
        ),
      ),
    );
  }
}

/// A file that is still arriving, with a real progress bar.
class _Receiving extends StatelessWidget {
  final AttachmentInfo info;
  final String         transferId;
  const _Receiving({required this.info, required this.transferId});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: TransferProgress.of(transferId),
      builder: (context, progress, _) => SizedBox(
        width: 200,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              info.kind == 'image'
                  ? 'Receiving photo'
                  : info.kind == 'audio'
                      ? 'Receiving voice message'
                      : info.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor: Colors.white.withOpacity(0.15),
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${(progress * 100).round()}%',
              style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.7)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A voice message: play or pause, with a bar you can tap to jump around.
class VoiceTile extends StatefulWidget {
  final AttachmentInfo info;
  final bool           isMe;
  const VoiceTile({super.key, required this.info, required this.isMe});

  @override
  State<VoiceTile> createState() => _VoiceTileState();
}

class _VoiceTileState extends State<VoiceTile> {
  // Only one voice message plays at a time.
  static AudioPlayer? _active;

  AudioPlayer? _player;
  final _subs = <StreamSubscription>[];
  bool _playing = false;
  Duration _position = Duration.zero;
  late Duration _total = Duration(milliseconds: widget.info.durationMs);
  bool _failed = false;

  Future<void> _toggle() async {
    try {
      if (_player == null) {
        final player = AudioPlayer();
        _player = player;
        final length = await player.setFilePath(widget.info.path);
        if (length != null && length > Duration.zero) _total = length;
        _subs.add(player.positionStream.listen((p) {
          if (mounted) setState(() => _position = p);
        }));
        _subs.add(player.playerStateStream.listen((s) {
          if (s.processingState == ProcessingState.completed) {
            player.pause();
            player.seek(Duration.zero);
            if (mounted) setState(() => _playing = false);
          } else if (mounted) {
            setState(() => _playing = s.playing);
          }
        }));
      }
      final player = _player!;
      if (player.playing) {
        await player.pause();
      } else {
        if (_active != null && _active != player) await _active!.pause();
        _active = player;
        await player.play();
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _seekTo(double fraction) {
    final player = _player;
    if (player == null || _total == Duration.zero) return;
    player.seek(_total * fraction.clamp(0.0, 1.0));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    if (_active == _player) _active = null;
    _player?.dispose();
    super.dispose();
  }

  String _fmt(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final progress = _total.inMilliseconds == 0
        ? 0.0
        : (_position.inMilliseconds / _total.inMilliseconds).clamp(0.0, 1.0);

    return SizedBox(
      width: 220,
      child: Row(
        children: [
          GestureDetector(
            onTap: _failed ? null : _toggle,
            child: Container(
              width: 40, height: 40,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(widget.isMe ? 0.2 : 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _failed
                    ? Icons.error_outline_rounded
                    : (_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                color: Colors.white,
                size: 26,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                LayoutBuilder(
                  builder: (context, box) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => _seekTo(d.localPosition.dx / box.maxWidth),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 4,
                          backgroundColor: Colors.white.withOpacity(0.2),
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                Text(
                  _failed
                      ? 'Could not play'
                      : _fmt(_playing || _position > Duration.zero ? _position : _total),
                  style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.7)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
