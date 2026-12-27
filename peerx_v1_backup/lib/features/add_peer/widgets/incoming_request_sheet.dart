import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/relay/relay_service.dart';
import '../../../data/db/database.dart';
import '../../../shared/theme/app_theme.dart';
import 'package:drift/drift.dart' show Value;

class IncomingRequestSheet extends StatefulWidget {
  final String  requestId;
  final String  fromDeviceId;
  final String? displayName; // what they call themselves

  const IncomingRequestSheet({
    super.key,
    required this.requestId,
    required this.fromDeviceId,
    this.displayName,
  });

  @override
  State<IncomingRequestSheet> createState() => _IncomingRequestSheetState();
}

class _IncomingRequestSheetState extends State<IncomingRequestSheet> {
  late final TextEditingController _nameCtrl;

  String get requestId    => widget.requestId;
  String get fromDeviceId => widget.fromDeviceId;
  String get _shortId     => fromDeviceId.substring(0, 8).toUpperCase();

  @override
  void initState() {
    super.initState();
    // Their chosen name shows as the placeholder and is used if this is left
    // empty.
    _nameCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color:        AppTheme.menu,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        24, 12, 24,
        MediaQuery.of(context).padding.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle
          Container(
            width:      40,
            height:     4,
            decoration: BoxDecoration(
              color:        AppTheme.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 28),

          // Icon
          Container(
            width:      72,
            height:     72,
            decoration: BoxDecoration(
              color:        AppTheme.primary.withOpacity(0.15),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Icon(
              Icons.person_add_rounded,
              color: AppTheme.primary,
              size:  32,
            ),
          ),
          const SizedBox(height: 20),

          const Text(
            'Peer request',
            style: TextStyle(
              fontSize:   22,
              fontWeight: FontWeight.w700,
              color:      Colors.white,
            ),
          ),
          const SizedBox(height: 24),

          // ID card
          Container(
            width:      double.infinity,
            padding:    const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color:        AppTheme.surfaceRaised,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Their ID',
                  style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      _shortId,
                      style: const TextStyle(
                        fontSize:   22,
                        fontWeight: FontWeight.w700,
                        color:      Colors.white,
                        fontFamily: 'monospace',
                        letterSpacing: 1,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon:      const Icon(Icons.copy_rounded, size: 16),
                      color:     AppTheme.textSecondary,
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: fromDeviceId));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content:         const Text('ID copied'),
                            backgroundColor: AppTheme.menuRaised,
                            behavior:        SnackBarBehavior.floating,
                            shape:           RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                Text(
                  fromDeviceId,
                  style: const TextStyle(
                    fontSize:   10,
                    color:      AppTheme.textMuted,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Name them
          TextField(
            controller:         _nameCtrl,
            maxLength:          40,
            textCapitalization: TextCapitalization.words,
            style:              const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              labelText:   'Save as',
              hintText:    widget.displayName,
              counterText: '',
              prefixIcon:  Icon(Icons.badge_outlined, color: AppTheme.textMuted),
            ),
          ),
          const SizedBox(height: 20),

          // Accept button
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => _respond(context, true),
              style:     FilledButton.styleFrom(
                backgroundColor: AppTheme.button,
                padding:         const EdgeInsets.symmetric(vertical: 16),
                shape:           RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text(
                'Accept',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Reject button
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () => _respond(context, false),
              style:     OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side:            BorderSide(color: AppTheme.border),
                padding:         const EdgeInsets.symmetric(vertical: 16),
                shape:           RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text(
                'Decline',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Block button
          TextButton(
            onPressed: () => _block(context),
            style:     TextButton.styleFrom(
              foregroundColor: Colors.redAccent,
            ),
            child: const Text('Block this ID'),
          ),
        ],
      ),
    );
  }

  Future<void> _respond(BuildContext context, bool accepted) async {
    // Read before popping: the controller is disposed with the sheet.
    final typed = _nameCtrl.text.trim();
    Navigator.pop(context);

    await RelayService().sendAddResponse(
      toDeviceId: fromDeviceId,
      requestId:  requestId,
      accepted:   accepted,
    );

    await database.requestsDao.updateStatus(
      requestId,
      accepted ? 'accepted' : 'rejected',
    );

    if (accepted) {
      final existing = await database.contactsDao.getContact(fromDeviceId);
      await database.contactsDao.upsertContact(ContactsCompanion(
        deviceId:  Value(fromDeviceId),
        // Their key arrived with the request; otherwise key_sync fills it in.
        publicKey: Value(RelayService().cachedKey(fromDeviceId) ?? fromDeviceId),
        nickname:  Value(typed.isNotEmpty
            ? typed
            : (existing?.nickname ?? widget.displayName)),
        status:    const Value('active'),
        createdAt: Value(existing?.createdAt ?? DateTime.now().millisecondsSinceEpoch),
      ));
      RelayService().refreshSubscriptions();
    }
  }

  Future<void> _block(BuildContext context) async {
    Navigator.pop(context);
    await database.requestsDao.blockDevice(fromDeviceId);
    await database.contactsDao.blockContact(fromDeviceId);
    await database.requestsDao.updateStatus(requestId, 'blocked');
  }
}