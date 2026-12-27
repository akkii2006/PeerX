import 'dart:convert';
import 'package:crypto/crypto.dart';

/// A number two people can compare (read out, or side by side) to be sure
/// nobody swapped keys between them. It is built from both public keys, in a
/// fixed order, so both phones show the same digits. If either key were
/// replaced on the way, the numbers would not match.
///
/// 12 groups of 5 digits.
String safetyNumber(String myPublicKeyB64, String theirPublicKeyB64) {
  final a = base64Decode(myPublicKeyB64);
  final b = base64Decode(theirPublicKeyB64);
  final firstIsA = _compare(a, b) <= 0;

  final digest = sha512.convert([
    ...utf8.encode('peerx-safety-v1'),
    ...(firstIsA ? a : b),
    ...(firstIsA ? b : a),
  ]).bytes;

  final groups = <String>[];
  for (var i = 0; i < 12; i++) {
    // 3 bytes (24 bits) per group keeps the digits close to evenly spread.
    final v = (digest[i * 3] << 16) | (digest[i * 3 + 1] << 8) | digest[i * 3 + 2];
    groups.add((v % 100000).toString().padLeft(5, '0'));
  }
  return groups.join(' ');
}

int _compare(List<int> a, List<int> b) {
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    if (a[i] != b[i]) return a[i] - b[i];
  }
  return a.length - b.length;
}
