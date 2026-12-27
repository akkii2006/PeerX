import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/pay/pay_protocol.dart';
import '../../core/people/people.dart';
import '../../core/split/split_math.dart';
import '../../core/split/split_store.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/inputs.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';

enum _How { equal, exact, percent, shares }

/// Add or edit one expense.
class AddExpensePage extends StatefulWidget {
  final String conv;
  final List<String> members;
  final Expense? editing;
  final String chapter; // where a new expense goes
  const AddExpensePage({super.key, required this.conv, required this.members, this.editing, this.chapter = ''});
  @override
  State<AddExpensePage> createState() => _AddExpensePageState();
}

class _AddExpensePageState extends State<AddExpensePage> {
  final _title = TextEditingController();
  final _amount = TextEditingController(); // the bill, before tax and discount
  final _tax = TextEditingController();
  final _disc = TextEditingController();
  late String _payer = SplitStore.instance.me;
  late final List<String> _people = {...widget.members, ...?widget.editing?.shares.keys, if (widget.editing != null) widget.editing!.paidBy}.toList();
  late final Set<String> _in = widget.members.toSet();
  final _vals = <String, TextEditingController>{};
  _How _how = _How.equal;
  String? _cat;
  DateTime _date = DateTime.now();
  late String _ch = widget.editing?.ch ?? widget.chapter;
  String? _error;
  bool _busy = false;

