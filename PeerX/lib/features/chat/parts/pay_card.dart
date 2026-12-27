import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../core/wallet/pay_protocol.dart';
import '../../../core/wallet/rates.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/controls.dart';
import '../../money/wallet_widgets.dart';

/// A payment request or a payment, shown in the chat.
class PayCardView extends StatelessWidget {
  final PayCard card;
  final bool mine;
  final String peerName;
  final VoidCallback? onPay;
  final VoidCallback? onDecline;
  final VoidCallback? onQr;
  final VoidCallback? onCheck; // press and hold: look at the network again
  const PayCardView({super.key, required this.card, required this.mine, required this.peerName, this.onPay, this.onDecline, this.onQr, this.onCheck});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final as = Rates.instance.showAs;
    final who = peerName.isEmpty ? 'They' : peerName;
    final isReq = card.kind == PayKind.request;

    final String title;
    if (isReq) {
      title = mine ? 'You requested' : '$who requested';
    } else {
      title = mine ? 'You paid' : '$who paid you';
    }

    String? status;
    Color statusColor = c.secondaryLabel;
    IconData? statusIcon;
    switch (card.status) {
      case PayStatus.open:
        status = isReq ? (mine ? 'Waiting for $who' : null) : null;
        break;
      case PayStatus.sent:
        status = isReq ? (mine ? 'Payment sent, confirming' : 'You paid, confirming') : (mine ? 'Sent, confirming' : 'Confirming');
        break;
      case PayStatus.done:
        status = isReq ? (mine ? 'Received' : 'Paid') : (mine ? 'Confirmed' : 'Received');
        statusColor = c.success;
        statusIcon = CupertinoIcons.checkmark_circle_fill;
        break;
      case PayStatus.declined:
        status = mine ? 'Declined' : 'You declined';
        statusColor = c.destructive;
        break;
    }
    final canAnswer = isReq && !mine && card.status == PayStatus.open;
    final alt = showAmountAlt(card.coin, card.amount, as);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s, horizontal: Space.xl),
      child: GestureDetector(
        onDoubleTap: isReq && mine && card.status != PayStatus.declined ? onQr : null,
        onLongPress: card.status == PayStatus.sent ? onCheck : null,
        child: Container(
          padding: const EdgeInsets.all(Space.l),
          decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card), border: Border.all(color: c.separator.withOpacity(0.5), width: 0.5)),
          child: Column(children: [
            Row(children: [
              CoinBadge(card.coin, size: 30),
              const SizedBox(width: Space.s),
              Expanded(child: Text(title, style: PxType.subhead.copyWith(color: c.secondaryLabel, fontWeight: FontWeight.w600))),
              if (!card.real) Text('Test', style: PxType.caption.copyWith(color: c.warning, fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: Space.m),
            Text(showAmount(card.coin, card.amount, as), style: PxType.title1.copyWith(color: c.label, fontWeight: FontWeight.w700)),
            if (alt != null) Text(alt, style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            if (card.note.isNotEmpty) ...[
              const SizedBox(height: Space.s),
              Text(card.note, textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.label)),
            ],
            const SizedBox(height: Space.m),
            if (canAnswer)
              Column(children: [
                Row(children: [
                  Expanded(child: PxButton('Decline', style: PxButtonStyle.tinted, onPressed: onDecline)),
                  const SizedBox(width: Space.s),
                  Expanded(child: PxButton('Pay', onPressed: onPay)),
                ]),
                if (onQr != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: Pressable(
                      onTap: onQr,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: Space.xs, horizontal: Space.m),
                        child: Text('Pay from another wallet', style: PxType.footnote.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
              ])
            else if (status != null)
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (statusIcon != null) ...[Icon(statusIcon, size: 16, color: statusColor), const SizedBox(width: 4)],
                Text(status, style: PxType.footnote.copyWith(color: statusColor, fontWeight: FontWeight.w600)),
              ]),
            if (isReq && mine && card.status == PayStatus.open)
              Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text('Double tap for a QR code', style: PxType.caption.copyWith(color: c.tertiaryLabel))),
          ]),
        ),
      ),
    );
  }
}
