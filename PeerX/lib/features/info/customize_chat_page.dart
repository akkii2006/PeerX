import 'package:drift/drift.dart' show Value;
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/crypto/local_crypt.dart';
import '../../core/people/people.dart';
import '../../core/profile/avatar_store.dart';
import '../../core/relay/relay_service.dart';
import '../../data/db/database.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/wallpapers/art_scenes.dart';
import '../../design/wallpapers/wallpaper.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';

/// Make a chat yours: wallpaper, bubble colour, quick reaction, and for a
/// contact their nickname, photo, colour and private notes. Nothing here is
/// ever sent to anyone.
class CustomizeChatPage extends StatefulWidget {
  final String id;
  final bool isGroup;
  const CustomizeChatPage({super.key, required this.id, this.isGroup = false});

  @override
  State<CustomizeChatPage> createState() => _CustomizeChatPageState();
}

class _CustomizeChatPageState extends State<CustomizeChatPage> {
  String? _notes;

  @override
  void initState() {
    super.initState();
    _loadNotes();
  }

  Future<void> _loadNotes() async {
    final p = await database.chatPrefsDao.get(widget.id);
    final n = p?.notes == null ? null : await LocalCrypt().decrypt(p!.notes);
    if (mounted) setState(() => _notes = n);
  }

