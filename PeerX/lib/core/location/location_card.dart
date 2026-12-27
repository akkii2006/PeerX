import 'dart:convert';

/// A location in a chat: a spot or a place someone picked, or a live
/// location that moves until it ends.
const locationPrefix = '\u0015loc:';

class LocationCard {
  final bool live;
  final double lat;
  final double lon;
  final String name; // a place's name, e.g. a restaurant
  final String address;
  final int until; // live: when it ends, ms since epoch; 0 means until stopped
  final bool stopped; // live: the sender stopped it (or it ran out)
  final int at; // when this position was taken

  const LocationCard({
    required this.live,
    required this.lat,
    required this.lon,
    this.name = '',
    this.address = '',
    this.until = 0,
    this.stopped = false,
    this.at = 0,
  });

  /// Still moving: live, not stopped and not past its end.
  bool activeAt(int now) => live && !stopped && (until == 0 || now < until);

  LocationCard copy({double? lat, double? lon, bool? stopped, int? at}) => LocationCard(
        live: live,
        lat: lat ?? this.lat,
        lon: lon ?? this.lon,
        name: name,
        address: address,
        until: until,
        stopped: stopped ?? this.stopped,
        at: at ?? this.at,
      );

  static double _round(double v) => (v * 1e6).roundToDouble() / 1e6;

  String encode() => locationPrefix +
      jsonEncode({
        if (live) 'l': 1,
        'a': _round(lat),
        'o': _round(lon),
        if (name.isNotEmpty) 'n': name,
        if (address.isNotEmpty) 'd': address,
        if (until > 0) 'u': until,
        if (stopped) 's': 1,
        if (at > 0) 't': at,
      });

  static LocationCard? parse(String? plaintext) {
    if (plaintext == null || !plaintext.startsWith(locationPrefix)) return null;
    try {
      final j = jsonDecode(plaintext.substring(locationPrefix.length)) as Map<String, dynamic>;
      final lat = (j['a'] as num).toDouble(), lon = (j['o'] as num).toDouble();
      if (lat.abs() > 90 || lon.abs() > 180) return null;
      return LocationCard(
        live: j['l'] == 1,
        lat: lat,
        lon: lon,
        name: (j['n'] as String?) ?? '',
        address: (j['d'] as String?) ?? '',
        until: (j['u'] as num?)?.toInt() ?? 0,
        stopped: j['s'] == 1,
        at: (j['t'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  String get preview => live ? 'Sharing live location' : (name.isNotEmpty ? '📍 $name' : '📍 Location');
}
