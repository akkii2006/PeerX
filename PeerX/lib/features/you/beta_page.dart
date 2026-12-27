import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/settings/app_prefs.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/page.dart';
import '../../peerz/pz_store.dart';
import '../../peerz/pz_theme.dart';

/// You > Beta features: things that are still new. Tap one to read what it is,
/// and switch it on or off underneath.
class BetaFeaturesPage extends StatefulWidget {
  const BetaFeaturesPage({super.key});
  @override
  State<BetaFeaturesPage> createState() => _BetaFeaturesPageState();
}

class _BetaFeaturesPageState extends State<BetaFeaturesPage> {
  bool _open = false;
  bool _openY = false;
  bool _openL = false;
  bool _openN = false;
  bool _openC = false;

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: Listenable.merge([PeerZ.instance, AppPrefs.instance]),
      builder: (context, _) {
        final on = PeerZ.instance.enabled;
        final yOn = AppPrefs.instance.b('peeryOn');
        final lOn = AppPrefs.instance.b('liveLocation');
        final nOn = AppPrefs.instance.b('notesBeta');
        final cOn = AppPrefs.instance.b('cloudBeta');
        return PxListPage(title: 'Beta features', children: [
          PxSection(children: [
            PxRow(
              leading: PxRowIcon(CupertinoIcons.qrcode, const Color(0xFF00B8A9)),
              title: 'PeerY',
              value: yOn ? 'On' : 'Off',
              trailing: AnimatedRotation(turns: _openY ? 0.25 : 0, duration: const Duration(milliseconds: 180), child: Icon(CupertinoIcons.chevron_right, size: 16, color: c.tertiaryLabel)),
              onTap: () => setState(() => _openY = !_openY),
            ),
            if (_openY) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.m),
                child: Text('Send files by QR code. No internet needed.', style: PxType.subhead.copyWith(color: c.secondaryLabel)),
              ),
              PxSwitchRow(
                title: 'Use PeerY',
                value: yOn,
                onChanged: (v) {
                  Haptics.tap();
                  AppPrefs.instance.set('peeryOn', v);
                },
              ),
            ],
          ]),
          PxSection(children: [
            PxRow(
              leading: PxRowIcon(CupertinoIcons.location_fill, const Color(0xFF007AFF)),
              title: 'Location',
              value: lOn ? 'On' : 'Off',
              trailing: AnimatedRotation(turns: _openL ? 0.25 : 0, duration: const Duration(milliseconds: 180), child: Icon(CupertinoIcons.chevron_right, size: 16, color: c.tertiaryLabel)),
              onTap: () => setState(() => _openL = !_openL),
            ),
            if (_openL) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.m),
                child: Text('Share a place, where you are, or your live location in a chat.', style: PxType.subhead.copyWith(color: c.secondaryLabel)),
              ),
              PxSwitchRow(
                title: 'Share location',
                value: lOn,
                onChanged: (v) {
                  Haptics.tap();
                  AppPrefs.instance.set('liveLocation', v);
                },
              ),
            ],
          ]),
          PxSection(children: [
            PxRow(
              leading: PxRowIcon(CupertinoIcons.cloud_fill, const Color(0xFF0A84FF)),
              title: 'PeerX Cloud',
              value: cOn ? 'On' : 'Off',
              trailing: AnimatedRotation(turns: _openC ? 0.25 : 0, duration: const Duration(milliseconds: 180), child: Icon(CupertinoIcons.chevron_right, size: 16, color: c.tertiaryLabel)),
              onTap: () => setState(() => _openC = !_openC),
            ),
            if (_openC) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.m),
                child: Text('Encrypted file storage on the PeerX server. Needs an invite.', style: PxType.subhead.copyWith(color: c.secondaryLabel)),
              ),
              PxSwitchRow(
                key: const ValueKey('beta-cloud'),
                title: 'Use PeerX Cloud',
                value: cOn,
                onChanged: (v) {
                  Haptics.tap();
                  AppPrefs.instance.set('cloudBeta', v);
                },
              ),
              if (cOn)
                PxSwitchRow(
                  key: const ValueKey('beta-cloud-tab'),
                  title: 'In the tab bar',
                  value: AppPrefs.instance.b('cloudTab'),
                  onChanged: (v) {
                    Haptics.tap();
                    AppPrefs.instance.set('cloudTab', v);
                  },
                ),
            ],
          ]),
          if (defaultTargetPlatform == TargetPlatform.android)
            PxSection(children: [
              PxRow(
                leading: PxRowIcon(CupertinoIcons.bell_fill, const Color(0xFFFF9500)),
                title: 'Reminders',
                value: nOn ? 'On' : 'Off',
                trailing: AnimatedRotation(turns: _openN ? 0.25 : 0, duration: const Duration(milliseconds: 180), child: Icon(CupertinoIcons.chevron_right, size: 16, color: c.tertiaryLabel)),
                onTap: () => setState(() => _openN = !_openN),
              ),
              if (_openN) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.m),
                  child: Text('Reminders, checklists and Call me in your own chat.', style: PxType.subhead.copyWith(color: c.secondaryLabel)),
                ),
                PxSwitchRow(
                  title: 'Use reminders',
                  value: nOn,
                  onChanged: (v) {
                    Haptics.tap();
                    AppPrefs.instance.set('notesBeta', v);
                  },
                ),
              ],
            ]),
        ]);
      },
    );
  }
}
