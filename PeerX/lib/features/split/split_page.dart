import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/pay/pay_protocol.dart';
import '../../core/people/people.dart';
import '../../core/split/split_math.dart';
import '../../core/split/split_store.dart';
import '../../data/db/database.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import 'amount_sheet.dart';
import 'add_expense_page.dart';

/// Shared expenses for one chat: who paid, who owes, and settling up.
class SplitPage extends StatefulWidget {
  final String conv;
  final bool isGroup;
  final String title;
  final String? chapter; // open straight into this chapter
  const SplitPage({super.key, required this.conv, required this.isGroup, required this.title, this.chapter});
  @override
  State<SplitPage> createState() => _SplitPageState();
}

class _SplitPageState extends State<SplitPage> {
  final store = SplitStore.instance;
  Ledger? _l;
  List<String> _members = [];
  String? _who; // only expenses involving this person
  String? _cat; // only this category
  bool _select = false;
  final _picked = <String>{};
  late String? _chapter = widget.chapter; // null: everything

  @override
  void initState() {
    super.initState();
    store.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    store.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final l = await store.ledger(widget.conv);
    final ids = widget.isGroup ? [for (final m in await database.groupsDao.members(widget.conv)) m.deviceId] : [store.me, widget.conv];
    // Group members who turned PeerX off with me are left out.
    if (!ids.contains(store.me)) ids.add(store.me);
    if (mounted) setState(() { _l = l; _members = ids; });
  }

  String _name(String id) => id == store.me ? 'You' : People.instance.nameOf(id);

  List<Expense> _shown(Ledger l) => [
        for (final e in l.liveExpenses(chapter: _chapter))
          if ((_who == null || e.paidBy == _who || (e.shares[_who] ?? 0) > 0) && (_cat == null || e.cat == _cat)) e
      ];

