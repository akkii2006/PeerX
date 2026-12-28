import '../location/location_settings.dart';
import 'dart:async';
import '../../core/update/app_update.dart';
import '../../core/calls/phone_history.dart';
import 'dart:io';
import 'package:url_launcher/url_launcher.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter/material.dart';
import 'bottom_bar_page.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/diagnostics/error_log.dart';
import '../../core/notifications/sounds.dart';
import 'permissions_page.dart';
import 'sound_page.dart';
import '../../core/identity/identity_service.dart';
import '../../core/profile/avatar_store.dart';
import '../../core/profile/profile_sharing.dart';
import '../../core/relay/relay_service.dart';
import '../../core/server/server_health.dart';
import '../../core/server/server_registry.dart';
import '../../core/lock/app_lock.dart';
import '../lock/lock_pages.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/calls/call_availability.dart';
import '../../core/settings/settings_service.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/mistyoz_link.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../contacts/add_contact_pages.dart';
import '../money/move_phone.dart';
import '../info/customize_chat_page.dart';

/// A grouped settings page with a glass bar on top.
class _SettingsScaffold extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _SettingsScaffold({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: PxTopBar(title: Text(title)),
      body: ListView(
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.xl, bottom: Space.xxxl),
        children: children,
      ),
    );
  }
}

// ── Profile ──────────────────────────────────────────────────────────────────

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _name = TextEditingController(text: SettingsService().displayName);
  final _mood = TextEditingController(text: AppPrefs.instance.mood);
  static const _moods = ['Available', 'Busy', 'At work', 'Sleeping', 'On holiday', 'Listening to music'];

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _mood.dispose();
    super.dispose();
  }

  bool get _changed => _name.text.trim() != SettingsService().displayName;

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    await SettingsService().setDisplayName(_name.text);
    AppPrefs.instance.setMood(AppPrefs.instance.mood); // refresh listeners
    Haptics.success();
    if (mounted) {
      setState(() {});
      showToast(context, 'Saved', icon: CupertinoIcons.checkmark_alt);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final me = IdentityService().deviceId;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: PxTopBar(title: const Text('Profile'), actions: [
        AnimatedOpacity(
          opacity: _changed ? 1 : 0,
          duration: Motion.fast,
          child: CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: Space.m),
            onPressed: _changed ? _save : null,
            child: const Text('Save', style: TextStyle(fontWeight: FontWeight.w600)),
          ),
        ),
      ]),
      body: ListenableBuilder(
        listenable: AvatarStore.changes,
        builder: (context, _) => ListView(
          padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.xl, bottom: Space.xxxl),
          children: [
            Center(
              child: GestureDetector(
                onTap: () => showActions(context, actions: [
                  PxAction('Choose a photo', () => AvatarStore.choose(me), icon: CupertinoIcons.photo),
                  if (AvatarStore.pathFor(me) != null)
                    PxAction('Remove photo', () => AvatarStore.remove(me), icon: CupertinoIcons.trash, destructive: true),
                ]),
                child: Column(children: [
                  PxAvatar(id: me, name: _name.text.isEmpty ? 'Me' : _name.text, size: 112),
                  const SizedBox(height: Space.s),
                  Text('Edit', style: PxType.subhead.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
            const SizedBox(height: Space.xl),
            PxSection(
              header: 'Name',
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs),
                  child: TextField(
                    controller: _name,
                    maxLength: 40,
                    textCapitalization: TextCapitalization.words,
                    onSubmitted: (_) => _changed ? _save() : null,
                    style: PxType.body.copyWith(color: c.label),
                    decoration: const InputDecoration(hintText: 'Your name', filled: false, counterText: '', contentPadding: EdgeInsets.symmetric(vertical: Space.m)),
                  ),
                ),
              ],
            ),
            PxSection(header: 'Status', children: [
              Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs),
                child: TextField(
                  controller: _mood,
                  maxLength: 60,
                  onChanged: AppPrefs.instance.setMood,
                  style: PxType.body.copyWith(color: c.label),
                  decoration: const InputDecoration(hintText: 'What are you up to?', filled: false, counterText: '', contentPadding: EdgeInsets.symmetric(vertical: Space.m)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
                child: Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                  for (final m in _moods)
                    Pressable(
                      onTap: () {
                        _mood.text = m;
                        AppPrefs.instance.setMood(m);
                        setState(() {});
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 6),
                        decoration: BoxDecoration(color: _mood.text == m ? c.accent.withOpacity(0.16) : c.fill, borderRadius: BorderRadius.circular(100)),
                        child: Text(m, style: PxType.footnote.copyWith(color: _mood.text == m ? c.accent : c.label)),
                      ),
                    ),
                ]),
              ),
            ])]),
            PxSection(header: 'Your ID', children: [
              PxRow(
                title: me.substring(0, 8).toUpperCase(),
                subtitle: me,
                trailing: Icon(CupertinoIcons.doc_on_doc, size: 18, color: c.accent),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: me));
                  showToast(context, 'ID copied', icon: CupertinoIcons.checkmark_alt);
                },
              ),
              PxRow(title: 'Show my QR code', accentTitle: true, chevron: true, onTap: () => pushPage(context, const MyCodePage())),
            ]),
          ],
        ),
      ),
    );
  }
}

// ── Appearance ───────────────────────────────────────────────────────────────

/// A colour wheel in a sheet. Returns null if dismissed.
Future<Color?> pickColor(BuildContext context, Color initial, {String title = 'Choose a colour'}) {
  var chosen = initial;
  return showPxSheet<Color>(context, builder: (ctx) {
    final c = ctx.px;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.xxl),
      child: Column(children: [
        Text(title, style: PxType.headline.copyWith(color: c.label)),
        const SizedBox(height: Space.l),
        ColorPicker(
          pickerColor: initial,
          onColorChanged: (v) => chosen = v,
          enableAlpha: false,
          hexInputBar: true,
          labelTypes: const [],
          pickerAreaHeightPercent: 0.7,
          displayThumbColor: true,
        ),
        const SizedBox(height: Space.l),
        PxButton('Use this colour', onPressed: () => Navigator.pop(ctx, chosen)),
      ]),
    );
  });
}

