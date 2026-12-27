import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../../core/calls/call_service.dart';
import '../../core/messages/call_log.dart';
import '../../core/relay/relay_service.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/contact_avatar.dart';

/// Full-screen voice call: calling, ringing, in progress, and ended.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> with SingleTickerProviderStateMixin {
  final _call = CallService();
  late final AnimationController _pulse;
  final _remoteView = RTCVideoRenderer();
  final _localView  = RTCVideoRenderer();
  bool _viewsReady = false;
  String _name = '';
  String? _nameFor;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))
      ..repeat();
    _call.addListener(_onChange);
    _loadName();
    _initViews();
  }

  Future<void> _initViews() async {
    await _remoteView.initialize();
    await _localView.initialize();
    if (!mounted) return;
    _viewsReady = true;
    _syncViews();
    setState(() {});
  }

  void _syncViews() {
    if (!_viewsReady) return;
    final remote = _call.remoteVideo ? _call.remoteStream : null;
    final local  = _call.videoOn ? _call.localVideoStream : null;
    if (_remoteView.srcObject != remote) _remoteView.srcObject = remote;
    if (_localView.srcObject != local) _localView.srcObject = local;
  }

  @override
  void dispose() {
    _call.removeListener(_onChange);
    _remoteView.srcObject = null;
    _localView.srcObject = null;
    _remoteView.dispose();
    _localView.dispose();
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _loadName() async {
    final id = _call.peerId;
    if (id == null || id == _nameFor) return;
    _nameFor = id;
    final n = await RelayService().displayNameOf(id);
    if (mounted) setState(() => _name = n);
  }

  void _onChange() {
    if (!mounted) return;
    _loadName();
    // CallService closes this screen itself when the call is over.
    _syncViews();
    setState(() {});
  }

  String get _status {
    switch (_call.phase) {
      case CallPhase.calling:    return 'Calling...';
      case CallPhase.ringing:    return 'Incoming voice call';
      case CallPhase.connecting: return 'Connecting...';
      case CallPhase.active:     return formatCallLength(_call.seconds);
      case CallPhase.ended:      return _call.endNote.isEmpty ? 'Call ended' : _call.endNote;
      case CallPhase.idle:       return '';
    }
  }

  bool get _ringingAnim =>
      _call.phase == CallPhase.calling ||
      _call.phase == CallPhase.ringing ||
      _call.phase == CallPhase.connecting;

  @override
  Widget build(BuildContext context) {
    final id = _call.peerId ?? ' ';
    final ended = _call.phase == CallPhase.ended;
    if (_viewsReady && (_call.remoteVideo || _call.videoOn) && !ended) {
      return _videoLayout();
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _call.minimize();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0F3D3A), Color(0xFF07201F), Colors.black],
              stops: [0, 0.55, 1],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    tooltip: 'Minimise',
                    icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 32),
                    onPressed: _call.phase == CallPhase.ringing ? null : _call.minimize,
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_rounded, size: 13, color: Colors.white.withOpacity(0.55)),
                    const SizedBox(width: 6),
                    Text(
                      'End-to-end encrypted',
                      style: TextStyle(fontSize: 12.5, color: Colors.white.withOpacity(0.55)),
                    ),
                  ],
                ),
                const Spacer(flex: 2),

                // Avatar with soft rings that spread while it rings
                SizedBox(
                  width: 280,
                  height: 280,
                  child: AnimatedBuilder(
                    animation: _pulse,
                    builder: (context, child) => CustomPaint(
                      painter: _RingsPainter(
                        t: _pulse.value,
                        active: _ringingAnim,
                        talking: _call.phase == CallPhase.active,
                      ),
                      child: child,
                    ),
                    child: Center(
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: AppTheme.primary.withOpacity(0.45),
                              blurRadius: 40,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: ContactAvatar(
                          deviceId: id,
                          name: _name.isEmpty ? '?' : _name,
                          size: 132,
                          radius: 66,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  _name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(
                    _status,
                    key: ValueKey(_status),
                    style: TextStyle(
                      fontSize: 17,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: ended ? Colors.redAccent.shade100 : Colors.white.withOpacity(0.72),
                    ),
                  ),
                ),
                const Spacer(flex: 3),

                // Controls
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: _call.phase == CallPhase.ringing
                      ? _incomingButtons()
                      : _callButtons(ended),
                ),
                const SizedBox(height: 44),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _videoLayout() {
    final top = MediaQuery.of(context).padding.top;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _call.minimize();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // The other person full screen, or a calm backdrop until they turn
            // their camera on.
            if (_call.remoteVideo)
              RTCVideoView(
                _remoteView,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              )
            else
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF0F3D3A), Colors.black],
                  ),
                ),
                child: Center(
                  child: ContactAvatar(
                    deviceId: _call.peerId ?? ' ',
                    name: _name.isEmpty ? '?' : _name,
                    size: 120,
                    radius: 60,
                  ),
                ),
              ),

            // Top shade with name and time
            Positioned(
              top: 0, left: 0, right: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(8, top + 4, 20, 24),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black.withOpacity(0.65), Colors.transparent],
                  ),
                ),
                child: Row(children: [
                  IconButton(
                    tooltip: 'Minimise',
                    icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 32),
                    onPressed: _call.minimize,
                  ),
                  Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white)),
                    const SizedBox(height: 2),
                    Text(_status,
                        style: TextStyle(
                            fontSize: 14,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: Colors.white.withOpacity(0.8))),
                  ],
                )),
                  const SizedBox(width: 120),
                ]),
              ),
            ),

            // Your own camera, small
            if (_call.videoOn)
              Positioned(
                top: top + 12,
                right: 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: 104,
                    height: 148,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white24),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: RTCVideoView(
                      _localView,
                      mirror: _call.frontCamera,
                      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                    ),
                  ),
                ),
              ),

            // Controls
            Positioned(
              left: 0, right: 0, bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 40, 16, 0),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black.withOpacity(0.75)],
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _RoundButton(
                          icon: _call.muted ? Icons.mic_off_rounded : Icons.mic_none_rounded,
                          label: _call.muted ? 'Unmute' : 'Mute',
                          color: Colors.white.withOpacity(_call.muted ? 0.95 : 0.18),
                          iconColor: _call.muted ? Colors.black : Colors.white,
                          size: 56,
                          onTap: _call.toggleMute,
                        ),
                        _RoundButton(
                          icon: _call.videoOn ? Icons.videocam_rounded : Icons.videocam_off_rounded,
                          label: _call.videoOn ? 'Camera' : 'Camera off',
                          color: Colors.white.withOpacity(_call.videoOn ? 0.18 : 0.95),
                          iconColor: _call.videoOn ? Colors.white : Colors.black,
                          size: 56,
                          onTap: _call.toggleVideo,
                        ),
                        if (_call.videoOn)
                          _RoundButton(
                            icon: Icons.cameraswitch_rounded,
                            label: 'Flip',
                            color: Colors.white.withOpacity(0.18),
                            size: 56,
                            onTap: _call.switchCamera,
                          ),
                        _RoundButton(
                          icon: _call.speaker ? Icons.volume_up_rounded : Icons.volume_down_rounded,
                          label: 'Speaker',
                          color: Colors.white.withOpacity(_call.speaker ? 0.95 : 0.18),
                          iconColor: _call.speaker ? Colors.black : Colors.white,
                          size: 56,
                          onTap: _call.toggleSpeaker,
                        ),
                        _RoundButton(
                          icon: Icons.call_end_rounded,
                          label: 'End',
                          color: const Color(0xFFE5484D),
                          size: 56,
                          onTap: () {
                            HapticFeedback.mediumImpact();
                            _call.hangUp();
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _incomingButtons() {
    return Row(
      key: const ValueKey('incoming'),
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _RoundButton(
          icon: Icons.call_end_rounded,
          label: 'Decline',
          color: const Color(0xFFE5484D),
          size: 74,
          onTap: () {
            HapticFeedback.mediumImpact();
            _call.decline();
          },
        ),
        _RoundButton(
          icon: Icons.call_rounded,
          label: 'Accept',
          color: const Color(0xFF30A46C),
          size: 74,
          onTap: () {
            HapticFeedback.mediumImpact();
            _call.accept();
          },
        ),
      ],
    );
  }

  Widget _callButtons(bool ended) {
    final live = !ended;
    return Column(
      key: const ValueKey('call'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _RoundButton(
              icon: _call.muted ? Icons.mic_off_rounded : Icons.mic_none_rounded,
              label: _call.muted ? 'Unmute' : 'Mute',
              color: Colors.white.withOpacity(_call.muted ? 0.95 : 0.14),
              iconColor: _call.muted ? Colors.black : Colors.white,
              size: 64,
              onTap: live ? _call.toggleMute : null,
            ),
            _RoundButton(
              icon: Icons.videocam_rounded,
              label: 'Video',
              color: Colors.white.withOpacity(0.14),
              size: 64,
              onTap: (live && _call.phase == CallPhase.active) ? _call.toggleVideo : null,
            ),
            _RoundButton(
              icon: _call.speaker ? Icons.volume_up_rounded : Icons.volume_down_rounded,
              label: 'Speaker',
              color: Colors.white.withOpacity(_call.speaker ? 0.95 : 0.14),
              iconColor: _call.speaker ? Colors.black : Colors.white,
              size: 64,
              onTap: live ? _call.toggleSpeaker : null,
            ),
          ],
        ),
        const SizedBox(height: 30),
        _RoundButton(
          icon: Icons.call_end_rounded,
          label: 'End',
          color: const Color(0xFFE5484D),
          size: 74,
          onTap: live
              ? () {
                  HapticFeedback.mediumImpact();
                  _call.hangUp();
                }
              : null,
        ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final Color iconColor;
  final double size;
  final VoidCallback? onTap;

  const _RoundButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.size,
    this.iconColor = Colors.white,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: color,
            shape: const CircleBorder(),
            elevation: 0,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(
                width: size,
                height: size,
                child: Icon(icon, color: iconColor, size: size * 0.42),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(fontSize: 12.5, color: Colors.white.withOpacity(0.7)),
          ),
        ],
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  final double t;
  final bool active;
  final bool talking;
  _RingsPainter({required this.t, required this.active, required this.talking});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const base = 66.0;
    final maxR = size.width / 2;
    if (active) {
      for (var i = 0; i < 3; i++) {
        final p = (t + i / 3) % 1;
        final r = base + (maxR - base) * p;
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = AppTheme.primary.withOpacity(0.5 * (1 - p));
        canvas.drawCircle(c, r, paint);
      }
    } else if (talking) {
      // A calm glow while the call is live.
      final breathe = 0.5 + 0.5 * math.sin(t * 2 * math.pi);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = AppTheme.primary.withOpacity(0.25 + 0.2 * breathe);
      canvas.drawCircle(c, base + 14 + 6 * breathe, paint);
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      old.t != t || old.active != active || old.talking != talking;
}
