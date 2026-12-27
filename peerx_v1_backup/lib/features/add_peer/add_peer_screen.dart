import '../../shared/widgets/wallpaper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/identity/add_link.dart';
import '../../core/identity/identity_service.dart';
import '../../core/relay/relay_service.dart';
import '../../data/db/database.dart';
import '../../shared/theme/app_theme.dart';
import '../../core/settings/settings_service.dart';
import 'scan_screen.dart';
import 'widgets/guided_add_sheet.dart';
import 'widgets/incoming_request_sheet.dart';
import 'package:drift/drift.dart' show Value;

class AddPeerScreen extends StatefulWidget {
  const AddPeerScreen({super.key});

  @override
  State<AddPeerScreen> createState() => _AddPeerScreenState();
}

class _AddPeerScreenState extends State<AddPeerScreen> {
  final _identity    = IdentityService();
  final _relay       = RelayService();

  String get _myId => _identity.deviceId;
  String get _shortId => _myId.substring(0, 8).toUpperCase();

  @override
  void initState() {
    super.initState();
    _listenForRequests();
  }

  void _listenForRequests() {
    _relay.onAddRequest.listen((event) async {
      // Check if blocked
      final blocked = await database.requestsDao.isBlocked(event.fromDeviceId);
      if (blocked) return;

      await SettingsService().rememberPeerName(event.fromDeviceId, event.displayName);

      // Save to DB
      await database.requestsDao.insertRequest(PeerRequestsCompanion(
        id:           Value(event.requestId),
        fromDeviceId: Value(event.fromDeviceId),
        receivedAt:   Value(DateTime.now().millisecondsSinceEpoch),
      ));

      // Show bottom sheet
      if (mounted) {
        showModalBottomSheet(
          context:           context,
          backgroundColor:   Colors.transparent,
          isScrollControlled: true,
          builder:           (_) => IncomingRequestSheet(
            requestId:    event.requestId,
            fromDeviceId: event.fromDeviceId,
            displayName:  event.displayName,
          ),
        );
      }
    });

    _relay.onAddResponse.listen((event) async {
      if (!event.accepted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content:         const Text('Request declined'),
              backgroundColor: AppTheme.menuRaised,
              behavior:        SnackBarBehavior.floating,
              shape:           RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          );
        }
        return;
      }

      // Add as contact: the name you picked in the add flow wins, then the
      // name they announced, then the short ID.
      final picked   = await SettingsService().takePendingNickname(event.fromDeviceId);
      final existing = await database.contactsDao.getContact(event.fromDeviceId);
      await database.contactsDao.upsertContact(ContactsCompanion(
        deviceId:  Value(event.fromDeviceId),
        // Their key came with the response; otherwise key_sync fills it in.
        publicKey: Value(_relay.cachedKey(event.fromDeviceId) ?? event.fromDeviceId),
        // Re-adding someone keeps the name you already gave them.
        nickname:  Value(picked ?? existing?.nickname ?? event.displayName),
        status:    const Value('active'),
        createdAt: Value(existing?.createdAt ?? DateTime.now().millisecondsSinceEpoch),
      ));
      _relay.refreshSubscriptions();
      // Anything they dropped while we were removed goes out again.
      _relay.resendPending(event.fromDeviceId);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:         const Text('Connection established!'),
            backgroundColor: AppTheme.primary,
            behavior:        SnackBarBehavior.floating,
            shape:           RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      }
    });
  }

  /// Opens the camera; a scanned PeerX code sends the request straight away.
  Future<void> _scanQr() async {
    final target = await Navigator.push<AddTarget>(
      context,
      MaterialPageRoute(builder: (_) => const ScanScreen()),
    );
    if (target == null || !mounted) return;

    if (target.deviceId == _myId) {
      _showError('That\'s your own code');
      return;
    }
    final existing = await database.contactsDao.getContact(target.deviceId);
    if (existing != null &&
        (existing.status == 'active' || existing.status == 'saved' || existing.status == 'hidden')) {
      _showError('Already in your contacts');
      return;
    }

    // Use the name from the code; it can be renamed any time.
    final settings = SettingsService();
    if (target.name != null) {
      await settings.setPendingNickname(target.deviceId, target.name!);
    }
    await settings.rememberPeerName(target.deviceId, target.name);
    await _relay.sendAddRequest(target.deviceId);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:         Text('Request sent${target.name == null ? '' : ' to ${target.name}'}'),
          backgroundColor: AppTheme.menuRaised,
          behavior:        SnackBarBehavior.floating,
          shape:           RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
  }

  void _openAddFlow() {
    showModalBottomSheet(
      context:            context,
      backgroundColor:    Colors.transparent,
      isScrollControlled: true,
      builder:            (_) => const GuidedAddSheet(),
    );
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content:         Text(msg),
        backgroundColor: Colors.redAccent,
        behavior:        SnackBarBehavior.floating,
        shape:           RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  void _copyMyId() {
    Clipboard.setData(ClipboardData(text: _myId));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content:         const Text('Your ID copied!'),
        backgroundColor: AppTheme.menuRaised,
        behavior:        SnackBarBehavior.floating,
        shape:           RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffold,
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            backgroundColor: AppTheme.header,
            surfaceTintColor:      Colors.transparent,
            expandedHeight:        120,
            pinned:                true,
            automaticallyImplyLeading: false,
            flexibleSpace:         FlexibleSpaceBar(
              titlePadding:        const EdgeInsets.only(left: 20, bottom: 16),
              title:               Text(
                'Add Peer',
                style: TextStyle(
                  fontSize:     28,
                  fontWeight:   FontWeight.w800,
                  color:        AppTheme.onHeader,
                  letterSpacing: -1,
                ),
              ),
              background: const AppHeaderBackground(),
            ),
          ),

          SliverPadding(
            padding: const EdgeInsets.all(20),
            sliver:  SliverList(
              delegate: SliverChildListDelegate([

                // ── Your ID card ─────────────────────────────────────────

                Container(
                  padding:    const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color:        AppTheme.surfaceCard,
                    borderRadius: BorderRadius.circular(20),
                    border:       Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding:    const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color:        AppTheme.primary.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.fingerprint_rounded,
                              color: AppTheme.primary,
                              size:  20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Text(
                            'Your ID',
                            style: TextStyle(
                              fontSize:   15,
                              fontWeight: FontWeight.w600,
                              color:      Colors.white,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Short ID display
                      Text(
                        _shortId,
                        style: const TextStyle(
                          fontSize:   32,
                          fontWeight: FontWeight.w800,
                          color:      Colors.white,
                          letterSpacing: 2,
                          fontFamily: 'monospace',
                        ),
                      ),
                      const SizedBox(height: 4),

                      // Full ID
                      Text(
                        _myId,
                        style: const TextStyle(
                          fontSize:   11,
                          color:      AppTheme.textMuted,
                          fontFamily: 'monospace',
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Copy button
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _copyMyId,
                          icon:      const Icon(Icons.copy_rounded, size: 16),
                          label:     const Text('Copy my ID'),
                          style:     FilledButton.styleFrom(
                            backgroundColor: AppTheme.button,
                            padding:         const EdgeInsets.symmetric(vertical: 14),
                            shape:           RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),

                      // My QR code: tap to reveal, for someone to scan.
                      Theme(
                        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          childrenPadding: const EdgeInsets.only(top: 4, bottom: 8),
                          iconColor: AppTheme.textSecondary,
                          collapsedIconColor: AppTheme.textSecondary,
                          leading: Icon(Icons.qr_code_2_rounded, color: AppTheme.primary),
                          title: const Text(
                            'My QR code',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          children: [
                            Center(
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: QrImageView(
                                  data: buildAddLink(_myId, SettingsService().displayName),
                                  size: 210,
                                  backgroundColor: Colors.white,
                                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // ── Add someone ──────────────────────────────────────────

                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _openAddFlow,
                    icon:      const Icon(Icons.person_add_alt_1_rounded, size: 20),
                    label:     const Text(
                      'Add someone',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.button,
                      padding:         const EdgeInsets.symmetric(vertical: 16),
                      shape:           RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _scanQr,
                    icon:      const Icon(Icons.qr_code_scanner_rounded, size: 20),
                    label:     const Text(
                      'Scan QR code',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side:            BorderSide(color: AppTheme.border),
                      padding:         const EdgeInsets.symmetric(vertical: 16),
                      shape:           RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 32),

                // ── Pending requests ─────────────────────────────────────

                StreamBuilder<List<PeerRequest>>(
                  stream:  database.requestsDao.watchPendingRequests(),
                  builder: (context, snap) {
                    final requests = snap.data ?? [];
                    if (requests.isEmpty) return const SizedBox.shrink();

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Pending requests',
                              style: TextStyle(
                                fontSize:   15,
                                fontWeight: FontWeight.w600,
                                color:      Colors.white,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding:    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color:        AppTheme.primary,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${requests.length}',
                                style: const TextStyle(
                                  fontSize:   11,
                                  fontWeight: FontWeight.w700,
                                  color:      Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ...requests.map((r) => _RequestTile(request: r)),
                      ],
                    );
                  },
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Request Tile ──────────────────────────────────────────────────────────────

class _RequestTile extends StatelessWidget {
  final PeerRequest request;
  const _RequestTile({required this.request});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin:     const EdgeInsets.only(bottom: 8),
      padding:    const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color:        AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border:       Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Container(
            width:      40,
            height:     40,
            decoration: BoxDecoration(
              color:        AppTheme.primary.withOpacity(0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.person_rounded, color: AppTheme.primary, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              SettingsService().peerName(request.fromDeviceId) ??
                  request.fromDeviceId.substring(0, 8).toUpperCase(),
              style: const TextStyle(
                fontSize:   15,
                fontWeight: FontWeight.w600,
                color:      Colors.white,
                fontFamily: 'monospace',
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              showModalBottomSheet(
                context:            context,
                backgroundColor:    Colors.transparent,
                isScrollControlled: true,
                builder:            (_) => IncomingRequestSheet(
                  requestId:    request.id,
                  fromDeviceId: request.fromDeviceId,
                  displayName:  SettingsService().peerName(request.fromDeviceId),
                ),
              );
            },
            child: const Text('Review'),
          ),
        ],
      ),
    );
  }
}