import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:peerx/core/worker/bg.dart';

/// How PeerX Cloud files are encrypted. The relay's link page
/// (PeerX-relay/src/cloudWeb.ts) reads the same formats in a browser.
///
///   piece  = nonce(12) | ciphertext | tag(16), AES-256-GCM, no extra data
///   a file = its plaintext cut into [cloudChunk] pieces, each sealed with the
///            file's own random key (an empty file is one empty piece)
///   meta   = a piece sealed with the account's files key, holding the name,
///            type, size, folder, the file's key and a small preview
///   lmeta  = a piece sealed with the file's key: {n, m, s}, for a link
///   link   = `#k=<file key>` or, with a password, `#p=<salt>.<wrapped key>`
///            (PBKDF2-SHA256, 100000 rounds), all base64url
const cloudChunk = 4 * 1024 * 1024;
const cloudOverhead = 28;
const _pbkdfRounds = 100000;

/// How many pieces a file of [plain] bytes makes, and their total size.
({int chunks, int size}) cloudLayout(int plain) {
  final chunks = plain == 0 ? 1 : (plain + cloudChunk - 1) ~/ cloudChunk;
  return (chunks: chunks, size: plain + chunks * cloudOverhead);
}

Uint8List randomBytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

// These run inside Isolate.run: top-level, taking and returning plain bytes
// only, so nothing else gets copied into the worker.

Future<Uint8List> _seal(List<int> key, List<int> plain) async {
  final aes = AesGcm.with256bits();
  final nonce = aes.newNonce();
  final box = await aes.encrypt(plain, secretKey: SecretKey(key), nonce: nonce);
  final b = BytesBuilder(copy: false)
    ..add(box.nonce)
    ..add(box.cipherText)
    ..add(box.mac.bytes);
  return b.takeBytes();
}

Future<Uint8List> _open(List<int> key, Uint8List blob) async {
  if (blob.length < cloudOverhead) throw const FormatException('short');
  final box = SecretBox(
    blob.sublist(12, blob.length - 16),
    nonce: blob.sublist(0, 12),
    mac: Mac(blob.sublist(blob.length - 16)),
  );
  return Uint8List.fromList(await AesGcm.with256bits().decrypt(box, secretKey: SecretKey(key)));
}

/// Seals one piece. Big pieces are done on a background worker.
Future<Uint8List> cloudSeal(Uint8List key, Uint8List plain) {
  if (plain.length < 64 * 1024) return _seal(key, plain);
  final k = Uint8List.fromList(key);
  return bg(() => _seal(k, plain));
}

/// Opens one piece. Throws if it was tampered with or the key is wrong.
Future<Uint8List> cloudOpen(Uint8List key, Uint8List blob) {
  if (blob.length < 64 * 1024) return _open(key, blob);
  final k = Uint8List.fromList(key);
  return bg(() => _open(k, blob));
}

/// Reads piece [index] of a file on disk and seals it.
Future<Uint8List> cloudSealPiece(String path, int index, Uint8List key) async {
  final raf = await File(path).open();
  try {
    await raf.setPosition(index * cloudChunk);
    final plain = await raf.read(cloudChunk);
    return await cloudSeal(key, plain);
  } finally {
    await raf.close();
  }
}

/// What a file's meta holds.
class CloudMeta {
  final String kind; // 'file' | 'folder'
  final String name;
  final String mime;
  final int size;
  final String folder; // the id of the folder it is in, '' at the top
  final int added;
  final Uint8List? key; // files only
  final Uint8List? preview;
  /// A shared folder (in its owner's own list): its id and key.
  final String share;
  final Uint8List? shareKey;
  /// Inside a shared folder: the name of whoever added it.
  final String by;
  /// Kept by the app itself (PeerX Mail in Cloud), never shown in the browser.
  final bool hidden;

  const CloudMeta({required this.kind, required this.name, this.mime = '', this.size = 0, this.folder = '', required this.added, this.key, this.preview, this.share = '', this.shareKey, this.by = '', this.hidden = false});

  bool get isFolder => kind == 'folder';
  bool get isShared => share.isNotEmpty && shareKey != null;

  CloudMeta copy({String? name, String? folder, Uint8List? preview}) =>
      CloudMeta(kind: kind, name: name ?? this.name, mime: mime, size: size, folder: folder ?? this.folder, added: added, key: key, preview: preview ?? this.preview, share: share, shareKey: shareKey, by: by, hidden: hidden);

  Map<String, dynamic> toJson() => {
        'v': 1,
        'kind': kind,
        'n': name,
        'm': mime,
        's': size,
        'f': folder,
        't': added,
        if (key != null) 'k': base64Encode(key!),
        if (preview != null) 'p': base64Encode(preview!),
        if (share.isNotEmpty) 'sh': share,
        if (shareKey != null) 'sk': base64Encode(shareKey!),
        if (by.isNotEmpty) 'by': by,
        if (hidden) 'h': 1,
      };

  static CloudMeta? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = j['kind'] == 'folder' ? 'folder' : 'file';
    final name = j['n'];
    if (name is! String) return null;
    Uint8List? b(Object? v) {
      if (v is! String) return null;
      try {
        return base64Decode(v);
      } catch (_) {
        return null;
      }
    }

    final key = b(j['k']);
    if (kind == 'file' && (key == null || key.length != 32)) return null;
    return CloudMeta(
      kind: kind,
      name: name,
      mime: j['m'] is String ? j['m'] as String : '',
      size: j['s'] is num ? (j['s'] as num).toInt() : 0,
      folder: j['f'] is String ? j['f'] as String : '',
      added: j['t'] is num ? (j['t'] as num).toInt() : 0,
      key: key,
      preview: b(j['p']),
      share: j['sh'] is String ? j['sh'] as String : '',
      shareKey: b(j['sk']),
      by: j['by'] is String ? (j['by'] as String).substring(0, (j['by'] as String).length.clamp(0, 40)) : '',
      hidden: j['h'] == 1 || j['h'] == true,
    );
  }

  Future<String> seal(Uint8List filesKey) async => base64Encode(await cloudSeal(filesKey, Uint8List.fromList(utf8.encode(jsonEncode(toJson())))));

  static Future<CloudMeta?> open(Uint8List filesKey, String sealed) async {
    try {
      return fromJson(jsonDecode(utf8.decode(await cloudOpen(filesKey, base64Decode(sealed)))));
    } catch (_) {
      return null;
    }
  }
}

String _b64u(List<int> b) => base64Url.encode(b).replaceAll('=', '');

/// The part of a shared link after "#", and the sealed name card for the page.
Future<({String fragment, String lmeta})> cloudLinkSecrets({
  required Uint8List fileKey,
  required String name,
  required String mime,
  required int size,
  String password = '',
}) async {
  final lmeta = base64Encode(await cloudSeal(fileKey, Uint8List.fromList(utf8.encode(jsonEncode({'n': name, 'm': mime, 's': size})))));
  if (password.isEmpty) return (fragment: 'k=${_b64u(fileKey)}', lmeta: lmeta);
  final salt = randomBytes(16);
  final wrap = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: _pbkdfRounds, bits: 256)
      .deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
  final wrapped = await _seal(await wrap.extractBytes(), fileKey);
  return (fragment: 'p=${_b64u(salt)}.${_b64u(wrapped)}', lmeta: lmeta);
}
