import 'dart:typed_data';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../core/settings/app_prefs.dart';
import '../../../design/glass.dart';
import '../../../design/haptics.dart';
import '../../../design/tokens.dart';

class ComposerAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const ComposerAction(this.icon, this.label, this.onTap);
}

class ComposerBanner {
  final String title;
  final String text;
  final IconData icon;
  final VoidCallback onCancel;
  const ComposerBanner({required this.title, required this.text, required this.icon, required this.onCancel});
}

/// The message bar: + for attachments, a field that grows, and a mic you hold
/// to record (slide left to cancel, up to lock) that turns into a send
/// button once you type.
class Composer extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSend;
  final VoidCallback onAttach;
  final Future<bool> Function() onStartRecording;
  final VoidCallback onFinishRecording;
  final VoidCallback onCancelRecording;
  final Duration recordingElapsed;
  final bool recording;
  final ComposerBanner? banner;
  final String? progressLabel;
  final double? progressValue;
  final bool editing;

  /// A GIF or sticker pasted from the keyboard.
  final void Function(Uint8List data, String mime)? onContent;

  /// Small buttons inside the text box, on the right (my own chat: a
  /// reminder and a checklist).
  final List<ComposerAction> fieldActions;

  const Composer({
    super.key,
    this.onContent,
    required this.controller,
    required this.focusNode,
    required this.onSend,
    required this.onAttach,
    required this.onStartRecording,
    required this.onFinishRecording,
    required this.onCancelRecording,
    required this.recording,
    this.recordingElapsed = Duration.zero,
    this.banner,
    this.progressLabel,
    this.progressValue,
    this.editing = false,
    this.fieldActions = const [],
  });

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  void _start() async {
    final ok = await widget.onStartRecording();
    if (ok) Haptics.lift();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final bottom = MediaQuery.of(context).padding.bottom;
    return GlassSurface(
      border: false,
      child: Container(
        decoration: BoxDecoration(border: AppPrefs.instance.b('composerTopBorder') ? Border(top: BorderSide(color: c.separator.withOpacity(0.5), width: 0.5)) : null),
        padding: EdgeInsets.fromLTRB(Space.s, Space.s, Space.s, Space.s + bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.banner != null) _Banner(widget.banner!),
            if (widget.progressLabel != null) _Progress(widget.progressLabel!, widget.progressValue),
            AnimatedSwitcher(
              duration: Motion.fast,
              child: widget.recording ? _recordingRow(c) : _typingRow(c),
            ),
          ],
        ),
      ),
    );
  }

  Widget _typingRow(PxColors c) {
    return Row(
      key: const ValueKey('typing'),
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (AppPrefs.instance.b('plusButton')) _RoundButton(
          icon: CupertinoIcons.plus,
          background: c.fill,
          color: c.secondaryLabel,
          onTap: () {
            Haptics.tap();
            widget.onAttach();
          },
        ),
        SizedBox(width: AppPrefs.instance.b('plusButton') ? Space.s : Space.xs),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 38),
            decoration: BoxDecoration(
              color: AppPrefs.instance.b('composerOutlined') ? (c.isDark ? const Color(0xFF1C1C1E) : Colors.white) : c.fill,
              borderRadius: BorderRadius.circular(AppPrefs.instance.d('composerRadius')),
              border: AppPrefs.instance.b('composerOutlined') ? Border.all(color: c.separator.withOpacity(0.8), width: 0.5) : null,
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: TextField(
              controller: widget.controller,
              focusNode: widget.focusNode,
              minLines: 1,
              maxLines: AppPrefs.instance.i('composerLines'),
              textCapitalization: AppPrefs.instance.capitalise ? TextCapitalization.sentences : TextCapitalization.none,
              keyboardType: TextInputType.multiline,
              contentInsertionConfiguration: widget.onContent == null
                  ? null
                  : ContentInsertionConfiguration(
                      allowedMimeTypes: const ['image/gif', 'image/png', 'image/webp'],
                      onContentInserted: (c) {
                        final d = c.data;
                        if (d != null && d.isNotEmpty) widget.onContent!(d, c.mimeType);
                      },
                    ),
              style: PxType.body.copyWith(color: c.label, fontSize: AppPrefs.instance.d('composerTextSize')),
              cursorColor: c.accent,
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                hintText: widget.editing ? 'Edit message' : (AppPrefs.instance.composerHint.isEmpty ? 'Message' : AppPrefs.instance.composerHint),
                hintStyle: PxType.body.copyWith(color: c.tertiaryLabel),
                contentPadding: const EdgeInsets.symmetric(horizontal: Space.m + 2, vertical: 9),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            )),
              if (!widget.editing)
                for (final a in widget.fieldActions)
                  GestureDetector(
                    key: ValueKey('composer-${a.label}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      Haptics.tap();
                      a.onTap();
                    },
                    child: Semantics(
                      label: a.label,
                      button: true,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
                        child: Icon(a.icon, size: 21, color: c.secondaryLabel),
                      ),
                    ),
                  ),
            ]),
          ),
        ),
        const SizedBox(width: Space.s),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: widget.controller,
          builder: (context, v, _) {
            final hasText = v.text.trim().isNotEmpty;
            return AnimatedSwitcher(
              duration: Motion.fast,
              transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
              child: (hasText || widget.editing || !AppPrefs.instance.b('showMic'))
                  ? _RoundButton(
                      key: const ValueKey('send'),
                      icon: widget.editing ? CupertinoIcons.checkmark_alt : (AppPrefs.instance.i('sendIcon') == 1 ? CupertinoIcons.paperplane_fill : CupertinoIcons.arrow_up),
                      background: c.accent,
                      color: c.onAccent,
                      onTap: () {
                        Haptics.send();
                        widget.onSend();
                      },
                    )
                  : _RoundButton(
                      key: const ValueKey('mic'),
                      icon: CupertinoIcons.mic_fill,
                      background: Colors.transparent,
                      color: c.secondaryLabel,
                      onTap: _start,
                    ),
            );
          },
        ),
      ],
    );
  }

  Widget _recordingRow(PxColors c) {
    final e = widget.recordingElapsed;
    final time = '${e.inMinutes}:${(e.inSeconds % 60).toString().padLeft(2, '0')}';
    return SizedBox(
      key: const ValueKey('rec'),
      height: 44,
      child: Row(
        children: [
          _RoundButton(
            icon: CupertinoIcons.trash,
            background: c.fill,
            color: c.destructive,
            onTap: () {
              Haptics.warning();
              widget.onCancelRecording();
            },
          ),
          const SizedBox(width: Space.m),
          _Pulse(color: c.destructive),
          const SizedBox(width: Space.s),
          Text(time, style: PxType.headline.copyWith(color: c.label, fontFeatures: const [FontFeature.tabularFigures()])),
          const Spacer(),
          _RoundButton(
            icon: CupertinoIcons.arrow_up,
            background: c.accent,
            color: c.onAccent,
            onTap: () {
              Haptics.send();
              widget.onFinishRecording();
            },
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final Color background;
  final Color color;
  final VoidCallback? onTap;
  const _RoundButton({super.key, required this.icon, required this.background, required this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    final child = Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: Icon(icon, size: 21, color: color),
    );
    if (onTap == null) return Padding(padding: const EdgeInsets.all(3), child: child);
    return GestureDetector(onTap: onTap, child: Padding(padding: const EdgeInsets.all(3), child: child));
  }
}

class _Banner extends StatelessWidget {
  final ComposerBanner b;
  const _Banner(this.b);

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Container(
      margin: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.s),
      padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.xs, Space.s),
      decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(b.icon, size: 18, color: c.accent),
          const SizedBox(width: Space.s + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b.title, style: PxType.caption.copyWith(color: c.accent, fontWeight: FontWeight.w700)),
                Text(b.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: c.secondaryLabel)),
              ],
            ),
          ),
          CupertinoButton(
            padding: const EdgeInsets.all(Space.xs),
            minSize: 32,
            onPressed: b.onCancel,
            child: Icon(CupertinoIcons.xmark_circle_fill, size: 22, color: c.tertiaryLabel),
          ),
        ],
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  final String label;
  final double? value;
  const _Progress(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.s),
      child: Row(children: [
        Text(value == null ? label : '$label ${(value! * 100).round()}%',
            style: PxType.caption.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
        const SizedBox(width: Space.m),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(value: value, minHeight: 3, color: c.accent, backgroundColor: c.fill),
          ),
        ),
      ]),
    );
  }
}

class _Pulse extends StatefulWidget {
  final Color color;
  const _Pulse({required this.color});

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: 0.35, end: 1.0).animate(_a),
        child: Container(width: 10, height: 10, decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle)),
      );
}
