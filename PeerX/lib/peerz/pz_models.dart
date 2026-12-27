import 'pz_avatar.dart';

/// 0 once, 1 timer, 2 keep.
const snapOnce = 0, snapTimer = 1, snapKeep = 2;

int _int(dynamic v) => (v as num?)?.toInt() ?? 0;
String _str(dynamic v) => v is String ? v : '';
Set<String> _set(dynamic v) => ((v as List?) ?? const []).whereType<String>().toSet();
Map<String, String> _map(dynamic v) => ((v as Map?) ?? const {}).map((k, x) => MapEntry('$k', '$x'));

/// Someone on PeerZ: a follower, someone I follow, both, or just met.
class PzFriend {
  final String id;
  String name, username, bio, key;
  AvatarCfg avatar;
  String mine = ''; // do I follow them: '' | 'req' | 'ok'
  String theirs = ''; // do they follow me
  int followers = 0, following = 0, postCount = 0;
  int since = 0; // when I started following: nothing older counts as new
  int streakN = 0, streakAt = 0, mineAt = 0, theirsAt = 0, lastAt = 0;
  int readAt = 0; // when I last looked at our chat
  int theirRead = 0; // up to when they have seen it
  int seenTold = 0; // the newest line of theirs I have said I saw
  bool muted = false; // no notifications from them (only on this phone)
  Set<String> quiet = {}; // kinds they don't want notifications for
  Set<String> mutedPosts = {}; // their posts they want no notifications about
  List<String> via = const []; // who I follow that follows them (suggestions)

  PzFriend(this.id, this.name, this.avatar, {this.username = '', this.bio = '', this.key = ''});

  bool get followingThem => mine == 'ok';
  bool get followsMe => theirs == 'ok';

  /// Following each other: chat, Pzzz and streaks.
  bool get friends => mine == 'ok' && theirs == 'ok';

  /// The streak shown: gone if two days passed without both sending.
  int get streak => streakN > 0 && DateTime.now().millisecondsSinceEpoch - streakAt < 48 * 3600 * 1000 ? streakN : 0;

  /// A streak that will end soon unless both send.
  bool get atRisk => streak > 0 && DateTime.now().millisecondsSinceEpoch - streakAt > 30 * 3600 * 1000;

  /// When the streak ends unless it is kept up (0 without one).
  int get streakEnds => streak > 0 ? streakAt + 48 * 3600 * 1000 : 0;
  bool get iSent => mineAt > streakAt;
  bool get theySent => theirsAt > streakAt;

  /// The server's card for this person.
  void takeCard(Map<dynamic, dynamic> c) {
    final n = _str(c['name']).trim();
    username = _str(c['username']);
    if (n.isNotEmpty) name = n;
    bio = _str(c['bio']);
    final a = AvatarCfg.parse(c['avatar']);
    if (a != null) avatar = a;
    final k = _str(c['key']);
    if (k.isNotEmpty) key = k;
    followers = _int(c['followers']);
    following = _int(c['following']);
    postCount = _int(c['posts']);
    mine = _str(c['mine']);
    theirs = _str(c['theirs']);
  }

  Map<String, dynamic> toJson() => {
        'i': id, 'n': name, 'u': username, 'a': avatar.v, 'b': bio, 'k': key, 'mi': mine, 'th': theirs,
        'fc': followers, 'gc': following, 'pc': postCount, 'si': since,
        'sn': streakN, 'sa': streakAt, 'm': mineAt, 't': theirsAt, 'l': lastAt, 'r': readAt, 'tr': theirRead, 'st': seenTold,
        'mu': muted, 'q': quiet.toList(), 'pm': mutedPosts.toList(),
      };

  static PzFriend? from(dynamic j) {
    try {
      final m = j as Map<String, dynamic>;
      final f = PzFriend(m['i'] as String, _str(m['n']), AvatarCfg.parse(m['a']) ?? AvatarCfg.fromName(m['i'] as String), username: _str(m['u']), bio: _str(m['b']), key: _str(m['k']));
      f
        ..mine = _str(m['mi'])
        ..theirs = _str(m['th'])
        ..followers = _int(m['fc'])
        ..following = _int(m['gc'])
        ..postCount = _int(m['pc'])
        ..since = _int(m['si'])
        ..streakN = _int(m['sn'])
        ..streakAt = _int(m['sa'])
        ..mineAt = _int(m['m'])
        ..theirsAt = _int(m['t'])
        ..lastAt = _int(m['l'])
        ..readAt = _int(m['r'])
        ..theirRead = _int(m['tr'])
        ..seenTold = _int(m['st'])
        ..muted = m['mu'] == true
        ..quiet = _set(m['q'])
        ..mutedPosts = _set(m['pm']);
      return f;
    } catch (_) {
      return null;
    }
  }
}

