import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/links/link_preview.dart';
import 'package:peerx/core/messages/call_log.dart';
import 'package:peerx/core/messages/erase.dart';
import 'package:peerx/core/messages/group_events.dart';
import 'package:peerx/core/relay/control_messages.dart';
import 'package:peerx/design/tokens.dart';
import 'package:peerx/design/wallpapers/live_scenes.dart';
import 'package:peerx/design/wallpapers/art_scenes.dart';
import 'package:peerx/design/wallpapers/wallpaper.dart';

void main() {
  test('phone-to-phone notes round trip and refuse junk', () {
    expect(parseEdit(editSignal(messageId: 'a', text: 'fixed'))?.text, 'fixed');
    expect(parseEdit(editSignal(messageId: 'a', text: '\u0007deleted')), isNull);
    expect(parseEraseAnswer(eraseAnswerSignal('abc', true))?.accepted, true);
    expect(parseErase(eraseMessage(EraseState.pending)), EraseState.pending);
    expect(parseLastSeen(lastSeenSignal(1700000000000)), 1700000000000);
    expect(parseLastSeen('${controlPrefix}lastseen:{"t":-5}'), isNull);
    expect(parseGroupPicture(groupPictureSignal('g1', 5, 'AAAA'))?.version, 5);
    expect(parseGroupPicture(groupPictureSignal('g1', 0, 'AAAA')), isNull);
    expect(parseGroupEvent(groupEventMessage(const GroupEvent(GroupEventKind.left, 'Sam')))?.text, 'Sam left');
  });

  test('call notes and call log lines', () {
    expect(parseCall(callSignal('offer', 'abc', sdp: 'v=0', ts: 5))?.sdp, 'v=0');
    expect(parseCall(callSignal('video', 'a', video: true))?.video, true);
    expect(parseCall(callSignal('offer', 'abc')), isNull); // an offer needs details
    expect(parseCall('${controlPrefix}call:{"a":"hack","i":"x"}'), isNull);
    expect(parseCallLog(callLogMessage(const CallLog(true, CallResult.done, 151)))?.detail, '2:31');
  });

  test('link previews never reach local or private addresses', () {
    for (final h in ['localhost', '127.0.0.1', '10.0.0.5', '192.168.1.1', 'printer.local', 'fd00::1']) {
      expect(isPrivateHost(h), true, reason: h);
    }
    expect(isPrivateHost('example.com'), false);
  });

  test('brand colours: text stays readable on every accent and bubble', () {
    expect(PxColors.onColor(const Color(0xFFFFE066)), Colors.black);
    expect(PxColors.onColor(const Color(0xFF3D7BFF)), Colors.white);
    final light = PxColors.light(accentChoices.first), dark = PxColors.dark(accentChoices.first);
    expect(light.accent, const Color(0xFF3D7BFF));
    expect(dark.background, const Color(0xFF000000));
    expect(light.onReceived, Colors.black);
  });

  test('every art and cute wallpaper paints', () {
    for (final a in artSpecs) {
      final rec = ui.PictureRecorder();
      ArtPainter(a).paint(Canvas(rec), const Size(390, 844));
      rec.endRecording();
    }
    for (final e in cuteSpecs) {
      final rec = ui.PictureRecorder();
      CutePainter(e).paint(Canvas(rec), const Size(390, 844));
      rec.endRecording();
    }
    expect(artSpecs.length + cuteSpecs.length, greaterThan(80));
  });

  test('every live background paints at several moments', () {
    for (final id in Wallpapers.live.keys) {
      final clock = ValueNotifier<double>(0);
      final painter = livePainter(id, clock, const Color(0xFF3D7BFF));
      for (final t in [0.0, 3.0, 42.7]) {
        clock.value = t;
        final rec = ui.PictureRecorder();
        painter.paint(Canvas(rec), const Size(390, 844));
        rec.endRecording();
      }
    }
  });
}
