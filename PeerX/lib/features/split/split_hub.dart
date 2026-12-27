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
import 'insights.dart';
import 'amount_sheet.dart';
import 'split_page.dart';

enum _Tab { owe, owed, insights }

/// One balance between me and someone, in one chat (and chapter).
class _Line {
  final String conv, chatName, person;
  final String? chapter, chapterName;
  final bool isGroup;
  final int paise;
  const _Line({required this.conv, required this.chatName, required this.person, required this.isGroup, required this.paise, this.chapter, this.chapterName});
  String get where => chapterName == null ? chatName : '$chatName · $chapterName';
  String get target => chapter == null ? conv : '$conv#$chapter';
}

/// You > PeerX Pay > PeerX Split: everyone I owe and everyone who owes me,
/// across every chat, with insights.
class SplitHubPage extends StatefulWidget {
  const SplitHubPage({super.key});
  @override
  State<SplitHubPage> createState() => _SplitHubPageState();
}

class _SplitHubPageState extends State<SplitHubPage> {
  final store = SplitStore.instance;
  _Tab _tab = _Tab.owe;
  Map<String, Ledger>? _ledgers;
  final _names = <String, String>{};
  final _groups = <String>{};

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
    final all = await store.all();
    for (final conv in all.keys) {
      final g = await database.groupsDao.getGroup(conv);
      if (g != null) {
        _groups.add(conv);
        _names[conv] = g.name;
      } else {
        _names[conv] = People.instance.nameOf(conv);
      }
    }
    // Hide chats where PeerX Pay is off.
    if (mounted) setState(() => _ledgers = all);
  }

  String _name(String id) => id == store.me ? 'You' : People.instance.nameOf(id);

  /// Balances that involve me, one per chat (the same as the chat's
  /// "Everything" view, so the numbers always match).
  List<_Line> _lines() {
    final out = <_Line>[];
    _ledgers!.forEach((conv, l) {
      for (final d in simplify(l.net())) {
        if (d.from == store.me) out.add(_Line(conv: conv, chatName: _names[conv] ?? '', person: d.to, isGroup: _groups.contains(conv), paise: -d.paise));
        if (d.to == store.me) out.add(_Line(conv: conv, chatName: _names[conv] ?? '', person: d.from, isGroup: _groups.contains(conv), paise: d.paise));
      }
    });
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    if (_ledgers == null) return const PxListPage(title: 'PeerX Split', children: [SizedBox(height: 80), Center(child: CupertinoActivityIndicator())]);
    final lines = _lines();
    final owe = lines.where((x) => x.paise < 0).toList();
    final owed = lines.where((x) => x.paise > 0).toList();
    final oweTotal = owe.fold<int>(0, (a, x) => a - x.paise);
    final owedTotal = owed.fold<int>(0, (a, x) => a + x.paise);

    return PxListPage(title: 'PeerX Split', children: [
      StatPair(
        StatCard(label: 'You owe', value: rupees(oweTotal), sub: '${{for (final x in owe) x.person}.length} people', color: oweTotal > 0 ? c.destructive : c.secondaryLabel),
        StatCard(label: 'Owed to you', value: rupees(owedTotal), sub: '${{for (final x in owed) x.person}.length} people', color: owedTotal > 0 ? c.success : c.secondaryLabel),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.l),
        child: CupertinoSlidingSegmentedControl<_Tab>(
          groupValue: _tab,
          children: const {_Tab.owe: Text('You owe'), _Tab.owed: Text('Owed to you'), _Tab.insights: Text('Insights')},
          onValueChanged: (v) => setState(() => _tab = v ?? _Tab.owe),
        ),
      ),
      ...switch (_tab) {
        _Tab.owe => _people(c, owe, owing: true),
        _Tab.owed => _people(c, owed, owing: false),
        _Tab.insights => _insights(c),
      },
    ]);
  }

  /// One section per person, one row per chat (or chapter) with the action.
  List<Widget> _people(PxColors c, List<_Line> lines, {required bool owing}) {
    if (lines.isEmpty) {
      return [
        const SizedBox(height: Space.xl),
        PxEmptyState(icon: CupertinoIcons.checkmark_seal_fill, title: owing ? 'You owe nobody' : 'Nobody owes you', message: 'All settled.'),
      ];
    }
    final by = <String, List<_Line>>{};
    for (final x in lines) {
      by.putIfAbsent(x.person, () => []).add(x);
    }
    final order = by.keys.toList()..sort((a, b) => by[b]!.fold<int>(0, (s, x) => s + x.paise.abs()).compareTo(by[a]!.fold<int>(0, (s, x) => s + x.paise.abs())));
    return [
      for (final p in order)
        PxSection(
          header: '${_name(p)} · ${rupees(by[p]!.fold<int>(0, (s, x) => s + x.paise.abs()))}',
          children: [
            for (final x in by[p]!)
              PxRow(
                title: x.where,
                subtitle: x.isGroup ? 'Group' : null,
                value: rupees(x.paise.abs()),
                trailing: owing
                    ? _Action('Paid', filled: true, onTap: () => _more(x, owing))
                    : _Action('Nudge', onTap: () async {
                        final err = await store.nudge(x.person, x.paise.abs(), x.where);
                        if (mounted) showToast(context, err ?? 'Nudge sent');
                      }),
                onTap: () => _more(x, owing),
              ),
          ],
        ),
    ];
  }

  void _more(_Line x, bool owing) {
    showActions(context, title: x.where, actions: [
      if (!owing)
        PxAction('Nudge', () async {
          final err = await store.nudge(x.person, x.paise.abs(), x.where);
          if (mounted) showToast(context, err ?? 'Nudge sent');
        }),
      PxAction(owing ? 'Mark as paid' : 'They paid me', () async {
        final r = await askAmount(context, title: owing ? 'How much did you pay?' : 'How much did they pay?', button: owing ? 'Paid' : 'Record', paise: x.paise.abs(), withNote: false);
        if (r == null) return;
        if (owing) {
          await store.markPaid(x.conv, x.person, r.paise, ch: x.chapter ?? '');
          if (mounted) showToast(context, 'Marked as paid');
        } else {
          await store.theyPaid(x.conv, x.person, r.paise, ch: x.chapter ?? '');
        }
      }),
      PxAction('Open ${x.chatName}', () => pushPage(context, SplitPage(conv: x.conv, isGroup: x.isGroup, title: x.chatName, chapter: x.chapter))),
    ]);
  }

  List<Widget> _insights(PxColors c) {
    final all = <(String conv, Expense e)>[
      for (final entry in _ledgers!.entries)
        for (final e in entry.value.liveExpenses()) (entry.key, e),
    ];
    if (all.isEmpty) {
      return [const SizedBox(height: Space.xl), const PxEmptyState(icon: CupertinoIcons.chart_bar_alt_fill, title: 'No expenses yet', message: 'Add one in any chat with PeerX Split.')];
    }
    final me = store.me;
    final myShare = all.fold<int>(0, (a, x) => a + (x.$2.shares[me] ?? 0));
    final iPaid = all.where((x) => x.$2.paidBy == me).fold<int>(0, (a, x) => a + x.$2.total);
    final total = all.fold<int>(0, (a, x) => a + x.$2.total);
    final settled = _ledgers!.values.expand((l) => l.settlements.values).where((s) => !s.del && (s.from == me || s.to == me)).toList();

    final months = lastMonths(6);
    int monthShare((int, int) m) => all.where((x) {
          final d = DateTime.fromMillisecondsSinceEpoch(x.$2.ts);
          return d.year == m.$1 && d.month == m.$2;
        }).fold(0, (a, x) => a + (x.$2.shares[me] ?? 0));

    final byCat = <String, int>{};
    for (final x in all) {
      final v = x.$2.shares[me] ?? 0;
      if (v > 0) byCat[x.$2.cat] = (byCat[x.$2.cat] ?? 0) + v;
    }
    final byChat = <String, int>{};
    for (final x in all) {
      byChat[x.$1] = (byChat[x.$1] ?? 0) + x.$2.total;
    }
    List<(String, int)> sorted(Map<String, int> m, String Function(String) label) =>
        [for (final e in (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(6)) (label(e.key), e.value)];

    return [
      StatPair(
        StatCard(label: 'Your share', value: rupees(myShare), sub: 'of ${rupees(total)} spent', color: c.accent),
        StatCard(label: 'You paid', value: rupees(iPaid), sub: '${all.length} expense${all.length == 1 ? '' : 's'}', color: c.label),
      ),
      const InsightHeader('Your share by month'),
      MonthBars(labels: [for (final m in months) monthNames[m.$2 - 1]], a: [for (final m in months) monthShare(m)], colorA: c.accent),
      if (byCat.isNotEmpty) ...[
        const InsightHeader('Your share by category'),
        ShareBars(items: sorted(byCat, (k) => splitCategories[k] ?? 'Other'), color: c.accent),
      ],
      const InsightHeader('Spent by chat'),
      ShareBars(items: sorted(byChat, (k) => _names[k] ?? ''), color: c.success),
      PxSection(header: 'Settled', children: [
        PxRow(title: 'Payments recorded', value: '${settled.length}'),
        PxRow(title: 'You paid back', value: rupees(settled.where((s) => s.from == me).fold(0, (a, s) => a + s.paise))),
        PxRow(title: 'You got back', value: rupees(settled.where((s) => s.to == me).fold(0, (a, s) => a + s.paise))),
      ]),
    ];
  }
}

class _Action extends StatelessWidget {
  final String label;
  final bool filled;
  final VoidCallback onTap;
  const _Action(this.label, {this.filled = false, required this.onTap});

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