/// A file on the server: which one, the key that opens it, what kind it is.
class PzBlob {
  final String id, key, ext;
  final String thumb; // a tiny picture (base64) shown while the real one comes
  const PzBlob(this.id, this.key, this.ext, [this.thumb = '']);
  Map<String, dynamic> toJson() => {'b': id, 'k': key, 'e': ext, if (thumb.isNotEmpty) 't': thumb};
  static PzBlob? parse(dynamic j) {
    if (j is! Map || j['b'] is! String || j['k'] is! String) return null;
    final ext = _str(j['e']);
    final t = _str(j['t']);
    return PzBlob(j['b'] as String, j['k'] as String, RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext) ? ext : 'bin', t.length > 4000 ? '' : t);
  }
}

bool pzIsVideoPath(String p) => p.endsWith('.mp4') || p.endsWith('.mov');

/// One line of a PeerZ chat.
class PzItem {
  final String id, peer;
  final bool mine;
  final String kind; // snap | msg | react (to a story) | photo | video | file | voice
  String text;
  String path;
  final int mode, secs, at;
  final bool canSave;
  final bool shots; // the sender lets screenshots be taken
  final String ref; // a story this message or reaction is about
  final String reply; // the chat line this answers
  int openedAt;
  bool saved, shot;
  Map<String, String> reacts; // who reacted with what
  bool edited = false;
  String state = ''; // mine: '' sent, 'wait' on its way, 'fail'
  PzBlob? blob; // still to be fetched while [path] is empty
  String fileName = '';
  int size = 0, dur = 0;

  PzItem({required this.id, required this.peer, required this.mine, required this.kind, this.text = '', this.path = '', this.mode = snapOnce, this.secs = 5, this.canSave = false, this.shots = false, this.ref = '', this.reply = '', required this.at, this.openedAt = 0, this.saved = false, this.shot = false, Map<String, String>? reacts})
      : reacts = reacts ?? {};

  bool get isVideo => pzIsVideoPath(path) || kind == 'video';
  bool get isMedia => kind == 'photo' || kind == 'video' || kind == 'file' || kind == 'voice';
  bool get openable => kind == 'snap' && !mine && path.isNotEmpty && (openedAt == 0 || mode == snapKeep);
  bool get unopened => kind == 'snap' && !mine && openedAt == 0;

  /// One line for the chat list and reply quotes.
  String get preview => switch (kind) {
        'snap' => 'Pzzz',
        'photo' => 'Photo',
        'video' => 'Video',
        'voice' => 'Voice note',
        'file' => fileName.isEmpty ? 'File' : fileName,
        'react' => 'Reacted $text',
        _ => text,
      };

  Map<String, dynamic> toJson() => {
        'i': id, 'p': peer, 'm': mine, 'k': kind, 'x': text, 'f': path, 'md': mode, 's': secs, 'cs': canSave, 'ss': shots, 'rf': ref, 're': reply,
        'at': at, 'o': openedAt, 'sd': saved, 'sh': shot, if (reacts.isNotEmpty) 'rx': reacts, if (edited) 'ed': true, if (state.isNotEmpty) 'st': state,
        if (blob != null) 'bl': blob!.toJson(), if (fileName.isNotEmpty) 'fn': fileName, if (size > 0) 'sz': size, if (dur > 0) 'du': dur,
      };

  static PzItem? from(dynamic j) {
    try {
      final m = j as Map<String, dynamic>;
      return PzItem(
        id: m['i'] as String, peer: m['p'] as String, mine: m['m'] == true, kind: m['k'] as String, text: _str(m['x']), path: _str(m['f']),
        mode: _int(m['md']), secs: m['s'] == null ? 5 : _int(m['s']), canSave: m['cs'] == true, shots: m['ss'] == true, ref: _str(m['rf']), reply: _str(m['re']),
        at: _int(m['at']), openedAt: _int(m['o']), saved: m['sd'] == true, shot: m['sh'] == true, reacts: _map(m['rx']),
      )
        ..edited = m['ed'] == true
        ..state = _str(m['st'])
        ..blob = PzBlob.parse(m['bl'])
        ..fileName = _str(m['fn'])
        ..size = _int(m['sz'])
        ..dur = _int(m['du']);
    } catch (_) {
      return null;
    }
  }
}

class PzStory {
  final String id, from; // from: a friend's id, or my own id
  String path;
  final int at;
  bool seen;
  final List<String> views;
  final Map<String, String> reacts; // who reacted with what
  String myReact = ''; // my reaction to a friend's story
  PzBlob? blob;
  PzStory({required this.id, required this.from, required this.path, required this.at, this.seen = false, List<String>? views, Map<String, String>? reacts, this.blob})
      : views = views ?? [],
        reacts = reacts ?? {};
  bool get expired => DateTime.now().millisecondsSinceEpoch - at > 24 * 3600 * 1000;
  bool get ready => path.isNotEmpty;
  bool get isVideo => pzIsVideoPath(path);

