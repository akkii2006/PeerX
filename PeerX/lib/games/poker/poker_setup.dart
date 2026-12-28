import 'package:flutter/material.dart';
import '../widgets.dart';
import 'poker.dart';

/// Choosing the table: chips, blinds, timer, rebuys and bots. Null if closed.
Future<Map<String, int>?> pokerSetup(BuildContext context, Map<String, dynamic> last, {required int people, required bool solo}) {
  var o = PokerOptions.from(last);
  if (solo && o.bots < 1) o = PokerOptions.from({...o.toJson(), 'bt': 3});
  return showModalBottomSheet<Map<String, int>>(
    context: context,
    backgroundColor: const Color(0xFF0E0E12),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => SizedBox(
      height: MediaQuery.of(ctx).size.height * 0.85,
      child: _Setup(start: o, people: people, solo: solo),
    ),
  );
}

class _Setup extends StatefulWidget {
  final PokerOptions start;
  final int people;
  final bool solo;
  const _Setup({required this.start, required this.people, required this.solo});
  @override
  State<_Setup> createState() => _SetupState();
}

class _SetupState extends State<_Setup> {
  late int chips = widget.start.chips, sb = widget.start.sb, bb = widget.start.bb, rise = widget.start.riseMinutes, timer = widget.start.timer, rebuys = widget.start.rebuys, bots = widget.start.bots, level = widget.start.botLevel;

  Widget _head(String t) => Padding(padding: const EdgeInsets.fromLTRB(2, 16, 2, 8), child: Text(t, style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.w700, fontSize: 13)));

  Widget _chips<T>(List<(T, String)> all, T now, void Function(T) pick) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (v, label) in all)
          GestureDetector(
            onTap: () => setState(() => pick(v)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(color: v == now ? const Color(0xFF30D158) : const Color(0xFF1C1C22), borderRadius: BorderRadius.circular(100)),
              child: Text(label, style: TextStyle(color: v == now ? Colors.black : Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
            ),
          ),
      ]);

  Future<int?> _custom(String title, int now) async {
    final ctl = TextEditingController(text: '$now');
    final v = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(controller: ctl, keyboardType: TextInputType.number, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, int.tryParse(ctl.text.trim())), child: const Text('Save')),
        ],
      ),
    );
    return v;
  }

  static String _n(int v) => v >= 1000 ? '${v ~/ 1000},${(v % 1000).toString().padLeft(3, '0')}' : '$v';

  @override
  Widget build(BuildContext context) {
    final most = 8 - widget.people;
    const chipChoices = [1000, 5000, 10000];
    const blindChoices = [(5, 10), (10, 20), (25, 50), (50, 100)];
    return SafeArea(
      top: false,
      child: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 8), children: [
            const Text('Poker', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
            _head('Starting chips'),
            _chips<int>([for (final c in chipChoices) (c, _n(c)), (chipChoices.contains(chips) ? -1 : chips, chipChoices.contains(chips) ? 'Custom' : _n(chips))], chips, (v) async {
              if (v == -1 || !chipChoices.contains(v)) {
                final c = await _custom('Starting chips', chips);
                if (c != null && c >= 100) setState(() => chips = c);
              } else {
                chips = v;
              }
            }),
            _head('Blinds'),
            _chips<int>([for (final (s, b) in blindChoices) (b, '$s / $b'), (blindChoices.any((x) => x.$2 == bb) ? -1 : bb, blindChoices.any((x) => x.$2 == bb) ? 'Custom' : '$sb / $bb')], bb, (v) async {
              if (v == -1 || !blindChoices.any((x) => x.$2 == v)) {
                final b = await _custom('Big blind', bb);
                if (b != null && b >= 2) setState(() {
                  bb = b;
                  sb = b ~/ 2;
                });
              } else {
                bb = v;
                sb = blindChoices.firstWhere((x) => x.$2 == v).$1;
              }
            }),
            _head('Blinds go up'),
            _chips<int>(const [(0, 'Never'), (10, 'Every 10 min'), (15, 'Every 15 min'), (20, 'Every 20 min')], rise, (v) => rise = v),
            _head('Time to act'),
            _chips<int>(const [(20, '20 s'), (30, '30 s'), (60, '60 s'), (0, 'No limit')], timer, (v) => timer = v),
            _head('Rebuys'),
            _chips<int>(const [(0, 'Off'), (1, '1'), (3, '3'), (-1, 'Unlimited')], rebuys, (v) => rebuys = v),
            _head('Bots'),
            _chips<int>([for (var i = widget.solo ? 1 : 0; i <= most; i++) (i, i == 0 ? 'None' : '$i')], bots, (v) => bots = v),
            if (bots > 0) ...[
              _head('Bot skill'),
              _chips<int>(const [(1, 'Easy'), (2, 'Normal'), (3, 'Hard')], level, (v) => level = v),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: SizedBox(
            width: double.infinity,
            child: gameButton(widget.solo ? 'Play' : 'Create table', () => Navigator.pop(context, Map<String, int>.from(PokerOptions(chips: chips, sb: sb, bb: bb, riseMinutes: rise, timer: timer, rebuys: rebuys, bots: bots, botLevel: level).toJson()))),
          ),
        ),
      ]),
    );
  }
}
