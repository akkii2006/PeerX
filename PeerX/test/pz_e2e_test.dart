// Real PeerZ users against a real relay on this machine: friends, stories,
// posts, blogs, replies, chat, Pzzz, blocking, deleting and catching up.
// Needs the relay built (npm run build in PeerX-relay); skipped without it.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/peerz/pz_avatar.dart';
import 'package:peerx/peerz/pz_engine.dart';

final relayDir = Platform.environment['PEERX_RELAY'] ?? '${Platform.environment['HOME']}/Desktop/PeerX/PeerX-relay';

class MemoryHost extends PzHost {
  final String who;
  final Directory root;
  final String url;
  MemoryHost(this.who, this.root, this.url);
  final _values = <String, String>{};
  String? _keys;
  bool _on = true;
  final notices = <({String from, String body, PzTarget target})>[];
  final errors = <Object>[];
  bool front = true;

  @override
  String read(String key) => _values[key] ?? '';
  @override
  Future<void> write(String key, String value) async => _values[key] = value;
  @override
  bool get on => _on;
  @override
  void setOn(bool v) => _on = v;
  @override
  Future<Directory> dir() => Directory('${root.path}/$who').create(recursive: true);
  @override
  String get serverUrl => url;
  @override
  Future<String?> readKeys() async => _keys;
  @override
  Future<void> writeKeys(String? json) async => _keys = json;
  String? token;
  @override
  String? get pushToken => token;
  @override
  String? get platform => null;
  @override
  bool get foreground => front;
  @override
  String get fallbackName => who;
  @override
  String get peerxId => who.codeUnits.fold(7, (a, c) => a * 31 + c).toRadixString(16).padLeft(32, 'a');
  final asked = <String>[], expected = <String>[];
  @override
  Future<void> addOnPeerx(String id) async => asked.add(id);
  @override
  Future<void> expectFromPeerx(String id) async => expected.add(id);
  @override
  String contactName(String id) => id;
  @override
  void snapshotChanged() {}
  @override
  Future<void> notify(String from, String body, PzTarget target) async => notices.add((from: from, body: body, target: target));
  @override
  Future<({File file, String ext, int durationMs})> prepare(File source) async => (file: source, ext: source.path.split('.').last, durationMs: 0);
  @override
  Future<bool> saveToGallery(String path, bool video) async => true;
  @override
  void log(Object error, StackTrace stack) => errors.add('$error\n$stack');
}

/// Waits until [ok] holds, refreshing the given users while waiting.
Future<void> until(String what, bool Function() ok, [List<PeerZBase> refresh = const []]) async {
  final end = DateTime.now().add(const Duration(seconds: 25));
  var n = 0;
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('Never happened: $what');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (++n % 10 == 0) {
      for (final p in refresh) {
        await p.refresh();
      }
    }
  }
}