  Map<String, dynamic> toJson() => {'i': id, 'f': from, 'p': path, 'at': at, 's': seen, 'v': views, 'r': reacts, 'mr': myReact, if (blob != null) 'bl': blob!.toJson()};
  static PzStory? parse(dynamic j) {
    try {
      final m = j as Map<String, dynamic>;
      return PzStory(id: m['i'] as String, from: m['f'] as String, path: _str(m['p']), at: _int(m['at']), seen: m['s'] == true, views: _set(m['v']).toList(), reacts: _map(m['r']), blob: PzBlob.parse(m['bl']))..myReact = _str(m['mr']);
    } catch (_) {
      return null;
    }
  }
}

class PzComment {
  final String id, from, name, text;
  final int at;
  final String parent; // the comment this answers ('' for one straight on the post)
  final Set<String> likes;
  PzComment({required this.id, required this.from, required this.name, required this.text, required this.at, this.parent = '', Set<String>? likes}) : likes = likes ?? {};
  Map<String, dynamic> toJson() => {'i': id, 'f': from, 'n': name, 't': text, 'at': at, if (parent.isNotEmpty) 'pa': parent, if (likes.isNotEmpty) 'lk': likes.toList()};
  static PzComment? parse(dynamic j) {
    try {
      final m = j as Map<String, dynamic>;
      final t = _str(m['t']).trim();
      if (t.isEmpty) return null;
      return PzComment(id: m['i'] as String, from: m['f'] as String, name: _str(m['n']).trim(), text: t.length > 500 ? t.substring(0, 500) : t, at: _int(m['at']), parent: _str(m['pa']), likes: _set(m['lk']));
    } catch (_) {
      return null;
    }
  }
}

/// A post or a blog. Kept until its owner deletes it.
class PzPost {
  final String id, from;
  String caption, place;
  int at;
  List<String> media; // file paths, '' while one is still arriving
  List<PzBlob> blobs; // the same files on the server
  final Set<String> likes;
  final List<PzComment> comments;
  bool seen;
  bool edited = false;
  bool blog; // a short text post (with a few pictures), shown on the Blog page
  int fresh; // new likes and comments on my post I haven't looked at
  int kv = 1; // which of the owner's keys locks it
  PzPost({required this.id, required this.from, this.caption = '', this.place = '', required this.at, required this.media, List<PzBlob>? blobs, Set<String>? likes, List<PzComment>? comments, this.seen = false, this.fresh = 0, this.blog = false})
      : blobs = blobs ?? [],
        likes = likes ?? {},
        comments = comments ?? [];

  bool get ready => (blog || media.isNotEmpty) && media.every((m) => m.isNotEmpty);
  static bool isVideoPath(String p) => pzIsVideoPath(p);

  Map<String, dynamic> toJson() => {
        'i': id, 'f': from, 'c': caption, 'l': place, 'at': at, 'm': media, 'bs': [for (final b in blobs) b.toJson()], 'lk': likes.toList(),
        'cm': [for (final c in comments) c.toJson()], 's': seen, 'fr': fresh, 'e': edited, 'kv': kv, if (blog) 'bl': true,
      };
  static PzPost? parse(dynamic j) {
    try {
      final m = j as Map<String, dynamic>;
      return PzPost(
        id: m['i'] as String, from: m['f'] as String, caption: _str(m['c']), place: _str(m['l']), at: _int(m['at']),
        media: ((m['m'] as List?) ?? const []).map((e) => '$e').toList(),
        blobs: ((m['bs'] as List?) ?? const []).map(PzBlob.parse).whereType<PzBlob>().toList(),
        likes: _set(m['lk']),
        comments: ((m['cm'] as List?) ?? const []).map(PzComment.parse).whereType<PzComment>().toList(),
        seen: m['s'] == true, fresh: _int(m['fr']), blog: m['bl'] == true,
      )
        ..edited = m['e'] == true
        ..kv = m['kv'] == null ? 1 : _int(m['kv']);
    } catch (_) {
      return null;
    }
  }
}

/// Kinds of PeerZ notification that can each be turned off.
const pzAlertKinds = <String, String>{
  'snap': 'Pzzz',
  'msg': 'Chat messages',
  'story': 'New stories',
  'react': 'Story reactions',
  'post': 'New posts',
  'blog': 'New blogs',
  'like': 'Likes on my posts',
  'comment': 'Comments and replies',
  'fr': 'Friend requests',
  'invite': 'PeerZ invites in PeerX chats',
};

/// The setting an alert's type falls under.
String? pzAlertKindOf(String type) => switch (type) {
      'snap' => 'snap',
      'msg' || 'media' => 'msg',
      'story' => 'story',
      'react' => 'react',
      'post' => 'post',
      'blog' => 'blog',
      'like' => 'like',
      'comment' || 'reply' => 'comment',
      'fr' || 'ok' || 'px' => 'fr',
      _ => null,
    };

/// Where a tapped notification leads.
class PzTarget {
  final String type; // an alert type
  final String id; // the post, story or message it is about
  final String from;
  const PzTarget(this.type, this.id, this.from);
  Map<String, dynamic> toJson() => {'k': type, 'i': id, 'f': from};
  static PzTarget? parse(dynamic j) => j is Map && j['k'] is String ? PzTarget(j['k'] as String, _str(j['i']), _str(j['f'])) : null;
}
