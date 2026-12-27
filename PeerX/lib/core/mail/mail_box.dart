import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as hash;
import 'package:enough_mail/enough_mail.dart';
import '../cloud/cloud_crypto.dart' show cloudSeal, cloudOpen;

/// One email on this phone.
class MailMsg {
  MailMsg({
    required this.id,
    required this.folder,
    required this.kind,
    required this.date,
    this.read = false,
    this.fromName = '',
    this.fromAddr = '',
    this.to = const [],
    this.cc = const [],
    this.subject = '',
    this.snippet = '',
    this.text = '',
    this.rcpt = '',
    this.messageId = '',
    this.inReplyTo = '',
    this.references = const [],
    this.thread = '',
    this.e2e = false,
    this.unverified = false,
    this.attachments = 0,
    this.hash = '',
    this.size = 0,
    this.trashedAt = 0,
    this.listId = '',
  });

  final String id;
  String folder; // inbox | sent | drafts | archive | spam | trash
  final String kind; // in | sent | bounce | draft
  final int date;
  bool read;
  final String fromName, fromAddr;
  final List<String> to, cc; // "Name <addr>" or "addr"
  final String subject, snippet;
  final String text; // plain text, for search (first few thousand characters)
  final String rcpt; // which of my addresses it came to (or was sent from)
  final String messageId, inReplyTo;
  final List<String> references;
  String thread;
  final bool e2e, unverified;
  final int attachments;
  final String hash; // of the email itself: the same email is never kept twice
  final int size;
  int trashedAt;
  final String listId; // newsletters and lists: never an away reply

  String get who => fromName.isNotEmpty ? fromName : fromAddr;

  Map<String, dynamic> toJson() => {
        'i': id, 'f': folder, 'k': kind, 'd': date, 'r': read, 'fn': fromName, 'fa': fromAddr, 'to': to, 'cc': cc, 's': subject, 'sn': snippet,
        'tx': text, 'rc': rcpt, 'mid': messageId, 'irt': inReplyTo, 'ref': references, 'th': thread, 'e2e': e2e, 'uv': unverified, 'at': attachments,
        'h': hash, 'sz': size, 'ta': trashedAt, 'li': listId,
      };

  static MailMsg fromJson(Map<String, dynamic> j) => MailMsg(
        id: j['i'] as String,
        folder: j['f'] as String? ?? 'inbox',
        kind: j['k'] as String? ?? 'in',
        date: (j['d'] as num?)?.toInt() ?? 0,
        read: j['r'] == true,
        fromName: j['fn'] as String? ?? '',
        fromAddr: j['fa'] as String? ?? '',
        to: [for (final x in j['to'] as List? ?? const []) '$x'],
        cc: [for (final x in j['cc'] as List? ?? const []) '$x'],
        subject: j['s'] as String? ?? '',
        snippet: j['sn'] as String? ?? '',
        text: j['tx'] as String? ?? '',
        rcpt: j['rc'] as String? ?? '',
        messageId: j['mid'] as String? ?? '',
        inReplyTo: j['irt'] as String? ?? '',
        references: [for (final x in j['ref'] as List? ?? const []) '$x'],
        thread: j['th'] as String? ?? '',
        e2e: j['e2e'] == true,
        unverified: j['uv'] == true,
        attachments: (j['at'] as num?)?.toInt() ?? 0,
        hash: j['h'] as String? ?? '',
        size: (j['sz'] as num?)?.toInt() ?? 0,
        trashedAt: (j['ta'] as num?)?.toInt() ?? 0,
        listId: j['li'] as String? ?? '',
      );
}

String rawHash(List<int> raw) => hash.sha256.convert(raw).toString().substring(0, 32);

/// "Re: Fwd: Hello" -> "hello", for threading by subject when headers don't say.
String subjectKey(String s) => s.replaceAll(RegExp(r'^\s*((\[\d+\]\s*)?(re|fwd?|aw|sv|wg)\s*(\[\d+\])?\s*:\s*)+', caseSensitive: false), '').trim().toLowerCase();

