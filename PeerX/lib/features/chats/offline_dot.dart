import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/people/presence.dart';
import '../../design/widgets/overlays.dart';

/// A small orange dot, shown only after the app has failed to reach PeerX for
/// a few seconds. Tapping it says what it means.
class OfflineDot extends StatelessWidget {
  final double size;
  const OfflineDot({super.key, this.size = 9});

  static const color = Color(0xFFFF9F0A);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Presence.instance,
      builder: (context, _) {
        if (!Presence.instance.struggling) return const SizedBox.shrink();
        return GestureDetector(
          key: const ValueKey('offline-dot'),
          behavior: HitTestBehavior.opaque,
          onTap: () => showToast(context, "Can't reach PeerX right now. Messages will send when it's back.", icon: CupertinoIcons.wifi_exclamationmark),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Semantics(
              label: 'Not connected',
              child: Container(width: size, height: size, decoration: const BoxDecoration(color: color, shape: BoxShape.circle)),
            ),
          ),
        );
      },
    );
  }
}
