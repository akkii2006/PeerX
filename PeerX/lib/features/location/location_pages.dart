import 'dart:async';
import 'dart:io';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/identity/identity_service.dart';
import '../../core/location/live_location.dart';
import '../../core/location/location_card.dart';
import '../../core/people/people.dart';
import '../../core/people/presence.dart';
import '../../core/settings/app_prefs.dart';
import '../../data/db/database.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import 'apple_map.dart';

const _blue = Color(0xFF007AFF);
const _green = Color(0xFF34C759);

/// "just now", "20s ago", "5 min ago", "2 h ago".
String agoLabel(int ms, [int? now]) {
  final d = (now ?? DateTime.now().millisecondsSinceEpoch) - ms;
  if (d < 10 * 1000) return 'just now';
  if (d < 60 * 1000) return '${d ~/ 1000}s ago';
  if (d < 60 * 60 * 1000) return '${d ~/ 60000} min ago';
  if (d < 24 * 60 * 60 * 1000) return '${d ~/ 3600000} h ago';
  return '${d ~/ 86400000} d ago';
}

String _clock(BuildContext context, int ms) => TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(ms)).format(context);

/// Opens the place in the phone's maps app, for directions.
Future<void> openInMaps(double lat, double lon, String name) async {
  final label = Uri.encodeComponent(name.isEmpty ? 'Location' : name);
  final uri = Platform.isIOS
      ? Uri.parse('maps://?ll=$lat,$lon&q=$label')
      : Uri.parse('geo:$lat,$lon?q=$lat,$lon($label)');
  try {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      await launchUrl(Uri.parse('https://maps.apple.com/?ll=$lat,$lon&q=$label'), mode: LaunchMode.externalApplication);
    }
  } catch (_) {}
}

// ── Sending ───────────────────────────────────────────────────────────────────

/// Attach > Location: send where I am, a place I search for, a spot I move
/// the map to, or share my live location.
class LocationPickerPage extends StatefulWidget {
  final String chat;
  final bool allowLive;
  const LocationPickerPage({super.key, required this.chat, this.allowLive = true});

  @override
  State<LocationPickerPage> createState() => _LocationPickerPageState();
}

