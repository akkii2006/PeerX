import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// Checks that a Bitcoin payment is really inside a mined block, without
/// trusting the server that said so: the payment's path up to the block's
/// merkle root is recomputed here, and the block header is checked for work.
class BtcProof {
  static Uint8List _sha256d(List<int> b) => Uint8List.fromList(sha256.convert(sha256.convert(b).bytes).bytes);

  static Uint8List _hex(String s) {
    final out = Uint8List(s.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(s.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static String _toHex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List _rev(List<int> b) => Uint8List.fromList(b.reversed.toList());

  /// The merkle root (as shown by explorers) for [txid] with its [siblings]
  /// (explorer order) at position [pos] in the block.
  static String merkleRoot(String txid, List<String> siblings, int pos) {
    var cur = _rev(_hex(txid));
    var p = pos;
    for (final s in siblings) {
      final sib = _rev(_hex(s));
      cur = (p & 1) == 0 ? _sha256d([...cur, ...sib]) : _sha256d([...sib, ...cur]);
      p >>= 1;
    }
    return _toHex(_rev(cur));
  }

  /// What an 80-byte block header says.
  static ({String hash, String merkleRoot, int bits, int time})? parseHeader(String headerHex) {
    if (headerHex.length != 160 || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(headerHex)) return null;
    final h = _hex(headerHex);
    final hash = _toHex(_rev(_sha256d(h)));
    final root = _toHex(_rev(h.sublist(36, 68)));
    final time = ByteData.sublistView(h, 68, 72).getUint32(0, Endian.little);
    final bits = ByteData.sublistView(h, 72, 76).getUint32(0, Endian.little);
    return (hash: hash, merkleRoot: root, bits: bits, time: time);
  }

  static BigInt target(int bits) {
    final exp = bits >> 24;
    final mant = BigInt.from(bits & 0x7fffff);
    return exp <= 3 ? mant >> (8 * (3 - exp)) : mant << (8 * (exp - 3));
  }

  /// Is the header's hash below its own difficulty target (real work was done)?
  static bool hasWork(String hash, int bits) {
    final t = target(bits);
    return t > BigInt.zero && BigInt.parse(hash, radix: 16) <= t;
  }

  /// Are two difficulty targets close enough to belong to the same chain?
  /// Difficulty moves at most 4x per two weeks, so recent blocks stay close.
  static bool similarDifficulty(int a, int b, {int factor = 16}) {
    final ta = target(a), tb = target(b);
    if (ta == BigInt.zero || tb == BigInt.zero) return false;
    final hi = ta > tb ? ta : tb, lo = ta > tb ? tb : ta;
    return hi <= lo * BigInt.from(factor);
  }
}
