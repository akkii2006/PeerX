import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/scheduler.dart' show timeDilation;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../design/glass.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import 'settings_service.dart';

/// How the app looks and feels. Kept on this phone.
class AppPrefs extends ChangeNotifier {
  AppPrefs._();
  static final AppPrefs instance = AppPrefs._();

  static const _key = 'app_prefs_v3';

  // Basics
  ThemeMode themeMode = ThemeMode.system;
  int accentIndex = 0;            // -1 means the custom colour
  int? customAccent;
  double textScale = 1.0;
  bool haptics = true;
  bool typingHaptics = true;
  GlassMode glass = GlassMode.frosted;
  String? defaultWallpaper;
  bool onboarded = false;
  String mood = '';

  // Extra
  int clockMode = 0;              // 0 phone setting, 1 12-hour, 2 24-hour
  bool replySwipeLeft = false;    // false: swipe right
  double bubbleRadius = 18;
  bool bubbleTails = true;
  int? sentColor;                 // overrides your bubbles everywhere
  int? receivedColor;
  int? sentTextColor;             // the text inside your bubbles
  int? receivedTextColor;         // the text inside their bubbles
  double chatTextScale = 1.0;
  bool showBubbleTime = true;
  bool showStatusLabel = true;    // "Delivered" / "Read" under your last message
  bool bigEmoji = true;
  bool groupAvatars = true;
  bool reduceMotion = false;
  bool showPreviews = true;       // message previews in the chat list
  int previewLines = 2;
  double wallpaperDim = 0.18;
  bool capitalise = true;
  String quickEmoji = '\u2764\uFE0F';

  // More
  bool bubblesOff = false;        // no bubbles at all, just text
  double bubbleOpacity = 1.0;
  double bubbleMaxWidth = 0.76;
  int messageSpacing = 1;         // 0 tight, 1 normal, 2 roomy
  int bubblePadding = 1;          // 0 snug, 1 normal, 2 roomy
  int chatFont = 0;               // 0 phone font, 1 serif, 2 mono
  bool boldText = false;
  bool showDayLabels = true;
  bool showSenderNames = true;
  bool showTicks = true;
  int avatarSize = 1;             // chat list: 0 small, 1 medium, 2 large
  bool showOnlineDots = true;
  bool tabLabels = true;
  String composerHint = '';
  bool headerAvatar = true;
  bool headerStatus = true;
  double imageRadius = 16;
  double backgroundTint = 0.0;
  bool callOnSpeaker = false;
  bool typingDots = true;

  // ── More options, kept in one table so adding one is a single line ────────