class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = AppPrefs.instance;
    final c = context.px;
    final custom = p.accentIndex < 0;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) => _SettingsScaffold(title: 'Appearance', children: [
        PxSection(header: 'Theme', children: [
          Padding(
            padding: const EdgeInsets.all(Space.m),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<ThemeMode>(
                groupValue: p.themeMode,
                onValueChanged: (v) {
                  Haptics.tick();
                  if (v != null) p.setThemeMode(v);
                },
                children: const {ThemeMode.system: Text('Automatic'), ThemeMode.light: Text('Light'), ThemeMode.dark: Text('Dark')},
              ),
            ),
          ),
        ]),
        PxSection(header: 'Colour', children: [
          SizedBox(
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.all(Space.l),
              child: Wrap(
                spacing: Space.m,
                runSpacing: Space.m,
                children: [
                  for (var i = 0; i < accentChoices.length; i++)
                    _Dot(color: accentChoices[i], selected: p.accentIndex == i, onTap: () => p.setAccent(i)),
                  // The last one: any colour you like.
                  _Dot(
                    color: custom ? p.accent : null,
                    rainbow: !custom,
                    selected: custom,
                    onTap: () async {
                      final v = await pickColor(context, p.accent, title: 'Your colour');
                      if (v != null) p.setCustomAccent(v);
                    },
                  ),
                ],
              ),
            ),
          ),
        ]),
        PxSection(header: 'Text size', children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.s),
            child: Column(children: [
              Text('The quick brown fox jumps over the lazy dog.', textAlign: TextAlign.center, style: PxType.body.copyWith(color: c.label, fontSize: 17 * p.textScale)),
              Row(children: [
                Text('A', style: PxType.footnote.copyWith(color: c.secondaryLabel)),
                Expanded(
                  child: CupertinoSlider(
                    value: p.textScale,
                    min: 0.85,
                    max: 1.3,
                    divisions: 9,
                    activeColor: c.accent,
                    onChanged: (v) {
                      Haptics.tick();
                      p.setTextScale(v);
                    },
                  ),
                ),
                Text('A', style: PxType.title3.copyWith(color: c.secondaryLabel)),
              ]),
            ]),
          ),
        ]),
        WallpaperPickerSection(value: p.defaultWallpaper, onPick: p.setDefaultWallpaper),
        PxSection(children: [
          PxRow(
            leading: PxRowIcon(CupertinoIcons.slider_horizontal_3, const Color(0xFF5E5CE6)),
            title: 'Extra',
            chevron: true,
            onTap: () => pushPage(context, const ExtraPage()),
          ),
        ]),
      ]),
    );
  }
}

class _Dot extends StatelessWidget {
  final Color? color;
  final bool selected;
  final bool rainbow;
  final VoidCallback onTap;
  const _Dot({this.color, required this.selected, this.rainbow = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Pressable(
      onTap: onTap,
      scale: 0.88,
      child: AnimatedContainer(
        duration: Motion.fast,
        width: 46,
        height: 46,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: selected ? c.label : Colors.transparent, width: 2)),
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: rainbow ? null : color,
            gradient: rainbow
                ? const SweepGradient(colors: [Color(0xFFFF3B30), Color(0xFFFF9F0A), Color(0xFFFFD60A), Color(0xFF34C759), Color(0xFF30B0C7), Color(0xFF3D7BFF), Color(0xFFAF52DE), Color(0xFFFF3B30)])
                : null,
          ),
          child: rainbow ? const Icon(CupertinoIcons.eyedropper, size: 18, color: Colors.white) : null,
        ),
      ),
    );
  }
}

// ── Extra appearance options ────────────────────────────────────────────────

class _Kit {
  final BuildContext context;
  final AppPrefs p = AppPrefs.instance;
  _Kit(this.context);
  PxColors get c => context.px;

  Widget seg<T extends Object>(T value, Map<T, Widget> items, void Function(T) on) => Padding(
        padding: const EdgeInsets.all(Space.m),
        child: SizedBox(
          width: double.infinity,
          child: CupertinoSlidingSegmentedControl<T>(
            groupValue: value,
            children: items,
            onValueChanged: (v) {
              Haptics.tick();
              if (v != null) on(v);
            },
          ),
        ),
      );

  Widget label(String t) => _Label(t);

  Widget slider(String name, double v, double min, double max, ValueChanged<double> on, {String Function(double)? fmt}) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
        child: Row(children: [
          SizedBox(width: 118, child: Text(name, style: PxType.body.copyWith(color: c.label))),
          Expanded(child: CupertinoSlider(value: v.clamp(min, max), min: min, max: max, activeColor: c.accent, onChanged: on)),
          SizedBox(width: 46, child: Text(fmt?.call(v) ?? '', textAlign: TextAlign.right, style: PxType.footnote.copyWith(color: c.secondaryLabel))),
        ]),
      );

  Widget sw(String title, bool value, void Function(bool) on) => PxSwitchRow(title: title, value: value, onChanged: on);

  Widget flag(String title, String key) => sw(title, p.b(key), (v) => p.set(key, v));
  Widget amount(String name, String key, double min, double max, {String Function(double)? fmt}) =>
      slider(name, p.d(key), min, max, (v) => p.set(key, v), fmt: fmt ?? (v) => v.round().toString());
  Widget pct(String name, String key, double min, double max) =>
      amount(name, key, min, max, fmt: (v) => '${(v * 100).round()}%');
  Widget choice(String key, Map<int, String> items) =>
      seg<int>(p.i(key), {for (final e in items.entries) e.key: Text(e.value)}, (v) => p.set(key, v));

  Widget colorRow(String name, int? value, Color fallback, void Function(Color?) on) => PxRow(
        title: name,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (value != null)
            CupertinoButton(padding: const EdgeInsets.symmetric(horizontal: Space.s), minSize: 30, onPressed: () => on(null), child: const Text('Reset')),
          Container(width: 28, height: 28, decoration: BoxDecoration(color: Color(value ?? fallback.value), shape: BoxShape.circle, border: Border.all(color: c.separator))),
        ]),
        onTap: () async {
          final v = await pickColor(context, Color(value ?? fallback.value), title: name);
          if (v != null) on(v);
        },
      );

  Future<void> pickEmoji() => showPxSheet<void>(context, builder: (ctx) => SizedBox(
        height: 380,
        child: EmojiPicker(
          onEmojiSelected: (_, e) {
            Navigator.pop(ctx);
            p.update(() => p.quickEmoji = e.emoji);
          },
          config: Config(
            height: 380,
            emojiViewConfig: EmojiViewConfig(backgroundColor: c.isDark ? c.cell : c.groupedBackground, columns: 8, emojiSizeMax: 30),
            categoryViewConfig: CategoryViewConfig(backgroundColor: c.isDark ? c.cell : c.groupedBackground, indicatorColor: c.accent, iconColorSelected: c.accent, iconColor: c.tertiaryLabel),
            bottomActionBarConfig: const BottomActionBarConfig(enabled: false),
          ),
        ),
      ));
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0),
        child: Text(text, style: PxType.footnote.copyWith(color: context.px.secondaryLabel)),
      );
}

