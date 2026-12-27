import 'dart:convert';
import '../identity/identity_vault.dart';

/// What moving to a new phone carries: the recovery phrase (so the wallet
/// comes along) and the PeerX ID with its keys (so the new phone is the same
/// person to everyone).
const transferPrefix = 'peerx-move:1:';

class Transfer {
  final String? phrase;
  final StoredIdentity identity;
  final List<String> servers; // the servers the old phone uses, so the new one finds the same ones
  final Map<String, String>? peerz; // the PeerZ account, so it moves too
  const Transfer(this.phrase, this.identity, [this.servers = const [], this.peerz]);
}

String buildTransfer({String? phrase, required StoredIdentity identity, List<String> servers = const [], Map<String, String>? peerz}) {
  final j = {
    if (phrase != null) 'p': phrase,
    if (servers.isNotEmpty) 'sv': servers.take(4).toList(),
    'i': {'d': identity.deviceId, 'k': identity.publicKey, 's': identity.privateKey},
    if (peerz != null) 'z': peerz,
  };
  return transferPrefix + base64Url.encode(utf8.encode(jsonEncode(j)));
}

Transfer? parseTransfer(String raw) {
  final t = raw.trim();
  if (!t.startsWith(transferPrefix)) return null;
  try {
    final j = jsonDecode(utf8.decode(base64Url.decode(t.substring(transferPrefix.length)))) as Map<String, dynamic>;
    final i = j['i'] as Map<String, dynamic>;
    final id = StoredIdentity(deviceId: i['d'] as String, publicKey: i['k'] as String, privateKey: i['s'] as String);
    if (id.deviceId.length != 32) return null;
    final sv = [for (final u in (j['sv'] as List? ?? const [])) if (u is String && u.startsWith('wss://') && u.length <= 200) u];
    final z = j['z'];
    final peerz = z is Map && z['k'] is String ? {'k': z['k'] as String, 'u': '${z['u'] ?? ''}'} : null;
    return Transfer(j['p'] as String?, id, sv, peerz);
  } catch (_) {
    return null;
  }
}