  Future<void> _set(ChatPrefsCompanion c) {
    Haptics.tick();
    return database.chatPrefsDao.change(widget.id, c);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: const PxTopBar(title: Text('Customise')),
      body: StreamBuilder<ChatPref?>(
        stream: database.chatPrefsDao.watch(widget.id),
        builder: (context, snap) {
          final p = snap.data;
          final contact = People.instance.contact(widget.id);
          final name = widget.isGroup ? 'Group' : People.instance.nameOf(widget.id);
          return ListView(
            padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.l, bottom: Space.xxxl),
            children: [
              _Preview(id: widget.id, prefs: p),
              const SizedBox(height: Space.section),
              if (!widget.isGroup) ...[
                PxSection(header: 'Identity', children: [
                  PxRow(
                    leading: PxAvatar(id: widget.id, name: name, size: 30),
                    title: 'Photo',
                    value: AvatarStore.pathFor(widget.id) == null ? 'Add' : 'Change',
                    chevron: true,
                    onTap: () => showActions(context, actions: [
                      PxAction('Choose a photo', () => AvatarStore.choose(widget.id), icon: CupertinoIcons.photo),
                      if (AvatarStore.pathFor(widget.id) != null)
                        PxAction('Remove photo', () => AvatarStore.remove(widget.id), icon: CupertinoIcons.trash, destructive: true),
                    ]),
                  ),
                  PxRow(
                    leading: PxRowIcon(CupertinoIcons.textformat, c.accent),
                    title: 'Nickname',
                    value: contact?.nickname?.isNotEmpty == true ? contact!.nickname : 'None',
                    chevron: true,
                    onTap: () async {
                      final v = await showTextInput(context, title: 'Nickname', initial: contact?.nickname ?? '', placeholder: 'Name', maxLength: 40);
                      if (v != null) {
                        await database.contactsDao.updateNickname(widget.id, v.trim());
                        RelayService();
                      }
                    },
                  ),
                  PxRow(
                    leading: PxRowIcon(CupertinoIcons.doc_text, const Color(0xFFFF9F0A)),
                    title: 'Notes',
                    subtitle: (_notes == null || _notes!.isEmpty) ? 'Add a private note' : _notes,
                    chevron: true,
                    onTap: () async {
                      final v = await showTextInput(context, title: 'Notes', message: 'Only you can see this.', initial: _notes ?? '', maxLength: 500, maxLines: 5);
                      if (v == null) return;
                      final t = v.trim();
                      await _set(ChatPrefsCompanion(notes: Value(t.isEmpty ? null : await LocalCrypt().encrypt(t))));
                      setState(() => _notes = t);
                    },
                  ),
                ]),
                _ColorSection(
                  title: 'Contact colour',
                  colors: People.palette,
                  value: p?.contactColor,
                  onPick: (v) => _set(ChatPrefsCompanion(contactColor: Value(v))),
                ),
              ],
              WallpaperPickerSection(value: p?.wallpaper, onPick: (w) => _set(ChatPrefsCompanion(wallpaper: Value(w)))),
              _ColorSection(
                title: 'Your bubble colour',
                colors: accentChoices,
                value: p?.bubbleColor,
                onPick: (v) => _set(ChatPrefsCompanion(bubbleColor: Value(v))),
              ),
              PxSection(header: 'Quick reaction', children: [
                PxRow(
                  title: 'Reaction',
                  trailing: Text(p?.quickEmoji ?? '❤️', style: const TextStyle(fontSize: 24)),
                  chevron: true,
                  onTap: () => _pickEmoji(context),
                ),
              ]),
            ],
          );
        },
      ),
    );
  }

  void _pickEmoji(BuildContext context) {
    final c = context.px;
    showPxSheet<void>(context, builder: (ctx) => SizedBox(
      height: 380,
      child: EmojiPicker(
        onEmojiSelected: (_, e) {
          Navigator.pop(ctx);
          _set(ChatPrefsCompanion(quickEmoji: Value(e.emoji)));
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
}

class _Preview extends StatelessWidget {
  final String id;
  final ChatPref? prefs;
  const _Preview({required this.id, required this.prefs});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final mine = prefs?.bubbleColor == null ? c.sent : Color(prefs!.bubbleColor!);
    Widget bubble(String t, bool me) => Align(
          alignment: me ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.symmetric(horizontal: Space.m + 2, vertical: Space.s),
            decoration: BoxDecoration(color: me ? mine : c.received, borderRadius: BorderRadius.circular(18)),
            child: Text(t, style: PxType.subhead.copyWith(color: me ? PxColors.onColor(mine) : c.onReceived)),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.page),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.card),
        child: SizedBox(
          height: 200,
          child: Stack(fit: StackFit.expand, children: [
            WallpaperView(spec: prefs?.wallpaper),
            Padding(
              padding: const EdgeInsets.all(Space.l),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                bubble('This is how your chat looks', false),
                bubble('Looks great! \u{1F60D}', true),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _ColorSection extends StatelessWidget {
  final String title;
  final String? footer;
  final List<Color> colors;
  final int? value;
  final ValueChanged<int?> onPick;
  const _ColorSection({required this.title, this.footer, required this.colors, required this.value, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return PxSection(header: title, footer: footer, children: [
      SizedBox(
        width: double.infinity,
        child: Padding(
        padding: const EdgeInsets.all(Space.l),
        child: Wrap(
          spacing: Space.m,
          runSpacing: Space.m,
          children: [
            _Swatch(
              selected: value == null,
              onTap: () => onPick(null),
              child: Container(
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.separator)),
                child: Icon(CupertinoIcons.nosign, size: 18, color: c.secondaryLabel),
              ),
            ),
            for (final col in colors)
              _Swatch(
                selected: value == col.value,
                onTap: () => onPick(col.value),
                child: Container(decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
              ),
          ],
        ),
      ),
      ),
    ]);
  }
}

class _Swatch extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  const _Swatch({required this.selected, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Pressable(
      onTap: onTap,
      scale: 0.88,
      child: AnimatedContainer(
        duration: Motion.fast,
        width: 40,
        height: 40,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: selected ? c.label : Colors.transparent, width: 2)),
        child: child,
      ),
    );
  }
}

/// Wallpapers to choose from, in groups: live scenes, gradients, cute
/// patterns, art, and your own photo.
class WallpaperPickerSection extends StatefulWidget {
  final String? value;
  final ValueChanged<String?> onPick;
  const WallpaperPickerSection({super.key, required this.value, required this.onPick});

  @override
  State<WallpaperPickerSection> createState() => _WallpaperPickerSectionState();
}

class _WallpaperPickerSectionState extends State<WallpaperPickerSection> {
  late int _tab = _tabFor(widget.value);

  static int _tabFor(String? v) {
    if (v == null) return 0;
    if (v.startsWith('g:')) return 1;
    if (v.startsWith('e:')) return 2;
    if (v.startsWith('a:')) return 3;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final value = widget.value;

    Widget tile(String? spec, String label, {Widget? overlay}) {
      final selected = value == spec;
      return Pressable(
        onTap: () => widget.onPick(spec),
        scale: 0.94,
        child: SizedBox(
          width: 78,
          child: Column(children: [
            AnimatedContainer(
              duration: Motion.fast,
              width: 74,
              height: 120,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: selected ? c.accent : Colors.transparent, width: 2.5)),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Stack(fit: StackFit.expand, children: [
                  spec == null ? ColoredBox(color: c.background) : WallpaperView(spec: spec, animate: false),
                  if (overlay != null) Center(child: overlay),
                ]),
              ),
            ),
            const SizedBox(height: Space.xs),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.caption.copyWith(color: selected ? c.accent : c.secondaryLabel)),
          ]),
        ),
      );
    }

    final isPhoto = value != null && value.startsWith('p:');
    final tiles = <Widget>[
      if (_tab == 0) ...[
        tile(null, 'None', overlay: Icon(CupertinoIcons.nosign, color: c.tertiaryLabel)),
        Pressable(
          onTap: () async {
            final w = await Wallpapers.pickPhoto();
            if (w != null) widget.onPick(w);
          },
          child: SizedBox(
            width: 78,
            child: Column(children: [
              Container(
                width: 74,
                height: 120,
                margin: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(11), border: isPhoto ? Border.all(color: c.accent, width: 2.5) : null),
                child: Icon(CupertinoIcons.photo_on_rectangle, color: c.accent),
              ),
              const SizedBox(height: Space.xs),
              Text('My photo', style: PxType.caption.copyWith(color: isPhoto ? c.accent : c.secondaryLabel)),
            ]),
          ),
        ),
        for (final e in Wallpapers.live.entries)
          tile('l:${e.key}', e.value),
      ],
      if (_tab == 1) for (final e in Wallpapers.gradientNames.entries) tile('g:${e.key}', e.value),
      if (_tab == 2) for (final e in cuteSpecs) tile('e:${e.id}', e.name),
      if (_tab == 3) for (final a in artSpecs) tile('a:${a.id}', a.name),
    ];

    return PxSection(header: 'Wallpaper', children: [
      Padding(
        padding: const EdgeInsets.all(Space.m),
        child: SizedBox(
          width: double.infinity,
          child: CupertinoSlidingSegmentedControl<int>(
            groupValue: _tab,
            onValueChanged: (v) {
              Haptics.tick();
              setState(() => _tab = v ?? 0);
            },
            children: const {0: Text('Live'), 1: Text('Colour'), 2: Text('Cute'), 3: Text('Art')},
          ),
        ),
      ),
      // One row that scrolls sideways.
      SizedBox(
        height: 120 + 5 + Space.xs + 22 + Space.m,
        child: ListView.separated(
          key: ValueKey(_tab),
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.m),
          itemCount: tiles.length,
          separatorBuilder: (_, __) => const SizedBox(width: Space.s),
          itemBuilder: (_, i) => tiles[i],
        ),
      ),
    ]);
  }
}
