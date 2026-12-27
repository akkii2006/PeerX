import 'package:flutter/material.dart';
import 'jetpack_core.dart';
import 'jetpack_maps.dart';
import 'widgets.dart';

/// Choosing how to play the jetpack shooter. [people] are already in; the rest
/// of the six places can be bots. Null if closed.
Future<Map<String, int>?> jetpackSetup(BuildContext context, Map<String, dynamic> last, {required int people, required bool solo}) {
  var o = JetOptions.from(last);
  if (solo) {
    if (o.bots < 1) o = o.copy(bots: 3);
  } else if (o.bots > jetMax - people) {
    o = o.copy(bots: jetMax - people);
  }
  return showModalBottomSheet<Map<String, int>>(
    context: context,
    backgroundColor: const Color(0xFF0E0E12),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => SizedBox(
      height: MediaQuery.of(ctx).size.height * 0.85,
      child: JetSetupBody(start: o, people: people, solo: solo),
    ),
  );
}

class JetSetupBody extends StatefulWidget {
  final JetOptions start;
  final int people;
  final bool solo;
  const JetSetupBody({super.key, required this.start, required this.people, required this.solo});
  @override
  State<JetSetupBody> createState() => _JetSetupBodyState();
}

class _JetSetupBodyState extends State<JetSetupBody> {
  late JetOptions o = widget.start;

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

  @override
  Widget build(BuildContext context) {
    final most = jetMax - widget.people;
    final teams = o.mode >= 1 && o.mode <= 3;
    return SafeArea(
      top: false,
      child: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 8), children: [
            const Text('Jetpack shooter', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
            _head('Mode'),
            _chips([for (var i = 0; i < jetModes.length; i++) (i, jetModes[i])], o.mode, (v) => o = o.copy(mode: v)),
            Padding(padding: const EdgeInsets.fromLTRB(2, 8, 2, 0), child: Text(jetModeHelp[o.mode], style: const TextStyle(color: Colors.white38, fontSize: 13))),
            _head('Map'),
            _chips([(-1, 'Random'), for (var i = 0; i < jetMaps.length; i++) (i, jetMaps[i].name)], o.map, (v) => o = o.copy(map: v)),
            _head('Time limit'),
            _chips([for (final m in jetMinutes) (m, '$m min')], o.minutes, (v) => o = o.copy(minutes: v)),
            _head('Bots'),
            _chips([for (var i = widget.solo ? 1 : 0; i <= most; i++) (i, i == 0 ? 'None' : '$i')], o.bots, (v) => o = o.copy(bots: v)),
            if (o.bots > 0) ...[
              _head('Bot skill'),
              _chips([for (var i = 0; i < jetLevels.length; i++) (i, jetLevels[i])], o.level, (v) => o = o.copy(level: v)),
              if (teams && !widget.solo) ...[
                _head('Teams'),
                _chips([(false, 'Mixed'), (true, 'Us against the bots')], o.versusBots, (v) => o = o.copy(versusBots: v)),
              ],
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: SizedBox(width: double.infinity, child: gameButton('Play', () => Navigator.pop(context, o.toMap()))),
        ),
      ]),
    );
  }
}
