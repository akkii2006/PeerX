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

  static const _maxBytes = 256 * 1024;
  final _cache = <String, Future<LinkPreview?>>{};

  Future<LinkPreview?> preview(String url) =>
      _cache.putIfAbsent(url, () => _fetch(url));

  Future<LinkPreview?> _fetch(String url) async {
    try {
      var uri = Uri.parse(url);
      if (uri.scheme != 'http' && uri.scheme != 'https') return null;

      final client = http.Client();
      try {
        // Follow a few redirects by hand so each hop can be checked.
        for (var hop = 0; hop < 4; hop++) {
          if (isPrivateHost(uri.host)) return null;
          // A name that resolves to a private address is refused too.
          final addrs = await InternetAddress.lookup(uri.host).timeout(const Duration(seconds: 4));
          if (addrs.isEmpty || addrs.any((a) => isPrivateHost(a.address))) return null;

          final req = http.Request('GET', uri)
            ..followRedirects = false
            ..headers['User-Agent'] = 'Mozilla/5.0 (compatible; PeerX link preview)'
            ..headers['Accept'] = 'text/html';
          final res = await client.send(req).timeout(const Duration(seconds: 6));

          if (res.isRedirect) {
            final loc = res.headers['location'];
            if (loc == null) return null;
            uri = uri.resolve(loc);
            if (uri.scheme != 'http' && uri.scheme != 'https') return null;
            continue;
          }
          if (res.statusCode != 200) return null;
          final type = res.headers['content-type'] ?? '';
          if (!type.contains('text/html')) return null;

          final bytes = <int>[];
          await for (final chunk in res.stream.timeout(const Duration(seconds: 6))) {
            bytes.addAll(chunk);
            if (bytes.length >= _maxBytes) break;
          }
          return _parse(uri, utf8.decode(bytes, allowMalformed: true));
        }
      } finally {
        client.close();
      }
    } catch (_) {}
    return null;
  }

  LinkPreview? _parse(Uri uri, String html) {
    final head = html.length > 120000 ? html.substring(0, 120000) : html;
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
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'\s+'), ' ');
}