  @override
  Widget build(BuildContext context) {
    final l = _l;
    final c = context.px;
    if (l == null) return PxListPage(title: 'PeerX Split', children: const []);
    if (!l.on) {
      return PxListPage(title: 'PeerX Split', children: [
        const SizedBox(height: Space.xl),
        PxEmptyState(icon: CupertinoIcons.divide_circle_fill, title: 'PeerX Split', message: 'Track who paid and who owes in ${widget.title}.'),
        Padding(padding: const EdgeInsets.all(Space.page), child: PxButton('Turn on', onPressed: () => store.turnOn(widget.conv))),
      ]);
    }
    // A chapter that was deleted on another phone.
    if (_chapter != null && (l.chapters[_chapter]?.del ?? true)) _chapter = null;
    final net = l.net(chapter: _chapter);
    final mine = net[store.me] ?? 0;
    final debts = simplify(net);
    final live = l.liveExpenses(chapter: _chapter);
    final shown = _shown(l);
    final settles = l.settlements.values.where((s) => !s.del && (_chapter == null || s.ch == _chapter)).toList()..sort((a, b) => b.ts.compareTo(a.ts));
    final chapters = l.liveChapters();
    final chapterName = _chapter == null ? null : l.chapters[_chapter]!.name;
    final spent = live.fold<int>(0, (a, e) => a + e.total);
    final myShare = live.fold<int>(0, (a, e) => a + (e.shares[store.me] ?? 0));
    final filtered = _who != null || _cat != null;

    return PxListPage(
      title: chapterName ?? 'PeerX Split',
      actions: [PxIconButton(CupertinoIcons.add, onPressed: () => pushPage(context, AddExpensePage(conv: widget.conv, members: _members, chapter: _chapter ?? '')))],
      children: [
        _ChapterBar(
          chapters: chapters,
          selected: _chapter,
          onSelect: (id) => setState(() { _chapter = id; _who = null; _picked.clear(); _select = false; }),
          onNew: _newChapter,
          onManage: _manageChapter,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
          child: Column(children: [
            Text(mine == 0 ? 'All settled' : (mine > 0 ? 'You are owed' : 'You owe'), style: PxType.subhead.copyWith(color: c.secondaryLabel)),
            if (mine != 0) Text(rupees(mine.abs()), style: PxType.title1.copyWith(color: mine > 0 ? c.success : c.destructive, fontWeight: FontWeight.w700)),
            if (live.isNotEmpty) ...[
              const SizedBox(height: Space.xs),
              Text('Total ${rupees(spent)} · Your share ${rupees(myShare)}', style: PxType.footnote.copyWith(color: c.tertiaryLabel)),
            ],
          ]),
        ),
        if (debts.isNotEmpty)
          PxSection(header: 'Settle up', children: [
            for (final d in debts)
              PxRow(
                title: '${_name(d.from)} ${d.from == store.me ? 'owe' : 'owes'} ${_name(d.to)}',
                value: rupees(d.paise),
                trailing: d.from == store.me
                    ? _Chip('Paid', filled: true, onTap: () => _cash(d))
                    : (d.to == store.me ? _Chip('Nudge', onTap: () => _nudge(d)) : null),
                onTap: d.from == store.me || d.to == store.me ? () => _settle(d) : null,
              ),
          ]),
        if (net.length > 1)
          PxSection(header: 'Balances', children: [
            for (final e in (net.entries.toList()..sort((a, b) => b.value.compareTo(a.value))))
              PxRow(
                title: _name(e.key),
                value: e.value > 0 ? 'is owed ${rupees(e.value)}' : 'owes ${rupees(-e.value)}',
                accentTitle: _who == e.key,
                onTap: () => setState(() => _who = _who == e.key ? null : e.key),
              ),
          ]),
        PxSection(header: filtered ? 'Expenses (filtered)' : 'Expenses', children: [
          if (shown.isEmpty) PxRow(title: live.isEmpty ? 'Nothing yet' : 'No matches', subtitle: live.isEmpty ? 'Tap + to add the first one' : null),
          for (final e in shown)
            PxRow(
              leading: _select ? Icon(_picked.contains(e.id) ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle, color: _picked.contains(e.id) ? c.accent : c.tertiaryLabel) : null,
              title: e.title,
              subtitle: '${_name(e.paidBy)} paid ${rupees(e.total)} · ${splitCategories[e.cat] ?? 'Other'}',
              value: _yours(e),
              chevron: !_select,
              onTap: () => _select ? setState(() => _picked.contains(e.id) ? _picked.remove(e.id) : _picked.add(e.id)) : pushPage(context, ExpensePage(conv: widget.conv, id: e.id, members: _members)),
            ),
        ]),
        if (_select)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
            child: Row(children: [
              Expanded(child: PxButton('Done', style: PxButtonStyle.tinted, onPressed: () => setState(() { _select = false; _picked.clear(); }))),
              const SizedBox(width: Space.s),
              Expanded(child: PxButton(_picked.isEmpty ? 'Delete' : 'Delete ${_picked.length}', style: PxButtonStyle.destructive, onPressed: _picked.isEmpty ? null : () => _deletePicked(live))),
            ]),
          ),
        if (settles.isNotEmpty)
          PxSection(header: 'Payments', children: [
            for (final s in settles)
              PxRow(
                title: '${_name(s.from)} paid ${_name(s.to)}',
                value: rupees(s.paise),
                trailing: s.to == store.me && !s.ok
                    ? CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(44, 32),
                        onPressed: () => store.confirm(widget.conv, s),
                        child: const Text('Got it'),
                      )
                    : (s.ok ? const Icon(CupertinoIcons.checkmark_circle_fill, size: 18, color: Color(0xFF34C759)) : null),
                onTap: () => _undo(s),
              ),
          ]),
        PxSection(children: [
          PxRow(title: 'Filter', value: _filterLabel(), chevron: true, onTap: () => _filter(live)),
          if (live.isNotEmpty && !_select) PxRow(title: 'Select expenses', onTap: () => setState(() => _select = true)),
          PxRow(title: 'Sync', onTap: () async { await store.sync(widget.conv); if (mounted) showToast(context, 'Synced'); }),
        ]),
        PxSection(children: [
          if (debts.isNotEmpty)
            PxRow(
              title: 'Mark everything as settled',
              onTap: () async {
                if (await showConfirm(context, title: 'Mark everything as settled?', message: chapterName == null ? 'Every balance is recorded as paid, for everyone.' : 'Every balance in $chapterName is recorded as paid, for everyone.', confirm: 'Settle')) {
                  await store.settleAll(widget.conv, chapter: _chapter);
                }
              },
            ),
          if (live.isNotEmpty || settles.isNotEmpty)
            PxRow(
              title: chapterName == null ? 'Clear all expenses' : 'Clear this chapter',
              destructive: true,
              onTap: () async {
                if (await showConfirm(context, title: 'Clear everything?', message: chapterName == null ? 'All expenses and payments are removed for everyone.' : 'Everything in $chapterName is removed for everyone.', confirm: 'Clear', destructive: true)) {
                  await store.clearAll(widget.conv, chapter: _chapter);
                }
              },
            ),
          PxRow(title: 'Turn off on this phone', destructive: true, onTap: () => store.turnOff(widget.conv)),
        ]),
      ],
    );
  }

  String? _filterLabel() {
    final parts = [if (_who != null) _name(_who!), if (_cat != null) splitCategories[_cat] ?? 'Other'];
    return parts.isEmpty ? null : parts.join(', ');
  }

  Future<void> _filter(List<Expense> live) async {
    await showActions(context, title: 'Show only', actions: [
      PxAction('Everything', () => setState(() { _who = null; _cat = null; })),
      for (final m in _members) PxAction(_name(m), () => setState(() => _who = m)),
      for (final k in {for (final e in live) e.cat}) PxAction(splitCategories[k] ?? 'Other', () => setState(() => _cat = k)),
    ]);
  }

  String? _yours(Expense e) {
    final owe = e.shares[store.me] ?? 0;
    final lent = e.paidBy == store.me ? e.total - owe : 0;
    if (lent > 0) return '+${rupees(lent)}';
    if (owe > 0 && e.paidBy != store.me) return '-${rupees(owe)}';
    return null;
  }

  Future<void> _deletePicked(List<Expense> live) async {
    final list = live.where((e) => _picked.contains(e.id)).toList();
    if (await showConfirm(context, title: 'Delete ${list.length} expense${list.length == 1 ? '' : 's'}?', message: 'They are removed for everyone.', confirm: 'Delete', destructive: true)) {
      await store.deleteMany(widget.conv, list);
      if (mounted) setState(() { _select = false; _picked.clear(); });
    }
  }

  Future<void> _undo(Settlement s) async {
    if (await showConfirm(context, title: 'Remove this payment?', message: 'The balance goes back to what it was.', confirm: 'Remove', destructive: true)) {
      await store.undoSettlement(widget.conv, s);
    }
  }

  String get _where {
    final ch = _chapter == null ? null : _l?.chapters[_chapter]?.name;
    return ch ?? widget.title;
  }

  String get _note => 'PeerX Split: $_where';

  /// Where a PeerX Pay payment is recorded: the chat, and the chapter.
  String get _target => _chapter == null ? widget.conv : '${widget.conv}#$_chapter';


  Future<void> _newChapter() async {
    final name = await showTextInput(context, title: 'New chapter', message: 'A trip, a flat, an event: its own list and balances.', placeholder: 'Goa trip', confirm: 'Create', maxLength: 40);
    if (name == null || name.trim().isEmpty) return;
    final c = await store.saveChapter(widget.conv, name);
    if (mounted) setState(() => _chapter = c.id);
  }

  Future<void> _manageChapter(Chapter c) async {
    await showActions(context, title: c.name, actions: [
      PxAction('Rename', () async {
        final name = await showTextInput(context, title: 'Rename chapter', initial: c.name, confirm: 'Save', maxLength: 40);
        if (name != null && name.trim().isNotEmpty) await store.saveChapter(widget.conv, name, old: c);
      }),
      PxAction('Delete chapter', () async {
        if (await showConfirm(context, title: 'Delete ${c.name}?', message: 'The chapter and everything in it are removed for everyone.', confirm: 'Delete', destructive: true)) {
          await store.deleteChapter(widget.conv, c);
          if (mounted) setState(() => _chapter = null);
        }
      }, destructive: true),
    ]);
  }

  Future<void> _nudge(Debt d) async {
    final err = await store.nudge(d.from, d.paise, _where);
    if (mounted) showToast(context, err ?? 'Nudge sent');
  }

  /// Any amount up to what is owed counts, so part payments are fine.
  Future<void> _cash(Debt d) async {
    final owe = d.from == store.me;
    final r = await askAmount(context, title: owe ? 'How much did you pay?' : 'How much did they pay?', button: owe ? 'Paid' : 'Record', paise: d.paise, withNote: false);
    if (r == null) return;
    // Paid outside the app: recorded for everyone. They can say "Got it".
    if (owe) {
      await store.markPaid(widget.conv, d.to, r.paise, ch: _chapter ?? '');
      if (mounted) showToast(context, 'Marked as paid');
    } else {
      await store.theyPaid(widget.conv, d.from, r.paise, ch: _chapter ?? '');
    }
  }

  void _settle(Debt d) {
    final owe = d.from == store.me;
    final other = owe ? d.to : d.from;
    showActions(context, title: owe ? 'You owe ${_name(other)} ${rupees(d.paise)}' : '${_name(other)} owes you ${rupees(d.paise)}', actions: [
      PxAction(owe ? 'Mark as paid' : 'They paid me', () => _cash(d)),
      if (!owe) PxAction('Nudge', () => _nudge(d)),
    ]);
  }
}