/// Reads an email into what the lists and threads show.
MailMsg parseMail(Uint8List raw, {required String id, required String folder, required String kind, String rcpt = '', bool e2e = false, int? fallbackDate}) {
  final m = MimeMessage.parseFromData(raw);
  final from = m.from?.firstOrNull;
  String fmt(MailAddress a) => (a.personalName ?? '').trim().isEmpty ? a.email.toLowerCase() : '${a.personalName!.trim()} <${a.email.toLowerCase()}>';
  String plain = '';
  try {
    plain = m.decodeTextPlainPart() ?? '';
    if (plain.trim().isEmpty) plain = htmlToText(m.decodeTextHtmlPart() ?? '');
  } catch (_) {}
  final snippet = plain.replaceAll(RegExp(r'\s+'), ' ').trim();
  final refs = (m.getHeaderValue('references') ?? '').split(RegExp(r'\s+')).where((x) => x.contains('@')).map(_bareId).toList();
  var atts = 0;
  try {
    atts = m.findContentInfo().length;
  } catch (_) {}
  final auth = [...?m.headers?.where((h) => h.lowerCaseName == 'arc-authentication-results' || h.lowerCaseName == 'authentication-results').map((h) => (h.value ?? '').toLowerCase())];
  final failed = auth.isNotEmpty && auth.any((v) => RegExp(r'\bdmarc=fail\b').hasMatch(v) || (RegExp(r'\bspf=fail\b').hasMatch(v) && !RegExp(r'\bdkim=pass\b').hasMatch(v)));
  final date = m.decodeDate()?.millisecondsSinceEpoch ?? fallbackDate ?? DateTime.now().millisecondsSinceEpoch;
  return MailMsg(
    id: id,
    folder: folder,
    kind: kind,
    date: date > DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ? DateTime.now().millisecondsSinceEpoch : date,
    fromName: (from?.personalName ?? '').trim(),
    fromAddr: (from?.email ?? '').toLowerCase(),
    to: [for (final a in m.to ?? const <MailAddress>[]) fmt(a)],
    cc: [for (final a in m.cc ?? const <MailAddress>[]) fmt(a)],
    subject: (m.decodeSubject() ?? '').trim(),
    snippet: snippet.length > 160 ? snippet.substring(0, 160) : snippet,
    text: plain.length > 4000 ? plain.substring(0, 4000) : plain,
    rcpt: rcpt.toLowerCase(),
    messageId: _bareId(m.getHeaderValue('message-id') ?? ''),
    inReplyTo: _bareId(m.getHeaderValue('in-reply-to') ?? ''),
    references: refs,
    e2e: e2e,
    unverified: failed,
    attachments: atts,
    hash: rawHash(raw),
    size: raw.length,
    listId: (m.getHeaderValue('list-id') ?? m.getHeaderValue('list-unsubscribe') ?? '').isNotEmpty || (m.getHeaderValue('precedence') ?? '').toLowerCase().contains('bulk') ? 'list' : '',
  );
}

String _bareId(String v) => v.trim().replaceAll(RegExp(r'^<|>$'), '').toLowerCase();

/// Very small HTML to text, for snippets and search (display uses a web view).
String htmlToText(String html) {
  var s = html.replaceAll(RegExp(r'<(script|style|head)[^>]*>[\s\S]*?</\1>', caseSensitive: false), ' ');
  s = s.replaceAll(RegExp(r'<br\s*/?>|</p>|</div>|</tr>|</li>|</h[1-6]>|</blockquote>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'<hr[^>]*>', caseSensitive: false), '\n———\n');
  s = s.replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ');
  s = s.replaceAll(RegExp(r'</t[dh]>', caseSensitive: false), ' ');
  s = s.replaceAll(RegExp(r'<[^>]+>'), '');
  s = s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
    final c = int.tryParse(m[1]!);
    return c == null || c > 0x10FFFF ? '' : String.fromCharCode(c);
  });
  return s.replaceAll(RegExp(r'[ \t]+'), ' ').replaceAll(RegExp(r'\n\s*\n+'), '\n\n').trim();
}

/// The emails on this phone: each one sealed with this phone's own key,
/// plus a sealed index for the lists. Nothing here is readable without the
/// phone's key (kept in the keychain / Keystore).
class MailBox {
  MailBox(this.dir, this._key);
  final Directory dir;
  final List<int> _key;
  final msgs = <String, MailMsg>{};
  final _byMid = <String, String>{}; // message-id -> thread
  final _hashes = <String>{};

