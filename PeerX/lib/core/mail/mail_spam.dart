import 'dart:convert';
import 'dart:math';
import 'package:enough_mail/enough_mail.dart';

/// PeerX Mail's spam filter. It runs on the phone (the server never reads
/// mail): a few clear rules, plus a word list learned from your own "Spam"
/// and "Not spam".
class SpamFilter {
  SpamFilter(this._load, this._save);
  final String Function() _load;
  final Future<void> Function(String) _save;

  static const threshold = 4.0;

  static const _phrases = [
    'verify your account', 'verify your identity', 'you have won', 'you\'ve won', 'lottery', 'act now', 'urgent action required', 'click here to claim',
    'claim your prize', 'wire transfer', '100% free', 'risk-free', 'risk free', 'dear customer', 'dear user', 'password expired', 'account suspended',
    'account has been suspended', 'inheritance', 'crypto giveaway', 'bitcoin giveaway', 'double your', 'limited time offer', 'congratulations you',
    'final notice', 'unclaimed', 'beneficiary', 'western union', 'gift card', 'confirm your password', 'unusual sign-in activity', 'kindly',
  ];
  static const _brands = ['paypal', 'apple', 'google', 'amazon', 'microsoft', 'netflix', 'facebook', 'instagram', 'whatsapp', 'icloud', 'outlook', 'chase', 'hsbc', 'sbi', 'hdfc', 'icici', 'binance', 'coinbase', 'dhl', 'fedex'];
  static const _risky = ['exe', 'scr', 'js', 'vbs', 'bat', 'cmd', 'jar', 'iso', 'img', 'docm', 'xlsm', 'pptm', 'hta', 'msi', 'ps1', 'lnk', 'html', 'htm'];

  Map<String, List<int>> _words = {}; // word -> [spam, ham]
  int _spamN = 0, _hamN = 0;
  bool _loaded = false;

  void _ensure() {
    if (_loaded) return;
    _loaded = true;
    try {
      final j = jsonDecode(_load()) as Map<String, dynamic>;
      _spamN = (j['s'] as num?)?.toInt() ?? 0;
      _hamN = (j['h'] as num?)?.toInt() ?? 0;
      _words = {for (final e in (j['w'] as Map<String, dynamic>? ?? const {}).entries) e.key: [for (final x in e.value as List) (x as num).toInt()]};
    } catch (_) {}
  }

  static Iterable<String> _tokens(String text) => RegExp(r"[a-z0-9$€£₹%']{3,24}").allMatches(text.toLowerCase()).map((m) => m[0]!).toSet();

  /// Learns from a choice you made ("Spam" or "Not spam").
  Future<void> learn(String text, {required bool spam}) async {
    _ensure();
    for (final t in _tokens(text).take(400)) {
      final c = _words.putIfAbsent(t, () => [0, 0]);
      c[spam ? 0 : 1]++;
    }
    if (spam) {
      _spamN++;
    } else {
      _hamN++;
    }
    // Kept small: the words seen most.
    if (_words.length > 6000) {
      final keep = _words.entries.toList()..sort((a, b) => (b.value[0] + b.value[1]).compareTo(a.value[0] + a.value[1]));
      _words = Map.fromEntries(keep.take(4000));
    }
    await _save(jsonEncode({'s': _spamN, 'h': _hamN, 'w': _words}));
  }

  /// 0..1: how much the words look like what you called spam before.
  double? learned(String text) {
    _ensure();
    if (_spamN < 5 || _hamN < 5) return null;
    var logOdds = log(_spamN / _hamN);
    var n = 0;
    for (final t in _tokens(text)) {
      final c = _words[t];
      if (c == null || c[0] + c[1] < 2) continue;
      final ps = (c[0] + 1) / (_spamN + 2), ph = (c[1] + 1) / (_hamN + 2);
      logOdds += log(ps / ph);
      if (++n > 150) break;
    }
    return 1 / (1 + exp(-logOdds));
  }

