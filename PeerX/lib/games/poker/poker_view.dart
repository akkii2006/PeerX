import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/settings/settings_service.dart';
import '../app.dart';
import '../core.dart';
import '../store.dart';
import 'poker.dart';
import 'poker_driver.dart';
import 'poker_eval.dart';
import 'poker_play.dart' show holeCards;

const _felt = Color(0xFF1E5A3C), _feltDark = Color(0xFF123A27), _rim = Color(0xFF0F3322), _rimDark = Color(0xFF0A2418);
const _defaultEmoji = ['😂', '😮', '😎', '🔥', '😭', '👏', '🤡', '🙏'];

String _n(int v) {
  final s = v.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return '${v < 0 ? '-' : ''}$b';
}

/// The poker table.
class PokerView extends StatefulWidget {
  final GameCtx<GameState> c;
  const PokerView(this.c, {super.key});
  @override
  State<PokerView> createState() => _PokerViewState();
}

class _PokerViewState extends State<PokerView> {
  Poker get g => widget.c.state as Poker;
  int get me => widget.c.me;
  GameMatch? get match => Games.store.matches.values.where((m) => identical(m.state, g)).firstOrNull;

  Timer? _tick;
  final _turnSince = <String, DateTime>{};
  bool _raising = false;
  double _raiseTo = 0;
  String _pre = ''; // '', 'checkfold', 'callany'
  bool _muteEmoji = false;
  bool _emojiOpen = false;
  final _emojiShown = <int, (String, int, DateTime)>{};
  int _lastEmojiAt = 0;
  List<String> _fav = [..._defaultEmoji];
  int _showOfferHand = -1;