  String get _me => SplitStore.instance.me;
  String _name(String id) => id == _me ? 'You' : People.instance.nameOf(id);
  static String _money(int p) => p % 100 == 0 ? '${p ~/ 100}' : (p / 100).toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    for (final m in _people) {
      _vals[m] = TextEditingController();
    }
    final e = widget.editing;
    if (e != null) {
      _title.text = e.title;
      _amount.text = _money(e.subtotal);
      if (e.taxBp > 0) _tax.text = percentText(e.taxBp);
      if (e.discBp > 0) _disc.text = percentText(e.discBp);
      _payer = e.paidBy;
      _cat = e.cat;
      _date = DateTime.fromMillisecondsSinceEpoch(e.ts);
      _in
        ..clear()
        ..addAll(e.shares.entries.where((x) => x.value > 0).map((x) => x.key));
      _how = _How.values.firstWhere((h) => h.name == e.how, orElse: () => _How.exact);
      // Put back exactly what was typed; older expenses only have the shares.
      final typed = e.inputs.isNotEmpty ? e.inputs : (_how == _How.exact ? e.shares : const <String, int>{});
      for (final x in typed.entries) {
        if (!_vals.containsKey(x.key)) continue;
        _vals[x.key]!.text = switch (_how) {
          _How.exact => _money(x.value),
          _How.percent => percentText(x.value),
          _How.shares => '${x.value}',
          _How.equal => '',
        };
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_title, _amount, _tax, _disc, ..._vals.values]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _ids => _people.where(_in.contains).toList();

  List<Chapter> get _chapters => SplitStore.instance.peek(widget.conv)?.liveChapters() ?? const [];

  /// The bill after discount and tax, or null if something isn't a number.
  int? get _total {
    final sub = parseRupees(_amount.text);
    final tax = parsePercent(_tax.text);
    final disc = parsePercent(_disc.text);
    if (sub == null || tax == null || disc == null) return null;
    return afterTaxAndDiscount(sub, taxBp: tax, discBp: disc);
  }

  Future<void> _save() async {
    final sub = parseRupees(_amount.text);
    final tax = parsePercent(_tax.text);
    final disc = parsePercent(_disc.text);
    if (_title.text.trim().isEmpty) return setState(() => _error = 'What was it for?');
    if (sub == null || sub <= 0 || sub > 100000000) return setState(() => _error = 'Enter an amount');
    if (tax == null) return setState(() => _error = 'Tax must be a percentage from 0 to 100');
    if (disc == null || disc >= 10000) return setState(() => _error = 'Discount must be a percentage below 100');
    final total = afterTaxAndDiscount(sub, taxBp: tax, discBp: disc);
    if (total <= 0) return setState(() => _error = 'The total comes to nothing');
    final ids = _ids;
    if (ids.isEmpty) return setState(() => _error = 'Pick who shares it');

    Map<String, int> shares;
    Map<String, int> inputs = const {};
    switch (_how) {
      case _How.equal:
        shares = splitEqual(total, ids);
      case _How.exact:
        // Amounts are typed against the bill; tax and discount are shared in
        // the same proportion.
        inputs = {for (final i in ids) i: parseRupees(_vals[i]!.text) ?? 0};
        final sum = inputs.values.fold<int>(0, (a, b) => a + b);
        if (sum != sub) return setState(() => _error = sum > sub ? 'Amounts are ${rupees(sum - sub)} too much' : '${rupees(sub - sum)} still to share');
        shares = distribute(total, inputs);
      case _How.percent:
        inputs = {for (final i in ids) i: parsePercent(_vals[i]!.text) ?? 0};
        if (inputs.values.fold<int>(0, (a, b) => a + b) != 10000) return setState(() => _error = 'Percentages must add up to 100');
        shares = splitPercent(total, inputs);
      case _How.shares:
        inputs = {for (final i in ids) i: int.tryParse(_vals[i]!.text.trim()) ?? 0};
        if (inputs.values.every((x) => x <= 0)) return setState(() => _error = 'Give at least one person a share');
        shares = splitShares(total, inputs);
    }
    setState(() { _busy = true; _error = null; });
    final old = widget.editing;
    final title = _title.text.trim();
    await SplitStore.instance.saveExpense(
      widget.conv,
      Expense(
        id: old?.id ?? SplitStore.instance.newId(),
        ver: (old?.ver ?? 0) + 1,
        del: false,
        title: title,
        cat: _cat ?? guessCategory(title),
        by: _me,
        total: total,
        ts: _date.millisecondsSinceEpoch,
        paidBy: _payer,
        shares: shares,
        sub: sub,
        taxBp: tax,
        discBp: disc,
        how: _how.name,
        inputs: inputs,
        ch: _ch,
      ),
    );
    Haptics.success();
    if (mounted) Navigator.pop(context);
  }

  /// With amounts or percentages, the last person ticked gets whatever is
  /// left, so 2 people need only one number typed.
  String? get _lastId {
    final ids = _ids;
    return ids.length < 2 ? null : ids.last;
  }

  void _autofill() {
    final last = _lastId;
    if (last == null) return;
    final ids = _ids;
    if (_how == _How.exact) {
      final sub = parseRupees(_amount.text);
      if (sub == null) return;
      var used = 0;
      for (final i in ids) {
        if (i != last) used += parseRupees(_vals[i]!.text) ?? 0;
      }
      _vals[last]!.text = used > sub ? '0' : _money(sub - used);
    } else if (_how == _How.percent) {
      var used = 0;
      for (final i in ids) {
        if (i != last) used += parsePercent(_vals[i]!.text) ?? 0;
      }
      _vals[last]!.text = used >= 10000 ? '0' : percentText(10000 - used);
    }
  }

  Widget _box(TextEditingController t, String hint, {double width = 96, ValueChanged<String>? onChanged}) => SizedBox(
        width: width,
        child: PxField(controller: t, hint: hint, number: true, align: TextAlign.end, onChanged: (v) { onChanged?.call(v); setState(() {}); }),
      );

  Future<void> _pickDate() async {
    var picked = _date;
    await showPxSheet<void>(context, builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 216,
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.date,
              initialDateTime: _date,
              maximumDate: DateTime.now().add(const Duration(minutes: 1)),
              onDateTimeChanged: (d) => picked = d,
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.xl), child: PxButton('Done', onPressed: () => Navigator.pop(ctx))),
        ]));
    if (mounted) setState(() => _date = DateTime(picked.year, picked.month, picked.day, _date.hour, _date.minute));
  }

  String get _dateLabel {
    final now = DateTime.now();
    if (_date.year == now.year && _date.month == now.month && _date.day == now.day) return 'Today';
    return '${_date.day}/${_date.month}/${_date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final sub = parseRupees(_amount.text) ?? 0;
    final total = _total ?? sub;
    final adjusted = total != sub && sub > 0;
    final ids = _ids;
    // What each person ends up owing, shown as you type.
    Map<String, int>? preview;
    if (total > 0 && ids.isNotEmpty) {
      switch (_how) {
        case _How.equal:
          preview = splitEqual(total, ids);
        case _How.exact:
          final w = {for (final i in ids) i: parseRupees(_vals[i]!.text) ?? 0};
          if (w.values.fold<int>(0, (a, b) => a + b) == sub) preview = distribute(total, w);
        case _How.percent:
          final w = {for (final i in ids) i: parsePercent(_vals[i]!.text) ?? 0};
          if (w.values.fold<int>(0, (a, b) => a + b) == 10000) preview = splitPercent(total, w);
        case _How.shares:
          final w = {for (final i in ids) i: int.tryParse(_vals[i]!.text.trim()) ?? 0};
          if (w.values.any((x) => x > 0)) preview = splitShares(total, w);
      }
    }

    return PxListPage(title: widget.editing == null ? 'New expense' : 'Edit expense', children: [
      PxSection(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: Space.xs), child: PxField(controller: _title, hint: 'What for', filled: false, autofocus: widget.editing == null, onChanged: (_) => setState(() {}))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: Space.xs), child: PxField(controller: _amount, hint: '₹ Amount', number: true, filled: false, onChanged: (_) => setState(_autofill))),
        PxRow(title: 'Discount', trailing: _box(_disc, '0 %')),
        PxRow(title: 'Tax', trailing: _box(_tax, '0 %')),
        if (adjusted) PxRow(title: 'Total', value: rupees(total)),
      ]),
      PxSection(children: [
        PxRow(
          title: 'Paid by',
          value: _name(_payer),
          chevron: true,
          onTap: () => showActions(context, title: 'Paid by', actions: [for (final m in _people) PxAction(_name(m), () => setState(() => _payer = m))]),
        ),
        PxRow(title: 'Date', value: _dateLabel, chevron: true, onTap: _pickDate),
        if (_chapters.isNotEmpty)
          PxRow(
            title: 'Chapter',
            value: _chapters.where((c) => c.id == _ch).map((c) => c.name).firstOrNull ?? 'None',
            chevron: true,
            onTap: () => showActions(context, title: 'Chapter', actions: [
              PxAction('None', () => setState(() => _ch = '')),
              for (final c in _chapters) PxAction(c.name, () => setState(() => _ch = c.id)),
            ]),
          ),
      ]),
      PxSection(header: 'Split between', children: [
        Padding(
          padding: const EdgeInsets.all(Space.m),
          child: CupertinoSlidingSegmentedControl<_How>(
            groupValue: _how,
            children: const {_How.equal: Text('Equal'), _How.exact: Text('Amounts'), _How.percent: Text('%'), _How.shares: Text('Shares')},
            onValueChanged: (v) => setState(() { _how = v ?? _How.equal; _autofill(); }),
          ),
        ),
        for (final m in _people)
          PxRow(
            leading: Icon(_in.contains(m) ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle, color: _in.contains(m) ? c.accent : c.tertiaryLabel),
            title: _name(m),
            subtitle: _how != _How.equal && preview != null && _in.contains(m) ? rupees(preview[m] ?? 0) : null,
            value: _how == _How.equal && preview != null && _in.contains(m) ? rupees(preview[m] ?? 0) : null,
            trailing: _how == _How.equal || !_in.contains(m)
                ? null
                : _box(_vals[m]!, _how == _How.exact ? '₹' : (_how == _How.percent ? '%' : '×'), onChanged: (_) { if (m != _lastId) _autofill(); }),
            onTap: () => setState(() { _in.contains(m) ? _in.remove(m) : _in.add(m); _autofill(); }),
          ),
      ]),
      PxSection(header: 'Category', children: [
        Padding(
          padding: const EdgeInsets.all(Space.m),
          child: Wrap(spacing: Space.s, runSpacing: Space.s, children: [
            for (final e in splitCategories.entries)
              Pressable(
                onTap: () => setState(() => _cat = e.key),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 6),
                  decoration: BoxDecoration(color: (_cat ?? guessCategory(_title.text)) == e.key ? c.accent : c.cell, borderRadius: BorderRadius.circular(100), border: Border.all(color: c.separator, width: 0.5)),
                  child: Text(e.value, style: PxType.footnote.copyWith(color: (_cat ?? guessCategory(_title.text)) == e.key ? c.onAccent : c.label)),
                ),
              ),
          ]),
        ),
      ]),
      if (_error != null) Padding(padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.m), child: Text(_error!, style: PxType.footnote.copyWith(color: c.destructive))),
      Padding(padding: const EdgeInsets.symmetric(horizontal: Space.page), child: PxButton('Save', busy: _busy, onPressed: _save)),
    ]);
  }
}
