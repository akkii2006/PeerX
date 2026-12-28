import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// One authenticator account (RFC 6238 TOTP or RFC 4226 HOTP).
class OtpAccount {
  final String id;
  final String issuer, label;
  final Uint8List secret;
  final String algo; // SHA1 | SHA256 | SHA512
  final int digits, period;
  final bool hotp;
  final int counter;
  final int order;

  const OtpAccount({
    required this.id,
    required this.issuer,
    required this.label,
    required this.secret,
    this.algo = 'SHA1',
    this.digits = 6,
    this.period = 30,
    this.hotp = false,
    this.counter = 0,
    this.order = 0,
  });

  OtpAccount copy({String? issuer, String? label, int? counter, int? order}) => OtpAccount(
        id: id, issuer: issuer ?? this.issuer, label: label ?? this.label, secret: secret, algo: algo,
        digits: digits, period: period, hotp: hotp, counter: counter ?? this.counter, order: order ?? this.order);

  Map<String, dynamic> toJson() => {
        'id': id, 'is': issuer, 'lb': label, 'sec': base32Encode(secret), 'alg': algo,
        'dg': digits, 'pd': period, if (hotp) 'hotp': true, if (hotp) 'ctr': counter, 'ord': order,
      };

  static OtpAccount? fromJson(Map<String, dynamic> j) {
    final sec = base32Decode(j['sec'] as String? ?? '');
    if (sec == null || sec.isEmpty) return null;
    return OtpAccount(
      id: j['id'] as String,
      issuer: j['is'] as String? ?? '',
      label: j['lb'] as String? ?? '',
      secret: sec,
      algo: const {'SHA1', 'SHA256', 'SHA512'}.contains(j['alg']) ? j['alg'] as String : 'SHA1',
      digits: ((j['dg'] as num?)?.toInt() ?? 6).clamp(6, 8),
      period: ((j['pd'] as num?)?.toInt() ?? 30).clamp(10, 300),
      hotp: j['hotp'] == true,
      counter: (j['ctr'] as num?)?.toInt() ?? 0,
      order: (j['ord'] as num?)?.toInt() ?? 0,
    );
  }

  /// The code for a counter (HOTP) or the current time step (TOTP).
  String codeAt(int unixSeconds) => otpCode(secret, hotp ? counter : unixSeconds ~/ period, digits: digits, algo: algo);

  /// Seconds left in the current step (TOTP).
  int secondsLeft(int unixSeconds) => period - unixSeconds % period;

  String get title => issuer.isNotEmpty ? issuer : label;
}

/// RFC 4226: HMAC of the counter, dynamic truncation.
String otpCode(List<int> secret, int counter, {int digits = 6, String algo = 'SHA1'}) {
  final msg = ByteData(8)..setUint32(0, counter >> 32 & 0xffffffff)..setUint32(4, counter & 0xffffffff);
  final h = Hmac(algo == 'SHA512' ? sha512 : (algo == 'SHA256' ? sha256 : sha1), secret).convert(msg.buffer.asUint8List()).bytes;
  final o = h[h.length - 1] & 0xf;
  final bin = ((h[o] & 0x7f) << 24) | (h[o + 1] << 16) | (h[o + 2] << 8) | h[o + 3];
  var mod = 1;
  for (var i = 0; i < digits; i++) {
    mod *= 10;
  }
  return (bin % mod).toString().padLeft(digits, '0');
}

const _b32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

Uint8List? base32Decode(String input) {
  final s = input.toUpperCase().replaceAll(RegExp(r'[\s=-]'), '');
  if (s.isEmpty) return null;
  var buf = 0, bits = 0;
  final out = <int>[];
  for (final ch in s.split('')) {
    final v = _b32.indexOf(ch);
    if (v < 0) return null;
    buf = (buf << 5) | v;
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      out.add((buf >> bits) & 0xff);
    }
    buf &= (1 << bits) - 1;
  }
  return Uint8List.fromList(out);
}

String base32Encode(List<int> data) {
  final sb = StringBuffer();
  var buf = 0, bits = 0;
  for (final b in data) {
    buf = (buf << 8) | b;
    bits += 8;
    while (bits >= 5) {
      bits -= 5;
      sb.write(_b32[(buf >> bits) & 31]);
    }
    buf &= (1 << bits) - 1;
  }
  if (bits > 0) sb.write(_b32[(buf << (5 - bits)) & 31]);
  return sb.toString();
}

