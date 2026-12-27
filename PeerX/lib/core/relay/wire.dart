import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:peerx/core/worker/bg.dart';

/// The encrypted wire (v2): an extra layer between this phone and a PeerX
/// server, inside TLS, so a network edge that unlocks TLS (Cloudflare) sees
/// only scrambled frames. Must match PeerX-relay/src/wire.ts.
///
/// The phone opens the WebSocket with ?pxw=2&e=<one-time X25519 key>. The
/// server's first message is {type: wire, e, sig, serverId}: its one-time key
/// signed by its long-term identity. If that identity is the one this phone
/// remembers and the signature checks out, both sides derive
///   k = HKDF-SHA256(X25519(eC, eS), salt = eC | eS, info "peerx-wire-v2", 64)
/// and every later frame is binary: AES-256-GCM ciphertext | tag, the nonce
/// being the direction ("C2S\0"/"S2C\0") and a counter that goes up by one.
class WireStart {
  WireStart._(this._pair, this.publicKey);
  final SimpleKeyPair _pair;
  final Uint8List publicKey;

  static Future<WireStart> create() async {
    final pair = await X25519().newKeyPair();
    final pub = Uint8List.fromList((await pair.extractPublicKey()).bytes);
    return WireStart._(pair, pub);
  }

  /// [uri] with the request for the encrypted wire added.
  Uri ask(Uri uri) => uri.replace(queryParameters: {
        ...uri.queryParameters,
        'pxw': '2',
        'e': base64Url.encode(publicKey).replaceAll('=', ''),
      });

  /// Checks the server's hello and makes the session, or null if it isn't
  /// genuine (wrong server, bad signature). [pinned] is the server identity
  /// this phone remembers, if any.
  Future<WireSession?> finish(Map hello, {String? pinned}) async {
    try {
      final eS64 = hello['e'], sig64 = hello['sig'], id64 = hello['serverId'];
      if (eS64 is! String || sig64 is! String || id64 is! String) return null;
      if (pinned != null && pinned != id64) return null;
      final eS = base64Decode(eS64), sig = base64Decode(sig64), id = base64Decode(id64);
      if (eS.length != 32 || sig.length != 64 || id.length != 32) return null;
      final text = 'peerx-wire-v2|${base64Encode(publicKey)}|$eS64';
      final ok = await Ed25519().verify(utf8.encode(text), signature: Signature(sig, publicKey: SimplePublicKey(id, type: KeyPairType.ed25519)));
      if (!ok) return null;
      final shared = await X25519().sharedSecretKey(keyPair: _pair, remotePublicKey: SimplePublicKey(eS, type: KeyPairType.x25519));
      final k = await Hkdf(hmac: Hmac.sha256(), outputLength: 64)
          .deriveKey(secretKey: shared, nonce: [...publicKey, ...eS], info: utf8.encode('peerx-wire-v2'));
      final bytes = await k.extractBytes();
      return WireSession(Uint8List.fromList(bytes.sublist(0, 32)), Uint8List.fromList(bytes.sublist(32, 64)), serverId: id64);
    } catch (_) {
      return null;
    }
  }
}

const _c2s = [0x43, 0x32, 0x53, 0x00];
const _s2c = [0x53, 0x32, 0x43, 0x00];

List<int> _nonce(List<int> dir, int n) {
  final b = ByteData(12);
  for (var i = 0; i < 4; i++) {
    b.setUint8(i, dir[i]);
  }
  b.setUint64(4, n);
  return b.buffer.asUint8List();
}

// Top-level, plain bytes in and out: safe to run in Isolate.run.
Future<Uint8List> _seal(List<int> key, List<int> dir, int n, List<int> plain) async {
  final box = await AesGcm.with256bits().encrypt(plain, secretKey: SecretKey(key), nonce: _nonce(dir, n));
  return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
}

Future<Uint8List?> _open(List<int> key, List<int> dir, int n, Uint8List frame) async {
  if (frame.length < 16) return null;
  try {
    final box = SecretBox(frame.sublist(0, frame.length - 16), nonce: _nonce(dir, n), mac: Mac(frame.sublist(frame.length - 16)));
    return Uint8List.fromList(await AesGcm.with256bits().decrypt(box, secretKey: SecretKey(key)));
  } catch (_) {
    return null;
  }
}

Future<Uint8List> wireSeal(Uint8List key, bool fromPhone, int n, Uint8List plain) {
  final dir = fromPhone ? _c2s : _s2c;
  if (plain.length < 64 * 1024) return _seal(key, dir, n, plain);
  final k = Uint8List.fromList(key);
  return bg(() => _seal(k, dir, n, plain));
}

Future<Uint8List?> wireOpen(Uint8List key, bool fromPhone, int n, Uint8List frame) {
  final dir = fromPhone ? _c2s : _s2c;
  if (frame.length < 64 * 1024) return _open(key, dir, n, frame);
  final k = Uint8List.fromList(key);
  return bg(() => _open(k, dir, n, frame));
}

/// One encrypted connection. Frames are sealed and opened in parallel but
/// always handed on in order, so counters never get out of step.
class WireSession {
  WireSession(this._toServer, this._toPhone, {required this.serverId});
  final Uint8List _toServer, _toPhone;
  final String serverId;
  int _out = 0, _in = 0;
  Future<void> _tx = Future.value();
  Future<void> _rx = Future.value();
  bool _broken = false;

  bool get broken => _broken;

  /// Encrypts [text] and hands it to [emit] in order. [fail] if that breaks.
  void send(String text, void Function(Uint8List frame) emit, void Function() fail) {
    if (_broken) return;
    final n = _out++;
    final sealed = wireSeal(_toServer, true, n, Uint8List.fromList(utf8.encode(text)));
    _tx = _tx.then((_) async {
      if (_broken) return;
      try {
        emit(await sealed);
      } catch (_) {
        _broken = true;
        fail();
      }
    });
  }

  /// Opens a frame from the server and hands the text to [deliver] in order.
  /// A frame that doesn't open (tampered, repeated, out of order) calls [fail].
  void receive(Object data, void Function(String text) deliver, void Function() fail) {
    if (_broken) return;
    if (data is! List<int>) {
      _broken = true;
      fail();
      return;
    }
    final n = _in++;
    final opened = wireOpen(_toPhone, false, n, Uint8List.fromList(data));
    _rx = _rx.then((_) async {
      if (_broken) return;
      final plain = await opened;
      if (plain == null) {
        _broken = true;
        fail();
        return;
      }
      String text;
      try {
        text = utf8.decode(plain);
      } catch (_) {
        _broken = true;
        fail();
        return;
      }
      deliver(text);
    });
  }

  /// For tests: a session from fixed keys.
  static WireSession forKeys(Uint8List toServer, Uint8List toPhone) => WireSession(toServer, toPhone, serverId: '');
}
