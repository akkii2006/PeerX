import 'core/mail/mail_service.dart';
import 'features/mail/mail_home.dart';
import 'app/open_tabs.dart';
import 'dart:async';
import 'games/nudge.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'core/calls/call_availability.dart';
import 'core/lock/app_lock.dart';
import 'core/diagnostics/error_log.dart';
import 'core/notifications/quick_reply.dart';
import 'core/notifications/sounds.dart';
import 'core/notifications/widget_sync.dart';
import 'core/messages/disappearing.dart';
import 'peerz/pz_store.dart';
import 'peerz/pz_theme.dart' show applyPzBrightness;
import 'design/widgets/keyboard_dismiss.dart';
import 'core/split/split_store.dart';
import 'features/lock/lock_gate.dart';
import 'core/share/incoming_share.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'app/global_events.dart';
import 'app/home_shell.dart';
import 'core/attachments/attachment.dart';
import 'core/attachments/transfer.dart';
import 'features/contacts/requests_page.dart';
import 'core/cloud/cloud_store.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:video_compress/video_compress.dart';
import 'core/chats/open_chat.dart';
import 'features/notify/in_app_banner.dart';
import 'core/auth/auth_store.dart';
import 'core/shield/shield.dart';
import 'core/vpn/vpn.dart';
import 'core/cloud/cloud_apps.dart';
import 'core/web/web_login.dart';
import 'features/web/web_login_pages.dart';
import 'core/badge/badge_service.dart';
import 'core/calls/call_history.dart';
import 'core/calls/native_ring.dart';
import 'core/crypto/local_crypt.dart';
import 'core/identity/identity_service.dart';
import 'core/notes/notes.dart';
import 'core/location/live_location.dart';
import 'core/identity/shared_push_store.dart';
import 'core/notifications/notification_service.dart';
import 'core/notifications/push_service.dart';
import 'core/people/people.dart';
import 'core/people/presence.dart';
import 'core/profile/avatar_store.dart';
import 'core/profile/profile_sharing.dart';
import 'core/messages/scheduled_messages.dart';
import 'core/relay/relay_service.dart';
import 'core/server/server_registry.dart';
import 'core/server/server_sharing.dart';
import 'core/wallet/chain_servers.dart';
import 'core/wallet/wallet_service.dart';
import 'core/server/server_health.dart';
import 'core/settings/app_prefs.dart';
import 'core/settings/settings_service.dart';
import 'data/db/database.dart';
import 'design/glass.dart';
import 'design/theme.dart';
import 'design/tokens.dart';
import 'design/wallpapers/wallpaper.dart';
import 'features/calls/call_banner.dart';
import 'features/chat/chat_page.dart';
import 'features/onboarding/onboarding_page.dart';
import 'firebase_options.dart';
import 'features/chatlinks/chat_links_page.dart';
import 'core/chatlinks/chat_link_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Must be registered early, and as a top-level function.
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  unawaited(SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]));
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // The identity and settings come first: everything else depends on them.
  await IdentityService().init();
  await SettingsService().init();
  AppPrefs.instance.load();
  ErrorLog.instance.start();
  AppLock.instance.start();
  ServerRegistry.instance.load();
  unawaited(PeerZ.instance.load());
  unawaited(_forgetPeerXPay());
  ContactServers.instance.load();
  ChainServers.instance.load();

  // Independent setup, side by side.
  await Future.wait([
    LocalCrypt().init(),
    initAttachmentFolder(),
    AvatarStore.init(),
    Wallpapers.init(),
    GlassQuality.instance.init(),
    NotificationService().init(),
    Sounds.install(),
  ]);
  GlassQuality.instance.setMode(AppPrefs.instance.glass);
  People.instance.start();
  ProfileSharing.instance.start();
  ServerSharing.instance.start();
  CallAvailability.instance.start();
  ScheduledMessages.instance.start();
  Disappearing.instance.start();
  unawaited(WalletService.instance.init());
  Presence.instance.start();
  SharedPushStore.start();

  if (Platform.isAndroid) unawaited(Permission.notification.request());
  PushService().init();
  unawaited(NativeRing.init());
  unawaited(RelayService().connect().catchError((_) {}));

  WidgetsBinding.instance.addObserver(AppLifecycleObserver());
  NotificationService().onNotificationTap = _openConversation;
  InAppBanner.navigator = navigatorKey;
  InAppBanner.openChat = _openConversation;
  RelayService().onForegroundMessage = ({required conversationId, required title, required body, required avatarId, required avatarName, required group}) =>
      InAppBanner.message(conversationId: conversationId, title: title, body: body, avatarId: avatarId, avatarName: avatarName, group: group);
  // Chat links: a banner while the app is open; picked up now and on return.
  ChatLinkService.onIncoming = (chat, text) => InAppBanner.web(
        key: chat.key,
        title: chat.name,
        body: text,
        onTap: () => navigatorKey.currentState?.push(CupertinoPageRoute<void>(builder: (_) => WebChatPage(chat: chat))),
      );
  unawaited(ChatLinkService.instance.resume());
  NotificationService().onNoteTap = _openNote;
  NotificationService().onRequestsTap = _openRequests;
  NotificationService().onPeerZTap = (target) {
    // Whatever PeerX screen is open closes, so PeerZ shows.
    navigatorKey.currentState?.popUntil((r) => r.isFirst);
    PeerZ.instance.target = target;
    PeerZ.instance.openTab.value++;
    unawaited(PeerZ.instance.boot());
  };
  GlobalEvents.start(navigatorKey);
  showGameNudges(navigatorKey);

  runApp(const PeerXApp());
  // Something shared to PeerX from another app opens the "Send to" screen.
  WidgetsBinding.instance.addPostFrameCallback((_) => ShareInbox.instance.start());

  ServerInfo().start();
  cleanupOldTransfers().then((_) => failOrphanedTransfers());
  // An old call log from a test build, if this phone has one.
  unawaited(() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/call_diag.log');
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }());
  database.messagesDao.encryptLegacyRows();
  unawaited(backfillCallHistory());

  QuickReply.start();
  unawaited(PeerZ.instance.boot().then((_) => NotificationService().handlePeerZLaunch()));
  WidgetSync.start(_openConversation);
  final launchReply = await NotificationService().launchReply();
  if (launchReply != null) unawaited(QuickReply.send(launchReply.chat, launchReply.text));
  final launchId = launchReply != null ? null : await NotificationService().launchConversationId();
  if (launchId != null) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _openConversation(launchId));
  }
  if (launchReply == null && launchId == null && await NotificationService().launchedFromRequest()) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _openRequests());
  }
  final launchNote = launchReply != null || launchId != null ? null : await NotificationService().launchNote();
  if (launchNote != null) WidgetsBinding.instance.addPostFrameCallback((_) => _openNote(launchNote));
  unawaited(Notes.sync());
  unawaited(LiveLocation.instance.resume());
  _startCloud();
  BadgeService.sync();
}

