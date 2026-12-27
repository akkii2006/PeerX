import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/lock/app_lock.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';

/// Six dots and a number pad. [onComplete] gets the PIN and returns an error
/// to show (and the dots shake), or null if it was accepted.
class PinPad extends StatefulWidget {
  final String title;
  final String? message;
  final Future<String?> Function(String pin) onComplete;
  final VoidCallback? onBiometric;
  final IconData biometricIcon;
  final Widget? footer;
  const PinPad({
    super.key,
    required this.title,
    required this.onComplete,
    this.message,
    this.onBiometric,
    this.biometricIcon = CupertinoIcons.person_crop_circle_badge_checkmark,
    this.footer,
  });

  @override
  State<PinPad> createState() => PinPadState();
}

class PinPadState extends State<PinPad> with SingleTickerProviderStateMixin {
  String _digits = '';
  String? _error;
  bool _busy = false;
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  /// Shows an error from outside (for example, a waiting time).
  void showError(String text) {
    setState(() => _error = text);
  }

  Future<void> _press(String d) async {
    if (_busy || _digits.length >= AppLock.pinLength) return;
    Haptics.key();
    setState(() {
      _digits += d;
      _error = null;
    });
    if (_digits.length == AppLock.pinLength) {
      _busy = true;
      final pin = _digits;
      final err = await widget.onComplete(pin);
      if (!mounted) return;
      _busy = false;
      if (err != null) {
        Haptics.warning();
        setState(() {
          _error = err;
          _digits = '';
        });
        _shake.forward(from: 0);
      }
    }
  }

  void _back() {
    if (_busy || _digits.isEmpty) return;
    Haptics.tick();
    setState(() => _digits = _digits.substring(0, _digits.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(widget.title, textAlign: TextAlign.center, style: PxType.title2.copyWith(color: c.label)),
        const SizedBox(height: Space.s),
        SizedBox(
          height: 36,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: Text(
              _error ?? widget.message ?? '',
              textAlign: TextAlign.center,
              style: PxType.subhead.copyWith(color: _error != null ? c.destructive : c.secondaryLabel),
            ),
          ),
        ),
        const SizedBox(height: Space.l),
        AnimatedBuilder(
          animation: _shake,
          builder: (context, child) {
            final t = _shake.value;
            final dx = t == 0 ? 0.0 : (1 - t) * 14 * ((t * 6).floor().isEven ? 1 : -1);
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < AppLock.pinLength; i++)
                AnimatedContainer(
                  duration: Motion.fast,
                  margin: const EdgeInsets.symmetric(horizontal: 9),
                  width: 15,
                  height: 15,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _digits.length ? c.accent : Colors.transparent,
                    border: Border.all(color: i < _digits.length ? c.accent : c.tertiaryLabel, width: 1.5),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: Space.xxl),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final d in row) _key(c, d)]),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          widget.onBiometric == null
              ? const SizedBox(width: 92, height: 76)
              : _icon(c, widget.biometricIcon, widget.onBiometric!),
          _key(c, '0'),
          _icon(c, CupertinoIcons.delete_left, _back),
        ]),
        if (widget.footer != null) ...[const SizedBox(height: Space.l), widget.footer!],
      ],
    );
  }

  Widget _key(PxColors c, String d) => SizedBox(
        width: 92,
        height: 76,
        child: Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _press(d),
            child: Container(
              width: 68,
              height: 68,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: c.fill),
              child: Text(d, style: PxType.title1.copyWith(color: c.label, fontWeight: FontWeight.w500)),
            ),
          ),
        ),
      );

  Widget _icon(PxColors c, IconData icon, VoidCallback onTap) => SizedBox(
        width: 92,
        height: 76,
        child: Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(width: 68, height: 68, alignment: Alignment.center, child: Icon(icon, size: 28, color: c.secondaryLabel)),
          ),
        ),
      );
}
