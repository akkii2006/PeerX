import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import '../../core/audio/voice_recorder.dart';
import '../../core/calls/call_service.dart';
import '../../core/calls/voicemail.dart';
import '../../core/chats/formatting.dart';
import '../../core/people/people.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/overlays.dart';

/// Records a voicemail for [to] (up to a minute) and sends it.
Future<void> recordVoicemail(BuildContext context, String to) async {
  await showModalBottomSheet<void>(
    context: context,
    isDismissible: false,
    backgroundColor: const Color(0xFF15161B),
    builder: (_) => _RecordSheet(to: to),
  );
}

class _RecordSheet extends StatefulWidget {
  final String to;
  const _RecordSheet({required this.to});
  @override
  State<_RecordSheet> createState() => _RecordSheetState();
}

class _RecordSheetState extends State<_RecordSheet> {
  final _rec = VoiceRecorder();
  Timer? _tick;
  bool _on = false, _sending = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    if (!await _rec.start()) {
      if (mounted) setState(() => _error = 'Allow the microphone to leave a voicemail');
      return;
    }
    setState(() => _on = true);
    _tick = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      if (_rec.elapsed >= voicemailMax) _send();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(_rec.dispose());
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    _tick?.cancel();
    setState(() => _sending = true);
    final r = await _rec.stop();
    if (r == null || r.durationMs < 800) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final err = await Voicemails.send(widget.to, r.path, r.durationMs);
    try {
      await File(r.path).delete();
    } catch (_) {}
    if (!mounted) return;
    showToast(context, err ?? 'Voicemail sent');
    Navigator.of(context).pop();
  }

  Future<void> _cancel() async {
    _tick?.cancel();
    await _rec.cancel();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final left = voicemailMax - _rec.elapsed;
    final secs = left.isNegative ? 0 : left.inSeconds;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Voicemail for ${People.instance.nameOf(widget.to)}', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: Space.l),
          if (_error.isNotEmpty)
            Text(_error, style: const TextStyle(color: Colors.redAccent))
          else
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(CupertinoIcons.mic_fill, color: _on ? Colors.redAccent : Colors.white54),
              const SizedBox(width: 8),
              Text('0:${secs.toString().padLeft(2, '0')}', style: const TextStyle(color: Colors.white, fontSize: 28, fontFeatures: [FontFeature.tabularFigures()])),
            ]),
          const SizedBox(height: Space.xl),
          Row(children: [
            Expanded(child: PxButton('Cancel', style: PxButtonStyle.tinted, onPressed: _sending ? null : _cancel)),
            const SizedBox(width: Space.m),
            Expanded(child: PxButton(_sending ? 'Sending…' : 'Send', key: const ValueKey('voicemail-send'), onPressed: _sending || !_on ? null : _send)),
          ]),
        ]),
      ),
    );
  }
}

/// Calls > Voicemail.
class VoicemailList extends StatefulWidget {
  final double bottomInset;
  const VoicemailList({super.key, this.bottomInset = 0});
  @override
  State<VoicemailList> createState() => _VoicemailListState();
}

class _VoicemailListState extends State<VoicemailList> {
  AudioPlayer? _player;
  String? _playing;

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _play(VoicemailEntry v) async {
    if (_playing == v.id) {
      await _player?.stop();
      setState(() => _playing = null);
      return;
    }
    final a = await Voicemails.instance.info(v.id);
    if (a == null || a.path.isEmpty || !await File(a.path).exists()) {
      if (mounted) showToast(context, 'This voicemail is gone');
      return;
    }
    await _player?.dispose();
    final p = AudioPlayer();
    _player = p;
    setState(() => _playing = v.id);
    unawaited(Voicemails.instance.markHeard(v.id));
    try {
      await p.setFilePath(a.path);
      await p.play();
      await p.processingStateStream.firstWhere((s) => s == ProcessingState.completed);
    } catch (_) {}
    if (mounted && _playing == v.id) setState(() => _playing = null);
  }

  Future<void> _menu(VoicemailEntry v) async {
    final a = await Voicemails.instance.info(v.id);
    if (!mounted) return;
    await showActions(context, title: People.instance.nameOf(v.from), message: a?.transcript.isNotEmpty == true ? a!.transcript : null, actions: [
      PxAction('Call back', () async {
        final err = await CallService().startCall(v.from);
        if (err != null && mounted) showToast(context, err);
      }, icon: CupertinoIcons.phone_fill),
      PxAction('Delete', () => Voicemails.instance.delete(v.id), icon: CupertinoIcons.trash, destructive: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: Voicemails.instance,
      builder: (context, _) {
        final l = Voicemails.instance.all();
        if (l.isEmpty) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: EdgeInsets.only(bottom: widget.bottomInset + 40),
              child: const PxEmptyState(icon: CupertinoIcons.recordingtape, title: 'No voicemail'),
            ),
          );
        }
        return SliverList.builder(
          itemCount: l.length,
          itemBuilder: (context, i) {
            final v = l[i];
            final name = People.instance.nameOf(v.from);
            return InkWell(
              onTap: () => _play(v),
              onLongPress: () => _menu(v),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m),
                child: Row(children: [
                  PxAvatar(id: v.from, name: name, size: 44),
                  const SizedBox(width: Space.m),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name, style: PxType.headline.copyWith(color: c.label, fontWeight: v.heard ? FontWeight.w500 : FontWeight.w700)),
                      Text(listTime(context, v.at), style: PxType.footnote.copyWith(color: c.secondaryLabel)),
                    ]),
                  ),
                  if (!v.heard) Container(width: 9, height: 9, margin: const EdgeInsets.only(right: Space.m), decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle)),
                  Icon(_playing == v.id ? CupertinoIcons.stop_circle_fill : CupertinoIcons.play_circle_fill, color: c.accent, size: 30),
                  CupertinoButton(padding: const EdgeInsets.only(left: 8), onPressed: () => _menu(v), child: Icon(CupertinoIcons.ellipsis, color: c.secondaryLabel)),
                ]),
              ),
            );
          },
        );
      },
    );
  }
}
