import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/location/live_location.dart';
import '../../core/settings/app_prefs.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import 'location_pages.dart' show liveLengths;

/// You > Privacy > Location: how live location is shared.
class LocationSettingsPage extends StatelessWidget {
  const LocationSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppPrefs.instance, LiveLocation.instance]),
      builder: (context, _) {
        final c = context.px;
        final p = AppPrefs.instance;
        void set(String k, Object v) => p.set(k, v);

        Widget sw(String key, String title, IconData icon, Color color, {VoidCallback? after}) => PxSwitchRow(
              key: ValueKey('loc-$key'),
              leading: PxRowIcon(icon, color),
              title: title,
              value: p.b(key),
              onChanged: (v) {
                Haptics.tap();
                set(key, v);
                after?.call();
              },
            );

        Widget slider(String key, String title, double min, double max, String Function(double) fmt, {int? divisions}) {
          final v = p.d(key).clamp(min, max);
          return Padding(
            key: ValueKey('loc-$key'),
            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.s),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(title, style: PxType.body.copyWith(color: c.label))),
                Text(fmt(v), style: PxType.body.copyWith(color: c.secondaryLabel)),
              ]),
              SizedBox(
                width: double.infinity,
                child: CupertinoSlider(
                  value: v,
                  min: min,
                  max: max,
                  divisions: divisions,
                  activeColor: c.accent,
                  onChanged: (x) => set(key, x.roundToDouble()),
                ),
              ),
            ]),
          );
        }

        final shares = LiveLocation.instance.myShares;
        final len = p.i('locDefaultLen').clamp(0, liveLengths.length - 1);

        return PxListPage(title: 'Location', children: [
          if (shares.isNotEmpty)
            PxSection(header: 'Sharing now', children: [
              for (final s in shares)
                FutureBuilder<String>(
                  future: LiveLocation.chatName(s.chat),
                  builder: (context, name) => PxRow(
                    leading: PxRowIcon(CupertinoIcons.dot_radiowaves_left_right, const Color(0xFF34C759)),
                    title: name.data ?? '',
                    value: s.until == 0 ? 'Until you stop' : 'Until ${TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(s.until)).format(context)}',
                    trailing: CupertinoButton(
                      padding: const EdgeInsets.only(left: Space.s),
                      minSize: 0,
                      onPressed: () => LiveLocation.instance.stop(s.messageId),
                      child: Text('Stop', style: PxType.body.copyWith(color: c.destructive, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
              if (shares.length > 1)
                PxRow(title: 'Stop all', destructive: true, onTap: () => LiveLocation.instance.stopAll()),
            ]),
          PxSection(children: [
            sw('locKeepAlive', 'Keep sharing after closing PeerX', CupertinoIcons.arrow_2_circlepath, const Color(0xFF34C759), after: LiveLocation.instance.keepAliveChanged),
            sw('locRefresh', 'Let others refresh my location', CupertinoIcons.arrow_clockwise, const Color(0xFF007AFF)),
            sw('locPrecise', 'Precise location', CupertinoIcons.scope, const Color(0xFFFF9500)),
          ]),
          if (Platform.isIOS)
            PxSection(children: [
              sw('locLiveActivity', 'Lock Screen while sharing', CupertinoIcons.lock_fill, const Color(0xFF5E5CE6)),
              sw('locViewerActivity', 'Lock Screen when someone shares', CupertinoIcons.person_2_fill, const Color(0xFF5E5CE6)),
            ]),
          PxSection(children: [
            slider('locEvery', 'Send an update every', 10, 120, (v) => v < 60 ? '${v.round()} s' : '${(v / 60).toStringAsFixed(v % 60 == 0 ? 0 : 1)} min', divisions: 22),
            slider('locMoveM', 'Send early when I move', 10, 200, (v) => '${v.round()} m', divisions: 19),
            slider('locMaxHours', 'Stop "Until I stop" after', 0, 72, (v) => v == 0 ? 'Never' : '${v.round()} h', divisions: 72),
            slider('locBattery', 'Pause when battery is below', 0, 50, (v) => v == 0 ? 'Off' : '${v.round()}%', divisions: 10),
          ]),
          PxSection(children: [
            PxRow(
              key: const ValueKey('loc-locDefaultLen'),
              leading: PxRowIcon(CupertinoIcons.timer, const Color(0xFF8E8E93)),
              title: 'Default share length',
              value: liveLengths[len].$1,
              chevron: true,
              onTap: () => showActions(context, title: 'Default share length', actions: [
                for (var i = 0; i < liveLengths.length; i++) PxAction(liveLengths[i].$1, () => set('locDefaultLen', i)),
              ]),
            ),
            sw('locAskGroups', 'Ask before sharing in groups', CupertinoIcons.person_3_fill, const Color(0xFF30B0C7)),
            sw('locMapPics', 'Show map pictures in chats', CupertinoIcons.map_fill, const Color(0xFFFF3B30)),
          ]),
        ]);
      },
    );
  }
}