final navigatorKey = GlobalKey<NavigatorState>();

/// PeerX Pay was removed: its saved payment ID and settings go, once.
Future<void> _forgetPeerXPay() async {
  final s = SettingsService();
  if (s.rawString('pp_gone') == '1') return;
  for (final k in const ['pp_id', 'pp_name', 'pp_app', 'pp_off', 'pp_theirs', 'pp_on', 'pp_they_off']) {
    await s.remove(k);
  }
  await s.putString('pp_gone', '1');
}

/// PeerX Cloud: log back in with a remembered key, make previews for
/// uploads, and on Android keep going in the background while files go up.
void _startCloud() {
  CloudStore.makePreview = (path, mime) async {
    try {
      if (mime == 'application/pdf') {
        final page = await const MethodChannel('peerx/call').invokeMethod<Uint8List>('pdfThumb', {'path': path, 'size': 360});
        if (page == null) return null;
        return await FlutterImageCompress.compressWithList(page, minWidth: 240, minHeight: 240, quality: 60);
      }
      if (mime.startsWith('video/')) {
        final frame = await VideoCompress.getByteThumbnail(path, quality: 40);
        if (frame == null) return null;
        return await FlutterImageCompress.compressWithList(frame, minWidth: 240, minHeight: 240, quality: 60);
      }
      return await FlutterImageCompress.compressWithFile(path, minWidth: 240, minHeight: 240, quality: 60, keepExif: false);
    } catch (_) {
      return null;
    }
  };
  var shown = false;
  CloudStore.onUploading = (on, left) {
    if (!Platform.isAndroid) return;
    const MethodChannel('peerx/place').invokeMethod('keepUploads', {'on': on}).catchError((_) {});
    if (on) {
      shown = true;
      unawaited(NotificationService().showUploading(left));
    } else if (shown) {
      shown = false;
      unawaited(NotificationService().hideUploading());
    }
  };
  unawaited(CloudStore.instance.start().then((_) => _startMail()));
}