class _ExtraSub extends StatelessWidget {
  final String title;
  final List<Widget> Function(_Kit k) rows;
  const _ExtraSub(this.title, this.rows);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppPrefs.instance,
        builder: (context, _) => _SettingsScaffold(
          title: title,
          children: [
            ..._groups(rows(_Kit(context))),
          ],
        ),
      );

  // A page is a list of widgets; each run between `null` markers is a section.
  List<Widget> _groups(List<Widget> items) {
    // A label and the control under it are one row, so no line splits them.
    final out = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      final w = items[i];
      if (w is _Label && i + 1 < items.length) {
        out.add(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [w, items[i + 1]]));
        i++;
      } else {
        out.add(w);
      }
    }
    return [PxSection(children: out)];
  }
}

class ExtraPage extends StatelessWidget {
  const ExtraPage({super.key});

  @override
  Widget build(BuildContext context) {
    Widget item(IconData icon, Color color, String title, List<Widget> Function(_Kit k) build) => PxRow(
          leading: PxRowIcon(icon, color),
          title: title,
          chevron: true,
          onTap: () => pushPage(context, _ExtraSub(title, build)),
        );
    return _SettingsScaffold(title: 'Extra', children: [
      PxSection(children: [
        PxRow(
          key: const ValueKey('extra-bottom-bar'),
          leading: PxRowIcon(CupertinoIcons.square_grid_2x2_fill, const Color(0xFF0A84FF)),
          title: 'Bottom bar',
          chevron: true,
          onTap: () => pushPage(context, const BottomBarPage()),
        ),
        item(CupertinoIcons.slider_horizontal_3, const Color(0xFF5E5CE6), 'General', (k) => [
          k.label('Time'),
          k.seg<int>(k.p.clockMode, const {0: Text('Phone'), 1: Text('12-hour'), 2: Text('24-hour')}, (v) => k.p.update(() => k.p.clockMode = v)),
          k.label('Reply by swiping'),
          k.seg<bool>(k.p.replySwipeLeft, const {false: Text('Swipe right'), true: Text('Swipe left')}, (v) => k.p.update(() => k.p.replySwipeLeft = v)),
          k.label('Double-tap a message'),
          k.choice('doubleTap', const {0: 'React', 1: 'Reply', 2: 'Nothing'}),
          k.label('App font'),
          k.choice('appFont', const {0: 'Phone', 1: 'Serif', 2: 'Mono'}),
          k.flag('Bold text everywhere', 'boldUi'),
          k.flag('Remove game cards after 2 hours', 'gameAutoClear'),
          k.amount('Corner roundness', 'cardRadius', 4, 28),
          k.label('List rows'),
          k.choice('rowSize', const {0: 'Compact', 1: 'Normal', 2: 'Roomy'}),
          k.flag('Separator lines', 'separators'),
          k.amount('Animation speed', 'animSpeed', 0.5, 2.0, fmt: (v) => '${v.toStringAsFixed(1)}x'),
          k.label('Haptic strength'),
          k.choice('hapticLevel', const {1: 'Soft', 2: 'Normal', 3: 'Strong'}),
          k.flag('Allow rotating the screen', 'rotate'),
          k.label('Open the app on'),
          k.choice('startTab', const {0: 'Chats', 1: 'Calls', 2: 'You'}),
          k.slider('Background tint', k.p.backgroundTint, 0, 0.14, (v) => k.p.update(() => k.p.backgroundTint = v), fmt: (v) => '${(v / 0.14 * 100).round()}%'),
          k.sw('Reduce motion', k.p.reduceMotion, (v) => k.p.update(() => k.p.reduceMotion = v)),
          k.slider('Picture roundness', k.p.d('avatarRound'), 0.15, 0.5, (v) => k.p.set('avatarRound', v), fmt: (v) => '${(v / 0.5 * 100).round()}%'),
          k.flag('One letter on initials', 'singleInitial'),
          k.label('Pop-up messages appear'),
          k.seg<bool>(k.p.b('toastTop'), const {true: Text('At the top'), false: Text('At the bottom')}, (v) => k.p.set('toastTop', v)),
          k.amount('Pop-up time', 'toastSeconds', 1, 5, fmt: (v) => '${v.toStringAsFixed(1)} s'),
          k.amount('Sheet corners', 'sheetCorner', 8, 34),
          k.flag('Compact tab bar', 'tabBarCompact'),
          k.label('Call voice'),
          k.choice('callVoice', const {0: 'Male', 1: 'Female'}),
          k.flag('Last seen as "5 min ago"', 'lastSeenRelative'),
          k.flag('Lowercase am and pm', 'amPmLower'),
        ]),
        item(CupertinoIcons.chat_bubble_2, const Color(0xFF34C759), 'Chat list', (k) => [
          k.sw('Show message previews', k.p.showPreviews, (v) => k.p.update(() => k.p.showPreviews = v)),
          k.seg<int>(k.p.previewLines, const {1: Text('1 line'), 2: Text('2 lines')}, (v) => k.p.update(() => k.p.previewLines = v)),
          k.label('Picture size'),
          k.seg<int>(k.p.avatarSize, const {0: Text('Small'), 1: Text('Medium'), 2: Text('Large')}, (v) => k.p.update(() => k.p.avatarSize = v)),
          k.sw('Online dots', k.p.showOnlineDots, (v) => k.p.update(() => k.p.showOnlineDots = v)),
          k.sw('Tab bar labels', k.p.tabLabels, (v) => k.p.update(() => k.p.tabLabels = v)),
          k.flag('Unread chats first', 'unreadFirst'),
          k.flag('Time on each chat', 'listTime'),
          k.flag('"You:" before your messages', 'youPrefix'),
          k.flag('Swipe actions', 'swipeActions'),
          k.flag('Pinned chats as big pictures', 'pinnedTiles'),
          k.flag('Filter chips', 'filterChips'),
          k.flag('Search bar', 'searchBar'),
          k.flag('Unread as a dot', 'badgeDot'),
          k.flag('Full-width dividers', 'listDividerFull'),
          k.flag('Pin icon', 'showPinIcon'),
          k.flag('Muted icon', 'showMuteIcon'),
          k.flag('Bold name when unread', 'unreadBold'),
          k.amount('Name size', 'listNameSize', 13, 21),
          k.amount('Preview size', 'listPreviewSize', 11, 18),
          k.flag('Sender name in group previews', 'groupPrefix'),
          k.flag('Hide the Archived row', 'hideArchivedRow'),
          k.flag('"Draft:" label', 'draftLabel'),
          k.flag('"typing..." in the list', 'typingInList'),
          k.flag('First names only', 'firstNameOnly'),
          k.flag('Sort A to Z', 'sortAlpha'),
        ]),
        item(CupertinoIcons.bubble_left_fill, const Color(0xFF3D7BFF), 'Bubbles', (k) => [
          k.sw('Hide chat bubbles', k.p.bubblesOff, (v) => k.p.update(() => k.p.bubblesOff = v)),
          k.colorRow('Your bubbles', k.p.sentColor, k.c.sent, (v) => k.p.update(() => k.p.sentColor = v?.value)),
          k.colorRow('Their bubbles', k.p.receivedColor, k.c.received, (v) => k.p.update(() => k.p.receivedColor = v?.value)),
          k.colorRow('Your text', k.p.sentTextColor, PxColors.onColor(k.p.sentColor != null ? Color(k.p.sentColor!) : k.c.sent), (v) => k.p.update(() => k.p.sentTextColor = v?.value)),
          k.colorRow('Their text', k.p.receivedTextColor, PxColors.onColor(k.p.receivedColor != null ? Color(k.p.receivedColor!) : k.c.received), (v) => k.p.update(() => k.p.receivedTextColor = v?.value)),
          k.slider('Roundness', k.p.bubbleRadius, 8, 26, (v) => k.p.update(() => k.p.bubbleRadius = v), fmt: (v) => v.round().toString()),
          k.slider('Opacity', k.p.bubbleOpacity, 0.2, 1, (v) => k.p.update(() => k.p.bubbleOpacity = v), fmt: (v) => '${(v * 100).round()}%'),
          k.slider('Width', k.p.bubbleMaxWidth, 0.55, 0.92, (v) => k.p.update(() => k.p.bubbleMaxWidth = v), fmt: (v) => '${(v * 100).round()}%'),
          k.label('Padding'),
          k.seg<int>(k.p.bubblePadding, const {0: Text('Snug'), 1: Text('Normal'), 2: Text('Roomy')}, (v) => k.p.update(() => k.p.bubblePadding = v)),
          k.label('Space between messages'),
          k.seg<int>(k.p.messageSpacing, const {0: Text('Tight'), 1: Text('Normal'), 2: Text('Spaced')}, (v) => k.p.update(() => k.p.messageSpacing = v)),
          k.slider('Space above the text box', k.p.d('composerGap').clamp(0, 80).toDouble(), 0, 80, (v) => k.p.set('composerGap', v.roundToDouble()), fmt: (v) => v.round().toString()),
          if (Platform.isAndroid)
            k.slider('Space above the text box with 3-button navigation', k.p.composerNavGap.clamp(0, 150).toDouble(), 0, 150, (v) => k.p.set('composerNavGap', v.roundToDouble()), fmt: (v) => v.round().toString()),
          if (Platform.isAndroid)
            k.slider('Space above menus and sheets with 3-button navigation', k.p.d('sheetNavGap').clamp(0, 80).toDouble(), 0, 80, (v) => k.p.set('sheetNavGap', v.roundToDouble()), fmt: (v) => v.round().toString()),
          k.flag('Soft gradient', 'bubbleGradient'),
          k.flag('Shadow', 'bubbleShadow'),
          k.sw('Tails', k.p.bubbleTails, (v) => k.p.update(() => k.p.bubbleTails = v)),
          k.flag('Align all messages left', 'leftAlign'),
          k.slider('Photo corners', k.p.imageRadius, 0, 28, (v) => k.p.update(() => k.p.imageRadius = v), fmt: (v) => v.round().toString()),
          k.sw('Big emoji', k.p.bigEmoji, (v) => k.p.update(() => k.p.bigEmoji = v)),
        ]),
        item(CupertinoIcons.textformat, const Color(0xFFFF9F0A), 'Text and details', (k) => [
          k.flag('Chat with yourself', 'selfChat'),
          k.slider('Text size', k.p.chatTextScale, 0.85, 1.4, (v) => k.p.update(() => k.p.chatTextScale = v), fmt: (v) => '${(v * 100).round()}%'),
          k.label('Chat font'),
          k.seg<int>(k.p.chatFont, const {0: Text('Phone'), 1: Text('Serif'), 2: Text('Mono')}, (v) => k.p.update(() => k.p.chatFont = v)),
          k.sw('Bold chat text', k.p.boldText, (v) => k.p.update(() => k.p.boldText = v)),
          k.flag('Underline links', 'underlineLinks'),
          k.sw('Time inside bubbles', k.p.showBubbleTime, (v) => k.p.update(() => k.p.showBubbleTime = v)),
          k.flag('Time on the last message of a run only', 'timeOnlyLast'),
          k.sw('Sent, delivered and seen', k.p.showTicks, (v) => k.p.update(() => k.p.showTicks = v)),
          k.sw('Delivered and Read labels', k.p.showStatusLabel, (v) => k.p.update(() => k.p.showStatusLabel = v)),
          k.sw('Day labels', k.p.showDayLabels, (v) => k.p.update(() => k.p.showDayLabels = v)),
          k.flag('Full dates instead of Today', 'absoluteDates'),
          k.sw('Names in groups', k.p.showSenderNames, (v) => k.p.update(() => k.p.showSenderNames = v)),
          k.flag('Coloured names', 'colourNames'),
          k.sw('Pictures in groups', k.p.groupAvatars, (v) => k.p.update(() => k.p.groupAvatars = v)),
          k.sw('Typing dots', k.p.typingDots, (v) => k.p.update(() => k.p.typingDots = v)),
          k.amount('Name size in groups', 'senderNameSize', 10, 16),
          k.amount('Reaction size', 'reactionSize', 12, 24),
          k.flag('Reaction counts', 'showReactionCount'),
          k.amount('Time size', 'timeSize', 9, 14),
          k.amount('Reply quote lines', 'quoteLines', 1, 4),
          k.flag('Link cards', 'linkCards'),
          k.flag('"edited" label', 'showEditedLabel'),
          k.flag('Star and pin marks', 'showMarkIcons'),
        ]),
        item(CupertinoIcons.keyboard, const Color(0xFF30B0C7), 'Message box', (k) => [
          PxRow(
            title: 'Hint text',
            value: k.p.composerHint.isEmpty ? 'Message' : k.p.composerHint,
            chevron: true,
            onTap: () async {
              final v = await showTextInput(k.context, title: 'Hint text', initial: k.p.composerHint, placeholder: 'Message', maxLength: 30);
              if (v != null) k.p.update(() => k.p.composerHint = v.trim());
            },
          ),
          k.sw('Capitalise sentences', k.p.capitalise, (v) => k.p.update(() => k.p.capitalise = v)),
          k.label('Send button'),
          k.choice('sendIcon', const {0: 'Arrow', 1: 'Paper plane'}),
          k.amount('Roundness', 'composerRadius', 8, 26),
          k.amount('Most lines', 'composerLines', 2, 10),
          k.flag('Show the mic button', 'showMic'),
          k.flag('Attach button', 'plusButton'),
          k.flag('Outlined box', 'composerOutlined'),
          k.amount('Text size', 'composerTextSize', 13, 22),
          k.flag('Line above the box', 'composerTopBorder'),
          PxRow(
            title: 'Quick reaction',
            trailing: Text(k.p.quickEmoji, style: const TextStyle(fontSize: 24)),
            onTap: k.pickEmoji,
          ),
        ]),
        item(CupertinoIcons.photo, const Color(0xFFAF52DE), 'Chat screen', (k) => [
          k.slider('Wallpaper dim', k.p.wallpaperDim, 0, 0.7, (v) => k.p.update(() => k.p.wallpaperDim = v), fmt: (v) => '${(v * 100).round()}%'),
          k.amount('Photo wallpaper blur', 'wallpaperBlur', 0, 20),
          k.sw('Picture in the top bar', k.p.headerAvatar, (v) => k.p.update(() => k.p.headerAvatar = v)),
          k.sw('Status in the top bar', k.p.headerStatus, (v) => k.p.update(() => k.p.headerStatus = v)),
          k.flag('Pinned message bar', 'pinnedBar'),
          k.amount('Name size', 'headerNameSize', 14, 22),
          k.flag('Verified badge', 'showVerifiedBadge'),
          k.flag('Muted icon', 'showMuteHeader'),
          k.flag('Jump to latest button', 'jumpButton'),
          k.flag('Unread divider', 'unreadDivider'),
          k.pct('Highlight strength', 'highlightStrength', 0.05, 0.5),
          k.amount('Swipe to reply distance', 'swipeDistance', 40, 110),
          k.flag('Tick when the swipe is ready', 'swipeHaptic'),
          k.flag('Reactions in the long-press menu', 'menuReactions'),
          k.amount('Menu blur', 'menuBlur', 0, 30),
          k.pct('Menu dimming', 'menuDim', 0, 0.6),
          k.flag('Quick actions on info pages', 'infoActions'),
        ]),
        item(CupertinoIcons.phone_fill, const Color(0xFFFF3B30), 'Calls', (k) => [
          k.label('Call screen background'),
          k.choice('callBackdrop', const {0: 'Night', 1: 'My colour', 2: 'Black'}),
          k.sw('Start calls on speaker', k.p.callOnSpeaker, (v) => k.p.update(() => k.p.callOnSpeaker = v)),
          k.flag('Vibrate when ringing', 'ringVibrate'),
          k.flag('Vibrate when a call connects or ends', 'callHaptics'),
          k.flag('Start calls muted', 'muteOnStart'),
          k.amount('Picture size', 'callAvatarSize', 80, 190),
          k.flag('Pulsing rings while calling', 'callRings'),
          k.flag('"End-to-end encrypted" label', 'callEncryptedLabel'),
          k.label('Call bar colour'),
          k.choice('bannerColour', const {0: 'Green', 1: 'My colour'}),
        ]),
      ]),
      PxSection(children: [
        PxRow(
          title: 'Reset all customisation',
          destructive: true,
          onTap: () async {
            final ok = await showConfirm(context, title: 'Reset customisation?', message: 'Everything in Appearance and Extra goes back to the defaults.', confirm: 'Reset', destructive: true);
            if (!ok) return;
            AppPrefs.instance.resetAppearance();
            Haptics.success();
            if (context.mounted) showToast(context, 'Back to the defaults', icon: CupertinoIcons.arrow_counterclockwise);
          },
        ),
      ]),
    ]);
  }
}

