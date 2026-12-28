import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/mail/mail_pic.dart';
import '../../core/mail/mail_service.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import 'mail_widgets.dart';

/// An address's picture: a photo, a gradient, or just the initial.
class MailPicturePage extends StatefulWidget {
  final String name;
  const MailPicturePage({super.key, required this.name});
  @override
  State<MailPicturePage> createState() => _MailPicturePageState();
}

class _MailPicturePageState extends State<MailPicturePage> {
  MailService get _s => MailService.instance;
  String get _addr => '${widget.name}@$mailDomain';
  late String _kind; // 'photo' | 'grad' | 'none'
  Uint8List? _photo;
  int _style = 0;
  int _seed = math.Random().nextInt(0x7fffffff);
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final p = _s.picOf(_addr).value;
    _kind = p?.kind ?? 'none';
    if (p != null && p.kind == 'grad') {
      _style = p.style;
      _seed = p.seed;
    }
    _photo = p?.photo;
  }

  MailPic? get _preview => switch (_kind) {
        'photo' when _photo != null => MailPic.photo(_photo, 0),
        'grad' => MailPic.grad(_style, _seed, 0),
        _ => null,
      };

  /// A square from the middle, 320 px, as a small JPEG.
  Future<Uint8List?> _square(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final img = (await codec.getNextFrame()).image;
    final side = math.min(img.width, img.height).toDouble();
    final src = Rect.fromLTWH((img.width - side) / 2, (img.height - side) / 2, side, side);
    const out = 320.0;
    final rec = ui.PictureRecorder();
    Canvas(rec).drawImageRect(img, src, const Rect.fromLTWH(0, 0, out, out), Paint()..filterQuality = FilterQuality.high);
    final sq = await rec.endRecording().toImage(out.toInt(), out.toInt());
    final png = await sq.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return null;
    for (final q in [82, 70, 55, 40]) {
      final jpg = await FlutterImageCompress.compressWithList(png.buffer.asUint8List(), format: CompressFormat.jpeg, quality: q, minWidth: 320, minHeight: 320);
      if (jpg.length <= 46 * 1024) return jpg;
    }
    return null;
  }

  Future<void> _pickPhoto() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600);
    if (x == null) return;
    final sq = await _square(await x.readAsBytes());
    if (!mounted) return;
    if (sq == null) {
      showToast(context, "That picture won't work");
      return;
    }
    setState(() {
      _photo = sq;
      _kind = 'photo';
    });
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final err = switch (_kind) {
      'photo' => await _s.setPicture(widget.name, photo: _photo),
      'grad' => await _s.setPicture(widget.name, style: _style, seed: _seed),
      _ => await _s.setPicture(widget.name),
    };
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      showToast(context, err);
    } else {
      Haptics.success();
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final p = _preview;
    final name = _s.displayName(widget.name);
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: const PxTopBar(title: Text('Picture')),
      body: ListView(padding: const EdgeInsets.fromLTRB(Space.xl, Space.l, Space.xl, Space.xxl), children: [
        Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: p == null
                ? MailAvatar(key: const ValueKey('none'), name: name.isEmpty ? widget.name : name, addr: 'x@x', size: 128)
                : MailPicView(key: ValueKey('${p.kind}${p.style}${p.seed}${_photo?.length}'), pic: p, addr: _addr, size: 128),
          ),
        ),
        const SizedBox(height: Space.xl),
        CupertinoSlidingSegmentedControl<String>(
          groupValue: _kind,
          children: const {'photo': Text('Photo'), 'grad': Text('Gradient'), 'none': Text('Initial')},
          onValueChanged: (v) {
            if (v == null) return;
            if (v == 'photo' && _photo == null) {
              unawaited(_pickPhoto());
              return;
            }
            setState(() => _kind = v);
          },
        ),
        const SizedBox(height: Space.xl),
        if (_kind == 'photo')
          PxButton('Choose photo', key: const ValueKey('mail-pic-choose'), style: PxButtonStyle.tinted, onPressed: _pickPhoto),
        if (_kind == 'grad') ...[
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: Space.l,
            crossAxisSpacing: Space.l,
            children: [
              for (var i = 0; i < mailGradStyles.length; i++)
                GestureDetector(
                  key: ValueKey('mail-grad-$i'),
                  onTap: () {
                    Haptics.tick();
                    setState(() => _style = i);
                  },
                  child: Column(children: [
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: i == _style ? c.accent : Colors.transparent, width: 2.5)),
                        child: LayoutBuilder(builder: (_, box) => MailPicView(pic: MailPic.grad(i, _seed, 0), addr: _addr, size: math.min(box.maxWidth, box.maxHeight))),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(mailGradStyles[i], style: PxType.caption.copyWith(color: i == _style ? c.accent : c.secondaryLabel)),
                  ]),
                ),
            ],
          ),
          const SizedBox(height: Space.l),
          PxButton('Shuffle', key: const ValueKey('mail-grad-shuffle'), icon: CupertinoIcons.shuffle, style: PxButtonStyle.tinted, onPressed: () {
            Haptics.tick();
            setState(() => _seed = math.Random().nextInt(0x7fffffff));
          }),
        ],
        const SizedBox(height: Space.xl),
        PxButton('Save', key: const ValueKey('mail-pic-save'), busy: _busy, onPressed: _busy || (_kind == 'photo' && _photo == null) ? null : _save),
      ]),
    );
  }
}