/// PeerX Mail rides on the Cloud account: it starts when Cloud is logged in
/// and goes quiet when it isn't. Nothing of it touches PeerX's identity.
/// Links into the app: peerx://web?c=<the QR's text>, from a computer sign-in
/// page opened on this phone ("Open PeerX").
void _startLinks() {
  const ch = MethodChannel('peerx/links');
  Future<void> take() async {
    final raw = await ch.invokeMethod<String>('take').catchError((_) => null);
    if (raw == null) return;
    final c = Uri.tryParse(raw)?.queryParameters['c'];
    final link = c == null ? null : WebLink.parse(c);
    if (link == null) return;
    void go() {
      final ctx = navigatorKey.currentContext;
      if (ctx == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => go());
        return;
      }
      unawaited(approveWebLogin(ctx, link));
    }
    go();
  }

  ch.setMethodCallHandler((call) async {
    if (call.method == 'link') await take();
  });
  unawaited(take());
}

void _startMail() {
  _startLinks();
  unawaited(AuthStore.instance.start());
  unawaited(Vpn.instance.start()); // first: Shield hands over to it when it's on
  unawaited(Shield.instance.start());
  unawaited(CloudApps.start());
  final mail = MailService.instance;
  MailService.subscribe = (topic, on) async {
    for (var i = 0; i < 4; i++) {
      try {
        on ? await FirebaseMessaging.instance.subscribeToTopic(topic) : await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
        return;
      } catch (_) {
        await Future<void>.delayed(Duration(seconds: 3 << i));
      }
    }
  };
  MailService.playSent = (id) => id.isEmpty || id == 'none' ? null : unawaited(Sounds.preview(id));
  MailService.defaultCloudInBar = () => AppPrefs.instance.b('cloudBeta') && AppPrefs.instance.b('cloudTab');
  NotificationService.onMailTap = _openMail;
  var was = CloudStore.instance.loggedIn;
  CloudStore.instance.addListener(() {
    final now = CloudStore.instance.loggedIn;
    if (now == was) return;
    was = now;
    unawaited(now ? mail.start() : mail.loggedOut());
  });
  unawaited(mail.start());
  // The app icon count follows unread mail too.
  var lastUnread = -1;
  mail.addListener(() {
    final n = mail.unreadTotal;
    if (n == lastUnread) return;
    lastUnread = n;
    BadgeService.sync();
  });
  // Back in the app: new mail counts without opening Mail.
  AppLifecycleListener(onResume: () {
    if (CloudStore.instance.loggedIn) unawaited(mail.start());
    unawaited(Vpn.instance.check());
    unawaited(Shield.instance.refresh());
  });
  // A Mail notification tapped while PeerX was closed or in the background.
  FirebaseMessaging.onMessageOpenedApp.listen((m) {
    if (m.data['pxmail'] != null) _openMail();
  });
  unawaited(FirebaseMessaging.instance.getInitialMessage().then((m) {
    if (m?.data['pxmail'] != null) _openMail();
  }).catchError((_) {}));
}

void _openMail() {
  final state = navigatorKey.currentState;
  if (state == null) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _openMail());
    return;
  }
  state.popUntil((r) => r.isFirst);
  if (MailService.instance.inBottomBar && OpenTabs.mail != null) {
    OpenTabs.mail!();
    return;
  }
  unawaited(state.push(CupertinoPageRoute<void>(builder: (_) => const MailPage())));
}

/// A "wants to connect" notification was tapped: the requests list.
void _openRequests() {
  final state = navigatorKey.currentState;
  if (state == null) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _openRequests());
    return;
  }
  state.popUntil((r) => r.isFirst);
  OpenChats.showChatsTab.value++;
  state.push(CupertinoPageRoute(builder: (_) => const RequestsPage()));
}

/// A reminder's alert was tapped: my own chat, at that reminder.
void _openNote(String messageId) {
  navigatorKey.currentState?.push(CupertinoPageRoute(
    builder: (_) => ChatPage(conversationId: IdentityService().deviceId, focusMessageId: messageId),
  ));
}