class _LocationPickerPageState extends State<LocationPickerPage> {
  final _map = AppleMapController();
  final _search = TextEditingController();
  LivePos? _me;
  (double, double)? _center;
  List<MapPlace> _results = const [];
  MapPlace? _picked;
  bool _searching = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _locate();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    final denied = await LiveLocation.allow();
    if (denied != null) {
      if (mounted) setState(() => _error = denied);
      return;
    }
    final p = await LiveLocation.here();
    if (!mounted) return;
    if (p == null) {
      setState(() => _error = 'Could not get your location');
      return;
    }
    setState(() => _me = p);
  }

  bool get _movedAway {
    final me = _me, c = _center;
    if (me == null || c == null) return false;
    return (me.lat - c.$1).abs() > 0.0004 || (me.lon - c.$2).abs() > 0.0004;
  }

  Future<void> _done(Future<String?> job, {Future<void> Function()? after}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final err = await job;
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      showToast(context, err);
      return;
    }
    Haptics.success();
    if (after != null) await after();
    if (mounted) Navigator.pop(context, true);
  }

  /// iPhone: with location only "While Using", sharing stops if iOS closes
  /// PeerX. Ask for "Always"; if iOS won't ask again, offer Settings.
  Future<void> _askAlways() async {
    if (Platform.isAndroid) return _askBattery();
    final s = await LiveLocation.askAlways();
    if (s != 'whenInUse' || !mounted) return;
    final go = await showConfirm(context,
        title: 'Keep sharing when PeerX is closed?', message: 'Set Location to Always in Settings.', confirm: 'Open Settings');
    if (go) await Geolocator.openAppSettings();
  }

  /// Android: battery saving can pause PeerX's internet when the phone
  /// sits still with the screen off, so updates would bunch up. Asks once
  /// a share to leave PeerX out of it; skipping is fine.
  Future<void> _askBattery() async {
    try {
      if (await Permission.ignoreBatteryOptimizations.isGranted || !mounted) return;
      final go = await showConfirm(context, title: 'Keep sharing with the screen off?', message: 'Let PeerX run without battery limits.', confirm: 'Allow');
      if (go) await Permission.ignoreBatteryOptimizations.request();
    } catch (_) {}
  }

  void _sendHere() {
    final me = _me;
    if (me == null) return;
    _done(LiveLocation.instance.sendPlace(widget.chat, lat: me.lat, lon: me.lon, mine: true));
  }

  void _sendSpot() {
    final c = _center;
    if (c == null) return;
    _done(LiveLocation.instance.sendPlace(widget.chat, lat: c.$1, lon: c.$2));
  }

  void _sendPicked() {
    final p = _picked;
    if (p == null) return;
    _done(LiveLocation.instance.sendPlace(widget.chat, lat: p.lat, lon: p.lon, name: p.name, address: p.address));
  }

  Future<void> _shareLive() async {
    Duration? length;
    var chosen = false;
    // The default length (You > Privacy > Location) comes first.
    final first = AppPrefs.instance.i('locDefaultLen').clamp(0, liveLengths.length - 1);
    final ordered = [liveLengths[first], for (var i = 0; i < liveLengths.length; i++) if (i != first) liveLengths[i]];
    await showActions(context, title: 'Share live location', actions: [
      for (final (label, d) in ordered)
        PxAction(label, () {
          chosen = true;
          length = d;
        }),
    ]);
    if (!chosen || !mounted) return;
    if (AppPrefs.instance.b('locAskGroups')) {
      final group = await database.groupsDao.getGroup(widget.chat);
      if (group != null && mounted) {
        final ok = await showConfirm(context, title: 'Share your live location with ${group.name}?', confirm: 'Share');
        if (!ok || !mounted) return;
      }
    }
    _done(LiveLocation.instance.share(widget.chat, length), after: _askAlways);
  }

  void _runSearch(String q) {
    if (q.trim().isEmpty) return;
    setState(() => _searching = true);
    _map.search(q.trim());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final me = _me;
    final top = MediaQuery.of(context).padding.top;
    final picked = _picked;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      resizeToAvoidBottomInset: false,
      body: Column(children: [
        Container(
          color: c.groupedBackground,
          padding: EdgeInsets.fromLTRB(Space.s, top + Space.xs, Space.s, Space.s),
          child: Row(children: [
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: Space.s),
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel', style: PxType.body.copyWith(color: c.accent)),
            ),
            Expanded(
              child: CupertinoSearchTextField(
                key: const ValueKey('place-search'),
                controller: _search,
                placeholder: 'Search for a place',
                backgroundColor: c.fill,
                style: PxType.body.copyWith(color: c.label),
                onSubmitted: _runSearch,
                onSuffixTap: () {
                  _search.clear();
                  setState(() {
                    _results = const [];
                    _searching = false;
                  });
                },
              ),
            ),
          ]),
        ),
        Expanded(
          child: Stack(children: [
            Positioned.fill(
              child: me == null
                  ? Center(
                      child: _error == null
                          ? const CupertinoActivityIndicator()
                          : Padding(
                              padding: const EdgeInsets.all(Space.xl),
                              child: Text(_error!, textAlign: TextAlign.center, style: PxType.body.copyWith(color: c.secondaryLabel)),
                            ),
                    )
                  : AppleMap(
                      lat: me.lat,
                      lon: me.lon,
                      span: 0.008,
                      interactive: true,
                      controller: _map,
                      points: [
                        MapPoint(id: 'me', lat: me.lat, lon: me.lon, title: 'You', color: _blue, glyph: '●'),
                        if (picked != null) MapPoint(id: 'picked', lat: picked.lat, lon: picked.lon, title: picked.name),
                      ],
                      onCenter: (lat, lon) => setState(() => _center = (lat, lon)),
                      onResults: (r) => setState(() {
                        _results = r;
                        _searching = false;
                      }),
                    ),
            ),
            // The spot in the middle of the map, when it's been moved.
            if (_movedAway && picked == null)
              IgnorePointer(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 34),
                    child: Icon(CupertinoIcons.map_pin, size: 38, color: c.destructive),
                  ),
                ),
              ),
            if (_results.isNotEmpty || _searching)
              Positioned(
                left: Space.m,
                right: Space.m,
                top: Space.s,
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 300),
                  decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(14), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 12)]),
                  child: _searching
                      ? const Padding(padding: EdgeInsets.all(Space.l), child: CupertinoActivityIndicator())
                      : ListView(
                          shrinkWrap: true,
                          padding: EdgeInsets.zero,
                          children: [
                            for (final p in _results)
                              PxRow(
                                leading: PxRowIcon(CupertinoIcons.map_pin_ellipse, c.destructive),
                                title: p.name,
                                subtitle: p.address.isEmpty ? null : p.address,
                                onTap: () {
                                  Haptics.tick();
                                  FocusScope.of(context).unfocus();
                                  setState(() {
                                    _picked = p;
                                    _results = const [];
                                  });
                                  _map.centerOn(p.lat, p.lon, zoom: true);
                                },
                              ),
                          ],
                        ),
                ),
              ),
          ]),
        ),
        Container(
          color: c.groupedBackground,
          padding: EdgeInsets.fromLTRB(0, Space.m, 0, Space.m + MediaQuery.of(context).padding.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (picked != null)
              PxSection(margin: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.m), children: [
                PxRow(
                  leading: PxRowIcon(CupertinoIcons.map_pin_ellipse, c.destructive),
                  title: picked.name,
                  subtitle: picked.address.isEmpty ? null : picked.address,
                  trailing: CupertinoButton(
                    padding: EdgeInsets.zero,
                    minSize: 30,
                    onPressed: () => setState(() => _picked = null),
                    child: Icon(CupertinoIcons.xmark_circle_fill, color: c.tertiaryLabel),
                  ),
                ),
              ]),
            PxSection(margin: const EdgeInsets.symmetric(horizontal: Space.page), children: [
              if (picked != null)
                PxRow(
                  key: const ValueKey('send-place'),
                  leading: PxRowIcon(CupertinoIcons.paperplane_fill, c.accent),
                  title: 'Send ${picked.name}',
                  onTap: _busy ? null : _sendPicked,
                )
              else if (_movedAway)
                PxRow(
                  key: const ValueKey('send-spot'),
                  leading: PxRowIcon(CupertinoIcons.map_pin, c.destructive),
                  title: 'Send this spot',
                  onTap: _busy ? null : _sendSpot,
                ),
              PxRow(
                key: const ValueKey('send-here'),
                leading: PxRowIcon(CupertinoIcons.location_fill, _blue),
                title: 'Send my current location',
                onTap: me == null || _busy ? null : _sendHere,
              ),
              if (widget.allowLive)
                PxRow(
                  key: const ValueKey('share-live'),
                  leading: PxRowIcon(CupertinoIcons.dot_radiowaves_left_right, _green),
                  title: 'Share live location',
                  onTap: _busy ? null : _shareLive,
                ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// How long to share for.
const liveLengths = <(String, Duration?)>[
  ('15 minutes', Duration(minutes: 15)),
  ('1 hour', Duration(hours: 1)),
  ('8 hours', Duration(hours: 8)),
  ('Until I stop', null),
];

// ── In the chat ───────────────────────────────────────────────────────────────

/// A location in the chat: a small map, what it is, and for a live one, how
/// fresh it is and a Stop button for the person sharing.
class LocationCardView extends StatefulWidget {
  final Message message;
  final LocationCard card;
  final bool mine;
  final String? senderName;
  final VoidCallback onOpen;
  final void Function(GlobalKey key)? onLongPress;
  final GlobalKey? cardKey;
  const LocationCardView({super.key, required this.message, required this.card, required this.mine, required this.onOpen, this.senderName, this.onLongPress, this.cardKey});

  @override
  State<LocationCardView> createState() => _LocationCardViewState();
}

class _LocationCardViewState extends State<LocationCardView> {
  Timer? _tick;

  Future<void> _refresh(BuildContext context) async {
    Haptics.tap();
    final sent = await LiveLocation.instance.askRefresh(widget.message);
    if (!mounted) return;
    setState(() {});
    if (!sent) return;
    final online = Presence.instance.isOnline(widget.message.fromId);
    showToast(this.context, online ? 'Asked for a fresh location' : 'Waiting for their next update');
  }

  @override
  void initState() {
    super.initState();
    // "Updated 20s ago" keeps counting.
    if (widget.card.live) _tick = Timer.periodic(const Duration(seconds: 10), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final key = widget.cardKey ?? GlobalKey();
    return ListenableBuilder(
      listenable: LiveLocation.instance,
      builder: (context, _) {
        final live = LiveLocation.instance;
        final card = widget.card;
        final id = widget.message.messageId;
        final pos = live.positionOf(id, card);
        final active = card.live && live.isActive(id, card);
        final canStop = active && widget.mine && live.isMine(id);
        final canRefresh = active && !widget.mine;
        final pictures = AppPrefs.instance.b('locMapPics');
        final title = card.live ? (active ? 'Live location' : 'Live location ended') : (card.name.isNotEmpty ? card.name : 'Location');
        final now = DateTime.now().millisecondsSinceEpoch;
        String? sub;
        if (card.live && active) {
          sub = 'Updated ${agoLabel(pos.at, now)}${card.until > 0 ? ' · until ${_clock(context, card.until)}' : ''}';
        } else if (card.live) {
          sub = 'Last updated ${agoLabel(pos.at, now)}';
        } else if (card.address.isNotEmpty) {
          sub = card.address;
        }
        final pinColor = card.live ? (active ? _green : c.secondaryLabel) : c.destructive;
        return Align(
          alignment: widget.mine ? Alignment.centerRight : Alignment.centerLeft,
          child: GestureDetector(
            onTap: widget.onOpen,
            onLongPress: widget.onLongPress == null
                ? null
                : () {
                    Haptics.lift();
                    widget.onLongPress!(key);
                  },
            child: RepaintBoundary(
              key: key,
              child: Container(
                width: 250,
                margin: const EdgeInsets.symmetric(vertical: Space.xs, horizontal: Space.xs),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: c.isDark ? const Color(0xFF1C1C1E) : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: c.separator.withOpacity(0.5), width: 0.5),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  if (widget.senderName != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0),
                      child: Text(widget.senderName!, style: PxType.caption.copyWith(color: c.secondaryLabel, fontWeight: FontWeight.w600)),
                    ),
                  if (pictures)
                    SizedBox(
                      height: 140,
                      child: MapPicture(key: ValueKey('map-$id'), lat: pos.lat, lon: pos.lon, span: 0.006, pin: pinColor),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s + 2),
                    child: Row(children: [
                      Icon(card.live ? CupertinoIcons.dot_radiowaves_left_right : CupertinoIcons.map_pin_ellipse, size: 18, color: pinColor),
                      const SizedBox(width: Space.s),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600)),
                          if (sub != null) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: PxType.caption.copyWith(color: c.secondaryLabel)),
                        ]),
                      ),
                      if (canRefresh)
                        CupertinoButton(
                          key: ValueKey('refresh-live-$id'),
                          padding: const EdgeInsets.all(6),
                          minSize: 0,
                          onPressed: live.canAskRefresh(id) ? () => _refresh(context) : null,
                          child: Icon(CupertinoIcons.arrow_clockwise, size: 20, color: live.canAskRefresh(id) ? c.accent : c.tertiaryLabel),
                        ),
                      if (canStop)
                        CupertinoButton(
                          key: ValueKey('stop-live-$id'),
                          padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 6),
                          minSize: 0,
                          color: c.destructive.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(100),
                          onPressed: () async {
                            Haptics.tap();
                            await LiveLocation.instance.stop(id);
                          },
                          child: Text('Stop', style: PxType.subhead.copyWith(color: c.destructive, fontWeight: FontWeight.w600)),
                        ),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ── Full map ──────────────────────────────────────────────────────────────────

/// One location (or everyone sharing live in this chat) on a full map.
class LocationMapPage extends StatefulWidget {
  final String chat;
  final Message message;
  final LocationCard card;
  const LocationMapPage({super.key, required this.chat, required this.message, required this.card});

  @override
  State<LocationMapPage> createState() => _LocationMapPageState();
}

class _LocationMapPageState extends State<LocationMapPage> {
  final _map = AppleMapController();
  List<(Message, LocationCard)> _others = const [];
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _loadOthers();
    _tick = Timer.periodic(const Duration(seconds: 10), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// Everyone else sharing live in this chat right now.
  Future<void> _loadOthers() async {
    if (!widget.card.live) return;
    final rows = await database.messagesDao.recentForBrowsing(widget.chat, limit: 300);
    final found = <(Message, LocationCard)>[];
    for (final m in rows) {
      final card = LocationCard.parse(m.plaintext);
      if (card != null && card.live && m.messageId != widget.message.messageId && LiveLocation.instance.isActive(m.messageId, card)) found.add((m, card));
    }
    if (mounted) setState(() => _others = found);
  }

  String _who(Message m) => m.fromId == IdentityService().deviceId ? 'You' : People.instance.nameOf(m.fromId);

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: LiveLocation.instance,
      builder: (context, _) {
        final live = LiveLocation.instance;
        final card = widget.card;
        final id = widget.message.messageId;
        final pos = live.positionOf(id, card);
        final active = card.live && live.isActive(id, card);
        final mine = widget.message.fromId == IdentityService().deviceId;
        final everyone = [(widget.message, card), ..._others];
        final points = [
          for (final (m, k) in everyone)
            () {
              final p = live.positionOf(m.messageId, k);
              final who = _who(m);
              return MapPoint(
                id: m.messageId,
                lat: p.lat,
                lon: p.lon,
                title: k.live ? who : (k.name.isNotEmpty ? k.name : who),
                color: k.live ? (live.isActive(m.messageId, k) ? _green : const Color(0xFF8E8E93)) : const Color(0xFFFF3B30),
                glyph: k.live ? (who.isEmpty ? '' : who.characters.first.toUpperCase()) : '',
              );
            }(),
        ];
        final title = card.live ? (mine ? 'Your live location' : '${_who(widget.message)}\'s live location') : (card.name.isNotEmpty ? card.name : 'Location');
        final now = DateTime.now().millisecondsSinceEpoch;
        final sub = card.live
            ? (active ? 'Updated ${agoLabel(pos.at, now)}${card.until > 0 ? ' · until ${_clock(context, card.until)}' : ''}' : 'Ended · last updated ${agoLabel(pos.at, now)}')
            : (card.address.isNotEmpty ? card.address : '${card.lat.toStringAsFixed(5)}, ${card.lon.toStringAsFixed(5)}');
        return Scaffold(
          backgroundColor: c.groupedBackground,
          extendBodyBehindAppBar: true,
          appBar: PxTopBar(title: Text(card.live ? 'Live location' : 'Location')),
          body: Column(children: [
            Expanded(
              child: AppleMap(
                lat: pos.lat,
                lon: pos.lon,
                span: 0.008,
                interactive: true,
                controller: _map,
                points: points,
              ),
            ),
            Container(
              color: c.groupedBackground,
              padding: EdgeInsets.fromLTRB(0, Space.m, 0, Space.m + MediaQuery.of(context).padding.bottom),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                PxSection(margin: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.m), children: [
                  PxRow(
                    leading: PxRowIcon(card.live ? CupertinoIcons.dot_radiowaves_left_right : CupertinoIcons.map_pin_ellipse, card.live ? (active ? _green : const Color(0xFF8E8E93)) : c.destructive),
                    title: title,
                    subtitle: sub,
                    onTap: () => _map.centerOn(pos.lat, pos.lon, zoom: true),
                  ),
                  for (final (m, k) in _others)
                    PxRow(
                      leading: PxRowIcon(CupertinoIcons.person_fill, _green),
                      title: _who(m),
                      subtitle: 'Updated ${agoLabel(live.positionOf(m.messageId, k).at, now)}',
                      onTap: () {
                        final p = live.positionOf(m.messageId, k);
                        _map.centerOn(p.lat, p.lon, zoom: true);
                      },
                    ),
                ]),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.page),
                  child: Row(children: [
                    Expanded(child: PxButton('Open in Maps', icon: CupertinoIcons.map, style: PxButtonStyle.tinted, onPressed: () => openInMaps(pos.lat, pos.lon, card.name))),
                    if (active && mine && live.isMine(id)) ...[
                      const SizedBox(width: Space.m),
                      Expanded(
                        child: PxButton('Stop sharing', style: PxButtonStyle.destructive, onPressed: () async {
                          Haptics.tap();
                          await live.stop(id);
                        }),
                      ),
                    ],
                  ]),
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }
}

/// Opens the picker from the attach menu. Returns true if something was sent.
Future<bool> openLocationPicker(BuildContext context, String chat, {required bool allowLive}) async =>
    await pushPage<bool>(context, LocationPickerPage(chat: chat, allowLive: allowLive), fullscreen: true) == true;