  @override
  void initState() {
    super.initState();
    PokerDriver.instance.start();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() {});
    });
    try {
      final f = jsonDecode(SettingsService().rawString('poker_emoji') ?? '[]') as List;
      if (f.length == 8) _fav = [for (final e in f) '$e'];
    } catch (_) {}
    _muteEmoji = SettingsService().rawString('poker_mute') == '1';
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _move(Map<String, dynamic> m) {
    HapticFeedback.lightImpact();
    widget.c.move({'h': g.hand, ...m});
  }

  String _name(int s) {
    if (g.isBot(s)) return 'Bot ${s - g.humans + 1}';
    if (s == me) return 'You';
    return s < widget.c.names.length ? widget.c.names[s] : 'Player';
  }

  double _turnLeft(int s) {
    if (g.opt.timer <= 0 || g.toAct != s) return 1;
    final key = '${g.hand}/${g.street}/$s/${g.said.length}/${g.currentBet}';
    final since = _turnSince.putIfAbsent(key, DateTime.now);
    final left = 1 - DateTime.now().difference(since).inMilliseconds / (g.opt.timer * 1000);
    return left.clamp(0.0, 1.0);
  }

  List<int>? get _myCards {
    final m = match;
    if (m == null || me < 0) return null;
    return holeCards(g, me, PokerDriver.instance.known(m, g.hand, me));
  }

  // ── Pre-actions: done for you the moment it's your turn ──
  void _maybePre() {
    if (_pre.isEmpty || !widget.c.myTurn) return;
    final need = g.currentBet - (g.committed[me] ?? 0);
    final p = _pre;
    _pre = '';
    if (p == 'checkfold') {
      _move({'k': 'act', 'a': need == 0 ? 'check' : 'fold'});
    } else if (p == 'callany') {
      _move({'k': 'act', 'a': need == 0 ? 'check' : (need >= g.seats[me].chips ? 'allin' : 'call')});
    }
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybePre());
    final dark = Theme.of(context).brightness == Brightness.dark;
    // New reactions float for two seconds.
    for (final e in g.emoji.entries) {
      final had = _emojiShown[e.key];
      if (had == null || had.$2 != e.value.$2) _emojiShown[e.key] = (e.value.$1, e.value.$2, DateTime.now());
    }
    if (g.wonBy == me && g.phase == Phase.end && _showOfferHand != g.hand && g.shown[me] == null) {
      _showOfferHand = g.hand;
      Timer(const Duration(milliseconds: 2600), () {
        if (mounted) setState(() => _showOfferHand = -2);
      });
    }
    return Container(
      color: dark ? Colors.black : const Color(0xFFF2F2F7),
      child: SafeArea(
        top: false,
        child: Column(children: [
          _topLine(dark),
          Expanded(child: LayoutBuilder(builder: (context, box) => _table(box, dark))),
          _bottom(dark),
        ]),
      ),
    );
  }

  Widget _topLine(bool dark) {
    final fg = dark ? Colors.white70 : Colors.black54;
    final status = switch (g.phase) {
      Phase.waiting => 'Starting',
      Phase.shuffle || Phase.lock => 'Shuffling',
      Phase.over => 'Game over',
      _ => 'Blinds ${_n(g.sb)} / ${_n(g.bb)}',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 2),
      child: Row(children: [
        Expanded(child: Text(status, style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w600))),
        IconButton(icon: Icon(CupertinoIcons.ellipsis_circle, color: fg), onPressed: _menu),
      ]),
    );
  }

  // ── The table ──

  Widget _table(BoxConstraints box, bool dark) {
    final w = box.maxWidth, h = box.maxHeight;
    final n = g.seats.length;
    final children = <Widget>[];
    // The felt.
    final feltW = w * 0.78, feltH = h * 0.78;
    children.add(Positioned(
      left: (w - feltW) / 2,
      top: (h - feltH) / 2,
      width: feltW,
      height: feltH,
      child: Container(
        decoration: BoxDecoration(
          color: dark ? _feltDark : _felt,
          borderRadius: BorderRadius.circular(feltW / 2),
          border: Border.all(color: dark ? _rimDark : _rim, width: 8),
        ),
      ),
    ));
    // The middle: the table's cards and the pot.
    children.add(Positioned.fill(child: Center(child: _middle())));
    // Seats around the oval, mine at the bottom.
    final base = me >= 0 ? me : 0;
    for (var i = 0; i < n; i++) {
      final s = (base + i) % n;
      final a = math.pi / 2 + 2 * math.pi * i / n;
      final cx = w / 2 + math.cos(a) * w * 0.40;
      final cy = h / 2 + math.sin(a) * h * 0.42;
      // Kept fully on the table area (my seat, at the bottom, never runs under the bar).
      const seatH = 118.0;
      final top = (cy - 46).clamp(0.0, math.max(0.0, h - seatH)).toDouble();
      final left = (cx - 44).clamp(0.0, math.max(0.0, w - 88)).toDouble();
      children.add(Positioned(left: left, top: top, width: 88, child: _seat(s, s == me)));
      // The bet, between the seat and the middle.
      final bet = g.committed[s] ?? 0;
      if (bet > 0 && g.phase.index >= Phase.shuffle.index && g.phase.index <= Phase.showdown.index) {
        final bx = w / 2 + math.cos(a) * w * 0.24, by = h / 2 + math.sin(a) * h * 0.25;
        children.add(Positioned(left: bx - 30, top: by - 11, width: 60, child: _chipStack(bet)));
      }
      // A reaction above the seat.
      final em = _emojiShown[s];
      if (!_muteEmoji && em != null && DateTime.now().difference(em.$3).inMilliseconds < 2000) {
        final t = DateTime.now().difference(em.$3).inMilliseconds / 2000;
        children.add(Positioned(
          left: cx - 20,
          top: cy - 78 - 18 * t,
          child: Opacity(opacity: t < 0.8 ? 1 : (1 - t) * 5, child: Transform.scale(scale: t < 0.15 ? 0.6 + t * 2.7 : 1, child: Text(em.$1, style: const TextStyle(fontSize: 34)))),
        ));
      }
    }
    // Watchers' reactions rise from the bottom.
    return Stack(clipBehavior: Clip.none, children: children);
  }

  Widget _chipStack(int amount) => Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
        SizedBox(
          width: 14,
          height: 18,
          child: Stack(children: [
            for (var i = 0; i < 3; i++)
              Positioned(bottom: i * 3.0, child: Container(width: 14, height: 6, decoration: BoxDecoration(color: const [Color(0xFFE5E5EA), Color(0xFFFF453A), Color(0xFF0A84FF)][i], borderRadius: BorderRadius.circular(3), border: Border.all(color: Colors.black26, width: 0.5)))),
          ]),
        ),
        const SizedBox(width: 4),
        Flexible(child: Text(_n(amount), overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))),
      ]);

  Widget _middle() {
    final winningCards = <int>{};
    String? line;
    if (g.phase == Phase.end && g.lastWinners.isNotEmpty && !g.voided) {
      final w = g.lastWinners.first;
      line = '${_name(w.$1)} ${w.$1 == me ? 'win' : 'wins'} ${_n(w.$2)}${w.$3.isEmpty ? '' : ' with ${w.$3}'}';
      if (g.lastWinners.length > 1) line = '${g.lastWinners.map((x) => _name(x.$1)).join(' and ')} split the pot';
      for (final x in g.lastWinners) {
        final hole = g.shown[x.$1];
        if (hole != null && hole.length == 2 && g.board.length == 5) winningCards.addAll(bestHand([...hole, ...g.board]).cards);
      }
    }
    if (g.voided) line = 'Hand called off. Chips back';
    final sidePots = _sidePots();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < 5; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: i < g.board.length
                ? _Card(g.board[i], width: 40, dim: winningCards.isNotEmpty && !winningCards.contains(g.board[i]), lift: winningCards.contains(g.board[i]))
                : Container(width: 40, height: 56, decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: Colors.white24, width: 1))),
          ),
      ]),
      const SizedBox(height: 8),
      if (g.phase.index >= Phase.shuffle.index && g.phase.index <= Phase.showdown.index)
        Text('Pot ${_n(g.pot)}', style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
      for (var i = 0; i < sidePots.length; i++) Text('Side pot ${i + 1}  ${_n(sidePots[i])}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
      if (line != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(line, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
        ),
    ]);
  }

  /// Side pots (beyond the main one), from what each has put in.
  List<int> _sidePots() {
    if (g.allIn.isEmpty || g.phase.index > Phase.showdown.index) return const [];
    final levels = {for (final s in g.inHand) g.total[s] ?? 0}.where((x) => x > 0).toList()..sort();
    final pots = <int>[];
    var prev = 0;
    for (final lv in levels) {
      var amount = 0;
      for (final s in g.inHand) {
        amount += math.max(0, math.min(g.total[s] ?? 0, lv) - prev);
      }
      prev = lv;
      if (amount > 0) pots.add(amount);
    }
    return pots.length > 1 ? pots.sublist(1) : const [];
  }

  Widget _seat(int s, bool mine) {
    final st = g.seats[s];
    final acting = g.toAct == s && g.phase == Phase.play;
    final inHand = g.inHand.contains(s) && g.phase.index >= Phase.shuffle.index && g.phase.index <= Phase.end.index;
    final folded = g.folded.contains(s);
    final shown = g.shown[s];
    String? tag;
    if (inHand) {
      if (s == g.dealer) tag = 'D';
      if (s == g.sbSeat) tag = tag == null ? 'SB' : '$tag SB';
      if (s == g.bbSeat) tag = 'BB';
    }
    final state = st.left
        ? 'Left'
        : st.chips == 0 && !inHand
            ? 'Out'
            : folded
                ? 'Fold'
                : g.allIn.contains(s) && inHand
                    ? 'All-in'
                    : g.said[s];
    final initial = _name(s).characters.first.toUpperCase();
    return Opacity(
      opacity: folded || st.left || (st.chips == 0 && !inHand) ? 0.45 : 1,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        // Cards: face down for others, theirs when shown.
        SizedBox(
          height: mine ? 0 : 30,
          child: inHand && !folded && !mine
              ? Row(mainAxisSize: MainAxisSize.min, children: [
                  if (shown != null)
                    for (final c in shown) Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: _Card(c, width: 22))
                  else
                    for (var i = 0; i < 2; i++) const Padding(padding: EdgeInsets.symmetric(horizontal: 1), child: _CardBack(width: 20)),
                ])
              : null,
        ),
        Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          SizedBox(
            width: 46,
            height: 46,
            child: CircularProgressIndicator(value: acting ? _turnLeft(s) : 0, strokeWidth: 2.5, color: const Color(0xFF30D158), backgroundColor: Colors.transparent),
          ),
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: st.bot ? const Color(0xFF636366) : const Color(0xFF0A84FF), shape: BoxShape.circle),
            child: Text(initial, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          if (tag != null)
            Positioned(
              right: -10,
              bottom: -2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(color: tag.startsWith('D') ? Colors.white : const Color(0xFFFFD60A), borderRadius: BorderRadius.circular(6)),
                child: Text(tag, style: const TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.w800)),
              ),
            ),
        ]),
        const SizedBox(height: 2),
        Text(_name(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 3, color: Colors.black54)])),
        Text(_n(st.chips), style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600, shadows: [Shadow(blurRadius: 3, color: Colors.black54)])),
        if (state != null && state.isNotEmpty) Text(state, style: const TextStyle(color: Color(0xFFFFD60A), fontSize: 11, fontWeight: FontWeight.w700)),
      ]),
    );
  }

  // ── The bottom: my cards and what I can do ──

  Widget _bottom(bool dark) {
    final fg = dark ? Colors.white : Colors.black;
    final bg = dark ? const Color(0xFF1C1C1E) : Colors.white;
    if (me < 0) {
      return Container(
        color: bg,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(children: [
          Expanded(child: Text('Watching', style: TextStyle(color: fg, fontWeight: FontWeight.w700))),
          _emojiButton(fg),
        ]),
      );
    }
    final cards = _myCards;
    final inHand = g.inHand.contains(me) && !g.folded.contains(me) && g.phase.index >= Phase.play.index && g.phase.index <= Phase.end.index;
    final st = g.seats[me];
    final children = <Widget>[];
    if (_emojiOpen) children.add(_emojiRow(fg));
    children.add(Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      if (inHand && cards != null) ...[
        for (final c in cards) Padding(padding: const EdgeInsets.only(right: 4), child: _Card(c, width: 50)),
        const SizedBox(width: 8),
        Expanded(child: Text(handLine(cards, g.board), style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 15))),
      ] else if (g.phase == Phase.shuffle || g.phase == Phase.lock || (g.inHand.contains(me) && g.phase == Phase.play && cards == null)) ...[
        Expanded(child: Text('Dealing', style: TextStyle(color: fg.withValues(alpha: 0.6), fontWeight: FontWeight.w600))),
      ] else
        Expanded(child: Text(st.chips == 0 ? (g.canRebuy(me) ? 'Out of chips' : 'Out') : (g.phase == Phase.over ? 'Game over' : ''), style: TextStyle(color: fg, fontWeight: FontWeight.w600))),
      _emojiButton(fg),
    ]));
    // Show after winning without a showdown.
    if (_showOfferHand == g.hand && g.wonBy == me && g.phase == Phase.end && g.shown[me] == null && cards != null) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Text('Show', style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          for (final (label, which) in const [('Left', [0]), ('Right', [1]), ('Both', [0, 1])])
            Padding(padding: const EdgeInsets.only(right: 6), child: _pill(label, () => _showCards(which))),
        ]),
      ));
    }
    if (st.chips == 0 && g.canRebuy(me) && !st.wantsRebuy && g.phase != Phase.over) {
      children.add(Padding(padding: const EdgeInsets.only(top: 8), child: SizedBox(width: double.infinity, child: _button('Rebuy ${_n(g.opt.chips)}', () => _move({'k': 'rebuy'}), primary: true))));
    }
    if (widget.c.myTurn) {
      children.add(_actions(fg));
    } else if (inHand && g.phase == Phase.play && !g.allIn.contains(me)) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Expanded(child: _toggle('Check/Fold', _pre == 'checkfold', () => setState(() => _pre = _pre == 'checkfold' ? '' : 'checkfold'))),
          const SizedBox(width: 8),
          Expanded(child: _toggle('Call any', _pre == 'callany', () => setState(() => _pre = _pre == 'callany' ? '' : 'callany'))),
        ]),
      ));
    }
    return Container(color: bg, padding: const EdgeInsets.fromLTRB(14, 10, 14, 10), child: Column(mainAxisSize: MainAxisSize.min, children: children));
  }

  void _showCards(List<int> which) {
    final m = match;
    if (m == null) return;
    final sec = PokerDriver.instance.known(m, g.hand, me);
    if (sec == null) return;
    final pos = g.holePos(me);
    _move({'k': 'show', 'ky': {for (final i in which) '${pos[i]}': sec.cards[pos[i]]}});
    setState(() => _showOfferHand = -2);
  }

  Widget _actions(Color fg) {
    final have = g.committed[me] ?? 0;
    final chips = g.seats[me].chips;
    final need = math.max(0, g.currentBet - have);
    final maxTo = have + chips;
    final minTo = math.min(maxTo, g.currentBet + g.lastRaise);
    final canRaise = maxTo > g.currentBet && (!g.actedAt.containsKey(me) || g.fullBet > (g.actedAt[me] ?? 0));
    if (_raiseTo < minTo || _raiseTo > maxTo) _raiseTo = minTo.toDouble();
    final pot = g.pot + need;
    final rows = <Widget>[];
    if (_raising && canRaise) {
      int clampTo(num v) => (v.round()).clamp(minTo, maxTo);
      rows.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          for (final (label, to) in [('½ pot', clampTo(g.currentBet + pot / 2)), ('¾ pot', clampTo(g.currentBet + pot * 0.75)), ('Pot', clampTo(g.currentBet + pot)), ('All-in', maxTo)])
            Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: _pill(label, () => setState(() => _raiseTo = to.toDouble())))),
        ]),
      ));
      rows.add(Row(children: [
        Expanded(
          child: Slider(
            value: _raiseTo,
            min: minTo.toDouble(),
            max: math.max(minTo, maxTo).toDouble(),
            activeColor: const Color(0xFF30D158),
            onChanged: maxTo > minTo
                ? (v) {
                    // Rounded to the big blind (or all-in at the top).
                    var r = (v / g.bb).round() * g.bb;
                    if (v >= maxTo - g.bb / 2) r = maxTo;
                    setState(() => _raiseTo = r.clamp(minTo, maxTo).toDouble());
                  }
                : null,
          ),
        ),
        SizedBox(width: 64, child: Text(_n(_raiseTo.round()), textAlign: TextAlign.right, style: TextStyle(color: fg, fontWeight: FontWeight.w800))),
      ]));
      rows.add(Row(children: [
        Expanded(child: _button('Cancel', () => setState(() => _raising = false))),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: _button(_raiseTo.round() >= maxTo ? 'All-in ${_n(maxTo)}' : '${g.currentBet == 0 ? 'Bet' : 'Raise to'} ${_n(_raiseTo.round())}', () {
            final to = _raiseTo.round();
            _move(to >= maxTo ? {'k': 'act', 'a': 'allin'} : {'k': 'act', 'a': 'raise', 'to': to});
            setState(() => _raising = false);
          }, primary: true),
        ),
      ]));
    } else {
      rows.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Expanded(child: _button('Fold', () => _move({'k': 'act', 'a': need == 0 ? 'check' : 'fold'}), danger: need > 0)),
          const SizedBox(width: 8),
          Expanded(
            child: _button(
              need == 0 ? 'Check' : (need >= chips ? 'All-in ${_n(chips)}' : 'Call ${_n(need)}'),
              () => _move({'k': 'act', 'a': need == 0 ? 'check' : (need >= chips ? 'allin' : 'call')}),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: _button(g.currentBet == 0 ? 'Bet' : 'Raise', canRaise ? () => setState(() => _raising = true) : null, primary: true)),
        ]),
      ));
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }

  Widget _button(String label, VoidCallback? onTap, {bool primary = false, bool danger = false}) => SizedBox(
        height: 46,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: primary ? const Color(0xFF30D158) : (danger ? const Color(0xFF3A3A3C) : const Color(0xFF2C2C2E)),
            foregroundColor: primary ? Colors.black : Colors.white,
            disabledBackgroundColor: const Color(0xFF2C2C2E).withValues(alpha: 0.5),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
          onPressed: onTap,
          child: FittedBox(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
        ),
      );

  Widget _pill(String label, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: const Color(0xFF2C2C2E), borderRadius: BorderRadius.circular(100)),
          child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
        ),
      );

  Widget _toggle(String label, bool on, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? const Color(0xFF30D158) : const Color(0xFF2C2C2E), borderRadius: BorderRadius.circular(10)),
          child: Text(label, style: TextStyle(color: on ? Colors.black : Colors.white, fontWeight: FontWeight.w700)),
        ),
      );

  // ── Reactions ──

  Widget _emojiButton(Color fg) => IconButton(
        key: const ValueKey('poker-emoji'),
        icon: Icon(CupertinoIcons.smiley, color: fg),
        onPressed: () => setState(() => _emojiOpen = !_emojiOpen),
      );

  Widget _emojiRow(Color fg) => SizedBox(
        height: 48,
        child: Row(children: [
          for (var i = 0; i < _fav.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => _sendEmoji(_fav[i]),
                onLongPress: () async {
                  final e = await _pickEmoji();
                  if (e == null) return;
                  setState(() => _fav[i] = e);
                  await SettingsService().putString('poker_emoji', jsonEncode(_fav));
                },
                child: Center(child: Text(_fav[i], style: const TextStyle(fontSize: 26))),
              ),
            ),
          IconButton(
            icon: Icon(CupertinoIcons.add, color: fg),
            onPressed: () async {
              final e = await _pickEmoji();
              if (e != null) _sendEmoji(e);
            },
          ),
        ]),
      );

  void _sendEmoji(String e) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastEmojiAt < 2000) return;
    _lastEmojiAt = now;
    if (me >= 0) widget.c.move({'k': 'emo', 'e': e});
    setState(() => _emojiOpen = false);
  }

  /// Any emoji, typed with the phone's emoji keyboard.
  Future<String?> _pickEmoji() async {
    final ctl = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Any emoji'),
        content: TextField(controller: ctl, autofocus: true, maxLength: 8, textAlign: TextAlign.center, style: const TextStyle(fontSize: 30)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, ctl.text.trim().characters.take(2).toString()), child: const Text('OK')),
        ],
      ),
    );
    return v == null || v.isEmpty ? null : v;
  }

  // ── The menu ──

  Future<void> _menu() async {
    final host = me == 0;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (me >= 0 && g.phase != Phase.over)
            ListTile(
              title: Text(g.seats[me].sitOut ? 'Sit back in' : 'Sit out', style: const TextStyle(color: Colors.white)),
              onTap: () {
                Navigator.pop(c);
                _move({'k': 'sit', 'out': !g.seats[me].sitOut});
              },
            ),
          ListTile(
            title: const Text('Hand history', style: TextStyle(color: Colors.white)),
            onTap: () {
              Navigator.pop(c);
              _history();
            },
          ),
          ListTile(
            title: Text(_muteEmoji ? 'Show reactions' : 'Mute reactions', style: const TextStyle(color: Colors.white)),
            onTap: () async {
              Navigator.pop(c);
              setState(() => _muteEmoji = !_muteEmoji);
              await SettingsService().putString('poker_mute', _muteEmoji ? '1' : '0');
            },
          ),
          if (me >= 0 && g.phase != Phase.over && !g.seats[me].left)
            ListTile(
              title: const Text('Leave table', style: TextStyle(color: Color(0xFFFF453A))),
              onTap: () {
                Navigator.pop(c);
                _move({'k': 'leave'});
              },
            ),
          if (host && g.phase != Phase.over)
            ListTile(
              title: const Text('End game', style: TextStyle(color: Color(0xFFFF453A))),
              onTap: () {
                Navigator.pop(c);
                _move({'k': 'end'});
              },
            ),
          if (g.phase == Phase.over || g.seats.any((s) => s.left))
            ListTile(
              title: const Text('Standings', style: TextStyle(color: Colors.white)),
              onTap: () {
                Navigator.pop(c);
                _standings();
              },
            ),
        ]),
      ),
    );
  }

  void _history() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      isScrollControlled: true,
      builder: (c) => SizedBox(
        height: MediaQuery.of(c).size.height * 0.6,
        child: g.history.isEmpty
            ? const Center(child: Text('No hands yet', style: TextStyle(color: Colors.white54)))
            : ListView(padding: const EdgeInsets.all(16), children: [
                for (final r in g.history)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Hand ${r.h}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                      const SizedBox(height: 4),
                      Row(children: [for (final b in r.board) Padding(padding: const EdgeInsets.only(right: 3), child: _Card(b, width: 26))]),
                      const SizedBox(height: 4),
                      for (final w in r.winners)
                        Text('${_name(w.$1)} ${w.$1 == me ? 'won' : 'won'} ${_n(w.$2)}${w.$3.isEmpty ? '' : ' with ${w.$3}'}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    ]),
                  ),
              ]),
      ),
    );
  }

  void _standings() {
    final order = [for (var i = 0; i < g.seats.length; i++) i]..sort((a, b) => g.seats[b].chips.compareTo(g.seats[a].chips));
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Standings', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            for (var i = 0; i < order.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  SizedBox(width: 26, child: Text('${i + 1}', style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.w700))),
                  Expanded(child: Text(_name(order[i]), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
                  Text(_n(g.seats[order[i]].chips), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

/// A card, face up.
class _Card extends StatelessWidget {
  final int c;
  final double width;
  final bool dim, lift;
  const _Card(this.c, {required this.width, this.dim = false, this.lift = false});
  @override
  Widget build(BuildContext context) {
    final color = isRed(c) ? const Color(0xFFE0262C) : const Color(0xFF111111);
    return AnimatedSlide(
      offset: lift ? const Offset(0, -0.12) : Offset.zero,
      duration: const Duration(milliseconds: 250),
      child: TweenAnimationBuilder<double>(
        key: ValueKey(c),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()..rotateY((1 - t) * math.pi / 2),
          child: Opacity(opacity: dim ? 0.45 : 1, child: child),
        ),
        child: Container(
          width: width,
          height: width * 1.4,
          padding: EdgeInsets.all(width * 0.06),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(width * 0.14), border: Border.all(color: Colors.black12, width: 0.5)),
          child: FittedBox(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(rankChars[rankOf(c)], style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 20, height: 1)),
              Text(suitChars[suitOf(c)], style: TextStyle(color: color, fontSize: 20, height: 1.05)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A card, face down.
class _CardBack extends StatelessWidget {
  final double width;
  const _CardBack({required this.width});
  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: width * 1.4,
        decoration: BoxDecoration(color: const Color(0xFF2C3E70), borderRadius: BorderRadius.circular(width * 0.14), border: Border.all(color: Colors.white, width: 1.5)),
      );
}