// ── Privacy ─────────────────────────────────────────────────────────────────

class PrivacyPage extends StatefulWidget {
  const PrivacyPage({super.key});

  @override
  State<PrivacyPage> createState() => _PrivacyPageState();
}

class _PrivacyPageState extends State<PrivacyPage> {
  final _s = SettingsService();

  @override
  Widget build(BuildContext context) {
    return _SettingsScaffold(title: 'Privacy', children: [
      PxSection(
        children: [
          PxRow(
            key: const ValueKey('privacy-permissions'),
            leading: PxRowIcon(CupertinoIcons.hand_raised_fill, const Color(0xFF30D158)),
            title: 'Permissions',
            chevron: true,
            onTap: () => pushPage(context, const PermissionsPage()),
          ),
          PxRow(
            leading: PxRowIcon(CupertinoIcons.lock_shield_fill, const Color(0xFF3D7BFF)),
            title: 'App lock',
            value: AppLock.instance.enabled ? 'On' : 'Off',
            chevron: true,
            onTap: () async {
              await pushPage(context, const AppLockPage());
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
      PxSection(
        children: [
          PxSwitchRow(
            leading: PxRowIcon(CupertinoIcons.checkmark_alt_circle_fill, const Color(0xFF30B0C7)),
            title: 'Read receipts',
            value: _s.readReceipts,
            onChanged: (v) async {
              await _s.setReadReceipts(v);
              setState(() {});
            },
          ),
        ],
      ),
      PxSection(
        children: [
          PxSwitchRow(
            leading: PxRowIcon(CupertinoIcons.clock_fill, const Color(0xFF34C759)),
            title: 'Last seen and online',
            value: _s.showLastSeen,
            onChanged: (v) async {
              await _s.setShowLastSeen(v);
              RelayService().syncPrivacy();
              setState(() {});
            },
          ),
        ],
      ),
      PxSection(
        children: [
          PxSwitchRow(
            leading: PxRowIcon(CupertinoIcons.phone_fill, const Color(0xFF34C759)),
            title: 'Allow calls',
            value: AppPrefs.instance.b('allowCalls'),
            onChanged: (v) {
              AppPrefs.instance.set('allowCalls', v);
              RelayService().refreshSubscriptions(); // tells the relay whether to ring this phone
              unawaited(CallAvailability.instance.changed()); // and contacts, so their call buttons hide
              setState(() {});
            },
          ),
          PxSwitchRow(
            leading: PxRowIcon(CupertinoIcons.list_bullet, const Color(0xFF34C759)),
            title: 'Show calls in the Phone app',
            value: PhoneHistory.on,
            onChanged: (v) async {
              final ok = await PhoneHistory.set(v);
              if (!ok && mounted) showToast(context, 'Allow call history for PeerX to use this');
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
      if (AppPrefs.instance.b('liveLocation'))
        PxSection(children: [
          PxRow(
            leading: PxRowIcon(CupertinoIcons.location_fill, const Color(0xFF007AFF)),
            title: 'Location',
            chevron: true,
            onTap: () => pushPage(context, const LocationSettingsPage()),
          ),
        ]),
      if (Platform.isAndroid) const _UpdateSettings(),
      PxSection(children: [
        PxSwitchRow(
          leading: PxRowIcon(CupertinoIcons.person_crop_circle_fill, const Color(0xFFFF9F0A)),
          title: 'Share my picture and status',
          value: _s.shareProfile,
          onChanged: (v) async {
            await _s.setShareProfile(v);
            setState(() {});
            if (v) ProfileSharing.instance.sendToAll();
          },
        ),
      ]),
      PxSection(children: [
        PxSwitchRow(
          leading: PxRowIcon(CupertinoIcons.eye_slash_fill, const Color(0xFF8E8E93)),
          title: 'Hide my contacts',
          value: _s.hideContactList,
          onChanged: (v) async {
            await _s.setHideContactList(v);
            RelayService().refreshSubscriptions();
            setState(() {});
          },
        ),
      ]),
      PxSection(header: 'New phone', children: [
        PxRow(
          leading: PxRowIcon(CupertinoIcons.arrow_right_arrow_left_circle_fill, const Color(0xFF3D7BFF)),
          title: 'Move to a new phone',
          chevron: true,
          onTap: () => showMoveToPhone(context),
        ),
        PxRow(
          leading: PxRowIcon(CupertinoIcons.qrcode_viewfinder, const Color(0xFF3D7BFF)),
          title: 'Move from another phone',
          chevron: true,
          onTap: () => scanToMoveHere(context),
        ),
      ]),
      PxSection(
        children: [
          PxSwitchRow(
            leading: PxRowIcon(CupertinoIcons.link, const Color(0xFF5E5CE6)),
            title: 'Link previews',
            value: _s.linkPreviews,
            onChanged: (v) async {
              await _s.setLinkPreviews(v);
              setState(() {});
            },
          ),
        ],
      ),
    ]);
  }
}

// ── Notifications and haptics ───────────────────────────────────────────────

class FeelPage extends StatelessWidget {
  const FeelPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = AppPrefs.instance;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) => _SettingsScaffold(title: 'Notifications and haptics', children: [
        PxSection(children: [
          PxRow(
            leading: PxRowIcon(CupertinoIcons.bell_fill, const Color(0xFFFF3B30)),
            title: 'Notification settings',
            chevron: true,
            onTap: openAppSettings,
          ),
          PxRow(
            leading: PxRowIcon(CupertinoIcons.music_note_2, const Color(0xFFFF9500)),
            title: 'Message sound',
            value: soundLabel(Sounds.app),
            chevron: true,
            onTap: () => pushPage(context, const SoundPage(title: 'Message sound')).then((_) => p.notifyListeners()),
          ),
          PxSwitchRow(
            leading: PxRowIcon(CupertinoIcons.rectangle_dock, const Color(0xFF34C759)),
            title: 'In-app banners',
            value: p.b('inAppBanners'),
            onChanged: (v) => p.set('inAppBanners', v),
          ),
        ]),
        PxSection(
          header: 'Haptics',
          children: [
            PxSwitchRow(
              leading: PxRowIcon(CupertinoIcons.waveform, const Color(0xFF5E5CE6)),
              title: 'Haptic feedback',
              value: p.haptics,
              onChanged: p.setHaptics,
            ),
            PxSwitchRow(
              leading: PxRowIcon(CupertinoIcons.keyboard, const Color(0xFF8E8E93)),
              title: 'While typing',
              value: p.typingHaptics && p.haptics,
              onChanged: p.haptics ? p.setTypingHaptics : (_) {},
            ),
          ],
        ),
      ]),
    );
  }
}

// ── Photos and files ────────────────────────────────────────────────────────

/// How many photos and files go at once, and how hard photos are squeezed.
class TransfersPage extends StatelessWidget {
  const TransfersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = AppPrefs.instance;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final k = _Kit(context);
        const names = ['Strong', 'Balanced', 'Light', 'Original'];
        const notes = [
          'Small files that send fast. About 1 MB a photo.',
          'About 2 MB a photo. Good quality, quick to send.',
          'Close to the original. Up to about 6 MB a photo.',
          'Sent as they are, when they are JPEG, PNG or WebP and under 25 MB. Slower, and uses a lot of data.',
        ];
        return _SettingsScaffold(title: 'Photos and files', children: [
          PxSection(
            header: 'Sending',
            footer: 'You can send up to 100 photos at once. They go in batches of this size.',
            children: [
              k.slider('Photos and files at a time', p.sendBatch.toDouble(), 3, 50, (v) => p.set('sendBatch', v.round()), fmt: (v) => v.round().toString()),
            ],
          ),
          PxSection(
            header: 'Receiving',
            footer: 'How many received files are put together at once. Fewer uses less memory.',
            children: [
              k.slider('Files at a time', p.recvBatch.toDouble(), 3, 30, (v) => p.set('recvBatch', v.round()), fmt: (v) => v.round().toString()),
            ],
          ),
          PxSection(
            header: 'Photo compression',
            footer: notes[p.photoQuality],
            children: [
              k.seg<int>(p.photoQuality, {for (var i = 0; i < 4; i++) i: Text(names[i])}, (v) => p.set('photoQuality', v)),
            ],
          ),
        ]);
      },
    );
  }
}

// ── Server ──────────────────────────────────────────────────────────────────

class ServerPage extends StatefulWidget {
  const ServerPage({super.key});

  @override
  State<ServerPage> createState() => _ServerPageState();
}

class _ServerPageState extends State<ServerPage> {
  final _reg = ServerRegistry.instance;
  final _health = <String, ServerHealth>{};
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _reg.addListener(_changed);
    _checkAll();
    // Live speed and connection state change on their own.
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _reg.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _checkAll() async {
    for (final e in _reg.entries) {
      unawaited(_check(e.url));
    }
  }

  Future<void> _check(String url) async {
    final h = await ServerHealthService.check(url);
    if (mounted) setState(() => _health[url] = h);
  }

  /// The average speed over the routes that answered (never an address).
  static int? avgMs(String url) {
    final race = RelayService().linkInfo(url).race.values.where((v) => v > 0).toList();
    if (race.isNotEmpty) return (race.reduce((a, b) => a + b) / race.length).round();
    return RelayService().latencyOf(url);
  }

  String _subtitle(ServerEntry e, int index) {
    final h = _health[e.url];
    final parts = <String>[];
    if (!e.enabled) {
      parts.add('Off');
    } else if (RelayService().isLinkUp(e.url)) {
      final ms = avgMs(e.url);
      if (ms != null) parts.add('$ms ms');
    } else {
      parts.add('Connecting...');
    }
    if (h?.reachable == true) {
      if (h!.location != null && h.location!.isNotEmpty) parts.add(h.location!);
    } else if (h != null && e.enabled && !RelayService().isLinkUp(e.url)) {
      parts.add('Not reachable');
    }
    return parts.join(' · ');
  }

  Color _dot(PxColors c, ServerEntry e) {
    if (!e.enabled) return c.tertiaryLabel;
    return RelayService().isLinkUp(e.url) ? c.success : c.destructive;
  }

  Future<void> _toggle(ServerEntry e, bool on) async {
    final ok = await _reg.setEnabled(e.url, on);
    if (!ok && mounted) showToast(context, 'Keep at least one server on');
    if (on) unawaited(_check(e.url));
  }

  Future<void> _add() async {
    final addr = await showTextInput(
      context,
      title: 'Add a server',
      message: 'The address of a PeerX server, like relay.example.com. Messages still reach people on other servers.',
      placeholder: 'relay.example.com',
      maxLength: 200,
    );
    if (addr == null || addr.trim().isEmpty || !mounted) return;
    final name = await showTextInput(
      context,
      title: 'Name it',
      message: 'Only you see this.',
      placeholder: 'My server',
      maxLength: 30,
    );
    if (name == null || !mounted) return;
    final err = await _reg.add(addr, name);
    if (!mounted) return;
    if (err != null) {
      showToast(context, err);
    } else {
      final u = ServerRegistry.normalize(addr);
      if (u != null) unawaited(_check(u));
    }
  }

  static String _movedDate(DateTime d) {
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${m[d.month - 1]}';
  }

  void _options(ServerEntry e, int index) {
    // Server addresses are never shown.
    showActions(context, title: e.name, actions: [
      PxAction('More info', () => pushPage(context, ServerInfoPage(url: e.url, name: e.name)), icon: CupertinoIcons.info_circle),
      PxAction('Check connection', () => _check(e.url), icon: CupertinoIcons.arrow_clockwise),
      if (index > 0) PxAction('Move up', () => _reg.move(index, index - 1), icon: CupertinoIcons.arrow_up),
      if (index < _reg.entries.length - 1) PxAction('Move down', () => _reg.move(index, index + 1), icon: CupertinoIcons.arrow_down),
      if (!e.isDefault)
        PxAction('Rename', () async {
          final n = await showTextInput(context, title: 'Rename', initial: e.name, maxLength: 30);
          if (n != null) await _reg.rename(e.url, n);
        }, icon: CupertinoIcons.pencil),
      if (!e.isDefault)
        PxAction('Remove', () async {
          final yes = await showConfirm(context,
              title: 'Remove ${e.name}?',
              message: 'You will stop receiving messages sent to this server.',
              confirm: 'Remove',
              destructive: true);
          if (yes) await _reg.remove(e.url);
        }, icon: CupertinoIcons.trash, destructive: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final entries = _reg.entries;
    return _SettingsScaffold(title: 'Servers', children: [
      ValueListenableBuilder<ServerHealth?>(
        valueListenable: ServerInfo().latest,
        builder: (context, h, _) {
          final desc = h?.desc;
          if (desc == null || desc.isEmpty) return const SizedBox.shrink();
          return PxSection(header: 'From the server', children: [
            Padding(padding: const EdgeInsets.all(Space.l), child: Text(desc, style: PxType.subhead.copyWith(color: c.label))),
          ]);
        },
      ),
      PxSection(
        header: 'Your servers',
        footer: _reg.movedOn == null ? null : 'The default server moved on ${_movedDate(_reg.movedOn!)}.',
        children: [
          for (var i = 0; i < entries.length; i++)
            PxRow(
              leading: Container(
                width: 12,
                height: 12,
                margin: const EdgeInsets.all(9),
                decoration: BoxDecoration(color: _dot(c, entries[i]), shape: BoxShape.circle),
              ),
              title: entries[i].name,
              subtitle: _subtitle(entries[i], i),
              trailing: PxSwitch(value: entries[i].enabled, onChanged: (v) => _toggle(entries[i], v)),
              onTap: () => _options(entries[i], i),
            ),
          PxRow(title: 'Add a server', accentTitle: true, onTap: _add),
        ],
      ),
      PxSection(
        header: 'Switching',
        footer: _reg.smart
            ? 'PeerX picks the fastest working server for each person, and takes into account how many of your contacts use it. Your order breaks ties.'
            : 'PeerX always uses your servers in the order above.',
        children: [
          PxSwitchRow(
            title: 'Switch automatically',
            value: _reg.smart,
            onChanged: (v) => _reg.setSmart(v),
          ),
        ],
      ),
    ]);
  }
}

/// One server in detail: its routes, speed and state. No addresses.
class ServerInfoPage extends StatefulWidget {
  const ServerInfoPage({super.key, required this.url, required this.name});
  final String url;
  final String name;
  @override
  State<ServerInfoPage> createState() => _ServerInfoPageState();
}

class _ServerInfoPageState extends State<ServerInfoPage> {
  ServerHealth? _h;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _load();
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final h = await ServerHealthService.check(widget.url);
    if (mounted) setState(() => _h = h);
  }

  String _uptime(int s) {
    if (s < 90) return '${s}s';
    if (s < 5400) return '${(s / 60).round()} min';
    if (s < 172800) return '${(s / 3600).round()} h';
    return '${(s / 86400).round()} days';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final relay = RelayService();
    final up = relay.isLinkUp(widget.url);
    final info = relay.linkInfo(widget.url);
    final routes = [widget.url, ...ServerRegistry.instance.aliasesOf(widget.url)];
    final h = _h;
    final desc = ServerInfo().latest.value?.desc;
    return _SettingsScaffold(title: widget.name, children: [
      PxSection(children: [
        PxRow(title: 'Status', value: up ? 'Connected' : 'Connecting...'),
        if (up && _ServerPageState.avgMs(widget.url) != null) PxRow(title: 'Speed', value: '${_ServerPageState.avgMs(widget.url)} ms'),
        PxRow(title: 'Encryption', value: info.encrypted ? 'On' : 'Standard'),
        if (h?.location != null && h!.location!.isNotEmpty) PxRow(title: 'Location', value: h.location!),
        if (h?.uptimeSec != null) PxRow(title: 'Uptime', value: _uptime(h!.uptimeSec!)),
      ]),
      if (routes.length > 1)
        PxSection(header: 'Routes', children: [
          for (final r in routes)
            PxRow(
              leading: Container(
                width: 12,
                height: 12,
                margin: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: info.race[r] != null ? c.success : c.tertiaryLabel,
                  shape: BoxShape.circle,
                ),
              ),
              title: routeName(r),
              subtitle: info.active == r ? 'In use' : null,
              value: info.race[r] == null ? null : '${info.race[r]} ms',
            ),
        ]),
      if (desc != null && desc.isNotEmpty)
        PxSection(header: 'Notice', children: [
          Padding(padding: const EdgeInsets.all(Space.l), child: Text(desc, style: PxType.subhead.copyWith(color: c.label))),
        ]),
      PxSection(children: [
        PxRow(title: 'Check connection', accentTitle: true, onTap: () {
          setState(() => _h = null);
          _load();
          relay.ensureLive();
        }),
      ]),
    ]);
  }
}

// ── About ───────────────────────────────────────────────────────────────────

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    Widget point(IconData i, String title, String text) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, color: c.accent, size: 24),
            const SizedBox(width: Space.l),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: PxType.headline.copyWith(color: c.label)),
                const SizedBox(height: 2),
                Text(text, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
              ]),
            ),
          ]),
        );
    return _SettingsScaffold(title: 'About', children: [
      Center(
        child: Column(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Image.asset('assets/icons/icon.png', width: 96, height: 96, fit: BoxFit.cover),
          ),
          const SizedBox(height: Space.l),
          Text('PeerX', style: PxType.title1.copyWith(color: c.label)),
          const SizedBox(height: Space.section),
        ]),
      ),
      PxSection(children: [
        point(CupertinoIcons.lock_shield_fill, 'End-to-end encrypted', 'Messages, photos, voice notes and calls are locked on your phone and only unlocked on theirs.'),
        point(CupertinoIcons.person_crop_circle_badge_xmark, 'No account, no phone number', 'You are a random ID that only exists on this phone.'),
        point(CupertinoIcons.arrow_right_arrow_left_circle_fill, 'A server that only passes things on', 'It holds encrypted messages for a while if someone is offline, and never sees what is inside.'),
        point(CupertinoIcons.phone_circle_fill, 'Calls go direct', 'Voice and video travel straight between the two phones.'),
      ]),
      PxSection(children: [
        PxRow(
          leading: PxRowIcon(CupertinoIcons.chevron_left_slash_chevron_right, const Color(0xFF8E8E93)),
          title: 'Source code',
          onTap: () => launchUrl(Uri.parse('https://github.com/akkii2006/PeerX'), mode: LaunchMode.externalApplication),
        ),
        PxRow(
          leading: PxRowIcon(CupertinoIcons.arrow_down_circle_fill, const Color(0xFF34C759)),
          title: 'Check for updates',
          onTap: () async {
            showToast(context, 'Checking');
            final r = await AppUpdate.instance.checkNow();
            if (!context.mounted) return;
            showToast(context, switch (r) {
              'new' => Platform.isAndroid ? 'An update is ready on the Chats tab' : 'A new version is on TestFlight',
              'none' => 'You have the latest version',
              _ => 'Not connected yet. Try again in a moment',
            });
          },
        ),
        PxRow(
          leading: PxRowIcon(CupertinoIcons.exclamationmark_triangle_fill, const Color(0xFFFF9500)),
          title: 'Error log',
          chevron: true,
          onTap: () => pushPage(context, const ErrorLogPage()),
        ),
      ]),
      const Center(child: MistyozLink()),
    ]);
  }
}