void main() {
  final built = File('$relayDir/dist/peerz.js').existsSync();
  late Directory tmp;
  late Process relay;
  late String url;
  final users = <PeerZBase>[];
  final relayLog = <String>[];

  Future<void> startRelay(int port) async {
    relay = await Process.start('node', ['$relayDir/dist/server.js'], environment: {
      'PORT': '$port',
      'STATE_FILE': '${tmp.path}/relay/state.json',
      'PZ_MIN_FREE_MB': '1',
    });
    relay.stdout.transform(const SystemEncoding().decoder).listen(relayLog.add);
    relay.stderr.transform(const SystemEncoding().decoder).listen(relayLog.add);
    final http = HttpClient();
    for (var i = 0; i < 80; i++) {
      try {
        final r = await (await http.getUrl(Uri.parse('http://127.0.0.1:$port/health'))).close();
        await r.drain<void>();
        http.close();
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    fail('The relay never came up:\n${relayLog.join()}');
  }

  setUpAll(() async {
    if (!built) return;
    tmp = await Directory.systemTemp.createTemp('pz_e2e');
    final s = await ServerSocket.bind('127.0.0.1', 0);
    final port = s.port;
    await s.close();
    url = 'ws://127.0.0.1:$port';
    await startRelay(port);
  });

  tearDownAll(() async {
    if (!built) return;
    for (final u in users) {
      await u.shutDown();
    }
    relay.kill();
    await relay.exitCode;
    await tmp.delete(recursive: true);
  });

  Future<PeerZBase> user(String name) async {
    final u = PeerZBase(MemoryHost(name.toLowerCase(), tmp, url));
    users.add(u);
    final err = await u.register(username: name.toLowerCase(), name: name, avatar: AvatarCfg.fromName(name), bio: 'I am $name');
    expect(err, isNull, reason: 'register $name');
    return u;
  }

  File file(String name, int size, [int seed = 1]) => File('${tmp.path}/$name')..writeAsBytesSync(List.generate(size, (i) => (i * seed + seed) % 251));
  MemoryHost hostOf(PeerZBase u) => u.host as MemoryHost;

  test('the whole of PeerZ between real users', () async {
    final asha = await user('Asha');
    final bala = await user('Bala');
    final chitra = await user('Chitra');

    // ── Usernames ──
    expect(await asha.usernameFree('bala'), false);
    expect(await asha.usernameFree('admin'), false);
    expect(await asha.usernameFree('nobody_yet'), true);
    expect(await chitra.setProfile(username: 'asha'), isNotNull, reason: 'taken names are refused');
    expect([for (final p in await asha.search('')) p.username], containsAll(['bala', 'chitra']), reason: 'everyone, before typing');
    expect((await asha.search('')).any((p) => p.id == asha.me), false);
    expect((await asha.search('b')).single.username, 'bala', reason: 'from the first letter');

    // ── Before being friends: a story and a post are already up ──
    expect(await asha.postStory(file('old.jpg', 4000, 3)), isNull);
    expect(await asha.createPost([file('p1.jpg', 3000, 5), file('p2.jpg', 2000, 7)], caption: 'Before you came', place: 'Hyderabad'), isNull);
    expect(await asha.createPost([], caption: 'My first thought', blog: true), isNull);

    // ── Friend request and accepting it ──
    hostOf(asha).front = false;
    expect(await bala.follow(asha.me), isNull);
    expect(bala.friends[asha.me]!.mine, 'req');
    await until('Asha sees the request', () => asha.requests.any((f) => f.id == bala.me), [asha]);
    await until('Asha is told about it', () => hostOf(asha).notices.any((n) => n.target.type == 'fr' && n.from == bala.me));
    hostOf(asha).front = true;
    // Nothing is visible before approval.
    await bala.refresh();
    expect(bala.posts, isEmpty);
    expect(bala.stories, isEmpty);

    expect(await asha.approve(bala.me), isNull);
    await asha.refresh();
    await bala.refresh();
    expect([asha.isFriend(bala.me), bala.isFriend(asha.me)], [true, true], reason: 'one accept is all it takes');
    // ── Catch-up: everything already up arrives, without counting as new ──
    await until('Bala gets the story, post and blog', () => bala.storiesOf(asha.me).length == 1 && bala.feed.length == 1 && bala.blogFeed.length == 1, [bala]);
    final got = bala.feed.single;
    expect(got.caption, 'Before you came');
    expect(got.place, 'Hyderabad');
    expect(File(got.media[0]).readAsBytesSync(), File('${tmp.path}/p1.jpg').readAsBytesSync(), reason: 'the photo arrives byte for byte');
    expect(File(got.media[1]).readAsBytesSync(), File('${tmp.path}/p2.jpg').readAsBytesSync());
    expect(bala.blogFeed.single.caption, 'My first thought');
    expect(bala.postBadge, 0, reason: 'old posts are not new');
    expect(bala.blogBadge, 0);
    expect(bala.storyBadge, 0, reason: 'old stories are not new');

    // The server never holds anything readable.
    final stored = [for (final f in Directory('${tmp.path}/relay/peerz').listSync(recursive: true).whereType<File>()) String.fromCharCodes(f.readAsBytesSync())].join();
    expect(stored.contains('Before you came'), false);
    expect(stored.contains('My first thought'), false);
    expect(stored.contains(String.fromCharCodes(File('${tmp.path}/p1.jpg').readAsBytesSync().sublist(0, 200))), false);

    // ── Something new after following does count ──
    expect(await asha.postStory(file('new.jpg', 1500, 11)), isNull);
    await until('the new story', () => bala.storiesOf(asha.me).length == 2, [bala]);
    expect(bala.storyBadge, 1);
    expect(bala.newStoriesFrom(asha.me), 1);

    // ── Views, reactions, likes, comments, replies ──
    await bala.follow(chitra.me);
    await chitra.refresh();
    expect(await chitra.approve(bala.me), isNull);
    await chitra.refresh();
    expect(chitra.isFriend(bala.me), true);

    final story = bala.storiesOf(asha.me).last;
    await bala.viewedStory(story);
    await bala.reactToStory(story, '🔥');
    await until('Asha sees the view and reaction', () => asha.storiesOf(asha.me).last.views.contains(bala.me) && asha.storiesOf(asha.me).last.reacts[bala.me] == '🔥', [asha]);

    final post = bala.feed.firstWhere((p) => p.from == asha.me);
    expect(await bala.toggleLike(post), isNull);
    expect(await bala.addComment(post, 'Lovely'), isNull);
    await until('Asha sees like and comment', () => asha.feed.single.likes.contains(bala.me) && asha.feed.single.comments.any((c) => c.text == 'Lovely' && c.name == 'Bala'), [asha]);
    expect(asha.postBadge, greaterThan(0));
    final mine = asha.feed.single;
    final first = mine.comments.single;
    expect(await asha.addComment(mine, 'Thank you', parent: first.id), isNull);
    expect(await asha.toggleCommentLike(mine, first), isNull);
    await until('Bala sees the reply and the like on it', () {
      final p = bala.post(post.id)!;
      return p.comments.any((c) => c.text == 'Thank you' && c.parent == first.id) && p.comments.any((c) => c.id == first.id && c.likes.contains(asha.me));
    }, [bala]);

    // ── Editing and deleting ──
    expect(await asha.editPost(mine, caption: 'Edited words', place: 'Goa'), isNull);
    await until('the edit arrives', () => bala.post(post.id)!.caption == 'Edited words' && bala.post(post.id)!.edited, [bala]);
    expect(await asha.deleteComment(asha.post(post.id)!, asha.post(post.id)!.comments.firstWhere((c) => c.id == first.id)), isNull);
    await until('the thread goes, replies and all', () => bala.post(post.id)!.comments.isEmpty, [bala]);

    // ── Someone who isn't a friend sees nothing ──
    await chitra.refresh();
    expect(chitra.posts.where((p) => p.from == asha.me), isEmpty);
    expect(await chitra.addComment(post, 'let me in'), isNotNull, reason: 'the server refuses strangers');

    // ── Friends can chat straight away ──
    hostOf(asha).front = false;
    await bala.sendMessage(asha.me, 'hi Asha');
    await until('the message arrives', () => asha.thread(bala.me).any((i) => i.text == 'hi Asha'));
    await until('with one notification', () => hostOf(asha).notices.any((n) => n.body == 'Bala: hi Asha' && n.target.type == 'msg'));
    hostOf(asha).front = true;

    final m = asha.thread(bala.me).firstWhere((i) => i.text == 'hi Asha');
    await asha.react(m, '❤️');
    await until('the reaction', () => bala.item(m.id)?.reacts[asha.me] == '❤️');
    await asha.sendMessage(bala.me, 'hello', replyTo: m.id);
    await until('the reply', () => bala.thread(asha.me).any((i) => i.text == 'hello' && i.reply == m.id));
    await bala.editMessage(bala.item(m.id)!, 'hi Asha!');
    await until('the edit', () => asha.item(m.id)!.text == 'hi Asha!' && asha.item(m.id)!.edited);
    asha.markChatRead(bala.me);
    await until('seen', () => bala.friends[asha.me]!.theirRead >= bala.item(m.id)!.at);
    bala.typing(asha.me);
    await until('typing', () => asha.isTyping(bala.me));
    await bala.deleteMessage(bala.item(m.id)!, forEveryone: true);
    await until('deleted for both', () => asha.item(m.id) == null);

    // ── Photos, files and voice in chat ──
    for (final (kind, name) in [('photo', 'c.jpg'), ('file', 'doc.pdf'), ('voice', 'v.m4a')]) {
      final f = file(name, 5000, 13);
      expect(await bala.sendMedia(asha.me, f, kind, name: name, dur: 3000), isNull, reason: kind);
      await until('$kind arrives', () => asha.thread(bala.me).any((i) => i.kind == kind && i.path.isNotEmpty));
      final got = asha.thread(bala.me).lastWhere((i) => i.kind == kind);
      expect(File(got.path).readAsBytesSync(), f.readAsBytesSync());
    }

    // ── Pzzz and streaks ──
    expect(await bala.sendSnap([asha.me], file('z.jpg', 2500, 17), mode: snapOnce), isNull);
    await until('the Pzzz arrives', () => asha.thread(bala.me).any((i) => i.kind == 'snap' && i.openable));
    final snap = asha.thread(bala.me).lastWhere((i) => i.kind == 'snap');
    await asha.finishedViewing(snap);
    expect(snap.path, '', reason: 'once means once');
    await until('Bala hears it was opened', () => bala.thread(asha.me).any((i) => i.kind == 'snap' && i.openedAt > 0));
    expect(await asha.sendSnap([bala.me], file('z2.jpg', 100, 19), mode: snapKeep), isNull);
    await until('both sent: a streak', () => bala.friends[asha.me]!.streak >= 1);

    // ── A friend who was offline catches up ──
    bala.stop();
    expect(await asha.createPost([file('later.jpg', 900, 23)], caption: 'While you were away'), isNull);
    await asha.sendMessage(bala.me, 'are you there');
    await bala.start();
    await until('it all catches up', () => bala.feed.any((p) => p.caption == 'While you were away' && p.ready) && bala.thread(asha.me).any((i) => i.text == 'are you there'), [bala]);

    // ── Deleting takes it away ──
    final gone = asha.feed.firstWhere((p) => p.caption == 'While you were away');
    expect(await asha.deletePost(gone), isNull);
    await until('the post goes', () => bala.post(gone.id) == null, [bala]);
    final st = asha.storiesOf(asha.me).first;
    expect(await asha.deleteStory(st), isNull);
    await until('the story goes', () => bala.story(st.id) == null, [bala]);

    // ── A new phone with the same PeerZ key reads everything again ──
    await asha.flush();
    final moved = MemoryHost('asha_new_phone', tmp, url).._keys = await asha.host.readKeys();
    moved._values['pz_username'] = 'asha';
    asha.stop();
    final asha2 = PeerZBase(moved);
    users.add(asha2);
    await asha2.start();
    await until('the new phone sees my own posts', () => asha2.posts.any((p) => p.from == asha2.me && p.caption == 'Edited words' && p.ready), [asha2]);
    expect(asha2.isFriend(bala.me), true);
    asha2.stop();
    await asha.start();
    await until('old phone back', () => asha.online);

    // ── Adding on PeerX: the ID only moves when allowed ──
    final ah = hostOf(asha), bh = hostOf(bala);
    expect(await asha.pxAsk(bala.me), isNull);
    expect(await asha.pxAsk(bala.me), isNotNull, reason: 'once a day');
    await until('Bala is asked', () => bala.pxWants.contains(asha.me));
    expect([ah.asked, ah.expected, bh.asked, bh.expected], everyElement(isEmpty), reason: 'nothing moves before Allow');
    await bala.pxDeny(asha.me);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(ah.asked, isEmpty);
    expect(bala.pxWants, isEmpty);
    // Said no: Asha is told, and can't ask again for a day.
    await until('Asha sees the no', () => asha.pxRefused(bala.me));
    expect(asha.pxAsked(bala.me), false);
    expect(await asha.pxAsk(bala.me), contains('tomorrow'));
    // Once the day is past:
    await ah.write('pz_pxrefused_${bala.me}', '');
    await ah.write('pz_pxout_${bala.me}', '');
    await bh.write('pz_pxno_${asha.me}', '');
    expect(await asha.pxAsk(bala.me), isNull);
    await until('asked again', () => bala.pxWants.contains(asha.me));
    await bala.pxAllow(asha.me);
    await until('Asha gets the ID and sends the request', () => ah.asked.contains(bh.peerxId));
    await until('and Bala will accept exactly hers', () => bh.expected.contains(ah.peerxId));
    expect(asha.contacts[bala.me], bh.peerxId);
    // The server never saw either PeerX ID.
    await Future<void>.delayed(const Duration(milliseconds: 3600));
    final kept = File('${tmp.path}/relay/state.json').readAsStringSync() + File('${tmp.path}/relay/peerz/peerz.json').readAsStringSync();
    expect(kept.contains(ah.peerxId) || kept.contains(bh.peerxId), false);

    // ── Removing a friend ends it for both, and locks them out of what comes next ──
    expect(await asha.removeFriend(bala.me), isNull);
    await bala.refresh();
    expect([asha.isFriend(bala.me), bala.isFriend(asha.me)], [false, false]);
    expect(bala.posts.where((p) => p.from == asha.me), isEmpty);
    expect(await asha.createPost([file('private.jpg', 700, 29)], caption: 'Not for Bala'), isNull);
    await bala.refresh();
    expect(bala.posts.any((p) => p.caption == 'Not for Bala'), false);

    // ── Both asking is the same as accepting ──
    expect(await bala.follow(asha.me), isNull);
    expect(bala.isFriend(asha.me), false);
    expect(await asha.follow(bala.me), isNull);
    expect(asha.isFriend(bala.me), true);
    await until('friends again, reading each other', () => bala.isFriend(asha.me) && bala.feed.any((p) => p.caption == 'Not for Bala' && p.ready), [bala, asha]);
    expect(await bala.unfollow(asha.me), isNull, reason: 'either one can end it');
    await asha.refresh();
    expect(asha.isFriend(bala.me), false);

    // ── A request can be taken back, and turned down ──
    expect(await bala.follow(asha.me), isNull);
    expect(await bala.unfollow(asha.me), isNull);
    await asha.refresh();
    expect(asha.requests, isEmpty);
    expect(await bala.follow(asha.me), isNull);
    await asha.refresh();
    expect(await asha.decline(bala.me), isNull);
    await bala.refresh();
    expect(bala.friends[asha.me]!.mine, '');

    // ── Block ──
    expect(await chitra.block(bala.me), isNull);
    expect(await bala.search('chit'), isEmpty);
    await bala.refresh();
    expect(bala.isFriend(chitra.me), false);
    expect(await bala.follow(chitra.me), isNotNull);

    // ── Deleting the account ──
    expect(await bala.follow(asha.me), isNull);
    await asha.refresh();
    expect(await asha.approve(bala.me), isNull);
    await until('friends once more', () => bala.isFriend(asha.me), [bala]);
    await asha.sendMessage(bala.me, 'before I go');
    await until('a last message', () => bala.thread(asha.me).any((i) => i.text == 'before I go'));
    final ashaId = asha.me;
    expect(await asha.wipe(), isNull);
    expect(await bala.search('ash'), isEmpty);
    await bala.refresh();
    expect(bala.posts.where((p) => p.from == ashaId), isEmpty);
    expect(bala.friends.containsKey(ashaId), false, reason: 'gone from the friend list');
    expect(bala.thread(ashaId), isEmpty, reason: 'and the chat with it');
    expect(await chitra.setProfile(username: 'asha'), isNull, reason: 'the name is free again');
    await Future<void>.delayed(const Duration(milliseconds: 3600)); // the server writes every 3 s
    final server = jsonDecode(File('${tmp.path}/relay/peerz/peerz.json').readAsStringSync()) as Map<String, dynamic>;
    expect((server['users'] as Map).containsKey(ashaId), false);
    expect((server['items'] as Map).values.where((i) => i['owner'] == ashaId), isEmpty);
    final blobs = server['blobs'] as Map;
    expect(blobs.values.where((b) => b['owner'] == ashaId), isEmpty);
    expect(Directory('${tmp.path}/relay/peerz/blobs').listSync().length, blobs.length, reason: 'no files left behind');

    for (final u in users) {
      expect(hostOf(u).errors, isEmpty, reason: hostOf(u).who);
    }
  }, timeout: const Timeout(Duration(minutes: 5)), skip: built ? false : 'build the relay first');

  test('a second server with PeerZ off is a plain relay', () async {
    final port = await () async {
      final s = await ServerSocket.bind('127.0.0.1', 0);
      final p = s.port;
      await s.close();
      return p;
    }();
    final second = await Process.start('node', ['$relayDir/dist/server.js'], environment: {
      'PORT': '$port',
      'STATE_FILE': '${tmp.path}/second/state.json',
      'PEERZ': 'off',
      'QUEUE_TOTAL_MB': '80',
    });
    second.stdout.drain<void>();
    second.stderr.drain<void>();
    final http = HttpClient();
    Map<String, dynamic>? health;
    for (var i = 0; i < 80 && health == null; i++) {
      try {
        final r = await (await http.getUrl(Uri.parse('http://127.0.0.1:$port/health'))).close();
        health = jsonDecode(await r.transform(utf8.decoder).join()) as Map<String, dynamic>;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    expect(health!['pz'], false);
    final r = await (await http.getUrl(Uri.parse('http://127.0.0.1:$port/pz/me'))).close();
    expect(r.statusCode, 404);
    await r.drain<void>();
    // PeerZ on such a server says so instead of failing oddly.
    final u = PeerZBase(MemoryHost('lost', tmp, 'ws://127.0.0.1:$port'));
    final err = await u.register(username: 'lost_one', name: 'Lost', avatar: AvatarCfg.fromName('x'));
    expect(err, contains('PeerZ'));
    await u.shutDown();
    expect(Directory('${tmp.path}/second/peerz').existsSync(), false, reason: 'nothing of PeerZ is kept there');
    http.close();
    second.kill();
    await second.exitCode;
  }, skip: built ? false : 'build the relay first');

  test('downloads resume, a reinstall finds the account, For You is ordered', () async {
    final a = await user('Dana'), b = await user('Eli'), c = await user('Fay');
    for (final x in [b, c]) {
      expect(await x.follow(a.me), isNull);
    }
    await a.refresh();
    expect(await a.approve(b.me), isNull);
    expect(await a.approve(c.me), isNull);
    expect(await b.follow(c.me), isNull);
    await c.refresh();
    expect(await c.approve(b.me), isNull);
    await b.refresh();

    // ── A half-fetched file carries on from where it stopped ──
    final f = file('r.jpg', 300000, 31);
    final id = await a.client!.upload(f);
    final out = File('${tmp.path}/resumed');
    await File('${out.path}.part').writeAsBytes(f.readAsBytesSync().sublist(0, 123456));
    final seen = <double>[];
    await a.client!.download(id, out, onProgress: seen.add);
    expect(out.readAsBytesSync(), f.readAsBytesSync());
    expect(seen.first, greaterThan(0.4), reason: 'it did not start again');
    await File('${out.path}2.part').writeAsBytes(List.filled(400000, 1)); // longer than the file
    await a.client!.download(id, File('${out.path}2'));
    expect(File('${out.path}2').readAsBytesSync(), f.readAsBytesSync());

    // ── For You: close people first, nobody filling the screen ──
    for (var i = 0; i < 4; i++) {
      expect(await a.createPost([], caption: 'dana $i', blog: true), isNull);
    }
    expect(await c.createPost([], caption: 'fay 0', blog: true), isNull);
    await until('Eli has all five', () => b.blogFeed.length == 5, [b]);
    final order = b.forYou().map((p) => p.from).toList();
    expect(order.length, 5);
    for (var i = 2; i < order.length; i++) {
      final three = order[i] == order[i - 1] && order[i] == order[i - 2];
      expect(three && order.sublist(i).any((x) => x != order[i]), false, reason: 'three in a row: $order');
    }

    // ── Editing the username still checks it, and nothing half-saves ──
    expect(await b.setProfile(username: 'dana', name: 'Changed'), isNotNull);
    expect(b.myName, 'Eli', reason: 'a refused change keeps the old name too');
    expect(await b.setProfile(username: 'eli_two', name: 'Eli Two'), isNull);
    expect([b.username, b.myName], ['eli_two', 'Eli Two']);

    // ── Reinstalled: the key is still there, the rest comes back ──
    final again = MemoryHost('eli_again', tmp, url).._keys = await b.host.readKeys();
    b.stop();
    final b2 = PeerZBase(again);
    users.add(b2);
    await b2.start();
    await until('the account is found', () => b2.username == 'eli_two' && b2.isFriend(a.me), [b2]);
    for (final u in [a, c, b2]) {
      expect(await u.wipe(), isNull);
    }
  }, timeout: const Timeout(Duration(minutes: 3)), skip: built ? false : 'build the relay first');

  test('a one-way follow from before becomes a friendship', () async {
    final port = await () async {
      final s = await ServerSocket.bind('127.0.0.1', 0);
      final p = s.port;
      await s.close();
      return p;
    }();
    Map<String, dynamic> person(String name, Map<String, String> following, [List<String> blocked = const []]) => {'username': name, 'name': name, 'bio': '', 'avatar': '', 'created': 1, 'following': following, 'blocked': blocked};
    final dir = Directory('${tmp.path}/old/peerz')..createSync(recursive: true);
    File('${dir.path}/peerz.json').writeAsStringSync(jsonEncode({
      'users': {
        'aaaaaaaa': person('one', {'bbbbbbbb': 'ok', 'cccccccc': 'req'}),
        'bbbbbbbb': person('two', {}),
        'cccccccc': person('three', {}),
        'dddddddd': person('four', {'eeeeeeee': 'req'}),
        'eeeeeeee': person('five', {'dddddddd': 'req', 'aaaaaaaa': 'ok'}, ['aaaaaaaa']),
      },
      'items': {}, 'blobs': {}, 'keys': {}, 'reports': [],
    }));
    final old = await Process.start('node', ['$relayDir/dist/server.js'], environment: {'PORT': '$port', 'STATE_FILE': '${tmp.path}/old/state.json', 'PZ_MIN_FREE_MB': '1'});
    old.stdout.drain<void>();
    old.stderr.drain<void>();
    Map users = {};
    for (var i = 0; i < 80; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      users = (jsonDecode(File('${dir.path}/peerz.json').readAsStringSync()) as Map)['users'] as Map;
      if ((users['bbbbbbbb']['following'] as Map).isNotEmpty) break;
    }
    old.kill();
    await old.exitCode;
    expect(users['aaaaaaaa']['following'], {'bbbbbbbb': 'ok', 'cccccccc': 'req'}, reason: 'a request still waits');
    expect(users['bbbbbbbb']['following'], {'aaaaaaaa': 'ok'});
    expect(users['cccccccc']['following'], isEmpty);
    expect(users['dddddddd']['following'], {'eeeeeeee': 'ok'}, reason: 'both had asked');
    expect(users['eeeeeeee']['following'], {'dddddddd': 'ok', 'aaaaaaaa': 'ok'});
    expect((users['aaaaaaaa']['following'] as Map).containsKey('eeeeeeee'), false, reason: 'not past a block');
    // Nothing kept that isn't needed.
    final all = jsonDecode(File('${dir.path}/peerz.json').readAsStringSync()) as Map;
    expect(all.containsKey('reports'), false);
    expect(users.values.any((u) => (u as Map).containsKey('created')), false);
  }, skip: built ? false : 'build the relay first');

  test('the server keeps a random channel for PeerZ, never the phone token', () async {
    Future<PeerZBase> with_(String name, String token) async {
      final h = MemoryHost(name, tmp, url)..token = token;
      final u = PeerZBase(h);
      users.add(u);
      expect(await u.register(username: name, name: name, avatar: AvatarCfg.fromName(name)), isNull);
      return u;
    }

    final channel = 'topic:pz_${'ab' * 16}';
    final older = await with_('old_app', 'THE-PHONES-OWN-TOKEN');
    final newer = await with_('new_app', channel);
    // Saved every few seconds.
    await Future<void>.delayed(const Duration(seconds: 12));
    older.stop();
    await older.start(); // signing in again offers it again
    await Future<void>.delayed(const Duration(seconds: 12));
    final tokens = (jsonDecode(File('${tmp.path}/relay/state.json').readAsStringSync()) as Map)['pushTokens'] as Map;
    expect(tokens[newer.me], channel);
    expect(tokens.containsKey(older.me), false);
    expect(tokens.values.contains('THE-PHONES-OWN-TOKEN'), false);
    for (final u in [older, newer]) {
      expect(await u.wipe(), isNull);
    }
  }, timeout: const Timeout(Duration(minutes: 2)), skip: built ? false : 'build the relay first');

  test('the server refuses what it should', () async {
    final http = HttpClient();
    final base = url.replaceFirst('ws', 'http');
    for (final path in ['/pz/me', '/pz/feed', '/pz/blob/abc']) {
      final r = await (await http.getUrl(Uri.parse('$base$path'))).close();
      expect(r.statusCode, 401, reason: path);
      await r.drain<void>();
    }
    final forged = await http.getUrl(Uri.parse('$base/pz/me'));
    forged.headers.set('authorization', 'Bearer ${'a' * 20}.99999999999999.xyz');
    final r = await forged.close();
    expect(r.statusCode, 401);
    await r.drain<void>();
    http.close();
  }, skip: built ? false : 'build the relay first');
}
