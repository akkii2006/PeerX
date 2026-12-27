import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// One contact travelling to a new phone.
class MovedContact {
  final String deviceId;
  final String publicKey;
  final String name;
  const MovedContact(this.deviceId, this.publicKey, this.name);
}

const contactsPrefix = 'peerx-contacts:1:';
const _chunk = 520; // characters per QR frame, small enough to scan quickly

/// The contact list as a few QR frames shown one after another. Each frame
/// says which one it is, so the other phone can collect them in any order.
List<String> buildContactFrames(List<MovedContact> list) {
  final json = jsonEncode([for (final c in list) {'d': c.deviceId, 'k': c.publicKey, 'n': c.name}]);
  final packed = base64Url.encode(gzip.encode(utf8.encode(json)));
  final session = Random.secure().nextInt(1 << 30).toRadixString(36);
  final parts = <String>[];
  for (var i = 0; i < packed.length; i += _chunk) {
    parts.add(packed.substring(i, min(i + _chunk, packed.length)));
  }
  if (parts.isEmpty) parts.add('');
  return [for (var i = 0; i < parts.length; i++) '$contactsPrefix$session:${i + 1}/${parts.length}:${parts[i]}'];
}

class ContactFrame {
  final String session;
  final int index; // 1-based
  final int total;
  final String data;
  const ContactFrame(this.session, this.index, this.total, this.data);
}

ContactFrame? parseContactFrame(String raw) {
  final t = raw.trim();
  if (!t.startsWith(contactsPrefix)) return null;
  final rest = t.substring(contactsPrefix.length);
  final a = rest.indexOf(':');
  if (a < 1) return null;
  final b = rest.indexOf(':', a + 1);
  if (b < 0) return null;
  final of = rest.substring(a + 1, b).split('/');
  if (of.length != 2) return null;
  final i = int.tryParse(of[0]), n = int.tryParse(of[1]);
  if (i == null || n == null || i < 1 || n < 1 || i > n || n > 400) return null;
  return ContactFrame(rest.substring(0, a), i, n, rest.substring(b + 1));
}

/// Puts the frames back together. Null if any are missing or damaged.
List<MovedContact>? assembleContacts(Map<int, String> parts, int total) {
  if (parts.length != total) return null;
  try {
    final packed = [for (var i = 1; i <= total; i++) parts[i]!].join();
    final json = jsonDecode(utf8.decode(gzip.decode(base64Url.decode(packed)))) as List;
    final out = <MovedContact>[];
    for (final e in json) {
      final m = e as Map;
      final id = m['d'] as String, key = m['k'] as String;
      if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id) || key.isEmpty || key.length > 100) continue;
      final name = ((m['n'] as String?) ?? '').replaceAll(RegExp(r'[\u0000-\u001F]'), '');
      out.add(MovedContact(id, key, name.length > 40 ? name.substring(0, 40) : name));
    }
    return out;
  } catch (_) {
    return null;
  }
}
