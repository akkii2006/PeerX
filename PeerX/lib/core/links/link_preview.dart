import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

/// A small card for a link: what the page calls itself.
class LinkPreview {
  final String url;
  final String host;
  final String? title;
  final String? description;
  final String? imageUrl;
  const LinkPreview({
    required this.url,
    required this.host,
    this.title,
    this.description,
    this.imageUrl,
  });
}

/// True for addresses a stranger's link must never make this phone call:
/// the phone itself, the home network, and other private ranges.
bool isPrivateHost(String host) {
  final h = host.toLowerCase();
  if (h == 'localhost' || h.endsWith('.local') || h.endsWith('.internal') || !h.contains('.') && !h.contains(':')) {
    return true;
  }
  final ip = InternetAddress.tryParse(h);
  if (ip == null) return false;
  if (ip.isLoopback || ip.isLinkLocal || ip.isMulticast) return true;
  if (ip.type == InternetAddressType.IPv4) {
    final b = ip.rawAddress;
    if (b[0] == 10 || b[0] == 0) return true;
    if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true;
    if (b[0] == 192 && b[1] == 168) return true;
    if (b[0] == 100 && b[1] >= 64 && b[1] <= 127) return true;
  } else {
    final b = ip.rawAddress;
    if ((b[0] & 0xFE) == 0xFC) return true; // unique local
  }
  return false;
}

/// Fetches previews from this phone only. No server of ours is involved; the
/// site itself sees the request, like opening the link would.
class LinkPreviewService {
  LinkPreviewService._();
  static final LinkPreviewService _instance = LinkPreviewService._();
  factory LinkPreviewService() => _instance;

  static const _maxBytes = 1024 * 1024;
  // Sites give link cards to apps that ask the way a messenger does. Plain
  // visitors often get an empty page (X, Amazon) or the card only far down
  // (YouTube, past 800 KB). A second name is tried if the first is refused.
  static const _agents = ['WhatsApp/2.23.20.0', 'facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)'];
  final _cache = <String, Future<LinkPreview?>>{};

  Future<LinkPreview?> preview(String url) => _cache.putIfAbsent(url, () async {
        final p = await _fetch(url);
        // No card (offline, say): ask again next time, not never.
        if (p == null) Timer(const Duration(minutes: 1), () => _cache.remove(url));
        return p;
      });