/// Everything, each chapter, and a button for a new one. Press and hold a
/// chapter to rename or delete it.
class _ChapterBar extends StatelessWidget {
  final List<Chapter> chapters;
  final String? selected;
  final ValueChanged<String?> onSelect;
  final VoidCallback onNew;
  final ValueChanged<Chapter> onManage;
  const _ChapterBar({required this.chapters, required this.selected, required this.onSelect, required this.onNew, required this.onManage});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    Widget chip(String label, bool on, VoidCallback tap, {VoidCallback? hold, IconData? icon}) => GestureDetector(
          onLongPress: hold,
          child: Pressable(
            onTap: tap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: Space.m + 2, vertical: 8),
              decoration: BoxDecoration(
                color: on ? c.accent : c.cell,
                borderRadius: BorderRadius.circular(100),
                border: on ? null : Border.all(color: c.separator, width: 0.5),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[Icon(icon, size: 15, color: on ? c.onAccent : c.accent), const SizedBox(width: 4)],
                Text(label, style: PxType.subhead.copyWith(color: on ? c.onAccent : (icon != null ? c.accent : c.label), fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.l),
      child: SizedBox(
        height: 38,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          children: [
            chip('Everything', selected == null, () => onSelect(null)),
            for (final ch in chapters) ...[
              const SizedBox(width: Space.s),
              chip(ch.name, selected == ch.id, () => onSelect(ch.id), hold: () => onManage(ch)),
            ],
            const SizedBox(width: Space.s),
            chip('Chapter', false, onNew, icon: CupertinoIcons.add),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final bool filled;
  final VoidCallback onTap;
  const _Chip(this.label, {this.filled = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 7),
        decoration: BoxDecoration(color: filled ? c.accent : c.accent.withOpacity(0.14), borderRadius: BorderRadius.circular(100)),
        child: Text(label, style: PxType.subhead.copyWith(color: filled ? c.onAccent : c.accent, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

/// One expense: who paid, what each person owes, edit and delete.
class ExpensePage extends StatelessWidget {
  final String conv;
  final String id;
  final List<String> members;
  const ExpensePage({super.key, required this.conv, required this.id, required this.members});

  @override
  Widget build(BuildContext context) {
    final store = SplitStore.instance;
    String name(String m) => m == store.me ? 'You' : People.instance.nameOf(m);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final e = store.peek(conv)?.expenses[id];
        if (e == null || e.del) return const PxListPage(title: 'Expense', children: []);
        final d = DateTime.fromMillisecondsSinceEpoch(e.ts);
        final c = context.px;
        return PxListPage(title: e.title, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
            child: Column(children: [
              Text(rupees(e.total), style: PxType.title1.copyWith(color: c.label, fontWeight: FontWeight.w700)),
              Text('${name(e.paidBy)} paid · ${splitCategories[e.cat] ?? 'Other'} · ${d.day}/${d.month}/${d.year}', style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            ]),
          ),
          if (e.sub > 0 && e.sub != e.total)
            PxSection(children: [
              PxRow(title: 'Bill', value: rupees(e.sub)),
              if (e.discBp > 0) PxRow(title: 'Discount', value: '${percentText(e.discBp)}%'),
              if (e.taxBp > 0) PxRow(title: 'Tax', value: '${percentText(e.taxBp)}%'),
              PxRow(title: 'Total', value: rupees(e.total)),
            ]),
          PxSection(header: 'Split between', children: [
            for (final x in e.shares.entries.where((x) => x.value > 0)) PxRow(title: name(x.key), value: rupees(x.value)),
          ]),
          PxSection(children: [
            PxRow(title: 'Edit', chevron: true, onTap: () => pushPage(context, AddExpensePage(conv: conv, members: members, editing: e))),
            PxRow(
              title: 'Delete',
              destructive: true,
              onTap: () async {
                if (await showConfirm(context, title: 'Delete this expense?', message: 'It is removed for everyone.', confirm: 'Delete', destructive: true)) {
                  await store.deleteExpense(conv, e);
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
          ]),
        ]);
      },
    );
  }
}
