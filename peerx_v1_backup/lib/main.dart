import 'core/theme/theme_settings.dart';
import 'features/calls/call_banner.dart';
import 'dart:async';
import 'core/calls/native_ring.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:permission_handler/permission_handler.dart';
import 'core/identity/identity_service.dart';
import 'core/relay/relay_service.dart';
import 'core/notifications/notification_service.dart';
import 'core/notifications/push_service.dart';
import 'core/settings/settings_service.dart';
import 'core/badge/badge_service.dart';
import 'core/server/server_health.dart';
import 'core/identity/shared_push_store.dart';
import 'core/attachments/attachment.dart';
import 'core/profile/avatar_store.dart';
import 'core/attachments/transfer.dart';
import 'core/crypto/local_crypt.dart';
import 'data/db/database.dart';
import 'features/chat/chat_screen.dart';
import 'shared/theme/app_theme.dart';
import 'features/home/home_screen.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Must be registered early, and as a top-level function.
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);


  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor:           Colors.transparent,
    statusBarIconBrightness:  Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
  ));

  // Must await, app screens depend on deviceId being set
  await IdentityService().init();
  await SettingsService().init();
  await ThemeSettings().load();
  await LocalCrypt().init(); // key for message text stored on this phone
  await initAttachmentFolder(); // where received photos and files are kept
  await AvatarStore.init(); // pictures you set for contacts
  SharedPushStore.start();

  // Init local notifications
  await NotificationService().init();

  // Request Android notification permission
  if (Platform.isAndroid) {
    await Permission.notification.request();
  }

  // Fire and forget, non-blocking, app works fine without push
  PushService().init();
  unawaited(NativeRing.init());

  // Connect to relay
  try {
    await RelayService().connect();
  } catch (_) {}


  final observer = AppLifecycleObserver();
  WidgetsBinding.instance.addObserver(observer);

  // Tapping a notification opens that conversation.
  NotificationService().onNotificationTap = _openConversation;

  runApp(const PeerXApp());
  ServerInfo().start();
  // Drop leftovers of files that never finished arriving.
  cleanupOldTransfers().then((_) => failOrphanedTransfers());
  // Messages saved before encryption existed get encrypted in the background.
  database.messagesDao.encryptLegacyRows();

  // App launched from a tap on a notification while it was closed.
  final launchId = await NotificationService().launchConversationId();
  if (launchId != null) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _openConversation(launchId));
  }
  BadgeService.sync();
}

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> _openConversation(String conversationId) async {
  final contact = await database.contactsDao.getContact(conversationId);
  if (contact == null) return;
  navigatorKey.currentState?.push(
    MaterialPageRoute(builder: (_) => ChatScreen(contact: contact)),
  );
}

class PeerXApp extends StatefulWidget {
  const PeerXApp({super.key});

  @override
  State<PeerXApp> createState() => _PeerXAppState();
}

class _PeerXAppState extends State<PeerXApp> {
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    ThemeSettings().addListener(_onTheme);
  }

  @override
  void dispose() {
    _refresh?.cancel();
    ThemeSettings().removeListener(_onTheme);
    super.dispose();
  }

  // Colours are read where each widget draws, so after a change every widget
  // is asked to draw again. State (scroll positions, open screens) is kept.
  void _onTheme() {
    setState(() {});
    _refresh?.cancel();
    _refresh = Timer(const Duration(milliseconds: 90), () {
      void visit(Element e) {
        e.markNeedsBuild();
        e.visitChildren(visit);
      }
      WidgetsBinding.instance.rootElement?.visitChildren(visit);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title:                      'PeerX',
      navigatorKey:               navigatorKey,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(
              (media.textScaler.scale(1).clamp(0.85, 1.3)) * ThemeSettings().fontScale,
            ),
          ),
          child: ColoredBox(
            color: ThemeSettings().base,
            child: CallBanner(child: child ?? const SizedBox.shrink()),
          ),
        );
      },
      debugShowCheckedModeBanner: false,
      theme:                      AppTheme.dark(),
      home:                       const HomeScreen(),
    );
  }
}

class AppLifecycleObserver extends WidgetsBindingObserver {
  static bool isInForeground = true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    isInForeground = state == AppLifecycleState.resumed;

    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        // Leave cleanly so contacts see us go offline right away and the
        // relay switches to push for anything that arrives meanwhile.
        RelayService().suspend();
        BadgeService.sync();
        break;
      case AppLifecycleState.resumed:
        RelayService().resume();
        BadgeService.sync();
        ServerInfo().refresh();
        break;
      default:
        break;
    }
  }
}