import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';
import 'package:peerx/core/attachments/transfer.dart';
import 'package:peerx/core/identity/identity_vault.dart';
import 'package:peerx/core/wallet/transfer_qr.dart';
import 'package:peerx/peerz/pz_avatar.dart';
import 'package:peerx/peerz/pz_client.dart';
import 'package:peerx/peerz/pz_fx.dart';
import 'package:peerx/peerz/pz_store.dart';
import 'package:peerx/peerz/pz_theme.dart';
import 'package:peerx/peerz/pz_widgets.dart';

void main() {
  test('avatar config round trips and rejects junk', () {
    final a = AvatarCfg.random(7);
    final back = AvatarCfg.parse(a.toJson())!;
    expect(back.v, a.v);
    expect(AvatarCfg.parse('[1,2,3]'), isNull);
    expect(AvatarCfg.parse('nope'), isNull);
    // out of range numbers are pulled back in
    final wild = AvatarCfg.parse(List.filled(AvatarCfg.fields.length, 999))!;
    for (var i = 0; i < wild.v.length; i++) {
      expect(wild[i], AvatarCfg.counts[i] - 1);
    }
    expect(AvatarCfg.fromName('amy').v, AvatarCfg.fromName('amy').v);
  });

  test('every look is a full colour matrix', () {
    for (final l in pzLooks) {
      expect(l.m.length, 20);
    }
    expect(pzFx.first.mode, 0);
  });

  test('friend streaks end after two days', () {
    final f = PzFriend('x', 'X', AvatarCfg.random(1));
    f.streakN = 5;
    f.streakAt = DateTime.now().millisecondsSinceEpoch - 10 * 3600 * 1000;
    expect(f.streak, 5);
    expect(f.atRisk, false);
    f.streakAt = DateTime.now().millisecondsSinceEpoch - 36 * 3600 * 1000;
    expect(f.atRisk, true);
    f.streakAt = DateTime.now().millisecondsSinceEpoch - 50 * 3600 * 1000;
    expect(f.streak, 0);
  });

  test('the invite card reads back', () {
    expect(parsePzNudge('$pzNudgePrefix${jsonEncode({'n': 'Amy'})}'), 'Amy');
    expect(parsePzNudge('hello'), isNull);
  });

  test('the accent colour starts green and can change', () {
    expect(kGold, pzAccents.first.$2);
    expect(pzAccents.first.$1, 'Green');
    setPzAccent(2);
    expect(kGold, pzAccents[2].$2);
    setPzAccent(999); // out of range is pulled back in
    expect(kGold, pzAccents.last.$2);
    setPzAccent(0);
  });

  testWidgets('swiping down far enough slides the page away, a little springs back', (tester) async {
    var closed = 0, paused = 0, resumed = 0;
    await tester.pumpWidget(MaterialApp(
      home: PzSwipeDown(
        onDismiss: () => closed++,
        onStart: () => paused++,
        onCancel: () => resumed++,
        child: const ColoredBox(color: Colors.red, child: SizedBox.expand()),
      ),
    ));
    // A short drag: springs back.
    await tester.drag(find.byType(ColoredBox).last, const Offset(0, 40));
    await tester.pumpAndSettle();
    expect(closed, 0);
    expect(paused, 1);
    expect(resumed, 1);
    // A long drag: it moves with the finger, then slides off and closes.
    final g = await tester.startGesture(const Offset(200, 200));
    await g.moveBy(const Offset(0, 100));
    await tester.pump();
    final t = tester.widget<Transform>(find.byType(Transform).first);
    expect(t.transform.getTranslation().y, greaterThan(0));
    await g.moveBy(const Offset(0, 200));
    await g.up();
    await tester.pumpAndSettle();
    expect(closed, 1);
  });

  test('file pieces refuse ids that could escape their folder', () {
    // The ids PeerZ uses: a Pzzz and a story (12 hex), and a post file (post id, dash, index).
    for (final id in ['a1b2c3d4e5f6', 'a1b2c3d4e5f6-0', 'a1b2c3d4e5f6-9']) {
      final frames = splitIntoChunkFrames(transferId: id, framed: Uint8List.fromList(List.filled(5000, 7)), kind: 'image', name: 'pzp_${id}_0.jpg');
      final back = parseChunkFrame(frames.first);
      expect(back, isNotNull, reason: id);
      expect(back!.transferId, id);
    }
    // Older builds sent an underscore: still accepted. A path trick never is.
    expect(parseChunkFrame(splitIntoChunkFrames(transferId: 'a1b2c3d4e5f6_0', framed: Uint8List(10), kind: 'image', name: 'x.jpg').first), isNotNull);
    for (final bad in ['../../etc/pass', 'a1b2c3d4/e5f6', 'a1b2c3d4.e5f6', 'short']) {
      expect(parseChunkFrame(splitIntoChunkFrames(transferId: bad, framed: Uint8List(10), kind: 'image', name: 'x.jpg').first), isNull, reason: bad);
    }
  });

  test('a blog with replies and likes on replies round trips', () {
    final p = PzPost(id: 'b1', from: 'me', caption: 'A thought', at: 5, media: [], blog: true, comments: [
      PzComment(id: 'c1', from: 'a', name: 'Amy', text: 'first', at: 6, likes: {'x', 'y'}),
      PzComment(id: 'c2', from: 'b', name: 'Bo', text: 'under first', at: 7, parent: 'c1'),
    ]);
    expect(p.ready, true); // a blog needs no picture
    expect(PzPost(id: 'p', from: 'me', at: 1, media: []).ready, false);
    final back = PzPost.parse(jsonDecode(jsonEncode(p.toJson())))!;
    expect(back.blog, true);
    expect(back.comments[0].likes, {'x', 'y'});
    expect(back.comments[1].parent, 'c1');
    expect(back.comments[0].parent, '');
    // A reply is clipped to 500 characters.
    final long = PzComment.parse({'i': 'c3', 'f': 'a', 't': 'x' * 900, 'at': 1})!;
    expect(long.text.length, 500);
  });

  test('the theme swaps between light and dark', () {
    applyPzBrightness(Brightness.light);
    expect(kLight, true);
    expect(kBg.computeLuminance() > 0.5, true);
    expect(kFg.computeLuminance() < 0.2, true);
    applyPzBrightness(Brightness.dark);
    expect(kLight, false);
    expect(kBg.computeLuminance() < 0.1, true);
    expect(kFg, Colors.white);
  });

  test('following, both ways, is what opens chat', () {
    final f = PzFriend('x', 'X', AvatarCfg.random(1))..mine = 'ok';
    expect(f.followingThem, true);
    expect(f.friends, false);
    f.theirs = 'req';
    expect(f.friends, false);
    f.theirs = 'ok';
    expect(f.friends, true);
  });

  test('the server\'s card fills a person in', () {
    final f = PzFriend('x', '', AvatarCfg.random(1))
      ..takeCard({'name': 'Asha', 'username': 'asha', 'bio': 'hi', 'key': 'K', 'followers': 3, 'following': 2, 'posts': 4, 'mine': 'req', 'theirs': ''});
    expect([f.name, f.username, f.bio, f.key, f.followers, f.following, f.postCount, f.mine], ['Asha', 'asha', 'hi', 'K', 3, 2, 4, 'req']);
    final b = PzFriend.from(jsonDecode(jsonEncode(f.toJson())))!;
    expect([b.username, b.mine, b.followers], ['asha', 'req', 3]);
  });

  test('chat lines keep replies, reactions and files', () {
    final it = PzItem(id: 'i', peer: 'x', mine: true, kind: 'file', reply: 'r1', at: 9, reacts: {'x': '🔥'})
      ..fileName = 'a.pdf'
      ..size = 7
      ..edited = true
      ..state = 'wait'
      ..blob = const PzBlob('b', 'k', 'pdf');
    final b = PzItem.from(jsonDecode(jsonEncode(it.toJson())))!;
    expect([b.reply, b.fileName, b.size, b.edited, b.state, b.blob!.ext, b.preview], ['r1', 'a.pdf', 7, true, 'wait', 'pdf', 'a.pdf']);
    expect(b.reacts, {'x': '🔥'});
    // A file type that isn't a plain extension can't become part of a path.
    expect(PzBlob.parse({'b': 'x', 'k': 'y', 'e': '../../x'})!.ext, 'bin');
  });

  test('every alert has words, a setting and a place to go', () {
    for (final t in ['snap', 'msg', 'media', 'story', 'react', 'post', 'blog', 'like', 'comment', 'reply', 'fr', 'ok']) {
      expect(PeerZBase.alertText(t, 'Amy', 'x').startsWith('Amy'), true, reason: t);
      expect(pzAlertKinds.containsKey(pzAlertKindOf(t)), true, reason: t);
      expect(PzTarget.parse(PzTarget(t, 'i', 'f').toJson())!.type, t);
    }
  });

  test('what is locked opens only with its key', () async {
    final key = pzRandom(32);
    final sealed = await pzSealJson({'t': 'secret words'}, key);
    expect(sealed.contains('secret'), false);
    expect((await pzOpenJson(sealed, key))!['t'], 'secret words');
    expect(await pzOpenJson(sealed, pzRandom(32)), isNull);
  });

  test('moving phones carries the PeerZ account', () {
    const id = StoredIdentity(deviceId: '0123456789abcdef0123456789abcdef', publicKey: 'p', privateKey: 's');
    final back = parseTransfer(buildTransfer(identity: id, peerz: {'k': '{}', 'u': 'asha'}))!;
    expect(back.peerz, {'k': '{}', 'u': 'asha'});
    expect(parseTransfer(buildTransfer(identity: id))!.peerz, isNull);
  });
}
