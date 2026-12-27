import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

// PeerY: sending a file between two phones as a stream of QR codes, with no
// network at all. The file is cut into blocks. Blocks go in groups of
// [peeryGroup]; a code carries one block, or a "repair" made by mixing a random
// half of a group's blocks together. A receiver that missed a few blocks
// rebuilds them from the repairs, whatever order the codes came in.

const peeryGroup = 48;
const _magic = 0x59;
const _tHeader = 0, _tData = 1;

/// How the data is packed (bits in the header's flags).
const peeryEncrypted = 1, peeryGzip = 2, peeryBundle = 4;

/// What it is, for the icon: 0 file, 1 photo, 2 video, 3 zip, 4 several files.
const peeryKinds = ['file', 'photo', 'video', 'zip', 'bundle'];

// ── Text for QR codes ────────────────────────────────────────────────────────

// QR codes hold plain capital letters and a few symbols very densely (the
// "alphanumeric" mode). Base45 turns bytes into exactly those characters.
const _b45 = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ \$%*+-./:';
final _b45Index = {for (var i = 0; i < _b45.length; i++) _b45.codeUnitAt(i): i};

String base45Encode(Uint8List d) {
  final out = StringBuffer();
  var i = 0;
  for (; i + 1 < d.length; i += 2) {
    final n = d[i] * 256 + d[i + 1];
    out..write(_b45[n % 45])..write(_b45[(n ~/ 45) % 45])..write(_b45[n ~/ 2025]);
  }
  if (i < d.length) {
    final n = d[i];
    out..write(_b45[n % 45])..write(_b45[n ~/ 45]);
  }
  return out.toString();
}

Uint8List? base45Decode(String s) {
  final len = s.length;
  if (len % 3 == 1) return null;
  final out = BytesBuilder(copy: false);
  var i = 0;
  for (; i + 2 < len; i += 3) {
    final c = _b45Index[s.codeUnitAt(i)], d = _b45Index[s.codeUnitAt(i + 1)], e = _b45Index[s.codeUnitAt(i + 2)];
    if (c == null || d == null || e == null) return null;
    final n = c + d * 45 + e * 2025;
    if (n > 0xFFFF) return null;
    out..addByte(n >> 8)..addByte(n & 0xFF);
  }
  if (i < len) {
    final c = _b45Index[s.codeUnitAt(i)], d = _b45Index[s.codeUnitAt(i + 1)];
    if (c == null || d == null) return null;
    final n = c + d * 45;
    if (n > 0xFF) return null;
    out.addByte(n);
  }
  return out.toBytes();
}

// ── Checksums ────────────────────────────────────────────────────────────────

final _crcTable = () {
  final t = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
    }
    t[n] = c;
  }
  return t;
}();