/// What went wrong on this phone. It never leaves unless you share it.
class ErrorLogPage extends StatefulWidget {
  const ErrorLogPage({super.key});
  @override
  State<ErrorLogPage> createState() => _ErrorLogPageState();
}

class _ErrorLogPageState extends State<ErrorLogPage> {
  List<String>? _lines;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await ErrorLog.instance.read();
    if (mounted) setState(() => _lines = l);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final p = AppPrefs.instance;
    final lines = _lines;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) => _SettingsScaffold(title: 'Error log', children: [
        PxSection(
          footer: 'Stays on this phone. It has no messages, names or numbers. Share it only if you want help with a problem.',
          children: [
            PxSwitchRow(title: 'Keep an error log', value: p.b('errorLog'), onChanged: (v) => p.set('errorLog', v)),
          ],
        ),
        if (lines != null && lines.isNotEmpty)
          PxSection(children: [
            PxRow(
              title: 'Share',
              leading: PxRowIcon(CupertinoIcons.share, const Color(0xFF3D7BFF)),
              onTap: () => SharePlus.instance.share(ShareParams(text: lines.join('\n'), subject: 'PeerX error log')),
            ),
            PxRow(
              title: 'Copy',
              leading: PxRowIcon(CupertinoIcons.doc_on_doc, const Color(0xFF8E8E93)),
              onTap: () {
                Clipboard.setData(ClipboardData(text: lines.join('\n')));
                showToast(context, 'Copied');
              },
            ),
            PxRow(
              title: 'Clear',
              destructive: true,
              onTap: () async {
                await ErrorLog.instance.clear();
                await _load();
              },
            ),
          ]),
        PxSection(header: lines == null ? null : '${lines.length} entries', children: [
          if (lines == null) const PxRow(title: 'Loading')
          else if (lines.isEmpty) const PxRow(title: 'Nothing has gone wrong')
          else
            for (final l in lines.take(60))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
                child: Text(l, style: PxType.caption.copyWith(color: c.secondaryLabel, fontFamily: 'monospace')),
              ),
        ]),
      ]),
    );
  }
}