  static const _defaults = <String, Object>{
    'selfChat': true,
    'liveLocation': false,
    'notesBeta': false,
    'inAppBanners': true,
    'cloudBeta': false,
    'cloudTab': false,
    'cloudIcons': false,
    'cloudSection': 0,
    'notesGrid': false,
    'notesTickedDown': false,
    'callVoice': 0,
    // location (You > Privacy > Location)
    'locKeepAlive': true, 'locLiveActivity': true, 'locViewerActivity': true, 'locRefresh': true,
    'locPrecise': true, 'locEvery': 30.0, 'locMoveM': 20.0, 'locDefaultLen': 1, 'locMaxHours': 0.0,
    'locBattery': 0.0, 'locAskGroups': false, 'locMapPics': true,
    // general
    'cardRadius': 16.0, 'rowSize': 1, 'appFont': 0, 'boldUi': false, 'separators': true,
    'animSpeed': 1.0, 'hapticLevel': 2, 'rotate': false, 'startTab': 0,
    // chat list
    'unreadFirst': false, 'listTime': true, 'youPrefix': true, 'swipeActions': true,
    'pinnedTiles': true, 'filterChips': true, 'searchBar': true, 'badgeDot': false,
    // chat
    'wallpaperBlur': 0.0, 'bubbleGradient': false, 'bubbleShadow': false, 'leftAlign': false,
    'timeOnlyLast': false, 'absoluteDates': false, 'doubleTap': 0, 'sendIcon': 0,
    'composerRadius': 20.0, 'showMic': true, 'composerLines': 6, 'underlineLinks': true,
    'pinnedBar': true, 'colourNames': true,
    // calls
    'callBackdrop': 2, 'ringVibrate': true, 'muteOnStart': false, 'callHaptics': true,
    // photos and files
    'errorLog': true,
    // PeerZ is out of Beta: on unless turned off.
    'pzOn': true, 'peeryOn': false, 'sendBatch': 10, 'recvBatch': 10, 'photoQuality': 1,
    // chat list (more)
    'listDividerFull': false, 'showPinIcon': true, 'showMuteIcon': true, 'unreadBold': true,
    'listNameSize': 16.0, 'listPreviewSize': 15.0, 'groupPrefix': true, 'hideArchivedRow': false,
    'draftLabel': true, 'typingInList': true, 'firstNameOnly': false, 'sortAlpha': false,
    // chat (more)
    'headerNameSize': 17.0, 'showVerifiedBadge': true, 'showMuteHeader': true, 'senderNameSize': 12.0,
    'reactionSize': 15.0, 'showReactionCount': true, 'timeSize': 11.0, 'tickSize': 13.0,
    'linkCards': true, 'quoteLines': 2, 'highlightStrength': 0.16, 'jumpButton': true,
    'unreadDivider': true, 'swipeDistance': 64.0, 'swipeHaptic': true, 'menuReactions': true,
    'menuBlur': 14.0, 'menuDim': 0.25, 'showEditedLabel': true, 'showMarkIcons': true,
    // message box
    'plusButton': true, 'composerOutlined': true, 'composerTextSize': 17.0, 'composerTopBorder': true,
    // calls and info (more)
    'allowCalls': true, 'outgoingCallKit': true, 'composerGap': 8.0, 'composerNavGap': 0.0, 'sheetNavGap': 12.0, 'callAvatarSize': 132.0, 'callRings': true, 'callEncryptedLabel': true, 'bannerColour': 0, 'infoActions': true,
    // look (more)
    'avatarRound': 0.5, 'singleInitial': false, 'toastTop': true, 'toastSeconds': 2.2,
    'sheetCorner': 22.0, 'tabBarCompact': false, 'lastSeenRelative': false, 'amPmLower': false,
    'gameAutoClear': false, 'callsInPhone': false,
    'autoUpdate': true, 'updateMobile': true, 'updateCharging': false, 'updateHours': 1,
  };
  final _x = <String, Object>{};

  /// Whether this phone shows the three Android navigation buttons (the
  /// swipe-up gesture bar leaves a gesture area at the bottom; buttons don't).
  bool threeButtonNav(BuildContext context) {
    final mq = MediaQuery.of(context);
    return Platform.isAndroid && mq.viewPadding.bottom > 0 && mq.systemGestureInsets.bottom == 0;
  }

  /// How much room menus, sheets and pages leave at the bottom, so the three
  /// Android buttons don't cover them: the height of the button bar plus the
  /// extra space set in Settings. Nothing on iPhone or with swipe navigation.
  double bottomGap(BuildContext context) {
    final mq = MediaQuery.of(context);
    if (!Platform.isAndroid || mq.viewInsets.bottom > 0) return 0; // keyboard up: the bar is hidden
    if (!(hasNavGap || threeButtonNav(context))) return 0;
    return mq.viewPadding.bottom + d('sheetNavGap');
  }

  /// How many photos and files are prepared and sent at once (3 to 50).
  int get sendBatch => i('sendBatch').clamp(3, 50);

  /// The same, for full-size originals (HD), which are big: at most 8.
  int get sendBatchHd => sendBatch < 8 ? sendBatch : 8;

  /// How many received files are put together at once (3 to 30).
  int get recvBatch => i('recvBatch').clamp(3, 30);

  /// 0 strong, 1 balanced, 2 light, 3 original.
  int get photoQuality => i('photoQuality').clamp(0, 3);

  /// Whether the person has set the 3-button space themselves.
  bool get hasNavGap => _x.containsKey('composerNavGap');

  /// How far the newest message sits above the text box while the text box is
  /// at the bottom (keyboard closed) on an Android phone with three buttons.
  double get composerNavGap => hasNavGap ? d('composerNavGap') : 50;

  bool b(String k) => (_x[k] ?? _defaults[k]) as bool;
  double d(String k) => ((_x[k] ?? _defaults[k]) as num).toDouble();
  int i(String k) => ((_x[k] ?? _defaults[k]) as num).toInt();

  void set(String k, Object v) => update(() => _x[k] = v);

