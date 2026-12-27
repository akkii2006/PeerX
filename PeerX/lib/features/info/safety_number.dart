import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/identity/identity_service.dart';
import '../../core/identity/safety_number.dart';
import '../../core/relay/relay_service.dart';
import '../../core/settings/settings_service.dart';
import '../../data/db/database.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/nav.dart';

Future<void> showSafetyNumber(BuildContext context, {required String peerId, required String name}) async {
  final contact = await database.contactsDao.getContact(peerId);
  if (contact == null || !context.mounted) return;
  await pushPage(context, SafetyNumberPage(contact: contact, name: name));
}

/// The 60-digit number both phones show. If it matches on both, nobody is in
/// the middle. Also where a changed key is accepted or refused.
class SafetyNumberPage extends StatefulWidget {
  final Contact contact;
  final String name;
  const SafetyNumberPage({super.key, required this.contact, required this.name});

  @override
  State<SafetyNumberPage> createState() => _SafetyNumberPageState();
}

class _SafetyNumberPageState extends State<SafetyNumberPage> {
  final _s = SettingsService();
  late String? _pending = _s.pendingKey(widget.contact.deviceId);
  late final String _trusted = widget.contact.publicKey;
  bool get _haveKey => _trusted != widget.contact.deviceId;
  bool get _verified => _s.verifiedKey(widget.contact.deviceId) == _trusted;

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final changed = _pending != null;
    final key = _pending ?? _trusted;
    final number = _haveKey ? safetyNumber(IdentityService().publicKey, key) : '';
    final groups = number.split(' ').where((g) => g.isNotEmpty).toList();
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: const PxTopBar(title: Text('Safety number')),
      extendBodyBehindAppBar: true,
      body: ListView(
        padding: EdgeInsets.fromLTRB(Space.page, MediaQuery.of(context).padding.top + 52 + Space.xxl, Space.page, Space.xxxl),
        children: [
          if (changed)
            Container(
              padding: const EdgeInsets.all(Space.l),
              margin: const EdgeInsets.only(bottom: Space.xl),
              decoration: BoxDecoration(color: c.destructive.withOpacity(0.12), borderRadius: BorderRadius.circular(Radii.card - 6)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(CupertinoIcons.exclamationmark_shield_fill, color: c.destructive),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Text(
                    "${widget.name}'s security key changed. That happens when they reinstall, but it could also mean someone is in the middle. Only trust the new key if the numbers below match on their phone.",
                    style: PxType.subhead.copyWith(color: c.label),
                  ),
                ),
              ]),
            ),
          if (!_haveKey)
            Text('Waiting for their key.', textAlign: TextAlign.center, style: PxType.body.copyWith(color: c.secondaryLabel))
          else ...[
            Center(
              child: Container(
                padding: const EdgeInsets.all(Space.l),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Radii.card)),
                child: QrImageView(data: number.replaceAll(' ', ''), size: 180, backgroundColor: Colors.white),
              ),
            ),
            const SizedBox(height: Space.xxl),
            Container(
              padding: const EdgeInsets.all(Space.xl),
              decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card - 6)),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: Space.xl,
                runSpacing: Space.m,
                children: [
                  for (final g in groups)
                    Text(g, style: PxType.title3.copyWith(color: c.label, fontFeatures: const [FontFeature.tabularFigures()], letterSpacing: 1.5, fontWeight: FontWeight.w500)),
                ],
              ),
            ),
            const SizedBox(height: Space.m),
            Text(
              'Compare these numbers with ${widget.name}, in person or on a call. If they match, your chat is secure.',
              textAlign: TextAlign.center,
              style: PxType.footnote.copyWith(color: c.secondaryLabel),
            ),
            const SizedBox(height: Space.xxl),
            if (changed) ...[
              PxButton('Trust new key', style: PxButtonStyle.destructive, onPressed: () async {
                Haptics.send();
                await RelayService().acceptNewKey(widget.contact.deviceId);
                if (mounted) Navigator.pop(context);
              }),
              const SizedBox(height: Space.s),
              PxButton('Keep the old key', style: PxButtonStyle.plain, onPressed: () async {
                await _s.setPendingKey(widget.contact.deviceId, null);
                if (mounted) Navigator.pop(context);
              }),
            ] else
              PxButton(
                _verified ? 'Clear verification' : 'Mark as verified',
                icon: _verified ? null : CupertinoIcons.checkmark_seal_fill,
                style: _verified ? PxButtonStyle.tinted : PxButtonStyle.filled,
                onPressed: () async {
                  Haptics.success();
                  await _s.setVerified(widget.contact.deviceId, _verified ? null : _trusted);
                  if (mounted) setState(() => _pending = _s.pendingKey(widget.contact.deviceId));
                },
              ),
          ],
        ],
      ),
    );
  }
}
