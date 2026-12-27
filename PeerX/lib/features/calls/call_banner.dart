import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/calls/call_service.dart';
import '../../core/messages/call_log.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/people/people.dart';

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
          CallPhase.calling => call.remoteRinging ? 'Ringing...' : 'Calling...',
          _ => 'Connecting...',
        };
        return Column(
          children: [
            Material(
              color: AppPrefs.instance.i('bannerColour') == 1 ? AppPrefs.instance.accent : const Color(0xFF34C759),
              child: InkWell(
                onTap: call.reopen,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, top + 6, 8, 6),
                  child: Row(
                    children: [
                      Icon(call.videoOn || call.remoteVideo ? CupertinoIcons.video_camera_solid : CupertinoIcons.phone_fill,
                          size: 18, color: Colors.white),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FutureBuilder<String>(
                          future: Future.value(call.peerId == null ? '' : People.instance.nameOf(call.peerId!)),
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
                        icon: const Icon(CupertinoIcons.phone_down_fill, color: Colors.white, size: 20),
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
