// The PeerZ screens on a small phone, light and dark: nothing may overflow or throw.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/peerz/pz_avatar.dart';
import 'package:peerx/peerz/pz_chat.dart';
import 'package:peerx/peerz/pz_home.dart';
import 'package:peerx/peerz/pz_posts.dart';
import 'package:peerx/peerz/pz_store.dart';
import 'package:peerx/peerz/pz_theme.dart';

void main() {
  final pz = PeerZ.instance;
  final long = 'A very long name that goes on and on';

  setUpAll(() {
    final a = PzFriend('a' * 32, long, AvatarCfg.fromName('a'), username: 'a_very_long_username', bio: 'bio ' * 30)
      ..mine = 'ok'
      ..theirs = 'ok'
      ..followers = 12345
      ..following = 999
      ..streakN = 120
      ..streakAt = DateTime.now().millisecondsSinceEpoch - 40 * 3600 * 1000;
    final b = PzFriend('b' * 32, long, AvatarCfg.fromName('b'), username: 'bee')..theirs = 'req';
    pz.friends[a.id] = a;
    pz.friends[b.id] = b;
    final now = DateTime.now().millisecondsSinceEpoch;
    pz.items.addAll([
      PzItem(id: '1', peer: a.id, mine: false, kind: 'msg', text: 'long message ' * 40, at: now - 5000, reacts: {'x': '🔥', 'y': '❤️'}),
      PzItem(id: '2', peer: a.id, mine: true, kind: 'msg', text: 'ok', reply: '1', at: now - 4000)..edited = true,
      PzItem(id: '3', peer: a.id, mine: false, kind: 'file', at: now - 3000)..fileName = 'a_really_long_file_name_that_keeps_going.pdf',
      PzItem(id: '4', peer: a.id, mine: true, kind: 'voice', at: now - 2000)..dur = 65000,
      PzItem(id: '5', peer: a.id, mine: false, kind: 'photo', at: now - 1000),
      PzItem(id: '6', peer: a.id, mine: false, kind: 'snap', at: now - 500),
      PzItem(id: '7', peer: a.id, mine: true, kind: 'react', text: '😂', ref: 'gone', at: now),
    ]);
  });

  for (final b in [Brightness.light, Brightness.dark]) {
    testWidgets('screens fit a small phone (${b.name})', (tester) async {
      tester.view.physicalSize = const Size(640, 1136); // 320 x 568
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final id = 'a' * 32;
      final pages = <String, Widget>{
        'setup': const Scaffold(body: PzSetupPage()),
        'find': const PzFindPage(),
        'people': PzPeoplePage(title: 'Followers', ids: () => [id, 'b' * 32]),
        'requests': const Scaffold(body: PzRequestsTab()),
        'settings': const PzSettingsPage(),
        'profile': PzProfilePage(id: id),
        'their request': PzProfilePage(id: 'b' * 32),
        'chat': PzChatPage(peer: id),
        'edit profile': const PzEditProfilePage(),
      };
      for (final e in pages.entries) {
        await tester.pumpWidget(MaterialApp(theme: buildPxTheme(b, Colors.teal), builder: (c, child) {
          applyPzBrightness(b);
          return child!;
        }, home: e.value));
        await tester.pump(const Duration(milliseconds: 400));
        final x = tester.takeException();
        // ignore: avoid_print
        if (x != null) print('BROKEN ${e.key}: $x');
        expect(x, isNull, reason: e.key);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 30));
        tester.takeException();
      }
    });
  }
}
