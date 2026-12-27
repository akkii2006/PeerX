import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../core/identity/identity_service.dart';
import '../../../core/people/people.dart';
import '../../../core/polls/poll.dart';
import '../../../core/polls/polls.dart';
import '../../../core/share/send_shared.dart';
import '../../../data/db/database.dart';
import '../../../design/haptics.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/controls.dart';
import '../../../design/widgets/lists.dart';
import '../../../design/widgets/overlays.dart';

/// A poll in a chat: tap a choice to vote, tap it again to take it back.
class PollCardView extends StatelessWidget {
  final Message message;
  final Poll poll;
  final String chat;
  final bool mine;
  final String? senderName;
  final GlobalKey? cardKey;
  final void Function(GlobalKey key)? onLongPress;
  const PollCardView({super.key, required this.message, required this.poll, required this.chat, required this.mine, this.senderName, this.cardKey, this.onLongPress});

  Future<void> _tap(int i, PollState s) async {
    if (s.ended) return;
    Haptics.tick();
    final me = IdentityService().deviceId;
    final now = s.votes[me] ?? const <int>[];
    final List<int> next;
    if (poll.multi) {
      next = now.contains(i) ? [for (final x in now) if (x != i) x] : [...now, i];
    } else {
      next = now.contains(i) ? const [] : [i];
    }
    await Polls.vote(chat, message.messageId, poll, next);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final key = cardKey ?? GlobalKey();
    return ListenableBuilder(
      listenable: Polls.store,
      builder: (context, _) {
        final s = Polls.store.stateOf(message.messageId);
        final me = IdentityService().deviceId;
        final mineVote = s.votes[me] ?? const <int>[];
        final total = s.voters;
        final top = [for (var i = 0; i < poll.options.length; i++) s.count(i)].fold<int>(0, (a, b) => b > a ? b : a);
        return Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: GestureDetector(
            onLongPress: onLongPress == null
                ? null
                : () {
                    Haptics.lift();
                    onLongPress!(key);
                  },
            child: RepaintBoundary(
              key: key,
              child: Container(
                key: ValueKey('poll-${message.messageId}'),
                width: 280,
                margin: const EdgeInsets.symmetric(vertical: Space.xs, horizontal: Space.xs),
                padding: const EdgeInsets.fromLTRB(Space.m, Space.s + 2, Space.m, Space.s),
                decoration: BoxDecoration(
                  color: c.isDark ? const Color(0xFF1C1C1E) : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: c.separator.withOpacity(0.5), width: 0.5),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  if (senderName != null)
                    Padding(padding: const EdgeInsets.only(bottom: 2), child: Text(senderName!, style: PxType.caption.copyWith(color: c.secondaryLabel, fontWeight: FontWeight.w600))),
                  Row(children: [
                    Icon(CupertinoIcons.chart_bar_alt_fill, size: 16, color: c.accent),
                    const SizedBox(width: 6),
                    Text(s.ended ? 'Poll ended' : (poll.multi ? 'Poll · pick any' : 'Poll'), style: PxType.caption.copyWith(color: c.secondaryLabel, fontWeight: FontWeight.w600)),
                  ]),
                  const SizedBox(height: 4),
                  Text(poll.question, style: PxType.headline.copyWith(color: c.label)),
                  const SizedBox(height: Space.s),
                  for (var i = 0; i < poll.options.length; i++)
                    _Choice(
                      key: ValueKey('poll-opt-$i'),
                      text: poll.options[i],
                      count: s.count(i),
                      share: total == 0 ? 0 : s.count(i) / total,
                      chosen: mineVote.contains(i),
                      leading: s.ended && top > 0 && s.count(i) == top,
                      multi: poll.multi,
                      enabled: !s.ended,
                      onTap: () => _tap(i, s),
                    ),
                  const SizedBox(height: 2),
                  CupertinoButton(
                    key: const ValueKey('poll-results'),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    minSize: 0,
                    onPressed: total == 0 ? null : () => _showResults(context),
                    child: Text(total == 0 ? 'No votes yet' : (total == 1 ? '1 vote · See who' : '$total votes · See who'),
                        style: PxType.footnote.copyWith(color: total == 0 ? c.tertiaryLabel : c.accent, fontWeight: FontWeight.w600)),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }

  void _showResults(BuildContext context) {
    final me = IdentityService().deviceId;
    showPxSheet<void>(context, builder: (ctx) {
      final c = ctx.px;
      final s = Polls.store.stateOf(message.messageId);
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(0, Space.m, 0, Space.xxl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: Text(poll.question, textAlign: TextAlign.center, style: PxType.title3.copyWith(color: c.label)),
          ),
          const SizedBox(height: Space.m),
          for (var i = 0; i < poll.options.length; i++)
            PxSection(
              header: '${poll.options[i]} · ${s.count(i)}',
              children: [
                if (s.votersFor(i).isEmpty)
                  PxRow(title: 'No votes', value: '')
                else
                  for (final v in s.votersFor(i)) PxRow(title: v == me ? 'You' : People.instance.nameOf(v)),
              ],
            ),
        ]),
      );
    });
  }
}

class _Choice extends StatelessWidget {
  final String text;
  final int count;
  final double share;
  final bool chosen, leading, multi, enabled;
  final VoidCallback onTap;
  const _Choice({super.key, required this.text, required this.count, required this.share, required this.chosen, required this.leading, required this.multi, required this.enabled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(
              chosen ? (multi ? CupertinoIcons.checkmark_square_fill : CupertinoIcons.checkmark_circle_fill) : (multi ? CupertinoIcons.square : CupertinoIcons.circle),
              size: 20,
              color: chosen ? c.accent : (enabled ? c.tertiaryLabel : c.separator),
            ),
            const SizedBox(width: Space.s),
            Expanded(child: Text(text, style: PxType.body.copyWith(color: c.label, fontWeight: leading ? FontWeight.w700 : FontWeight.w400))),
            const SizedBox(width: Space.s),
            Text('$count', style: PxType.subhead.copyWith(color: c.secondaryLabel, fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 5),
          Padding(
            padding: const EdgeInsets.only(left: 28),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 6,
                child: Stack(children: [
                  Positioned.fill(child: ColoredBox(color: c.fill)),
                  AnimatedFractionallySizedBox(
                    duration: Motion.normal,
                    curve: Curves.easeOutCubic,
                    widthFactor: share.clamp(0.0, 1.0),
                    heightFactor: 1,
                    alignment: Alignment.centerLeft,
                    child: ColoredBox(color: c.accent),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Write a poll and send it. Returns true if it was sent.
Future<bool> showPollComposer(BuildContext context, String chat) async {
  final sent = await showPxSheet<bool>(context, builder: (ctx) => _PollComposer(chat: chat));
  return sent == true;
}

class _PollComposer extends StatefulWidget {
  final String chat;
  const _PollComposer({required this.chat});

  @override
  State<_PollComposer> createState() => _PollComposerState();
}

class _PollComposerState extends State<_PollComposer> {
  final _question = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()];
  bool _multi = false, _busy = false;
  String? _error;

  @override
  void dispose() {
    _question.dispose();
    for (final o in _options) {
      o.dispose();
    }
    super.dispose();
  }

  Poll? get _poll => Poll.make(_question.text, [for (final o in _options) o.text], multi: _multi);

  void _changed() {
    // A new empty choice appears once the last one is filled in.
    if (_options.last.text.trim().isNotEmpty && _options.length < pollMaxOptions) _options.add(TextEditingController());
    setState(() => _error = null);
  }

  Future<void> _send() async {
    final p = _poll;
    if (p == null) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final err = await sendTextTo(widget.chat, p.encode());
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    Haptics.success();
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    InputDecoration deco(String hint) => InputDecoration(border: InputBorder.none, hintText: hint, hintStyle: PxType.body.copyWith(color: c.tertiaryLabel), counterText: '');
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xxl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('New poll', style: PxType.title2.copyWith(color: c.label)),
          const SizedBox(height: Space.l),
          PxSection(margin: EdgeInsets.zero, children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 2),
              child: TextField(
                key: const ValueKey('poll-question'),
                controller: _question,
                maxLength: pollMaxQuestion,
                minLines: 1,
                maxLines: 3,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                style: PxType.body.copyWith(color: c.label, fontWeight: FontWeight.w600),
                onChanged: (_) => _changed(),
                decoration: deco('Ask a question'),
              ),
            ),
          ]),
          const SizedBox(height: Space.m),
          PxSection(margin: EdgeInsets.zero, children: [
            for (var i = 0; i < _options.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 2),
                child: TextField(
                  key: ValueKey('poll-choice-$i'),
                  controller: _options[i],
                  maxLength: pollMaxOption,
                  textCapitalization: TextCapitalization.sentences,
                  style: PxType.body.copyWith(color: c.label),
                  onChanged: (_) => _changed(),
                  decoration: deco('Choice ${i + 1}'),
                ),
              ),
          ]),
          const SizedBox(height: Space.m),
          PxSection(margin: EdgeInsets.zero, children: [
            PxSwitchRow(title: 'More than one answer', value: _multi, onChanged: (v) => setState(() => _multi = v)),
          ]),
          const SizedBox(height: Space.l),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: Space.s), child: Text(_error!, textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.destructive))),
          PxButton('Send poll', key: const ValueKey('poll-send'), icon: CupertinoIcons.paperplane_fill, busy: _busy, onPressed: _busy || _poll == null ? null : _send),
        ]),
      ),
    );
  }
}
