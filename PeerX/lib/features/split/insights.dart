import 'package:flutter/material.dart';
import '../../core/pay/pay_protocol.dart';
import '../../design/tokens.dart';

/// Small building blocks for the PeerX Split insights page.

const monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The last [count] months, oldest first, as (year, month).
List<(int, int)> lastMonths(int count) {
  final now = DateTime.now();
  return [
    for (var i = count - 1; i >= 0; i--)
      (DateTime(now.year, now.month - i).year, DateTime(now.year, now.month - i).month),
  ];
}

/// "₹12.3k" style, for chart labels.
String shortRupees(int paise) {
  final r = paise / 100;
  if (r >= 100000) return '₹${(r / 100000).toStringAsFixed(r >= 1000000 ? 0 : 1)}L';
  if (r >= 1000) return '₹${(r / 1000).toStringAsFixed(r >= 10000 ? 0 : 1)}k';
  return '₹${r.round()}';
}

/// A rounded card with a label, a big number and a line under it.
class StatCard extends StatelessWidget {
  final String label, value;
  final String? sub;
  final Color color;
  final IconData? icon;
  const StatCard({super.key, required this.label, required this.value, this.sub, required this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Container(
      padding: const EdgeInsets.all(Space.l),
      decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (icon != null) ...[Icon(icon, size: 16, color: color), const SizedBox(width: 6)],
          Flexible(child: Text(label, style: PxType.footnote.copyWith(color: c.secondaryLabel, fontWeight: FontWeight.w600))),
        ]),
        const SizedBox(height: Space.s),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: PxType.title2.copyWith(color: color, fontWeight: FontWeight.w700))),
        if (sub != null) Text(sub!, style: PxType.caption.copyWith(color: c.tertiaryLabel)),
      ]),
    );
  }
}

/// Two stat cards side by side.
class StatPair extends StatelessWidget {
  final StatCard left, right;
  const StatPair(this.left, this.right, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.l),
        child: Row(children: [Expanded(child: left), const SizedBox(width: Space.m), Expanded(child: right)]),
      );
}

/// Bars per month, one or two series side by side.
class MonthBars extends StatelessWidget {
  final List<String> labels;
  final List<int> a;
  final List<int>? b;
  final Color colorA;
  final Color? colorB;
  final String? legendA, legendB;
  const MonthBars({super.key, required this.labels, required this.a, this.b, required this.colorA, this.colorB, this.legendA, this.legendB});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final top = [...a, ...?b].fold<int>(0, (m, v) => v > m ? v : m);
    Widget bar(int v, Color col) => Flexible(
          child: FractionallySizedBox(
            heightFactor: top == 0 ? 0.02 : (v / top).clamp(0.02, 1.0),
            alignment: Alignment.bottomCenter,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 16),
              decoration: BoxDecoration(color: v == 0 ? c.fill : col, borderRadius: BorderRadius.circular(5)),
            ),
          ),
        );
    return Container(
      margin: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.l),
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.m),
      decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card)),
      child: Column(children: [
        if (legendA != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.m),
            child: Row(children: [
              _dot(colorA), const SizedBox(width: 6), Text(legendA!, style: PxType.caption.copyWith(color: c.secondaryLabel)),
              if (legendB != null && colorB != null) ...[
                const SizedBox(width: Space.l), _dot(colorB!), const SizedBox(width: 6), Text(legendB!, style: PxType.caption.copyWith(color: c.secondaryLabel)),
              ],
              const Spacer(),
              Text(shortRupees(top), style: PxType.caption.copyWith(color: c.tertiaryLabel)),
            ]),
          ),
        SizedBox(
          height: 120,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = 0; i < labels.length; i++)
              Expanded(
                child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  bar(a[i], colorA),
                  if (b != null) ...[const SizedBox(width: 3), bar(b![i], colorB!)],
                ]),
              ),
          ]),
        ),
        const SizedBox(height: Space.s),
        Row(children: [
          for (final l in labels) Expanded(child: Text(l, textAlign: TextAlign.center, style: PxType.caption.copyWith(color: c.tertiaryLabel))),
        ]),
      ]),
    );
  }

  Widget _dot(Color col) => Container(width: 8, height: 8, decoration: BoxDecoration(color: col, shape: BoxShape.circle));
}

/// Horizontal bars for a breakdown (by person, by category).
class ShareBars extends StatelessWidget {
  final List<(String, int)> items;
  final Color color;
  const ShareBars({super.key, required this.items, required this.color});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final top = items.fold<int>(0, (m, x) => x.$2 > m ? x.$2 : m);
    return Container(
      margin: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.section),
      padding: const EdgeInsets.all(Space.l),
      decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card)),
      child: Column(children: [
        for (final (label, v) in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              SizedBox(width: 92, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.label))),
              const SizedBox(width: Space.s),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, box) => Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: top == 0 ? 4 : (box.maxWidth * v / top).clamp(4.0, box.maxWidth),
                      height: 10,
                      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(5)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: Space.s),
              Text(rupees(v), style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            ]),
          ),
      ]),
    );
  }
}

/// A section title outside a card.
class InsightHeader extends StatelessWidget {
  final String text;
  const InsightHeader(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.page + Space.xs, Space.s, Space.page, Space.s),
        child: Text(text.toUpperCase(), style: PxType.footnote.copyWith(color: context.px.secondaryLabel)),
      );
}