  static String _domain(String addr) => addr.contains('@') ? addr.substring(addr.lastIndexOf('@') + 1).toLowerCase() : '';
  static String _base(String domain) {
    final p = domain.split('.');
    return p.length >= 2 ? p[p.length - 2] : domain;
  }

  /// A domain made to look like a brand (paypa1, app1e-id, micros0ft).
  static bool lookalike(String domain) {
    final base = _base(domain);
    final plain = base.replaceAll('0', 'o').replaceAll('1', 'l').replaceAll('3', 'e').replaceAll('5', 's').replaceAll('rn', 'm').replaceAll('vv', 'w');
    for (final b in _brands) {
      if (base == b) return false;
      if (plain == b || (base.contains(b) && base != b && (base.contains('-') || RegExp(r'\d').hasMatch(base))) || (plain.contains(b) && plain != base)) return true;
    }
    return false;
  }

  /// Why an email looks like spam (empty: it doesn't), with its score.
  ({double score, List<String> why}) check(MimeMessage mime, {required String fromAddr, required bool unverified, required String text}) {
    var score = 0.0;
    final why = <String>[];
    void add(double s, String reason) {
      score += s;
      why.add(reason);
    }

    if (unverified) add(4, 'The sender failed its authenticity checks');
    final fromDomain = _domain(fromAddr);
    final name = mime.from?.firstOrNull?.personalName ?? '';
    final inName = RegExp(r'[\w.+-]+@([\w-]+\.[\w.-]+)').firstMatch(name);
    if (inName != null && inName[1]!.toLowerCase() != fromDomain) add(3, 'The name shows a different address');
    final replyTo = mime.replyTo?.firstOrNull?.email ?? '';
    if (replyTo.isNotEmpty && _base(_domain(replyTo)) != _base(fromDomain)) add(1.5, 'Replies go to another domain');
    if (fromDomain.isNotEmpty && lookalike(fromDomain)) add(4, 'The address imitates a well-known name');

    final html = mime.decodeTextHtmlPart() ?? '';
    if (html.isNotEmpty) {
      var mismatched = 0, links = 0;
      for (final a in RegExp(r'''<a\s[^>]*href\s*=\s*["']?(https?://[^"'\s>]+)[^>]*>([\s\S]*?)</a>''', caseSensitive: false).allMatches(html)) {
        links++;
        final href = Uri.tryParse(a[1]!)?.host.toLowerCase() ?? '';
        final shown = a[2]!.replaceAll(RegExp(r'<[^>]+>'), '').trim();
        final shownHost = RegExp(r'^(?:https?://)?([a-z0-9-]+(?:\.[a-z0-9-]+)+)', caseSensitive: false).firstMatch(shown)?.group(1)?.toLowerCase();
        if (shownHost != null && href.isNotEmpty && _base(shownHost) != _base(href)) mismatched++;
      }
      if (mismatched > 0) add(3, 'A link goes somewhere other than it says');
      if (links > 15 && text.trim().length < 200) add(1.5, 'Many links and little text');
    }
    try {
      for (final info in mime.findContentInfo()) {
        final f = (info.fileName ?? '').toLowerCase();
        final ext = f.contains('.') ? f.substring(f.lastIndexOf('.') + 1) : '';
        if (_risky.contains(ext)) {
          add(3, 'It has a risky attachment');
          break;
        }
      }
    } catch (_) {}
    final lower = '${mime.decodeSubject() ?? ''}\n$text'.toLowerCase();
    var hits = 0;
    for (final p in _phrases) {
      if (lower.contains(p)) hits++;
    }
    if (hits > 0) add(min(hits * 0.8, 3.0), 'It uses words common in spam');
    final subject = (mime.decodeSubject() ?? '').replaceAll(RegExp(r'[^A-Za-z]'), '');
    if (subject.length > 10 && subject.replaceAll(RegExp(r'[^A-Z]'), '').length / subject.length > 0.7) add(1, 'The subject shouts');
    final p = learned('${mime.decodeSubject() ?? ''} $text');
    if (p != null && p > 0.92) add(3, 'It looks like mail you marked as spam');
    if (p != null && p < 0.08) score -= 2;
    return (score: score, why: why);
  }
}
