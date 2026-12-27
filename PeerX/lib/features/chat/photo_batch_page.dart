import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';

/// What to send from [PhotoBatchPage].
typedef PhotoBatchResult = ({List<XFile> photos, bool hd, bool once});

/// Look through the photos you picked before sending: swipe between them,
/// take any out, then send them all. Returns the photos, whether to send them
/// in HD (as they are), and whether as view once.
class PhotoBatchPage extends StatefulWidget {
  final List<XFile> photos;
  /// View once can be chosen (not in my own chat).
  final bool allowOnce;
  const PhotoBatchPage({super.key, required this.photos, this.allowOnce = true});

  @override
  State<PhotoBatchPage> createState() => _PhotoBatchPageState();
}

class _PhotoBatchPageState extends State<PhotoBatchPage> {
  late final List<XFile> _photos = [...widget.photos];
  final _pages = PageController();
  int _at = 0;
  bool _hd = false;
  bool _once = false; // off every time, so nothing goes as view once by accident

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _removeCurrent() {
    if (_photos.length <= 1) {
      Navigator.pop(context);
      return;
    }
    Haptics.tick();
    setState(() {
      _photos.removeAt(_at);
      if (_at >= _photos.length) _at = _photos.length - 1;
    });
    _pages.jumpToPage(_at);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final bottom = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        PageView.builder(
          controller: _pages,
          physics: const BouncingScrollPhysics(),
          itemCount: _photos.length,
          onPageChanged: (i) {
            Haptics.tick();
            setState(() => _at = i);
          },
          itemBuilder: (_, i) => Padding(
            padding: EdgeInsets.fromLTRB(0, top + 56, 0, bottom + 170),
            child: InteractiveViewer(maxScale: 4, child: Center(child: Image.file(File(_photos[i].path), fit: BoxFit.contain, cacheWidth: (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context) * 2).round().clamp(800, 4096)))),
          ),
        ),
        Positioned(
          top: top + Space.xs,
          left: Space.s,
          right: Space.s,
          child: Row(children: [
            CupertinoButton(padding: const EdgeInsets.all(Space.s), onPressed: () => Navigator.pop(context), child: const Icon(CupertinoIcons.xmark, color: Colors.white, size: 24)),
            const Spacer(),
            Text('${_at + 1} / ${_photos.length}', style: PxType.headline.copyWith(color: Colors.white)),
            const Spacer(),
            if (widget.allowOnce) OnceChip(on: _once, onChanged: (v) => setState(() => _once = v)),
            HdChip(on: _hd, onChanged: (v) => setState(() => _hd = v)),
            CupertinoButton(padding: const EdgeInsets.all(Space.s), onPressed: _removeCurrent, child: const Icon(CupertinoIcons.trash, color: Colors.white, size: 22)),
          ]),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: bottom + Space.m,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 64,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Space.l),
                itemCount: _photos.length,
                separatorBuilder: (_, __) => const SizedBox(width: Space.xs),
                itemBuilder: (_, i) => GestureDetector(
                  onTap: () => _pages.animateToPage(i, duration: Motion.normal, curve: Curves.easeOut),
                  child: AnimatedContainer(
                    duration: Motion.fast,
                    width: 56,
                    height: 56,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: i == _at ? Colors.white : Colors.transparent, width: 2)),
                    child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(File(_photos[i].path), fit: BoxFit.cover, cacheWidth: 160)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: Space.m),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.page),
              child: PxButton(
                key: const ValueKey('batch-send'),
                _photos.length == 1 ? (_once ? 'Send view once' : 'Send photo') : (_once ? 'Send ${_photos.length} view once' : 'Send ${_photos.length} photos'),
                icon: CupertinoIcons.arrow_up,
                onPressed: () => Navigator.pop<PhotoBatchResult>(context, (photos: _photos, hd: _hd, once: _once)),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// The HD switch: on sends the photo without any compression.
class HdChip extends StatelessWidget {
  final bool on;
  final ValueChanged<bool> onChanged;
  const HdChip({super.key, required this.on, required this.onChanged});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        toggled: on,
        label: 'Send in HD, without compression',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            Haptics.tick();
            onChanged(!on);
          },
          child: AnimatedContainer(
            duration: Motion.fast,
            margin: const EdgeInsets.all(Space.xs),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(color: on ? Colors.white : Colors.black45, borderRadius: BorderRadius.circular(100), border: Border.all(color: Colors.white70)),
            child: Text('HD', style: TextStyle(color: on ? Colors.black : Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
          ),
        ),
      );
}

/// The view once switch: a "1" in a circle, like the HD one beside it.
class OnceChip extends StatelessWidget {
  final bool on;
  final ValueChanged<bool> onChanged;
  const OnceChip({super.key, required this.on, required this.onChanged});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        toggled: on,
        label: 'View once',
        child: GestureDetector(
          key: const ValueKey('once-chip'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            Haptics.tick();
            onChanged(!on);
          },
          child: AnimatedContainer(
            duration: Motion.fast,
            margin: const EdgeInsets.all(Space.xs),
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? Colors.white : Colors.black45, shape: BoxShape.circle, border: Border.all(color: Colors.white70, width: on ? 0 : 1.5)),
            child: Text('1', style: TextStyle(color: on ? Colors.black : Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
          ),
        ),
      );
}
