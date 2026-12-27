import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import '../../../core/audio/transcribe.dart';
import 'package:video_compress/video_compress.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:open_filex/open_filex.dart';
import '../../../core/contacts_share/vcard.dart';
import '../../../core/attachments/attachment.dart';
import '../../../core/attachments/transfer.dart';
import '../../../core/lock/app_lock.dart';
import '../../../core/messages/disappearing.dart';
import '../../../core/settings/app_prefs.dart';
import '../../../design/haptics.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/overlays.dart';

/// A photo in the chat. Tap to open it full screen.
class ImageContent extends StatelessWidget {
  final AttachmentInfo info;
  final String heroTag;
  final bool tail;
  /// The photos sent together with this one, so the viewer can swipe through them.
  final List<AttachmentInfo>? album;
  final int albumIndex;
  final int more; // shown as "+N" over the photo
  const ImageContent({super.key, required this.info, required this.heroTag, this.tail = false, this.album, this.albumIndex = 0, this.more = 0});

  @override
  Widget build(BuildContext context) {
    final w = math.min(MediaQuery.of(context).size.width * 0.66, 280.0);
    return GestureDetector(
      onTap: () => Navigator.of(context).push(PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black,
        transitionDuration: Motion.normal,
        reverseTransitionDuration: Motion.normal,
        pageBuilder: (_, __, ___) => MediaViewer(items: album ?? [info], index: album == null ? 0 : albumIndex, heroTag: heroTag),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      )),
      child: Hero(
        tag: heroTag,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppPrefs.instance.imageRadius),
          child: Stack(children: [
            Image.file(
              File(info.path),
              width: w,
              fit: BoxFit.cover,
              cacheWidth: (w * 2.5).round(),
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => FileContent(info: info, foreground: context.px.label, missing: true),
            ),
            if (more > 0)
              Positioned.fill(
                child: ColoredBox(
                  color: Colors.black38,
                  child: Center(child: Text('+$more', style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w700))),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Full-screen photos: swipe between the ones sent together, pinch to zoom,
/// swipe down to close, save one or all of them.
class MediaViewer extends StatefulWidget {
  final List<AttachmentInfo> items;
  final int index;
  final String heroTag;
  const MediaViewer({super.key, required this.items, required this.index, required this.heroTag});

  @override
  State<MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<MediaViewer> {
  late final PageController _pages = PageController(initialPage: widget.index);
  late int _at = widget.index;
  double _drag = 0;
  bool _chrome = true;
  bool _zoomed = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _saveOne() async {
    try {
      showToast(context, await saveAttachmentToDevice(widget.items[_at]), icon: CupertinoIcons.checkmark_alt);
    } catch (_) {
      showToast(context, 'Could not save');
    }
  }

  Future<void> _saveAll() async {
    var saved = 0;
    for (final it in widget.items) {
      try {
        await saveAttachmentToDevice(it);
        saved++;
      } catch (_) {}
    }
    if (!mounted) return;
    showToast(context, saved == widget.items.length ? 'Saved all ${widget.items.length} to Photos' : 'Saved $saved of ${widget.items.length}', icon: CupertinoIcons.checkmark_alt);
  }

  @override
  Widget build(BuildContext context) {
    final fade = (1 - (_drag.abs() / 400)).clamp(0.0, 1.0);
    final top = MediaQuery.of(context).padding.top;
    final many = widget.items.length > 1;
    return Scaffold(
      backgroundColor: Colors.black.withOpacity(fade),
      body: Stack(
        children: [
          GestureDetector(
            onTap: () => setState(() => _chrome = !_chrome),
            onVerticalDragUpdate: _zoomed ? null : (d) => setState(() => _drag += d.delta.dy),
            onVerticalDragEnd: _zoomed
                ? null
                : (d) {
                    if (_drag.abs() > 120 || d.primaryVelocity!.abs() > 900) {
                      Navigator.pop(context);
                    } else {
                      setState(() => _drag = 0);
                    }
                  },
            child: Transform.translate(
              offset: Offset(0, _drag),
              child: PageView.builder(
                controller: _pages,
                physics: _zoomed ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
                itemCount: widget.items.length,
                onPageChanged: (i) => setState(() {
                  _at = i;
                  _zoomed = false;
                }),
                itemBuilder: (_, i) {
                  final image = InteractiveViewer(
                    maxScale: 5,
                    onInteractionEnd: (d) {},
                    child: Center(child: Image.file(File(widget.items[i].path), gaplessPlayback: true, cacheWidth: _viewerWidth(context))),
                  );
                  return i == widget.index ? Hero(tag: widget.heroTag, child: image) : image;
                },
              ),
            ),
          ),
          AnimatedOpacity(
            opacity: _chrome && _drag == 0 ? 1 : 0,
            duration: Motion.fast,
            child: Padding(
              padding: EdgeInsets.fromLTRB(Space.s, top + Space.xs, Space.s, 0),
              child: Row(
                children: [
                  CupertinoButton(
                    padding: const EdgeInsets.all(Space.s),
                    onPressed: () => Navigator.pop(context),
                    child: const Icon(CupertinoIcons.xmark, color: Colors.white, size: 24),
                  ),
                  const Spacer(),
                  if (many) Text('${_at + 1} / ${widget.items.length}', style: PxType.headline.copyWith(color: Colors.white)),
                  const Spacer(),
                  if (many)
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: Space.s),
                      onPressed: _saveAll,
                      child: Text('Save all', style: PxType.subhead.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
                    ),
                  CupertinoButton(
                    padding: const EdgeInsets.all(Space.s),
                    onPressed: _saveOne,
                    child: const Icon(CupertinoIcons.square_arrow_down, color: Colors.white, size: 24),
                  ),
                ],
              ),
            ),
          ),
          if (many)
            Positioned(
              left: 0,
              right: 0,
              bottom: MediaQuery.of(context).padding.bottom + Space.l,
              child: AnimatedOpacity(
                opacity: _chrome && _drag == 0 ? 1 : 0,
                duration: Motion.fast,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (var i = 0; i < widget.items.length && i < 12; i++)
                    Container(
                      width: 7,
                      height: 7,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: i == _at ? Colors.white : Colors.white38),
                    ),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

/// A document or video: icon, name, size. Tap to open it in another app.
class FileContent extends StatelessWidget {
  final AttachmentInfo info;
  final Color foreground;
  final bool missing;
  const FileContent({super.key, required this.info, required this.foreground, this.missing = false});

  IconData get _icon {
    if (missing) return CupertinoIcons.exclamationmark_triangle;
    if (info.kind == 'video') return CupertinoIcons.film;
    if (info.mime == 'application/pdf') return CupertinoIcons.doc_text_fill;
    if (info.mime.startsWith('audio/')) return CupertinoIcons.music_note_2;
    return CupertinoIcons.doc_fill;
  }

  @override
  Widget build(BuildContext context) {
    if (!missing && isContactFile(info.name, info.mime)) {
      try {
        final file = File(info.path);
        // A contact card is small; anything huge is just a file.
        if (file.lengthSync() < 512 * 1024) {
          final card = ContactCard.parse(file.readAsStringSync());
          if (card != null) return _ContactBubble(card: card, path: info.path, foreground: foreground);
        }
      } catch (_) {}
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: missing
          ? null
          : () async {
              final r = await OpenFilex.open(info.path);
              if (r.type != ResultType.done && context.mounted) showToast(context, 'No app can open this file');
            },
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: foreground.withOpacity(0.14), borderRadius: BorderRadius.circular(10)),
              child: Icon(_icon, color: foreground, size: 22),
            ),
            const SizedBox(width: Space.m - 2),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(info.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: PxType.subhead.copyWith(color: foreground, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(missing ? 'File unavailable' : formatSize(info.size),
                      style: PxType.caption.copyWith(color: foreground.withOpacity(0.7))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A shared contact: who it is, and a way to keep it.
class _ContactBubble extends StatelessWidget {
  final ContactCard card;
  final String path;
  final Color foreground;
  const _ContactBubble({required this.card, required this.path, required this.foreground});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 250),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: foreground.withOpacity(0.14), shape: BoxShape.circle),
              child: Text(card.name.characters.first.toUpperCase(), style: PxType.headline.copyWith(color: foreground)),
            ),
            const SizedBox(width: Space.m - 2),
            Flexible(child: Text(card.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: PxType.headline.copyWith(color: foreground))),
          ]),
          for (final line in [...card.phones, ...card.emails])
            Padding(padding: const EdgeInsets.only(top: 4), child: Text(line, style: PxType.subhead.copyWith(color: foreground.withOpacity(0.85)))),
          const SizedBox(height: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              final r = await OpenFilex.open(path, type: 'text/x-vcard', uti: 'public.vcard');
              if (r.type != ResultType.done && context.mounted) showToast(context, 'No app can open this contact');
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: foreground.withOpacity(0.14), borderRadius: BorderRadius.circular(100)),
              child: Text('Save to Contacts', style: PxType.subhead.copyWith(color: foreground, fontWeight: FontWeight.w700)),
            ),
          ),
        ]),
      );
}

/// A file still arriving, with real progress.
class ReceivingContent extends StatelessWidget {
  final AttachmentInfo info;
  final String transferId;
  final Color foreground;
  const ReceivingContent({super.key, required this.info, required this.transferId, required this.foreground});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: TransferProgress.of(transferId),
      builder: (context, p, _) => SizedBox(
        width: 210,
        child: Row(
          children: [
            SizedBox(
              width: 34,
              height: 34,
              child: Stack(alignment: Alignment.center, children: [
                CircularProgressIndicator(value: p > 0 ? p : null, strokeWidth: 2.5, color: foreground, backgroundColor: foreground.withOpacity(0.2)),
                Icon(info.kind == 'image' ? CupertinoIcons.photo : CupertinoIcons.arrow_down, size: 15, color: foreground),
              ]),
            ),
            const SizedBox(width: Space.m - 2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    info.kind == 'image' ? 'Photo' : info.kind == 'audio' ? 'Voice message' : info.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PxType.subhead.copyWith(color: foreground, fontWeight: FontWeight.w600),
                  ),
                  Text('Receiving ${(p * 100).round()}%', style: PxType.caption.copyWith(color: foreground.withOpacity(0.7))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A voice message: play, a waveform that fills as it plays (tap or drag to
/// jump), and 1x / 1.5x / 2x speed.
class VoiceContent extends StatefulWidget {
  final AttachmentInfo info;
  final String seed;
  final Color foreground;
  /// The message it belongs to, so a transcript can be kept with it.
  final String? messageId;
  const VoiceContent({super.key, required this.info, required this.seed, required this.foreground, this.messageId});

  @override
  State<VoiceContent> createState() => _VoiceContentState();
}

class _VoiceContentState extends State<VoiceContent> {
  static AudioPlayer? _active;
  static const _speeds = [1.0, 1.5, 2.0];

  AudioPlayer? _player;
  final _subs = <StreamSubscription>[];
  bool _playing = false;
  Duration _pos = Duration.zero;
  late Duration _total = Duration(milliseconds: widget.info.durationMs);
  int _speed = 0;
  bool _failed = false;
  late final List<double> _bars = _makeBars();

  // Transcript: shown under the wave once asked for.
  bool _transcribing = false;
  String? _said;
  String? _txError;
  bool _txOpen = false;

  Future<void> _transcribe() async {
    final id = widget.messageId;
    if (id == null || _transcribing) return;
    Haptics.tap();
    setState(() {
      _transcribing = true;
      _txError = null;
      _txOpen = true;
    });
    try {
      final t = await Transcriber.transcribe(id, widget.info);
      if (mounted) setState(() => _said = t);
    } on TranscribeFailed catch (e) {
      if (mounted) setState(() => _txError = e.message);
    } catch (_) {
      if (mounted) setState(() => _txError = 'Could not transcribe this');
    } finally {
      if (mounted) setState(() => _transcribing = false);
    }
  }

  // The shape of the wave is drawn from the message id, so it stays the same
  // each time and differs between messages.
  List<double> _makeBars() {
    var h = 0;
    for (final u in widget.seed.codeUnits) {
      h = (h * 31 + u) & 0x7fffffff;
    }
    final r = math.Random(h);
    return List.generate(30, (i) {
      final env = math.sin((i / 29) * math.pi) * 0.5 + 0.5;
      return (0.25 + r.nextDouble() * 0.75) * env;
    });
  }

  Future<AudioPlayer> _ensure() async {
    final existing = _player;
    if (existing != null) return existing;
    final p = AudioPlayer();
    _player = p;
    final len = await p.setFilePath(widget.info.path);
    if (len != null && len > Duration.zero) _total = len;
    _subs.add(p.positionStream.listen((v) {
      if (mounted) setState(() => _pos = v);
    }));
    _subs.add(p.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) {
        p.pause();
        p.seek(Duration.zero);
        if (mounted) setState(() => _playing = false);
      } else if (mounted) {
        setState(() => _playing = s.playing);
      }
    }));
    return p;
  }

  Future<void> _toggle() async {
    Haptics.tap();
    try {
      final p = await _ensure();
      if (p.playing) {
        await p.pause();
      } else {
        if (_active != null && _active != p) await _active!.pause();
        _active = p;
        await p.setSpeed(_speeds[_speed]);
        await p.play();
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _cycleSpeed() async {
    Haptics.tick();
    setState(() => _speed = (_speed + 1) % _speeds.length);
    await _player?.setSpeed(_speeds[_speed]);
  }

  Future<void> _seek(double f) async {
    final p = await _ensure();
    if (_total == Duration.zero) return;
    await p.seek(_total * f.clamp(0.0, 1.0));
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

  String _fmt(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final fg = widget.foreground;
    final progress = _total.inMilliseconds == 0 ? 0.0 : (_pos.inMilliseconds / _total.inMilliseconds).clamp(0.0, 1.0);
    final said = widget.info.transcript.isNotEmpty ? widget.info.transcript : _said;
    final player = SizedBox(
      width: 232,
      child: Row(
        children: [
          GestureDetector(
            onTap: _failed ? null : _toggle,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: fg.withOpacity(0.16), shape: BoxShape.circle),
              child: Icon(
                _failed ? CupertinoIcons.exclamationmark : (_playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill),
                size: 18,
                color: fg,
              ),
            ),
          ),
          const SizedBox(width: Space.s + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                LayoutBuilder(
                  builder: (context, box) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => _seek(d.localPosition.dx / box.maxWidth),
                    onHorizontalDragUpdate: (d) => _seek(d.localPosition.dx / box.maxWidth),
                    child: SizedBox(
                      height: 26,
                      child: CustomPaint(painter: _WavePainter(_bars, progress, fg), size: Size(box.maxWidth, 26)),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _failed ? 'Could not play' : _fmt(_playing || _pos > Duration.zero ? _pos : _total),
                  style: PxType.caption.copyWith(color: fg.withOpacity(0.75), fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.xs),
          GestureDetector(
            onTap: _cycleSpeed,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(color: fg.withOpacity(0.16), borderRadius: BorderRadius.circular(100)),
              child: Text(
                '${_speeds[_speed] == 1.5 ? '1.5' : _speeds[_speed].toInt()}x',
                style: PxType.caption2.copyWith(color: fg, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
    if (widget.messageId == null) return player;
    final Widget under;
    if (_transcribing) {
      under = Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: fg.withOpacity(0.7))),
        const SizedBox(width: Space.s),
        Text('Transcribing', style: PxType.caption.copyWith(color: fg.withOpacity(0.75), fontWeight: FontWeight.w600)),
      ]);
    } else if (said != null && (_txOpen || widget.info.transcript.isNotEmpty)) {
      under = GestureDetector(
        key: ValueKey('transcript-${widget.messageId}'),
        onTap: () => setState(() => _txOpen = !_txOpen),
        child: SizedBox(
          width: 232,
          child: Text(said, maxLines: _txOpen ? null : 3, overflow: _txOpen ? null : TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: fg)),
        ),
      );
    } else if (_txError != null) {
      under = GestureDetector(
        onTap: _transcribe,
        child: SizedBox(width: 232, child: Text(_txError!, style: PxType.caption.copyWith(color: fg.withOpacity(0.75)))),
      );
    } else {
      under = GestureDetector(
        key: ValueKey('transcribe-${widget.messageId}'),
        behavior: HitTestBehavior.opaque,
        onTap: _transcribe,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(CupertinoIcons.text_quote, size: 13, color: fg.withOpacity(0.75)),
            const SizedBox(width: 4),
            Text('Transcribe', style: PxType.caption.copyWith(color: fg.withOpacity(0.75), fontWeight: FontWeight.w600)),
          ]),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      player,
      const SizedBox(height: Space.xs),
      under,
    ]);
  }
}

class _WavePainter extends CustomPainter {
  final List<double> bars;
  final double progress;
  final Color color;
  _WavePainter(this.bars, this.progress, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final n = bars.length;
    final gap = size.width / n;
    final w = (gap * 0.55).clamp(1.5, 3.5);
    for (var i = 0; i < n; i++) {
      final h = (bars[i] * size.height).clamp(3.0, size.height);
      final x = i * gap + gap / 2;
      final played = (i + 0.5) / n <= progress;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, size.height / 2), width: w, height: h), Radius.circular(w)),
        Paint()..color = played ? color : color.withOpacity(0.35),
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.progress != progress || old.color != color;
}


// ── Video ────────────────────────────────────────────────────────────────────

final _thumbs = <String, Future<File?>>{};

Future<File?> _thumbOf(String path) => _thumbs.putIfAbsent(path, () async {
      try {
        return await VideoCompress.getFileThumbnail(path, quality: 60, position: -1);
      } catch (_) {
        return null;
      }
    });

String _clock(int ms) {
  final s = (ms / 1000).round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// A video in the chat: a picture from it with a play button. Tap to watch.
class VideoContent extends StatelessWidget {
  final AttachmentInfo info;
  final Color foreground;
  const VideoContent({super.key, required this.info, required this.foreground});

  @override
  Widget build(BuildContext context) {
    final w = math.min(MediaQuery.of(context).size.width * 0.66, 280.0);
    final h = w * 0.62;
    return GestureDetector(
      onTap: () => Navigator.of(context).push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => VideoPlayerPage(info: info))),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppPrefs.instance.imageRadius),
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(fit: StackFit.expand, children: [
            FutureBuilder<File?>(
              future: _thumbOf(info.path),
              builder: (_, snap) => snap.data == null
                  ? const ColoredBox(color: Color(0xFF1C1C1E))
                  : Image.file(snap.data!, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: (w * 2.5).round()),
            ),
            Center(
              child: Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                child: const Icon(CupertinoIcons.play_fill, color: Colors.white, size: 26),
              ),
            ),
            Positioned(
              left: 8,
              bottom: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(100)),
                child: Text(info.durationMs > 0 ? _clock(info.durationMs) : formatSize(info.size), style: PxType.caption.copyWith(color: Colors.white)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Plays a video from the phone's own copy.
class VideoPlayerPage extends StatefulWidget {
  final AttachmentInfo info;
  const VideoPlayerPage({super.key, required this.info});

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  late final VideoPlayerController _c = VideoPlayerController.file(File(widget.info.path));
  bool _ready = false;
  bool _failed = false;
  bool _chrome = true;

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (!mounted) return;
      setState(() => _ready = true);
      _c.play();
    }).catchError((_) {
      if (mounted) setState(() => _failed = true);
    });
    _c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      showToast(context, await saveAttachmentToDevice(widget.info), icon: CupertinoIcons.checkmark_alt);
    } catch (_) {
      showToast(context, 'Could not save');
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final playing = _ready && _c.value.isPlaying;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        GestureDetector(
          onTap: () => setState(() => _chrome = !_chrome),
          child: Center(
            child: _failed
                ? Text('This video cannot be played here', style: PxType.subhead.copyWith(color: Colors.white70))
                : _ready
                    ? AspectRatio(aspectRatio: _c.value.aspectRatio, child: VideoPlayer(_c))
                    : const CupertinoActivityIndicator(color: Colors.white),
          ),
        ),
        if (_ready && _chrome)
          Center(
            child: GestureDetector(
              onTap: () => playing ? _c.pause() : _c.play(),
              child: Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle),
                child: Icon(playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill, color: Colors.white, size: 32),
              ),
            ),
          ),
        AnimatedOpacity(
          opacity: _chrome ? 1 : 0,
          duration: Motion.fast,
          child: Padding(
            padding: EdgeInsets.fromLTRB(Space.s, top + Space.xs, Space.s, 0),
            child: Row(children: [
              CupertinoButton(padding: const EdgeInsets.all(Space.s), onPressed: () => Navigator.pop(context), child: const Icon(CupertinoIcons.xmark, color: Colors.white, size: 24)),
              const Spacer(),
              CupertinoButton(padding: const EdgeInsets.all(Space.s), onPressed: _save, child: const Icon(CupertinoIcons.square_arrow_down, color: Colors.white, size: 24)),
            ]),
          ),
        ),
        if (_ready)
          Positioned(
            left: Space.l,
            right: Space.l,
            bottom: MediaQuery.of(context).padding.bottom + Space.l,
            child: AnimatedOpacity(
              opacity: _chrome ? 1 : 0,
              duration: Motion.fast,
              child: VideoProgressIndicator(_c, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Colors.white30, backgroundColor: Colors.white12)),
            ),
          ),
      ]),
    );
  }
}

// ── Stickers and clips ───────────────────────────────────────────────────────

/// A sticker: a small picture with no bubble around it.
class StickerContent extends StatelessWidget {
  final AttachmentInfo info;
  const StickerContent({super.key, required this.info});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: Image.file(
        File(info.path),
        width: 150,
        fit: BoxFit.contain,
        cacheWidth: 400,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => FileContent(info: info, foreground: context.px.label, missing: true),
      ),
    );
  }
}

/// A short silent video that loops by itself while it is on screen, like a GIF.
class ClipContent extends StatefulWidget {
  final AttachmentInfo info;
  const ClipContent({super.key, required this.info});
  @override
  State<ClipContent> createState() => _ClipContentState();
}

class _ClipContentState extends State<ClipContent> {
  VideoPlayerController? _c;
  bool _failed = false;

  Future<void> _start() async {
    if (_c != null || _failed) return;
    final c = VideoPlayerController.file(File(widget.info.path), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    _c = c;
    try {
      await c.initialize();
      await c.setVolume(0);
      await c.setLooping(true);
      if (!mounted) return;
      setState(() {});
      await c.play();
    } catch (_) {
      _failed = true;
      _c = null;
      await c.dispose();
      if (mounted) setState(() {});
    }
  }

  void _stop() {
    final c = _c;
    _c = null;
    if (c != null) {
      c.pause();
      c.dispose();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = math.min(MediaQuery.of(context).size.width * 0.6, 240.0);
    final c = _c;
    final ready = c != null && c.value.isInitialized;
    final ratio = ready && c.value.aspectRatio > 0 ? c.value.aspectRatio : 1.0;
    return VisibilityDetector(
      key: Key('clip-${widget.info.path}'),
      onVisibilityChanged: (v) {
        if (v.visibleFraction > 0.6) {
          _start();
        } else if (v.visibleFraction < 0.1) {
          _stop();
        }
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppPrefs.instance.imageRadius),
        child: SizedBox(
          width: w,
          height: w / ratio,
          child: Stack(fit: StackFit.expand, children: [
            if (ready) VideoPlayer(c) else const ColoredBox(color: Color(0xFF1C1C1E)),
            Positioned(
              left: 8,
              top: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(100)),
                child: Text('GIF', style: PxType.caption.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ── View once ────────────────────────────────────────────────────────────────

/// A photo or video that can be opened a single time. It shows as a note until
/// then; opening it shows it full screen, then it is gone from the phone.
class OnceContent extends StatelessWidget {
  final AttachmentInfo info;
  final String messageId;
  final bool mine;
  final Color foreground;
  const OnceContent({super.key, required this.info, required this.messageId, required this.mine, required this.foreground});

  Future<void> _open(BuildContext context) async {
    if (mine || info.path.isEmpty || !File(info.path).existsSync()) return;
    Haptics.tap();
    AppLock.instance.secureScreen(true, key: 'once-view'); // no screenshots while it is open
    try {
      if (info.kind == 'video') {
        await Navigator.of(context).push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => VideoPlayerPage(info: info)));
      } else {
        await Navigator.of(context).push(PageRouteBuilder<void>(
          opaque: true,
          pageBuilder: (_, __, ___) => _OnceViewer(path: info.path),
          transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
        ));
      }
    } finally {
      AppLock.instance.secureScreen(false, key: 'once-view');
    }
    await ViewOnce.opened(messageId);
  }

  @override
  Widget build(BuildContext context) {
    final word = info.kind == 'video' ? 'Video' : 'Photo';
    return GestureDetector(
      onTap: () => _open(context),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(mine ? CupertinoIcons.eye_slash_fill : CupertinoIcons.eye_fill, size: 20, color: foreground),
          const SizedBox(width: Space.s),
          Flexible(
            child: Text(
              mine ? '$word sent. They can open it once' : '$word. Tap to open once',
              style: PxType.body.copyWith(color: foreground, fontWeight: FontWeight.w600),
            ),
          ),
        ]),
      ),
    );
  }
}

class _OnceViewer extends StatelessWidget {
  final String path;
  const _OnceViewer({required this.path});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(child: InteractiveViewer(maxScale: 4, child: Center(child: Image.file(File(path), fit: BoxFit.contain, cacheWidth: _viewerWidth(context))))),
        SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(Space.m),
              child: GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                  child: const Icon(CupertinoIcons.xmark, color: Colors.white, size: 20),
                ),
              ),
            ),
          ),
        ),
        const SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.all(Space.l),
              child: Text('View once. It is deleted when you close it.', style: TextStyle(color: Colors.white70, fontSize: 13)),
            ),
          ),
        ),
      ]),
    );
  }
}


/// Full-screen photos are decoded at twice the screen's width (sharp when
/// zoomed, without holding a 12-megapixel picture in memory).
int _viewerWidth(BuildContext context) =>
    (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context) * 2).round().clamp(800, 4096);