/// Reads `otpauth://totp/Issuer:me@x.com?secret=...&issuer=...`. Null if it isn't one.
OtpAccount? parseOtpAuth(String raw, String id) {
  final u = Uri.tryParse(raw.trim());
  if (u == null || u.scheme != 'otpauth' || (u.host != 'totp' && u.host != 'hotp')) return null;
  final q = u.queryParameters;
  final secret = base32Decode(q['secret'] ?? '');
  if (secret == null || secret.isEmpty) return null;
  var path = Uri.decodeComponent(u.path.replaceFirst('/', ''));
  var issuer = q['issuer'] ?? '';
  var label = path;
  final colon = path.indexOf(':');
  if (colon > 0) {
    if (issuer.isEmpty) issuer = path.substring(0, colon).trim();
    label = path.substring(colon + 1).trim();
  }
  final algo = (q['algorithm'] ?? 'SHA1').toUpperCase();
  return OtpAccount(
    id: id,
    issuer: issuer,
    label: label,
    secret: secret,
    algo: const {'SHA1', 'SHA256', 'SHA512'}.contains(algo) ? algo : 'SHA1',
    digits: int.tryParse(q['digits'] ?? '')?.clamp(6, 8) ?? 6,
    period: int.tryParse(q['period'] ?? '')?.clamp(10, 300) ?? 30,
    hotp: u.host == 'hotp',
    counter: int.tryParse(q['counter'] ?? '') ?? 0,
  );
}

/// Reads Google Authenticator's "Transfer accounts" code
/// (`otpauth-migration://offline?data=...`, a small protobuf).
List<OtpAccount>? parseGoogleMigration(String raw, String Function() newId) {
  final u = Uri.tryParse(raw.trim());
  if (u == null || u.scheme != 'otpauth-migration') return null;
  final data = u.queryParameters['data'];
  if (data == null) return null;
  Uint8List bytes;
  try {
    bytes = base64Decode(base64.normalize(data.replaceAll(' ', '+')));
  } catch (_) {
    return null;
  }
  final out = <OtpAccount>[];
  try {
    for (final f in _proto(bytes)) {
      if (f.$1 != 1 || f.$2 is! Uint8List) continue; // otp_parameters
      Uint8List? secret;
      var name = '', issuer = '', algo = 1, digits = 1, type = 2, counter = 0;
      for (final g in _proto(f.$2 as Uint8List)) {
        switch (g.$1) {
          case 1:
            secret = g.$2 as Uint8List;
          case 2:
            name = utf8.decode(g.$2 as Uint8List, allowMalformed: true);
          case 3:
            issuer = utf8.decode(g.$2 as Uint8List, allowMalformed: true);
          case 4:
            algo = g.$2 as int;
          case 5:
            digits = g.$2 as int;
          case 6:
            type = g.$2 as int;
          case 7:
            counter = g.$2 as int;
        }
      }
      if (secret == null || secret.isEmpty) continue;
      var label = name;
      final colon = name.indexOf(':');
      if (colon > 0) {
        if (issuer.isEmpty) issuer = name.substring(0, colon);
        label = name.substring(colon + 1).trim();
      }
      out.add(OtpAccount(
        id: newId(),
        issuer: issuer,
        label: label,
        secret: secret,
        algo: algo == 2 ? 'SHA256' : (algo == 3 ? 'SHA512' : 'SHA1'),
        digits: digits == 2 ? 8 : 6,
        hotp: type == 1,
        counter: counter,
      ));
    }
  } catch (_) {
    return null;
  }
  return out;
}

/// The fields of a protobuf message: (field number, int or bytes).
List<(int, Object)> _proto(Uint8List b) {
  final out = <(int, Object)>[];
  var i = 0;
  int varint() {
    var shift = 0, v = 0;
    while (true) {
      final x = b[i++];
      v |= (x & 0x7f) << shift;
      if (x & 0x80 == 0) return v;
      shift += 7;
      if (shift > 63) throw const FormatException('varint');
    }
  }

  while (i < b.length) {
    final tag = varint();
    final field = tag >> 3, wire = tag & 7;
    if (wire == 0) {
      out.add((field, varint()));
    } else if (wire == 2) {
      final len = varint();
      if (i + len > b.length) throw const FormatException('len');
      out.add((field, Uint8List.sublistView(b, i, i + len)));
      i += len;
    } else if (wire == 5) {
      i += 4;
    } else if (wire == 1) {
      i += 8;
    } else {
      throw const FormatException('wire');
    }
  }
  return out;
}
