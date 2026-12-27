import 'package:flutter/material.dart';
import '../../core/pay/pay_protocol.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/inputs.dart';
import '../../design/widgets/overlays.dart';

/// Asks for an amount in rupees (and optionally what it was for).
Future<({int paise, String note})?> askAmount(BuildContext context, {required String title, required String button, int? paise, String note = '', bool withNote = true}) {
  return showPxSheet<({int paise, String note})>(context, builder: (ctx) => _AmountBody(title: title, button: button, paise: paise, note: note, withNote: withNote));
}

class _AmountBody extends StatefulWidget {
  final String title, button, note;
  final int? paise;
  final bool withNote;
  const _AmountBody({required this.title, required this.button, required this.paise, required this.note, required this.withNote});
  @override
  State<_AmountBody> createState() => _AmountBodyState();
}

class _AmountBodyState extends State<_AmountBody> {
  late final _amount = TextEditingController(text: widget.paise == null ? '' : (widget.paise! % 100 == 0 ? '${widget.paise! ~/ 100}' : (widget.paise! / 100).toStringAsFixed(2)));
  late final _note = TextEditingController(text: widget.note);
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _go() {
    final p = parseRupees(_amount.text);
    if (p == null || p < ppMinPaise || p > ppMaxPaise) {
      setState(() => _error = 'Enter an amount from ₹1 to ₹1,00,000');
      return;
    }
    Navigator.pop(context, (paise: p, note: _note.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xxl),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(widget.title, style: PxType.title2.copyWith(color: c.label)),
        const SizedBox(height: Space.l),
        PxField(controller: _amount, hint: '₹ Amount', number: true, autofocus: true),
        if (widget.withNote) ...[const SizedBox(height: Space.s), PxField(controller: _note, hint: 'What for (optional)', maxLength: 80)],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: Space.s), child: Text(_error!, style: PxType.footnote.copyWith(color: c.destructive))),
        const SizedBox(height: Space.l),
        PxButton(widget.button, onPressed: _go),
      ]),
    );
  }
}
