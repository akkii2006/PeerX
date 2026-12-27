/// What a PeerX QR code holds: who to add, and the name they go by.
///   peerx://add?id=<32 hex>&n=<name>
String buildAddLink(String deviceId, String displayName, {List<String> servers = const []}) {
  final name = displayName.trim();
  return Uri(
    scheme: 'peerx',
    host: 'add',
    queryParameters: {
      'id': deviceId,
      if (name.isNotEmpty) 'n': name,
      if (servers.isNotEmpty) 's': servers.take(3).join(','),
    },
  ).toString();
}

class AddTarget {
  final String  deviceId;
  final String? name;
  /// Servers the person says they use, if their code lists any.
  final List<String> servers;
  const AddTarget(this.deviceId, this.name, [this.servers = const []]);
}

final _idPattern = RegExp(r'^[0-9a-f]{32}$');

/// Reads a scanned code. Accepts the full link, or a bare ID. Returns null for
/// anything else, so a random QR code can't add anyone.
AddTarget? parseAddLink(String raw) {
  final text = raw.trim();

  if (_idPattern.hasMatch(text.toLowerCase())) {
    return AddTarget(text.toLowerCase(), null);
  }

  final uri = Uri.tryParse(text);
  if (uri == null || uri.scheme != 'peerx' || uri.host != 'add') return null;

  final id = uri.queryParameters['id']?.toLowerCase();
  if (id == null || !_idPattern.hasMatch(id)) return null;

  var name = uri.queryParameters['n']?.replaceAll(RegExp(r'[\u0000-\u001F]'), '').trim();
  if (name != null && name.isEmpty) name = null;
  if (name != null && name.length > 40) name = name.substring(0, 40);
  final servers = (uri.queryParameters['s'] ?? '')
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.startsWith('wss://') && e.length <= 200)
      .take(3)
      .toList();
  return AddTarget(id, name, servers);
}
