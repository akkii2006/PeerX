import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../core/pay/pay_protocol.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/controls.dart';
import '../../../design/widgets/px_mark.dart';

/// A PeerX Pay request, shown in the chat.
class PpCardView extends StatelessWidget {
  final PpCard card;
  final bool mine; // I asked for the money
  final String peerName;
  final VoidCallback? onPay;
  final VoidCallback? onDecline;
  final VoidCallback? onReceived;
  final VoidCallback? onPaidElsewhere; // I already paid some other way
  const PpCardView({super.key, required this.card, required this.mine, required this.peerName, this.onPay, this.onDecline, this.onReceived, this.onPaidElsewhere});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final who = peerName.isEmpty ? 'They' : peerName;
    final isPay = card.pay;
    // Who gets the money: whoever asked, or whoever was paid.
    final iAmPayee = isPay ? !mine : mine;
    final title = isPay ? (mine ? 'You paid' : '$who paid you') : (mine ? 'You requested' : '$who requested');
    String? status;
    Color color = c.secondaryLabel;
    IconData? icon;
    switch (card.status) {
      case PpStatus.open:
        status = mine ? 'Waiting for $who' : null;
      case PpStatus.paid:
        status = iAmPayee ? (isPay ? '$who says they paid' : '$who says they paid') : 'Waiting for $who to confirm';
        color = c.warning;
      case PpStatus.done:
        status = iAmPayee ? 'Received' : 'Paid';
        color = c.success;
        icon = CupertinoIcons.checkmark_circle_fill;
      case PpStatus.declined:
        status = mine ? 'Declined' : 'You declined';
        color = c.destructive;
    }
    final canAnswer = !isPay && !mine && card.status == PpStatus.open;
    final canReceive = iAmPayee && card.status == PpStatus.paid;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s, horizontal: Space.xl),
      child: Container(
        padding: const EdgeInsets.all(Space.l),
        decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card), border: Border.all(color: c.separator.withOpacity(0.5), width: 0.5)),
        child: Column(children: [
          Row(children: [
            const PxMarkBadge(box: 28, circle: true),
            const SizedBox(width: Space.s),
            Expanded(child: Text(title, style: PxType.subhead.copyWith(color: c.secondaryLabel, fontWeight: FontWeight.w600))),
            Text('PeerX Pay', style: PxType.caption.copyWith(color: c.tertiaryLabel)),
          ]),
          const SizedBox(height: Space.m),
          Text(rupees(card.paise), style: PxType.title1.copyWith(color: c.label, fontWeight: FontWeight.w700)),
          if (card.note.isNotEmpty) ...[
            const SizedBox(height: Space.s),
            Text(card.note, textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.label)),
          ],
          if (card.status == PpStatus.paid && card.ref.isNotEmpty) ...[
            const SizedBox(height: Space.xs),
            Text('Ref ${card.ref}', style: PxType.caption.copyWith(color: c.secondaryLabel)),
          ],
          const SizedBox(height: Space.m),
          if (canAnswer)
            Column(children: [
              Row(children: [
                Expanded(child: PxButton('Decline', style: PxButtonStyle.destructive, onPressed: onDecline)),
                const SizedBox(width: Space.s),
                Expanded(child: PxButton('Pay', onPressed: onPay)),
              ]),
              const SizedBox(height: Space.s),
              PxButton('Paid', icon: CupertinoIcons.checkmark_circle, style: PxButtonStyle.tinted, onPressed: onPaidElsewhere),
            ])
          else ...[
            if (status != null)
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (icon != null) ...[Icon(icon, size: 16, color: color), const SizedBox(width: 4)],
                Flexible(child: Text(status, style: PxType.footnote.copyWith(color: color, fontWeight: FontWeight.w600))),
              ]),
            if (canReceive)
              Padding(
                padding: const EdgeInsets.only(top: Space.s),
                child: PxButton('I received it', onPressed: onReceived),
              ),
          ],
        ]),
      ),
    );
  }
}