/// How PeerX updates itself on Android.
class _UpdateSettings extends StatefulWidget {
  const _UpdateSettings();
  @override
  State<_UpdateSettings> createState() => _UpdateSettingsState();
}

class _UpdateSettingsState extends State<_UpdateSettings> {
  static const _every = [1, 3, 6, 12, 24];

  void _set(String k, Object v) {
    AppPrefs.instance.set(k, v);
    AppUpdate.instance.syncBackground();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPrefs.instance;
    final on = p.b('autoUpdate');
    final h = p.i('updateHours');
    return PxSection(children: [
      PxSwitchRow(
        leading: PxRowIcon(CupertinoIcons.arrow_down_circle_fill, const Color(0xFF34C759)),
        title: 'Update automatically',
        value: on,
        onChanged: (v) => _set('autoUpdate', v),
      ),
      if (on) ...[
        PxSwitchRow(
          leading: PxRowIcon(CupertinoIcons.antenna_radiowaves_left_right, const Color(0xFF5E5CE6)),
          title: 'Use mobile data',
          value: p.b('updateMobile'),
          onChanged: (v) => _set('updateMobile', v),
        ),
        PxSwitchRow(
          leading: PxRowIcon(CupertinoIcons.battery_100, const Color(0xFFFF9F0A)),
          title: 'Only while charging',
          value: p.b('updateCharging'),
          onChanged: (v) => _set('updateCharging', v),
        ),
        PxRow(
          leading: PxRowIcon(CupertinoIcons.clock_fill, const Color(0xFF8E8E93)),
          title: 'Check for updates',
          value: h == 1 ? 'Every hour' : 'Every $h hours',
          chevron: true,
          onTap: () => showActions(context, title: 'Check for updates', actions: [
            for (final x in _every) PxAction(x == 1 ? 'Every hour' : 'Every $x hours', () => _set('updateHours', x)),
          ]),
        ),
      ],
    ]);
  }
}