  Color get accent => accentIndex < 0 && customAccent != null
      ? Color(customAccent!)
      : accentChoices[accentIndex.clamp(0, accentChoices.length - 1)];

  void load() {
    try {
      final raw = SettingsService().rawString(_key) ?? SettingsService().rawString('app_prefs_v2');
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        T g<T>(String k, T d) => j[k] is T ? j[k] as T : d;
        double gd(String k, double d) => (j[k] is num) ? (j[k] as num).toDouble() : d;
        themeMode = ThemeMode.values[g<int>('tm', 0).clamp(0, 2)];
        accentIndex = g<int>('ac', 0);
        customAccent = j['ca'] as int?;
        textScale = gd('ts', 1.0).clamp(0.85, 1.3);
        haptics = g('h', true);
        typingHaptics = g('th', true);
        defaultWallpaper = j['wp'] as String?;
        onboarded = g('ob', false);
        mood = g('md', '');
        clockMode = g<int>('ck', 0).clamp(0, 2);
        replySwipeLeft = g('rl', false);
        bubbleRadius = gd('br', 18).clamp(8, 26);
        bubbleTails = g('bt', true);
        sentColor = j['sc'] as int?;
        receivedColor = j['rc'] as int?;
        sentTextColor = j['stc'] as int?;
        receivedTextColor = j['rtc'] as int?;
        chatTextScale = gd('cs', 1.0).clamp(0.85, 1.4);
        showBubbleTime = g('st', true);
        showStatusLabel = g('sl', true);
        bigEmoji = g('be', true);
        groupAvatars = g('ga', true);
        reduceMotion = g('rm', false);
        showPreviews = g('sp', true);
        previewLines = g<int>('pl', 2).clamp(1, 2);
        wallpaperDim = gd('wd', 0.18).clamp(0, 0.7);
        capitalise = g('cp', true);
        quickEmoji = g('qe', '\u2764\uFE0F');
        bubblesOff = g('bo', false);
        bubbleOpacity = gd('bop', 1.0).clamp(0.2, 1.0);
        bubbleMaxWidth = gd('mw', 0.76).clamp(0.55, 0.92);
        messageSpacing = g<int>('ms', 1).clamp(0, 2);
        bubblePadding = g<int>('pd', 1).clamp(0, 2);
        chatFont = g<int>('cf', 0).clamp(0, 2);
        boldText = g('bd', false);
        showDayLabels = g('dl', true);
        showSenderNames = g('sn', true);
        showTicks = g('tk', true);
        avatarSize = g<int>('av', 1).clamp(0, 2);
        showOnlineDots = g('od', true);
        tabLabels = g('tl', true);
        composerHint = g('ch', '');
        headerAvatar = g('ha', true);
        headerStatus = g('hs', true);
        imageRadius = gd('ir', 16).clamp(0, 28);
        backgroundTint = gd('tn', 0.0).clamp(0, 0.14);
        callOnSpeaker = g('cl', false);
        typingDots = g('td', true);
        final x = j['x'];
        _x.clear();
        if (x is Map) {
          x.forEach((k, v) {
            final d = _defaults[k];
            if (d == null || v == null) return;
            if (d is bool && v is bool) _x[k as String] = v;
            if (d is double && v is num) _x[k as String] = v.toDouble();
            if (d is int && v is num) _x[k as String] = v.toInt();
          });
        }
      } else {
        onboarded = SettingsService().displayName.isNotEmpty;
      }
    } catch (_) {}
    Haptics.enabled = haptics;
    Haptics.level = i('hapticLevel');
    timeDilation = 1 / d('animSpeed').clamp(0.4, 2.5);
    try { applyOrientation(); } catch (_) {} // no binding yet in some tests
  }

  /// Upright only, or every way if "Allow rotating the screen" is on.
  void applyOrientation() {
    SystemChrome.setPreferredOrientations(b('rotate') ? DeviceOrientation.values : [DeviceOrientation.portraitUp]).catchError((_) {});
  }

  void _save() {
    SettingsService().putString(_key, jsonEncode({
      'tm': themeMode.index, 'ac': accentIndex, if (customAccent != null) 'ca': customAccent,
      'ts': textScale, 'h': haptics, 'th': typingHaptics,
      if (defaultWallpaper != null) 'wp': defaultWallpaper,
      'ob': onboarded, 'md': mood, 'ck': clockMode, 'rl': replySwipeLeft,
      'br': bubbleRadius, 'bt': bubbleTails,
      if (sentColor != null) 'sc': sentColor, if (receivedColor != null) 'rc': receivedColor,
      if (sentTextColor != null) 'stc': sentTextColor, if (receivedTextColor != null) 'rtc': receivedTextColor,
      'cs': chatTextScale, 'st': showBubbleTime, 'sl': showStatusLabel, 'be': bigEmoji,
      'ga': groupAvatars, 'rm': reduceMotion, 'sp': showPreviews, 'pl': previewLines,
      'wd': wallpaperDim, 'cp': capitalise, 'qe': quickEmoji,
      'bo': bubblesOff, 'bop': bubbleOpacity, 'mw': bubbleMaxWidth, 'ms': messageSpacing,
      'pd': bubblePadding, 'cf': chatFont, 'bd': boldText, 'dl': showDayLabels,
      'sn': showSenderNames, 'tk': showTicks, 'av': avatarSize, 'od': showOnlineDots,
      'tl': tabLabels, 'ch': composerHint, 'ha': headerAvatar, 'hs': headerStatus,
      'ir': imageRadius, 'tn': backgroundTint, 'cl': callOnSpeaker, 'td': typingDots,
      'x': _x,
    }));
    notifyListeners();
  }

  void update(void Function() change) {
    change();
    Haptics.enabled = haptics;
    Haptics.level = i('hapticLevel');
    timeDilation = 1 / d('animSpeed').clamp(0.4, 2.5);
    applyOrientation();
    _save();
  }

  void setThemeMode(ThemeMode m) => update(() => themeMode = m);
  void setAccent(int i) => update(() => accentIndex = i);
  void setCustomAccent(Color c) => update(() {
        customAccent = c.value;
        accentIndex = -1;
      });
  void setTextScale(double v) => update(() => textScale = v);
  void setHaptics(bool v) => update(() => haptics = v);
  void setTypingHaptics(bool v) => update(() => typingHaptics = v);
  void setDefaultWallpaper(String? w) => update(() => defaultWallpaper = w);
  void setOnboarded() => update(() => onboarded = true);
  void setMood(String m) => update(() => mood = m.trim());

  /// Puts every look-and-feel option back to how the app first looked. Your
  /// name, status and picture are not touched.
  void resetAppearance() => update(() {
        themeMode = ThemeMode.system;
        accentIndex = 0;
        customAccent = null;
        textScale = 1.0;
        haptics = true;
        typingHaptics = true;
        defaultWallpaper = null;
        clockMode = 0;
        replySwipeLeft = false;
        bubbleRadius = 18;
        bubbleTails = true;
        sentColor = null;
        receivedColor = null;
        sentTextColor = null;
        receivedTextColor = null;
        chatTextScale = 1.0;
        showBubbleTime = true;
        showStatusLabel = true;
        bigEmoji = true;
        groupAvatars = true;
        reduceMotion = false;
        showPreviews = true;
        previewLines = 2;
        wallpaperDim = 0.18;
        capitalise = true;
        quickEmoji = '\u2764\uFE0F';
        bubblesOff = false;
        bubbleOpacity = 1.0;
        bubbleMaxWidth = 0.76;
        messageSpacing = 1;
        bubblePadding = 1;
        chatFont = 0;
        boldText = false;
        showDayLabels = true;
        showSenderNames = true;
        showTicks = true;
        avatarSize = 1;
        showOnlineDots = true;
        tabLabels = true;
        composerHint = '';
        headerAvatar = true;
        headerStatus = true;
        imageRadius = 16;
        backgroundTint = 0.0;
        callOnSpeaker = false;
        typingDots = true;
        _x.clear();
      });

  // ── Clock ────────────────────────────────────────────────────────────────

  bool get use24h => switch (clockMode) {
        1 => false,
        2 => true,
        _ => ui.PlatformDispatcher.instance.views.isNotEmpty
            ? ui.PlatformDispatcher.instance.views.first.platformDispatcher.alwaysUse24HourFormat
            : false,
      };

  String formatClock(DateTime d) {
    final t = DateFormat(use24h ? 'HH:mm' : 'h:mm a').format(d);
    return !use24h && b('amPmLower') ? t.toLowerCase() : t;
  }
}
