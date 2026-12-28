import '../../app/bar_prefs.dart';
import 'package:flutter/cupertino.dart';
import '../../design/haptics.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/page.dart';
import '../../peerz/pz_home.dart';
import '../../peerz/pz_store.dart';

/// You > PeerZ: turn PeerZ on or off, and its settings.
class PeerZEntryPage extends StatelessWidget {
  const PeerZEntryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([PeerZ.instance, BarPrefs.instance]),
      builder: (context, _) {
        final pz = PeerZ.instance;
        final on = pz.enabled;
        return PxListPage(title: 'PeerZ', children: [
          // Hidden from the bottom bar: this is the way in.
          if (on && BarPrefs.instance.hidden('peerz'))
            PxSection(children: [
              PxRow(
                key: const ValueKey('peerz-open'),
                title: 'Open PeerZ',
                accentTitle: true,
                chevron: true,
                onTap: () {
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  pz.openTab.value++;
                },
              ),
            ]),
          PxSection(children: [
            PxSwitchRow(
              key: const ValueKey('peerz-on'),
              title: 'PeerZ',
              value: on,
              onChanged: (v) {
                Haptics.tap();
                pz.setEnabled(v);
              },
            ),
            if (on)
              PxSwitchRow(
                title: 'Full screen PeerZ',
                value: pz.fullScreen,
                onChanged: (v) {
                  Haptics.tap();
                  pz.setFullScreen(v);
                },
              ),
          ]),
          if (on && pz.registered)
            PxSection(children: [
              PxRow(title: 'PeerZ settings', chevron: true, onTap: () => pushPage(context, const PzSettingsPage())),
            ]),
        ]);
      },
    );
  }
}
