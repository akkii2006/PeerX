import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:peerx/core/relay/control_messages.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/core/share/incoming_share.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
  });

  group('the name a person chose for themselves', () {
    test('travels in their profile note', () {
      final note = profileSignal(version: 5, mood: 'hi', name: 'Asha');
      final p = parseProfile(note)!;
      expect(p.name, 'Asha');
      expect(p.mood, 'hi');
    });

    test('an older note without a name still parses', () {
      final p = parseProfile(profileSignal(version: 5, mood: ''))!;
      expect(p.name, '');
    });

    test('a junk name is dropped, not trusted', () {
      final tooLong = '${controlPrefix}profile:{"v":1,"m":"","nm":"${'x' * 100}"}';
      expect(parseProfile(tooLong)!.name, '');
      final control = '${controlPrefix}profile:{"v":1,"m":"","nm":"a\\u0001b"}';
      expect(parseProfile(control)!.name, '');
    });

    test('a name only counts as theirs when it came from them', () async {
      final s = SettingsService();
      await s.rememberPeerName('p1', 'Asha');
      expect(s.peerNameVerified('p1'), true);
      // From a group list: shown, but not passed on as theirs.
      await s.rememberPeerName('p2', 'Ravi', verified: false);
      expect(s.peerName('p2'), 'Ravi');
      expect(s.peerNameVerified('p2'), false);
      // Then they answer for themselves.
      await s.rememberPeerName('p2', 'Ravi K');
      expect(s.peerName('p2'), 'Ravi K');
      expect(s.peerNameVerified('p2'), true);
    });
  });

  group('what is shared to PeerX', () {
    test('files and text are read', () {
      final s = IncomingShare.parse('{"id":"abc-123-def","text":"look","files":['
          '{"path":"/c/share/0_a.jpg","name":"a.jpg","mime":"image/jpeg","size":2048},'
          '{"path":"","name":"huge.mov","mime":"video/quicktime","size":300000000,"big":true}]}')!;
      expect(s.id, 'abc-123-def');
      expect(s.text, 'look');
      expect(s.files.length, 2);
      expect(s.files[0].tooBig, false);
      expect(s.files[1].tooBig, true);
      expect(s.files[1].size, 300000000);
      expect(s.isEmpty, false);
    });

    test('a file that was not copied and is not too big is skipped', () {
      final s = IncomingShare.parse('{"id":"abc-123-def","text":"","files":[{"path":"","name":"x","mime":"a/b","size":1}]}')!;
      expect(s.files, isEmpty);
      expect(s.isEmpty, true);
    });

    test('junk is ignored', () {
      expect(IncomingShare.parse(null), isNull);
      expect(IncomingShare.parse(''), isNull);
      expect(IncomingShare.parse('nope'), isNull);
    });
  });
}
