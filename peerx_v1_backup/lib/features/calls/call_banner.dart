import 'package:flutter/material.dart';
import '../../core/calls/call_service.dart';
import '../../core/messages/call_log.dart';
import '../../core/relay/relay_service.dart';
import '../../shared/theme/app_theme.dart';

/// Wraps the whole app. While a call is going and its screen is minimised, a
/// slim bar sits at the top; tap it to go back to the call.
class CallBanner extends StatelessWidget {
  final Widget child;
  const CallBanner({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CallService(),
      builder: (context, _) {
        final call = CallService();
        final show = call.inCall && !call.screenOpen && call.phase != CallPhase.ringing;
        if (!show) return child;

        final top = MediaQuery.of(context).padding.top;
        final label = switch (call.phase) {
          CallPhase.active => formatCallLength(call.seconds),
          CallPhase.calling => 'Calling...',
          _ => 'Connecting...',
        };
        return Column(
          children: [
            Material(
              color: AppTheme.primary,
              child: InkWell(
                onTap: call.reopen,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, top + 6, 8, 6),
                  child: Row(
                    children: [
                      Icon(call.videoOn || call.remoteVideo ? Icons.videocam_rounded : Icons.call_rounded,
                          size: 18, color: Colors.white),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FutureBuilder<String>(
                          future: call.peerId == null ? null : RelayService().displayNameOf(call.peerId!),
                          builder: (_, n) => Text(
                            '${n.data ?? ''}  ·  $label  ·  tap to return',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'End call',
                        icon: const Icon(Icons.call_end_rounded, color: Colors.white, size: 20),
                        onPressed: call.hangUp,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
            ),
          ],
        );
      },
    );
  }
}