  Future<LinkPreview?> _fetch(String url) async {
    Uri uri;
    try {
      uri = Uri.parse(url);
    } catch (_) {
      return null;
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    LinkPreview? best;
    for (final agent in _agents) {
      final p = await _fetchAs(uri, agent);
      if (p != null && p.imageUrl != null) return p;
      best ??= p;
    }
    // YouTube answers with its title and picture directly.
    if (best?.imageUrl == null && _isYouTube(uri)) {
      final y = await _youTube(uri);
      if (y != null) return y;
    }
    return best;
  }

  static bool _isYouTube(Uri u) {
    final h = u.host.toLowerCase();
    return h == 'youtu.be' || h == 'youtube.com' || h.endsWith('.youtube.com');
  }

  Future<LinkPreview?> _youTube(Uri page) async {
    try {
      final api = Uri.https('www.youtube.com', '/oembed', {'url': page.toString(), 'format': 'json'});
      final res = await http.get(api).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final title = j['title'] as String?;
      final thumb = j['thumbnail_url'] as String?;
      if (title == null || title.isEmpty) return null;
      final img = thumb == null ? null : Uri.tryParse(thumb);
      return LinkPreview(
        url: page.toString(),
        host: 'youtube.com',
        title: title,
        description: j['author_name'] as String?,
        imageUrl: img != null && img.scheme == 'https' && !isPrivateHost(img.host) ? img.toString() : null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<LinkPreview?> _fetchAs(Uri start, String agent) async {
    var uri = start;
    try {
      final client = http.Client();
      try {
        // Follow a few redirects by hand so each hop can be checked.
        for (var hop = 0; hop < 5; hop++) {
          if (isPrivateHost(uri.host)) return null;
          // A name that resolves to a private address is refused too.
          final addrs = await InternetAddress.lookup(uri.host).timeout(const Duration(seconds: 4));
          if (addrs.isEmpty || addrs.any((a) => isPrivateHost(a.address))) return null;

          final req = http.Request('GET', uri)
            ..followRedirects = false
            ..headers['User-Agent'] = agent
            ..headers['Accept'] = 'text/html,application/xhtml+xml'
            ..headers['Accept-Language'] = 'en';
          final res = await client.send(req).timeout(const Duration(seconds: 6));

          if (res.isRedirect || (res.statusCode >= 300 && res.statusCode < 400)) {
            final loc = res.headers['location'];
            if (loc == null) return null;
            uri = uri.resolve(loc);
            if (uri.scheme != 'http' && uri.scheme != 'https') return null;
            continue;
          }
          if (res.statusCode != 200) return null;
          final type = res.headers['content-type'] ?? '';
          if (!type.contains('text/html') && !type.contains('xhtml')) return null;

          // Read until the page's head is over (the card lives there).
          final bytes = <int>[];
          var scanned = 0;
          await for (final chunk in res.stream.timeout(const Duration(seconds: 8))) {
            bytes.addAll(chunk);
            if (bytes.length >= _maxBytes) break;
            final from = scanned > 8 ? scanned - 8 : 0;
            if (_endsHead(bytes, from)) break;
            scanned = bytes.length;
          }
          return _parse(uri, utf8.decode(bytes, allowMalformed: true));
        }
      } finally {
        client.close();
      }
    } catch (_) {}
    return null;
  }

  /// True once `</head>` has arrived (looked for from [from] on).
  static bool _endsHead(List<int> b, int from) {
    const tag = [60, 47, 104, 101, 97, 100, 62]; // </head>
    for (var i = from; i + tag.length <= b.length; i++) {
      var ok = true;
      for (var k = 0; k < tag.length; k++) {
        final c = b[i + k];
        final t = tag[k];
        if (c != t && !(t >= 97 && c == t - 32)) {
          ok = false;
          break;
        }
      }
      if (ok) return true;
    }
    return false;
  }

  LinkPreview? _parse(Uri uri, String html) {
    final cut = html.toLowerCase().indexOf('</head>');
    final head = cut > 0 ? html.substring(0, cut) : html;
    String? meta(String key) {
      for (final m in RegExp(r'<meta\s+[^>]*>', caseSensitive: false).allMatches(head)) {
        final tag = m.group(0)!;
        final name = RegExp(r'''(?:property|name)\s*=\s*["']([^"']+)["']''', caseSensitive: false)
            .firstMatch(tag)
            ?.group(1)
            ?.toLowerCase();
        if (name != key) continue;
        final c = RegExp(r'''content\s*=\s*(?:"([^"]*)"|'([^']*)')''', caseSensitive: false)
            .firstMatch(tag);
        final v = c?.group(1) ?? c?.group(2);
        if (v != null && v.trim().isNotEmpty) return _decode(v.trim());
      }
      return null;
    }

    final title = meta('og:title') ??
        meta('twitter:title') ??
        RegExp(r'<title[^>]*>([^<]*)</title>', caseSensitive: false)
            .firstMatch(head)
            ?.group(1)
            ?.trim();
    final desc  = meta('og:description') ?? meta('description') ?? meta('twitter:description');
    var image   = meta('og:image') ?? meta('twitter:image');
    if (image != null) {
      final resolved = uri.resolve(image);
      image = (resolved.scheme == 'https' && !isPrivateHost(resolved.host)) ? resolved.toString() : null;
    }
    if ((title == null || title.isEmpty) && desc == null) return null;
    return LinkPreview(
      url:         uri.toString(),
      host:        uri.host.replaceFirst(RegExp(r'^www\.'), ''),
      title:       title == null ? null : _decode(title),
      description: desc,
      imageUrl:    image,
    );
  }

  String _decode(String s) => s
      .replaceAllMapped(RegExp(r'&#[xX]([0-9a-fA-F]{1,6});'), (m) => _char(int.tryParse(m[1]!, radix: 16)))
      .replaceAllMapped(RegExp(r'&#([0-9]{1,7});'), (m) => _char(int.tryParse(m[1]!)))
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\s+'), ' ');

  static String _char(int? c) => c == null || c <= 0 || c > 0x10FFFF || (c >= 0xD800 && c <= 0xDFFF) ? '' : String.fromCharCode(c);
}
