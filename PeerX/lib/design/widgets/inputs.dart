import 'package:flutter/material.dart';
import '../tokens.dart';

/// A single rounded text box with nothing else around it. Use this instead of
/// a bare TextField so boxes never double up or run past their container.
class PxField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final bool number;
  final bool autofocus;
  final int? maxLength;
  final ValueChanged<String>? onChanged;
  final bool filled; // draws its own rounded background
  final TextAlign align;
  const PxField({super.key, required this.controller, required this.hint, this.number = false, this.autofocus = false, this.maxLength, this.onChanged, this.filled = true, this.align = TextAlign.start});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: Space.l),
      alignment: Alignment.center,
      decoration: filled ? BoxDecoration(color: c.isDark ? c.fill : c.cell, borderRadius: BorderRadius.circular(Radii.card)) : null,
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        maxLength: maxLength,
        onChanged: onChanged,
        textAlign: align,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        style: PxType.body.copyWith(color: c.label),
        cursorColor: c.accent,
        decoration: InputDecoration(
          isDense: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
          counterText: '',
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          hintText: hint,
          hintStyle: PxType.body.copyWith(color: c.tertiaryLabel),
        ),
      ),
    );
  }
}
