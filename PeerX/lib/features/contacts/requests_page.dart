import 'package:drift/drift.dart' show Value;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/relay/relay_service.dart';
import '../../core/settings/settings_service.dart';
import '../../data/db/database.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';

/// Accepts a request: tells them, and adds them with the name you picked or
/// the one they gave.
Future<void> answerRequest(PeerRequest r, {required bool accept, String? nickname}) async {
  await RelayService().sendAddResponse(toDeviceId: r.fromDeviceId, requestId: r.id, accepted: accept);
  await database.requestsDao.updateStatus(r.id, accept ? 'accepted' : 'rejected');
  if (!accept) return;
  final existing = await database.contactsDao.getContact(r.fromDeviceId);
  final announced = SettingsService().peerName(r.fromDeviceId);
  await database.contactsDao.upsertContact(ContactsCompanion(
    deviceId: Value(r.fromDeviceId),
    publicKey: Value(RelayService().cachedKey(r.fromDeviceId) ?? r.fromDeviceId),
    nickname: Value((nickname != null && nickname.trim().isNotEmpty) ? nickname.trim() : (existing?.nickname ?? announced)),
    status: const Value('active'),
    createdAt: Value(existing?.createdAt ?? DateTime.now().millisecondsSinceEpoch),
  ));
  RelayService().refreshSubscriptions();
}

Future<void> blockRequest(PeerRequest r) async {
  await database.requestsDao.blockDevice(r.fromDeviceId);
  await database.contactsDao.blockContact(r.fromDeviceId);
  await database.requestsDao.updateStatus(r.id, 'blocked');
}

/// The card for one request, used on the page and when a request arrives.
class RequestCard extends StatefulWidget {
  final PeerRequest request;
  final VoidCallback? onDone;
  const RequestCard({super.key, required this.request, this.onDone});

  @override
  State<RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<RequestCard> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final r = widget.request;
    final announced = SettingsService().peerName(r.fromDeviceId);
    final label = announced ?? r.fromDeviceId.substring(0, 8).toUpperCase();
    return Container(
      padding: const EdgeInsets.all(Space.xl),
      decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card)),
      child: Column(children: [
        PxAvatar(id: r.fromDeviceId, name: label, size: 64),
        const SizedBox(height: Space.m),
        Text(label, style: PxType.title3.copyWith(color: c.label)),
        const SizedBox(height: 2),
        Text('wants to connect with you', style: PxType.subhead.copyWith(color: c.secondaryLabel)),
        const SizedBox(height: Space.xs),
        Text(r.fromDeviceId.substring(0, 8).toUpperCase(), style: PxType.caption.copyWith(color: c.tertiaryLabel, letterSpacing: 1.5)),
        const SizedBox(height: Space.l),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          style: PxType.body.copyWith(color: c.label),
          decoration: InputDecoration(hintText: announced == null ? 'Name them (optional)' : 'Call them "$announced"'),
        ),
        const SizedBox(height: Space.l),
        Row(children: [
          Expanded(child: PxButton('Decline', style: PxButtonStyle.tinted, onPressed: () async {
            await answerRequest(r, accept: false);
            widget.onDone?.call();
          })),
          const SizedBox(width: Space.s),
          Expanded(child: PxButton('Accept', onPressed: () async {
            Haptics.success();
            await answerRequest(r, accept: true, nickname: _name.text);
            if (context.mounted) showToast(context, "You're connected", icon: CupertinoIcons.checkmark_seal_fill);
            widget.onDone?.call();
          })),
        ]),
        CupertinoButton(
          onPressed: () async {
            final ok = await showConfirm(context, title: 'Block $label?', message: "They won't be able to send you requests.", confirm: 'Block', destructive: true);
            if (!ok) return;
            await blockRequest(r);
            widget.onDone?.call();
          },
          child: Text('Block', style: PxType.subhead.copyWith(color: c.destructive)),
        ),
      ]),
    );
  }
}

/// Every request waiting for an answer.
class RequestsPage extends StatelessWidget {
  const RequestsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: const PxTopBar(title: Text('Requests')),
      body: StreamBuilder<List<PeerRequest>>(
        stream: database.requestsDao.watchPendingRequests(),
        builder: (context, snap) {
          final list = snap.data ?? const <PeerRequest>[];
          if (snap.hasData && list.isEmpty) {
            return const PxEmptyState(icon: CupertinoIcons.person_crop_circle_badge_checkmark, title: 'All caught up', message: 'New contact requests show up here.');
          }
          return ListView.separated(
            padding: EdgeInsets.fromLTRB(Space.page, MediaQuery.of(context).padding.top + 52 + Space.l, Space.page, Space.xxxl),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: Space.l),
            itemBuilder: (context, i) => RequestCard(key: ValueKey(list[i].id), request: list[i]),
          );
        },
      ),
    );
  }
}