/// Opens a chat from a notification or a banner. Already open: stays put.
/// Anything else open is closed first, so chats don't pile up.
Future<void> _openConversation(String conversationId) => openConversationFrom(navigatorKey, conversationId);

Future<void> openConversationFrom(GlobalKey<NavigatorState> nav, String conversationId, {Widget Function(String id, bool group)? page}) async {
  if (OpenChats.isOpen(conversationId)) return;
  final group = await database.groupsDao.getGroup(conversationId);
  if (group == null) {
    final contact = await database.contactsDao.getContact(conversationId);
    if (contact == null || contact.status == 'removed' || contact.status == 'blocked') return;
  }
  var state = nav.currentState;
  // Opened from a notification while the app was starting: wait for it.
  for (var i = 0; state == null && i < 50; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    state = nav.currentState;
  }
  if (state == null) return;
  state.popUntil((r) => r.isFirst);
  OpenChats.showChatsTab.value++;
  unawaited(state.push(CupertinoPageRoute(
    builder: (_) => page?.call(conversationId, group != null) ?? ChatPage(conversationId: conversationId, isGroup: group != null),
  )));
}

class PeerXApp extends StatelessWidget {
  const PeerXApp({super.key});

  @override
  Widget build(BuildContext context) {
    final prefs = AppPrefs.instance;
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) => MaterialApp(
        title: 'PeerX',
        navigatorKey: navigatorKey,
        debugShowCheckedModeBanner: false,
        themeMode: prefs.themeMode,
        theme: buildPxTheme(Brightness.light, prefs.accent, tint: prefs.backgroundTint, fontFamily: const [null, 'serif', 'monospace'][prefs.i('appFont')]),
        darkTheme: buildPxTheme(Brightness.dark, prefs.accent, tint: prefs.backgroundTint, fontFamily: const [null, 'serif', 'monospace'][prefs.i('appFont')]),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          final dark = Theme.of(context).brightness == Brightness.dark;
          applyPzBrightness(Theme.of(context).brightness);
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarContrastEnforced: false,
            ),
            child: MediaQuery(
              // Follow the phone's text size, within limits that keep layouts
              // intact, then apply the app's own text size setting.
              data: media.copyWith(
                boldText: prefs.b('boldUi') || media.boldText,
                textScaler: TextScaler.linear(media.textScaler.scale(1).clamp(0.85, 1.25) * prefs.textScale),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: DefaultTextStyle(
                  style: PxType.body.copyWith(color: Theme.of(context).extension<PxColors>()!.label, decoration: TextDecoration.none),
                  child: KeyboardSwipeDismiss(child: AppLockGate(child: CallBanner(child: child ?? const SizedBox.shrink()))),
                ),
              ),
            ),
          );
        },
        home: const _Root(),
      ),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  @override
  Widget build(BuildContext context) {
    if (!AppPrefs.instance.onboarded) {
      return OnboardingPage(onDone: () => setState(() {}));
    }
    return const HomeShell();
  }
}

class AppLifecycleObserver extends WidgetsBindingObserver {
  static bool isInForeground = true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    isInForeground = state == AppLifecycleState.resumed;
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        // The icon badge must be right before the phone freezes the app.
        BadgeService.sync();
      case AppLifecycleState.paused:
        // Keep the connection a short while (a quick switch back is instant),
        // then leave cleanly so the relay switches to push.
        unawaited(RelayService().leaveSoon());
        PeerZ.instance.suspend();
        ChatLinkService.instance.pause();
        BadgeService.sync();
      case AppLifecycleState.detached:
        unawaited(RelayService().leaveNow());
        PeerZ.instance.suspend();
        BadgeService.sync();
      case AppLifecycleState.resumed:
        // The connection first: everything else can wait a moment.
        RelayService().stayed();
        RelayService().resume();
        unawaited(ChatLinkService.instance.resume());
        WidgetSync.takePending(_openConversation);
        unawaited(GlobalEvents.callBack(navigatorKey));
        // PeerZ catches up a moment later, after the messages waiting for me.
        Timer(const Duration(milliseconds: 1500), () => unawaited(PeerZ.instance.boot()));
        BadgeService.sync();
        ServerInfo().refresh();
        unawaited(WalletService.instance.poke());
      default:
        break;
    }
  }
}
