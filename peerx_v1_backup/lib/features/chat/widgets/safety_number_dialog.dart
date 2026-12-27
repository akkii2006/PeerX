import 'package:flutter/material.dart';
import '../../../core/identity/identity_service.dart';
import '../../../core/identity/safety_number.dart';
import '../../../core/relay/relay_service.dart';
import '../../../core/settings/settings_service.dart';
import '../../../data/db/database.dart';
import '../../../shared/theme/app_theme.dart';

/// Shows the safety number for a contact, and lets the person mark it as
/// verified, or deal with a key that changed.
Future<void> showSafetyNumberDialog(
  BuildContext context, {
  required String peerId,
  required String name,
}) async {
  final contact = await database.contactsDao.getContact(peerId);
  if (contact == null || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _SafetyNumberDialog(contact: contact, name: name),
  );
}

class _SafetyNumberDialog extends StatefulWidget {
  final Contact contact;
  final String  name;
  const _SafetyNumberDialog({required this.contact, required this.name});

  @override
  State<_SafetyNumberDialog> createState() => _SafetyNumberDialogState();
}

class _SafetyNumberDialogState extends State<_SafetyNumberDialog> {
  final _settings = SettingsService();
  late String? _pending = _settings.pendingKey(widget.contact.deviceId);
  late String  _trusted = widget.contact.publicKey;

  bool get _haveKey => _trusted != widget.contact.deviceId; // not the placeholder
  bool get _verified => _settings.verifiedKey(widget.contact.deviceId) == _trusted;

  @override
  Widget build(BuildContext context) {
    final changed  = _pending != null;
    final shownKey = _pending ?? _trusted;
    final number   = _haveKey
        ? safetyNumber(IdentityService().publicKey, shownKey).split(' ')
        : const <String>[];

    return AlertDialog(
        scrollable: true,
      backgroundColor: AppTheme.menuRaised,
      title: Text(widget.name),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (changed)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.redAccent.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.redAccent.withOpacity(0.5)),
              ),
              child: const Text(
                'Their security key changed. Only trust it if you can confirm '
                'the new number with them.',
                style: TextStyle(color: Colors.white, fontSize: 13, height: 1.35),
              ),
            ),
          if (!_haveKey)
            const Text('Waiting for their key.',
                style: TextStyle(color: AppTheme.textSecondary))
          else ...[
            const Text('Safety number',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 8,
              children: [
                for (final g in number)
                  Text(g,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontFamily: 'monospace',
                        letterSpacing: 1,
                      )),
              ],
            ),
            if (!changed && _verified) ...[
              const SizedBox(height: 14),
              Row(children: [
                Icon(Icons.verified_user_rounded, color: AppTheme.online, size: 18),
                const SizedBox(width: 8),
                const Text('Verified', style: TextStyle(color: Colors.white)),
              ]),
            ],
          ],
        ],
      ),
      actions: [
        if (changed) ...[
          TextButton(
            onPressed: () async {
              await _settings.setPendingKey(widget.contact.deviceId, null);
              if (mounted) Navigator.pop(context);
            },
            child: const Text('Keep old key'),
          ),
          FilledButton(
            onPressed: () async {
              await RelayService().acceptNewKey(widget.contact.deviceId);
              if (mounted) Navigator.pop(context);
            },
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Trust new key'),
          ),
        ] else ...[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          if (_haveKey)
            FilledButton(
              onPressed: () async {
                await _settings.setVerified(
                  widget.contact.deviceId,
                  _verified ? null : _trusted,
                );
                if (mounted) Navigator.pop(context);
              },
              child: Text(_verified ? 'Remove verification' : 'Mark as verified'),
            ),
        ],
      ],
    );
  }
}