  File get _index => File('${dir.path}/index');
  File _raw(String id) => File('${dir.path}/m/$id');

  Future<void> load() async {
    msgs.clear();
    _byMid.clear();
    _hashes.clear();
    try {
      if (!await _index.exists()) return;
      final plain = await cloudOpen(Uint8List.fromList(_key), await _index.readAsBytes());
      for (final j in (jsonDecode(utf8.decode(plain)) as List)) {
        final m = MailMsg.fromJson(Map<String, dynamic>.from(j as Map));
        msgs[m.id] = m;
      }
    } catch (_) {}
    for (final m in msgs.values) {
      if (m.messageId.isNotEmpty) _byMid[m.messageId] = m.thread;
      if (m.hash.isNotEmpty) _hashes.add(m.hash);
    }
  }

  bool hasHash(String h) => _hashes.contains(h);
  Set<String> get hashes => Set.of(_hashes);

  bool _saving = false, _again = false;
  Future<void> save() async {
    if (_saving) {
      _again = true;
      return;
    }
    _saving = true;
    try {
      do {
        _again = false;
        await dir.create(recursive: true);
        final data = utf8.encode(jsonEncode([for (final m in msgs.values) m.toJson()]));
        final tmp = File('${_index.path}.tmp');
        await tmp.writeAsBytes(await cloudSeal(Uint8List.fromList(_key), Uint8List.fromList(data)), flush: true);
        await tmp.rename(_index.path);
      } while (_again);
    } finally {
      _saving = false;
    }
  }

  /// Adds an email (and its sealed copy). Returns false if it was already here.
  Future<bool> add(MailMsg m, Uint8List raw) async {
    if (m.hash.isNotEmpty && _hashes.contains(m.hash)) return false;
    // Threads: by References / In-Reply-To, else by subject with the same person.
    String? t;
    for (final r in [m.inReplyTo, ...m.references.reversed]) {
      if (r.isNotEmpty && _byMid.containsKey(r)) {
        t = _byMid[r];
        break;
      }
    }
    if (t == null && subjectKey(m.subject).isNotEmpty) {
      final k = subjectKey(m.subject);
      final other = m.kind == 'sent' ? (m.to.isNotEmpty ? _addrIn(m.to.first) : '') : m.fromAddr;
      for (final x in msgs.values) {
        final xo = x.kind == 'sent' ? (x.to.isNotEmpty ? _addrIn(x.to.first) : '') : x.fromAddr;
        if (subjectKey(x.subject) == k && xo == other && (m.date - x.date).abs() < 60 * 86400000) {
          t = x.thread;
          break;
        }
      }
    }
    m.thread = t ?? (m.messageId.isNotEmpty ? m.messageId : m.id);
    if (m.messageId.isNotEmpty) _byMid[m.messageId] = m.thread;
    await dir.create(recursive: true);
    await Directory('${dir.path}/m').create(recursive: true);
    await _raw(m.id).writeAsBytes(await cloudSeal(Uint8List.fromList(_key), raw), flush: true);
    msgs[m.id] = m;
    if (m.hash.isNotEmpty) _hashes.add(m.hash);
    return true;
  }

  Future<Uint8List?> raw(String id) async {
    try {
      return await cloudOpen(Uint8List.fromList(_key), await _raw(id).readAsBytes());
    } catch (_) {
      return null;
    }
  }

  Future<void> remove(String id) async {
    final m = msgs.remove(id);
    if (m != null) _hashes.remove(m.hash);
    try {
      await _raw(id).delete();
    } catch (_) {}
  }

  Future<void> wipe() async {
    msgs.clear();
    _byMid.clear();
    _hashes.clear();
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}

String _addrIn(String v) {
  final m = RegExp(r'<([^>]+)>').firstMatch(v);
  return (m?.group(1) ?? v).trim().toLowerCase();
}

/// The address part of "Name <addr>".
String addrIn(String v) => _addrIn(v);

/// The name part of "Name <addr>", or the address.
String nameIn(String v) {
  final i = v.indexOf('<');
  final n = i > 0 ? v.substring(0, i).trim().replaceAll('"', '') : '';
  return n.isNotEmpty ? n : _addrIn(v);
}
