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
      listenable: PeerZ.instance,
      builder: (context, _) {
        final pz = PeerZ.instance;
        final on = pz.enabled;
        return PxListPage(title: 'PeerZ', children: [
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