int crc32(List<int> d, [int start = 0, int? end]) {
  var c = 0xFFFFFFFF;
  for (var i = start; i < (end ?? d.length); i++) {
    c = _crcTable[(c ^ d[i]) & 0xFF] ^ (c >>> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

// ── Header: the first code ───────────────────────────────────────────────────

class PeerYHeader {
  final int session; // told apart from any other transfer going on nearby
  final int flags, kind;
  final int block; // bytes in a block
  final int length; // bytes in the package
  final Uint8List sha; // SHA-256 of the package
  final String name;
  final Uint8List? salt, check; // for a passcode: the salt, and a way to tell a wrong one
  const PeerYHeader({required this.session, required this.flags, required this.kind, required this.block, required this.length, required this.sha, required this.name, this.salt, this.check});

  bool get encrypted => flags & peeryEncrypted != 0;
  bool get gzipped => flags & peeryGzip != 0;
  bool get bundle => flags & peeryBundle != 0;
  int get blocks => (length + block - 1) ~/ block;
  int get groups => (blocks + peeryGroup - 1) ~/ peeryGroup;
  int blocksIn(int g) => g < groups - 1 ? peeryGroup : blocks - (groups - 1) * peeryGroup;

  Uint8List encode() {
    final nameBytes = utf8.encode(peeryShortName(name, 80));
    final b = BytesBuilder()
      ..addByte(_magic)
      ..addByte(_tHeader)
      ..addByte(1) // version
      ..add(_u32(session))
      ..addByte(flags)
      ..addByte(kind)
      ..add(_u16(block))
      ..add(_u32(length >> 32))
      ..add(_u32(length & 0xFFFFFFFF))
      ..add(sha)
      ..addByte(nameBytes.length)
      ..add(nameBytes);
    if (encrypted) {
      b..add(salt!)..add(check!);
    }
    final body = b.toBytes();
    return Uint8List.fromList([...body, ..._u32(crc32(body))]);
  }

  static PeerYHeader? decode(Uint8List d) {
    try {
      if (d.length < 50 || d[0] != _magic || d[1] != _tHeader || d[2] != 1) return null;
      if (_rd32(d, d.length - 4) != crc32(d, 0, d.length - 4)) return null;
      final session = _rd32(d, 3), flags = d[7], kind = d[8];
      final block = (d[9] << 8) | d[10];
      final length = (_rd32(d, 11) << 32) | _rd32(d, 15);
      final sha = Uint8List.fromList(d.sublist(19, 51));
      final nl = d[51];
      final name = utf8.decode(d.sublist(52, 52 + nl), allowMalformed: true);
      var at = 52 + nl;
      Uint8List? salt, check;
      if (flags & peeryEncrypted != 0) {
        salt = Uint8List.fromList(d.sublist(at, at + 8));
        check = Uint8List.fromList(d.sublist(at + 8, at + 12));
        at += 12;
      }
      if (at + 4 != d.length || block < 64 || block > 2000 || length < 1) return null;
      return PeerYHeader(session: session, flags: flags, kind: kind, block: block, length: length, sha: sha, name: name, salt: salt, check: check);
    } catch (_) {
      return null;
    }
  }
}

List<int> _u32(int v) => [(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF];
List<int> _u16(int v) => [(v >> 8) & 0xFF, v & 0xFF];
int _rd32(Uint8List d, int at) => (d[at] << 24) | (d[at + 1] << 16) | (d[at + 2] << 8) | d[at + 3];

/// A name cut to [max] characters without losing its extension: the middle
/// goes, the ".jpg" stays.
String peeryShortName(String name, int max) {
  if (name.length <= max) return name;
  final dot = name.lastIndexOf('.');
  final ext = dot > 0 && name.length - dot <= 10 ? name.substring(dot) : '';
  final keep = max - ext.length - 1;
  return '${name.substring(0, keep)}~$ext';
}

// ── Data codes ───────────────────────────────────────────────────────────────

class PeerYData {
  final int session, group, sym;
  final Uint8List payload;
  const PeerYData(this.session, this.group, this.sym, this.payload);

  static Uint8List encode(int session, int group, int sym, Uint8List payload) {
    final body = Uint8List(12 + payload.length)
      ..[0] = _magic
      ..[1] = _tData;
    body.setRange(2, 6, _u32(session));
    body.setRange(6, 10, _u32(group));
    body.setRange(10, 12, _u16(sym));
    body.setRange(12, 12 + payload.length, payload);
    return Uint8List.fromList([...body, ..._u32(crc32(body))]);
  }

  static PeerYData? decode(Uint8List d) {
    if (d.length < 20 || d[0] != _magic || d[1] != _tData) return null;
    if (_rd32(d, d.length - 4) != crc32(d, 0, d.length - 4)) return null;
    return PeerYData(_rd32(d, 2), _rd32(d, 6), (d[10] << 8) | d[11], Uint8List.fromList(d.sublist(12, d.length - 4)));
  }
}

/// Codes start and end with a dollar sign so a scanner that trims spaces off the
/// ends can't change what is inside (a space is one of the 45 characters).
String peeryWrap(Uint8List bytes) => '\$${base45Encode(bytes)}\$';

/// What kind of code this is, and (for a header) its contents.
({PeerYHeader? header, PeerYData? data})? peeryParse(String text) {
  var t = text;
  if (t.length > 2 && t.startsWith('\$') && t.endsWith('\$')) t = t.substring(1, t.length - 1);
  final bytes = base45Decode(t);
  if (bytes == null || bytes.length < 2 || bytes[0] != _magic) return null;
  if (bytes[1] == _tHeader) {
    final h = PeerYHeader.decode(bytes);
    return h == null ? null : (header: h, data: null);
  }
  final d = PeerYData.decode(bytes);
  return d == null ? null : (header: null, data: d);
}

// ── Mixing blocks ────────────────────────────────────────────────────────────

/// Which blocks of a group a repair code mixes: both ends work it out the
/// same way from the session, the group and the repair's number.
int repairMask(int session, int group, int idx, int n) {
  var x = session * 0x9E3779B97F4A7C15 + group * 0xBF58476D1CE4E5B9 + idx * 0x94D049BB133111EB + 0x2545F4914F6CDD1D;
  x += 0x9E3779B97F4A7C15;
  var z = x;
  z = (z ^ (z >>> 30)) * 0xBF58476D1CE4E5B9;
  z = (z ^ (z >>> 27)) * 0x94D049BB133111EB;
  z = z ^ (z >>> 31);
  final all = (1 << n) - 1;
  final m = z & all;
  return m == 0 ? 1 << (idx % n) : m;
}

int _lowBit(int m) => (m & -m).bitLength - 1;
int _count(int m) {
  var c = 0;
  while (m != 0) {
    m &= m - 1;
    c++;
  }
  return c;
}

void _xor(Uint8List into, Uint8List other) {
  for (var i = 0; i < into.length; i++) {
    into[i] ^= other[i];
  }
}

// ── A passcode ───────────────────────────────────────────────────────────────

/// The key a passcode makes (PBKDF2 with HMAC-SHA256). Slow on purpose.
Uint8List peeryKey(String passcode, Uint8List salt, {int rounds = 60000}) {
  final hmac = Hmac(sha256, utf8.encode(passcode));
  final first = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
  var u = Uint8List.fromList(first);
  final out = Uint8List.fromList(first);
  for (var i = 1; i < rounds; i++) {
    u = Uint8List.fromList(hmac.convert(u).bytes);
    for (var k = 0; k < 32; k++) {
      out[k] ^= u[k];
    }
  }
  return out;
}

/// Lets the receiver tell a wrong passcode before anything else.
Uint8List peeryCheck(Uint8List key) => Uint8List.fromList(Hmac(sha256, key).convert(utf8.encode('PeerY check')).bytes.sublist(0, 4));

/// Scrambles (or unscrambles: it is the same thing) one block with the key.
void peeryCrypt(Hmac mac, int session, int blockIndex, Uint8List data) {
  var ctr = 0;
  for (var off = 0; off < data.length; off += 32) {
    final ks = mac.convert([..._u32(session), ..._u32(blockIndex), ..._u16(ctr++)]).bytes;
    final n = math.min(32, data.length - off);
    for (var i = 0; i < n; i++) {
      data[off + i] ^= ks[i];
    }
  }
}

// ── The sending side ─────────────────────────────────────────────────────────

class PeerYEncoder {
  final PeerYHeader header;
  final RandomAccessFile _file;
  final Hmac? _mac;
  int _round = 0, _group = 0;
  int sent = 0; // data codes made so far

  PeerYEncoder(this.header, File package, {Uint8List? key})
      : _file = package.openSync(),
        _mac = key == null ? null : Hmac(sha256, key);

  void close() => _file.closeSync();

  String get headerText => peeryWrap(header.encode());

  /// Data codes needed to carry the file once, and a little over (repairs).
  int get codesNeeded => (header.blocks * 1.12).ceil() + 2;

  Uint8List _block(int group, int i) {
    final idx = group * peeryGroup + i;
    final buf = Uint8List(header.block);
    _file.setPositionSync(idx * header.block);
    _file.readIntoSync(buf); // beyond the end stays zero
    final mac = _mac;
    if (mac != null) peeryCrypt(mac, header.session, idx, buf);
    return buf;
  }

  /// The next data code. Round after round it visits every group, so a burst
  /// of misses is spread across the file: first each group's own blocks, then
  /// repairs, for as long as the screen is shown.
  String nextText() {
    final g = _group, s = _round;
    final n = header.blocksIn(g);
    Uint8List payload;
    if (s < n) {
      payload = _block(g, s);
    } else {
      final mask = repairMask(header.session, g, s - n, n);
      payload = Uint8List(header.block);
      for (var i = 0; i < n; i++) {
        if (mask & (1 << i) != 0) _xor(payload, _block(g, i));
      }
    }
    _group++;
    if (_group >= header.groups) {
      _group = 0;
      _round = (_round + 1) & 0xFFFF;
    }
    sent++;
    return peeryWrap(PeerYData.encode(header.session, g, s & 0xFFFF, payload));
  }
}

// ── The receiving side ───────────────────────────────────────────────────────

class _Eq {
  int mask;
  final Uint8List data;
  _Eq(this.mask, this.data);
}

class PeerYDecoder {
  final PeerYHeader header;
  final RandomAccessFile _file;
  final String path;
  late final List<int> _have = List.filled(header.groups, 0);
  // For each unfinished group: repairs boiled down so each one adds something
  // new, keyed by the lowest missing block it still mixes in. Only missing
  // blocks appear in them (known ones are taken out as they arrive).
  final _rows = <int, Map<int, _Eq>>{};
  int known = 0; // blocks in hand
  bool _closed = false;

  // How many codes went by unseen lately (to tell the sender is too fast).
  int _lastOrder = -1;
  double _miss = 0;

  PeerYDecoder(this.header, File target)
      : path = target.path,
        _file = target.openSync(mode: FileMode.write) {
    _file.truncateSync(header.blocks * header.block);
  }

  bool get done => known >= header.blocks;

  /// 0..1: blocks in hand, plus repairs that will fill gaps.
  double get progress {
    var credit = 0;
    _rows.forEach((_, r) => credit += r.length);
    return math.min(1.0, (known + credit) / header.blocks);
  }

  /// About what share of codes is going by unread (0..1), lately.
  double get missRate => _miss;

  Uint8List _read(int g, int i) {
    final b = Uint8List(header.block);
    _file.setPositionSync((g * peeryGroup + i) * header.block);
    _file.readIntoSync(b);
    return b;
  }

  void _write(int g, int i, Uint8List b) {
    _file.setPositionSync((g * peeryGroup + i) * header.block);
    _file.writeFromSync(b);
  }

  void _noteOrder(PeerYData d) {
    final order = d.sym * header.groups + d.group;
    if (order == _lastOrder) return; // the same code read twice
    if (_lastOrder >= 0 && order > _lastOrder) {
      final gap = order - _lastOrder - 1;
      if (gap < 200) {
        // A running share: each step counts the codes missed before this one.
        final missed = gap / (gap + 1);
        _miss = _miss * 0.9 + missed * 0.1;
      }
    }
    _lastOrder = order;
  }

  /// Takes a code in. True when it taught us something.
  bool add(PeerYData d) {
    if (_closed || d.session != header.session || d.group >= header.groups || d.payload.length != header.block) return false;
    _noteOrder(d);
    final g = d.group, n = header.blocksIn(g);
    final full = (1 << n) - 1;
    if (_have[g] == full) return false;
    if (d.sym < n) {
      final bit = 1 << d.sym;
      if (_have[g] & bit != 0) return false;
      _write(g, d.sym, d.payload);
      _have[g] |= bit;
      known++;
      final rows = _rows[g];
      if (rows != null && rows.isNotEmpty) {
        // Take the new block out of every repair that mixes it in, then sort
        // them again (some may now add nothing and are dropped).
        final old = rows.values.toList();
        rows.clear();
        for (final r in old) {
          if (r.mask & bit != 0) {
            r.mask &= ~bit;
            _xor(r.data, d.payload);
          }
          _insert(rows, r.mask, r.data);
        }
      }
      if (_have[g] == full) {
        _rows.remove(g);
      } else {
        _trySolve(g);
      }
      return true;
    }
    final data = Uint8List.fromList(d.payload);
    var mask = repairMask(header.session, g, d.sym - n, n);
    var knownBits = mask & _have[g];
    while (knownBits != 0) {
      _xor(data, _read(g, _lowBit(knownBits)));
      knownBits &= knownBits - 1;
    }
    mask &= full & ~_have[g];
    final rows = _rows.putIfAbsent(g, () => {});
    final useful = _insert(rows, mask, data);
    if (useful) _trySolve(g);
    return useful;
  }

  /// Adds a repair if it brings something new. A repair that is only a mix of
  /// ones already held is dropped, so repairs can always keep coming in.
  bool _insert(Map<int, _Eq> rows, int mask, Uint8List data) {
    while (mask != 0) {
      final p = _lowBit(mask);
      final r = rows[p];
      if (r == null) {
        rows[p] = _Eq(mask, data);
        return true;
      }
      mask ^= r.mask;
      _xor(data, r.data);
    }
    return false;
  }

  /// Once there are as many different repairs as missing blocks, works the
  /// missing blocks out.
  void _trySolve(int g) {
    final n = header.blocksIn(g);
    final full = (1 << n) - 1;
    final need = _count(full & ~_have[g]);
    final rows = _rows[g];
    if (need == 0 || rows == null || rows.length < need) return;
    // Solve from the highest block down: a row only mixes in higher ones.
    final order = rows.keys.toList()..sort((a, b) => b.compareTo(a));
    final solved = <int, Uint8List>{};
    for (final p in order) {
      final row = rows[p]!;
      final out = Uint8List.fromList(row.data);
      var rest = row.mask & ~(1 << p);
      while (rest != 0) {
        final q = _lowBit(rest);
        final s = solved[q];
        if (s == null) return; // can't happen when every missing block has a row
        _xor(out, s);
        rest &= rest - 1;
      }
      solved[p] = out;
    }
    solved.forEach((p, b) => _write(g, p, b));
    _have[g] = full;
    known += need;
    _rows.remove(g);
  }

  /// Everything arrived: trim the padding and close the file.
  void finish() {
    if (_closed) return;
    _closed = true;
    _file.truncateSync(header.length);
    _file.closeSync();
  }

  void abandon() {
    if (_closed) return;
    _closed = true;
    try {
      _file.closeSync();
    } catch (_) {}
  }
}

/// Undoes the passcode on a received package (it was kept scrambled so the
/// repairs would add up).
void peeryUnscramble(String scrambledPath, String outPath, PeerYHeader h, Uint8List key) {
  final mac = Hmac(sha256, key);
  final src = File(scrambledPath).openSync();
  final dst = File(outPath).openSync(mode: FileMode.write);
  try {
    final buf = Uint8List(h.block);
    var left = h.length;
    for (var idx = 0; left > 0; idx++) {
      final n = math.min(left, h.block);
      src.setPositionSync(idx * h.block);
      src.readIntoSync(buf);
      peeryCrypt(mac, h.session, idx, buf);
      dst.writeFromSync(buf, 0, n);
      left -= n;
    }
  } finally {
    src.closeSync();
    dst.closeSync();
  }
}

// ── Several files in one ─────────────────────────────────────────────────────

/// "PYB1", a count, then for each file its name and size, then the files.
Future<void> peeryWriteBundle(List<({String name, File file})> items, File out) async {
  final sink = out.openWrite();
  final head = BytesBuilder()..add(utf8.encode('PYB1'))..add(_u16(items.length));
  final sizes = <int>[];
  for (final it in items) {
    final size = await it.file.length();
    sizes.add(size);
    final nb = utf8.encode(peeryShortName(it.name, 100));
    head..add(_u16(nb.length))..add(nb)..add(_u32(size >> 32))..add(_u32(size & 0xFFFFFFFF));
  }
  sink.add(head.toBytes());
  for (final it in items) {
    await sink.addStream(it.file.openRead());
  }
  await sink.close();
}

String _safeName(String n) {
  var s = n.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
  while (s.startsWith('.')) {
    s = s.substring(1);
  }
  return s.isEmpty ? 'file' : s;
}

/// Splits a bundle into files in [dir]. Names are cleaned so nothing can land
/// outside the folder, and clashes get a number.
List<File> peeryReadBundle(File bundle, Directory dir) {
  final raf = bundle.openSync();
  try {
    final head = Uint8List(6);
    raf.readIntoSync(head);
    if (utf8.decode(head.sublist(0, 4)) != 'PYB1') throw const FormatException('Not a bundle');
    final count = (head[4] << 8) | head[5];
    final entries = <(String, int)>[];
    for (var i = 0; i < count; i++) {
      final l = Uint8List(2);
      raf.readIntoSync(l);
      final nb = Uint8List((l[0] << 8) | l[1]);
      raf.readIntoSync(nb);
      final s = Uint8List(8);
      raf.readIntoSync(s);
      entries.add((utf8.decode(nb, allowMalformed: true), (_rd32(s, 0) << 32) | _rd32(s, 4)));
    }
    final out = <File>[];
    final used = <String>{};
    for (final e in entries) {
      var name = _safeName(e.$1);
      var k = 1;
      final base = _safeName(e.$1);
      while (!used.add(name.toLowerCase())) {
        final dot = base.lastIndexOf('.');
        name = dot > 0 ? '${base.substring(0, dot)} (${k++})${base.substring(dot)}' : '$base (${k++})';
      }
      final f = File('${dir.path}/$name');
      final w = f.openSync(mode: FileMode.write);
      var left = e.$2;
      final buf = Uint8List(65536);
      while (left > 0) {
        final n = raf.readIntoSync(buf, 0, math.min(left, buf.length));
        if (n <= 0) throw const FormatException('Short bundle');
        w.writeFromSync(buf, 0, n);
        left -= n;
      }
      w.closeSync();
      out.add(f);
    }
    return out;
  } finally {
    raf.closeSync();
  }
}
