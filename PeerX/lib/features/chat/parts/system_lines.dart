import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../core/chats/formatting.dart';
import '../../../core/messages/call_log.dart';
import '../../../core/messages/erase.dart';
import '../../../core/messages/group_events.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/controls.dart';

/// "Today", "Yesterday" or a date, centred between days.
class DayChip extends StatelessWidget {
  final int ms;
  final bool onWallpaper;
  const DayChip({super.key, required this.ms, this.onWallpaper = false});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.m),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 4),
          decoration: onWallpaper
              ? BoxDecoration(color: Colors.black.withOpacity(0.28), borderRadius: BorderRadius.circular(100))
              : null,
          child: Text(
            dayLabel(ms),
            style: PxType.caption.copyWith(
              color: onWallpaper ? Colors.white : c.secondaryLabel,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet centred line: "Sam joined", "You left".
class EventLine extends StatelessWidget {
  final String text;
  final bool onWallpaper;
  const EventLine(this.text, {super.key, this.onWallpaper = false});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s, horizontal: Space.xxxl),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 5),
          decoration: BoxDecoration(
            color: onWallpaper ? Colors.black.withOpacity(0.28) : c.fill,
            borderRadius: BorderRadius.circular(100),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: PxType.footnote.copyWith(color: onWallpaper ? Colors.white : c.secondaryLabel),
          ),
        ),
      ),
    );
  }
}

String groupEventText(GroupEvent e) => e.text;

/// A call in the conversation: tap to call back.
class CallLine extends StatelessWidget {
  final CallLog log;
  final int ms;
  final VoidCallback? onCallBack;
  const CallLine({super.key, required this.log, required this.ms, this.onCallBack});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final bad = log.result == CallResult.missed || log.result == CallResult.failed;
    final icon = log.result == CallResult.missed
        ? CupertinoIcons.phone_down_fill
        : log.outgoing
            ? CupertinoIcons.phone_fill_arrow_up_right
            : CupertinoIcons.phone_fill_arrow_down_left;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s),
      child: Center(
        child: Pressable(
          onTap: onCallBack,
          child: Container(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.l, Space.s),
            decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(100)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: (bad ? c.destructive : c.success).withOpacity(0.16), shape: BoxShape.circle),
                  child: Icon(icon, size: 16, color: bad ? c.destructive : c.success),
                ),
                const SizedBox(width: Space.s + 2),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(log.title, style: PxType.subhead.copyWith(color: bad ? c.destructive : c.label, fontWeight: FontWeight.w600)),
                    Text(
                      [clockTime(context, ms), if (log.detail != null) log.detail!].join(' · '),
                      style: PxType.caption.copyWith(color: c.secondaryLabel),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A request to erase the chat on both phones, with Accept / Decline.
class EraseCard extends StatelessWidget {
  final EraseState state;
  final bool mine;
  final String peerName;
  final void Function(bool accept)? onAnswer;
  const EraseCard({super.key, required this.state, required this.mine, required this.peerName, this.onAnswer});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final status = switch (state) {
      EraseState.pending when mine => 'Waiting for $peerName to answer',
      EraseState.pending => 'Accepting erases every message on both phones',
      EraseState.accepted => 'Chat erased',
      EraseState.declined => 'Declined',
    };
    final canAnswer = !mine && state == EraseState.pending && onAnswer != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s, horizontal: Space.xxl),
      child: Container(
        padding: const EdgeInsets.all(Space.l),
        decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card), border: Border.all(color: c.separator.withOpacity(0.5), width: 0.5)),
        child: Column(
          children: [
            Icon(CupertinoIcons.trash_circle_fill, size: 36, color: c.warning),
            const SizedBox(height: Space.s),
            Text('Erase this chat for both?', style: PxType.headline.copyWith(color: c.label)),
            const SizedBox(height: Space.xs),
            Text(mine ? 'You asked $peerName.' : '$peerName asked you.', style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            const SizedBox(height: Space.m),
            if (canAnswer)
              Row(children: [
                Expanded(child: PxButton('Decline', style: PxButtonStyle.tinted, onPressed: () => onAnswer!(false))),
                const SizedBox(width: Space.s),
                Expanded(child: PxButton('Erase', style: PxButtonStyle.destructive, onPressed: () => onAnswer!(true))),
              ])
            else
              Text(status, textAlign: TextAlign.center, style: PxType.footnote.copyWith(color: c.warning, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

/// "Unread messages" above the first one you haven't seen.
class UnreadDivider extends StatelessWidget {
  const UnreadDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.m),
      child: Row(
        children: [
          Expanded(child: Container(height: 0.5, color: c.accent.withOpacity(0.5))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.m),
            child: Text('Unread messages', style: PxType.caption.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
          ),
          Expanded(child: Container(height: 0.5, color: c.accent.withOpacity(0.5))),
        ],
      ),
    );
  }
}
