import 'dart:async';
import 'package:package_info_plus/package_info_plus.dart';
import '../core/calls/call_service.dart';
import '../core/calls/phone_history.dart';
import '../core/update/app_update.dart';
import '../peerz/pz_store.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/cupertino.dart';
import '../core/relay/relay_service.dart';
import '../core/settings/settings_service.dart';
import '../data/db/database.dart';
import '../design/haptics.dart';
import '../design/tokens.dart';
import '../design/widgets/overlays.dart';
import '../features/contacts/requests_page.dart';

/// Things that can happen whatever screen is open: someone asks to connect,
/// or answers your request.
class GlobalEvents {
  static final _subs = <StreamSubscription>[];

  /// A call someone started from the iPhone's Recents.
  static Future<void> callBack(GlobalKey<NavigatorState> nav) async {
    final id = await PhoneHistory.takeCallBack();
    if (id == null) return;
    // The app may still be connecting.
    for (var i = 0; i < 20 && !RelayService().isConnected; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    final err = await CallService().startCall(id);
    final ctx = nav.currentContext;
    if (err != null && ctx != null && ctx.mounted) showToast(ctx, err);
  }

  /// "Updated to build 70", once, the first time a new build opens.
  static Future<void> updated(GlobalKey<NavigatorState> nav) async {
    try {
      final now = (await PackageInfo.fromPlatform()).buildNumber;
      final before = SettingsService().rawString('last_build');
      await SettingsService().putString('last_build', now);
      await AppUpdate.instance.tidy();
      if (before == null || before == now) return;
      await Future<void>.delayed(const Duration(seconds: 2));
      final ctx = nav.currentContext;
      if (ctx != null && ctx.mounted) showToast(ctx, 'Updated to build $now', icon: CupertinoIcons.checkmark_seal_fill);
    } catch (_) {}
  }

  static void start(GlobalKey<NavigatorState> nav) {
    if (_subs.isNotEmpty) return;
    unawaited(PhoneHistory.sync());
    unawaited(callBack(nav));
    unawaited(updated(nav));
    final relay = RelayService();
    _subs.add(relay.onAddRequest.listen((e) async {
      if (await database.requestsDao.isBlocked(e.fromDeviceId)) return;
      await SettingsService().rememberPeerName(e.fromDeviceId, e.displayName);
      await database.requestsDao.insertRequest(PeerRequestsCompanion(
        id: Value(e.requestId),
        fromDeviceId: Value(e.fromDeviceId),
        receivedAt: Value(DateTime.now().millisecondsSinceEpoch),
      ));
      final r = await database.requestsDao.getRequest(e.requestId);
      // Already said yes to them on PeerZ: no need to ask again.
      if (r != null && PeerZ.instance.expectsPeerx(e.fromDeviceId)) {
        await answerRequest(r, accept: true);
        return;
      }
      final ctx = nav.currentContext;
      if (ctx == null || r == null || !ctx.mounted) return;
      Haptics.success();
      showPxSheet<void>(ctx, builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.xxl),
        child: RequestCard(request: r, onDone: () => Navigator.of(sheet).maybePop()),
      ));
    }));
    _subs.add(relay.onAddResponse.listen((e) async {
      final ctx = nav.currentContext;
      if (!e.accepted) {
        if (ctx != null && ctx.mounted) showToast(ctx, 'Your request was declined');
        return;
      }
      // The name they chose for themselves, kept apart from any nickname I give them.
      await SettingsService().rememberPeerName(e.fromDeviceId, e.displayName);
      final picked = await SettingsService().takePendingNickname(e.fromDeviceId);
      final existing = await database.contactsDao.getContact(e.fromDeviceId);
      await database.contactsDao.upsertContact(ContactsCompanion(
        deviceId: Value(e.fromDeviceId),
        publicKey: Value(relay.cachedKey(e.fromDeviceId) ?? e.fromDeviceId),
        nickname: Value(picked ?? existing?.nickname ?? e.displayName),
        status: const Value('active'),
        createdAt: Value(existing?.createdAt ?? DateTime.now().millisecondsSinceEpoch),
      ));
      relay.refreshSubscriptions();
      relay.resendPending(e.fromDeviceId);
      Haptics.success();
      if (ctx != null && ctx.mounted) showToast(ctx, "You're connected with ${picked ?? e.displayName ?? 'them'}", icon: CupertinoIcons.checkmark_seal_fill);
    }));
  }
}
