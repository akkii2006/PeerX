import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:enough_mail/enough_mail.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/mail/mail_box.dart';
import '../../core/mail/mail_service.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import 'mail_compose.dart';
import 'mail_widgets.dart';

@visibleForTesting
(String, String) debugSplitQuote(String t) => _MessageBodyState.splitQuote(t);

const _folderNames = {'inbox': 'Inbox', 'sent': 'Sent', 'archive': 'Archive', 'spam': 'Spam', 'trash': 'Trash'};

/// One conversation: the subject, then each email as a card. Older ones are
/// folded; the newest is open.
class MailThreadPage extends StatefulWidget {
  final String thread;
  const MailThreadPage({super.key, required this.thread});
  @override
  State<MailThreadPage> createState() => _MailThreadPageState();
}

class _MailThreadPageState extends State<MailThreadPage> {
  final _parsed = <String, MimeMessage?>{};
  final _open = <String>{};
  bool _all = false;
  bool _original = false;

  MailService get _s => MailService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_s.markThread(widget.thread, read: true));
  }

  Future<MimeMessage?> _mime(String id) async {
    if (_parsed.containsKey(id)) return _parsed[id];
    final m = await _s.open(id);
    _parsed[id] = m;
    return m;
  }

  List<MailMsg> get _msgs {
    final all = _s.thread(widget.thread);
    return all.isEmpty ? _s.thread(widget.thread, trash: true) : all;
  }

  /// The address to reply from: the one (or alias) it came to, if it's mine.
  String _fromFor(MailMsg m) {
    final rc = m.rcpt.replaceAll(RegExp(r'\+[^@]*@'), '@');
    if (_s.sendable.contains(rc)) return rc;
    final def = _s.sendFrom;
    return def.isEmpty ? (_s.sendable.firstOrNull ?? '') : '$def@$mailDomain';
  }

  MailDraft _replyDraft(MailMsg m, {bool all = false}) {
    final from = _fromFor(m);
    final mineAddrs = _s.sendable.toSet();
    final to = m.kind == 'sent' ? [...m.to] : [m.fromName.isEmpty ? m.fromAddr : '${m.fromName} <${m.fromAddr}>'];
    final cc = all ? [...m.to, ...m.cc].where((x) => !mineAddrs.contains(addrIn(x)) && addrIn(x) != m.fromAddr).toList() : <String>[];
    final subject = RegExp(r'^\s*re\s*:', caseSensitive: false).hasMatch(m.subject) ? m.subject : 'Re: ${m.subject}';
    return MailDraft(from: from, to: to, cc: cc, subject: subject, inReplyTo: m.messageId, references: [...m.references, if (m.messageId.isNotEmpty) m.messageId]);
  }

  /// The earlier email as HTML, for quoting.
  Future<String> _bodyHtml(MailMsg m) async {
    final mime = await _mime(m.id);
    final html = mime?.decodeTextHtmlPart();
    if (html != null && html.trim().isNotEmpty) return _stripDoc(html);
    return _esc((mime?.decodeTextPlainPart() ?? m.text).trim()).replaceAll('\n', '<br>');
  }

  Future<void> _reply(MailMsg m, {bool all = false}) async {
    final body = await _bodyHtml(m);
    final d = _replyDraft(m, all: all)
      ..quote = '<div class="px-quote"><div>On ${_esc(mailFullTime(m.date))}, ${_esc(m.who)} &lt;${_esc(m.fromAddr)}&gt; wrote:</div>'
          '<blockquote type="cite" style="margin:0 0 0 .8ex;border-left:2px solid #ccc;padding-left:1ex">$body</blockquote></div>';
    if (!mounted) return;
    await pushPage(context, MailComposePage(draft: d), fullscreen: true);
  }

  Future<void> _forward(MailMsg m) async {
    final mime = await _mime(m.id);
    final files = <String>[];
    if (mime != null) {
      final dir = Directory('${(await getTemporaryDirectory()).path}/mailfwd/${m.id}');
      await dir.create(recursive: true);
      for (final info in _infos(mime)) {
        final data = mime.getPart(info.fetchId)?.decodeContentBinary();
        if (data == null) continue;
        final f = File('${dir.path}/${_safe(info.fileName ?? 'file')}');
        await f.writeAsBytes(data);
        files.add(f.path);
      }
    }
    final body = await _bodyHtml(m);
    final subject = RegExp(r'^\s*fwd?\s*:', caseSensitive: false).hasMatch(m.subject) ? m.subject : 'Fwd: ${m.subject}';
    final quote = '<div class="px-quote">---------- Forwarded message ---------<br>From: ${_esc(m.who)} &lt;${_esc(m.fromAddr)}&gt;<br>Date: ${_esc(mailFullTime(m.date))}<br>'
        'Subject: ${_esc(m.subject)}<br>To: ${_esc(m.to.join(', '))}<br><br>$body</div>';
    if (!mounted) return;
    await pushPage(context, MailComposePage(draft: MailDraft(from: _fromFor(m), subject: subject, files: files, quote: quote)), fullscreen: true);
  }

  String get _folder => _msgs.isEmpty ? 'inbox' : (_msgs.lastWhere((m) => m.kind != 'sent', orElse: () => _msgs.last).folder);

  Future<void> _moveTo(String folder) async {
    Haptics.tap();
    await _s.markThread(widget.thread, folder: folder);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _trash() async {
    if (_folder == 'trash') {
      final ok = await showConfirm(context, title: 'Delete forever?', confirm: 'Delete', destructive: true);
      if (!ok) return;
      await _s.deleteThread(widget.thread);
      if (mounted) Navigator.pop(context);
    } else {
      await _moveTo('trash');
    }
  }

  Future<void> _more() async {
    final msgs = _msgs;
    if (msgs.isEmpty) return;
    final m = msgs.lastWhere((x) => x.kind != 'sent', orElse: () => msgs.last);
    final f = _folder;
    await showActions(context, actions: [
      PxAction('Move to…', () => showActions(context, title: 'Move to', actions: [
            for (final e in _folderNames.entries)
              if (e.key != f && e.key != 'sent') PxAction(e.value, () => _moveTo(e.key), icon: _folderIcon(e.key)),
          ])),
      if (m.kind == 'in' && f != 'spam') PxAction('Spam', () => _moveTo('spam')),
      if (f == 'spam') PxAction('Not spam', () => _moveTo('inbox')),
      PxAction(_original ? 'Adapted' : 'Original', () => setState(() => _original = !_original)),
      PxAction('Share', () async {
        final t = await _bodyText(m);
        await SharePlus.instance.share(ShareParams(text: '${m.subject}\n\n$t', subject: m.subject));
      }),
      if (m.kind == 'in' && m.fromAddr.isNotEmpty)
        PxAction('Block ${m.fromAddr}', () async {
          final ok = await showConfirm(context, title: 'Block ${m.fromAddr}?', confirm: 'Block', destructive: true);
          if (!ok) return;
          await _s.block(m.fromAddr);
          await _moveTo('trash');
        }, destructive: true),
    ]);
  }

  Future<String> _bodyText(MailMsg m) async {
    final mime = await _mime(m.id);
    final p = mime?.decodeTextPlainPart();
    if (p != null && p.trim().isNotEmpty) return p.trim();
    return htmlToText(mime?.decodeTextHtmlPart() ?? m.text);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: _s,
      builder: (context, _) {
        final msgs = _msgs;
        if (msgs.isEmpty) {
          return Scaffold(backgroundColor: c.background, appBar: const PxTopBar(), body: Center(child: Text('No mail', style: PxType.body.copyWith(color: c.secondaryLabel))));
        }
        final f = _folder;
        final unread = msgs.any((m) => !m.read);
        Widget act(IconData i, VoidCallback onTap, {Key? key}) => CupertinoButton(key: key, padding: const EdgeInsets.symmetric(horizontal: 9), minSize: 36, onPressed: onTap, child: Icon(i, size: 23));
        return Scaffold(
          backgroundColor: c.background,
          appBar: PxTopBar(actions: [
            if (f == 'archive' || f == 'spam' || f == 'trash')
              act(CupertinoIcons.tray_arrow_down, () => _moveTo('inbox'), key: const ValueKey('mail-thread-inbox'))
            else
              act(CupertinoIcons.archivebox, () => _moveTo('archive'), key: const ValueKey('mail-thread-archive')),
            act(CupertinoIcons.trash, _trash, key: const ValueKey('mail-thread-trash')),
            act(unread ? CupertinoIcons.envelope_open : CupertinoIcons.envelope_badge, () async {
              await _s.markThread(widget.thread, read: unread);
              if (!unread && mounted) Navigator.pop(this.context);
            }, key: const ValueKey('mail-thread-unread')),
            act(CupertinoIcons.ellipsis_circle, _more, key: const ValueKey('mail-thread-more')),
          ]),
          body: ListView(padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom + Space.xl), children: [
            _subject(msgs),
            ..._cards(msgs),
            _replyButtons(msgs.last),
          ]),
        );
      },
    );
  }

  Widget _subject(List<MailMsg> msgs) {
    final c = context.px;
    final last = msgs.last;
    final f = _folder;
    final alias = msgs.map((m) => m.rcpt).firstWhere((r) => r.contains('+'), orElse: () => '');
    Widget tag(String t, {Color? col}) => Container(
          margin: const EdgeInsets.only(right: 6, top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: (col ?? c.secondaryLabel).withOpacity(0.14), borderRadius: BorderRadius.circular(6)),
          child: Text(t, style: PxType.caption.copyWith(color: col ?? c.secondaryLabel, fontWeight: FontWeight.w600)),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.m),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SelectableText(last.subject.isEmpty ? '(No subject)' : last.subject, style: PxType.title2.copyWith(color: c.label, fontWeight: FontWeight.w700, height: 1.2)),
        Wrap(children: [
          tag(_folderNames[f] ?? 'Inbox'),
          if (msgs.length > 1) tag('${msgs.length} messages'),
          if (alias.isNotEmpty) tag(alias.split('@').first, col: c.accent),
          if (msgs.any((m) => m.e2e)) tag('Encrypted', col: c.success),
        ]),
      ]),
    );
  }

  List<Widget> _cards(List<MailMsg> msgs) {
    if (_open.isEmpty) _open.add(msgs.last.id);
    final out = <Widget>[];
    final fold = !_all && msgs.length >= 4;
    for (var i = 0; i < msgs.length; i++) {
      if (fold && i > 0 && i < msgs.length - 2) {
        if (i == 1) out.add(_moreRow(msgs.length - 3));
        continue;
      }
      final m = msgs[i];
      out.add(_MailCard(
        key: ValueKey('mail-card-${m.id}'),
        msg: m,
        open: _open.contains(m.id),
        original: _original,
        load: _mime,
        onToggle: () => setState(() => _open.contains(m.id) && msgs.length > 1 ? _open.remove(m.id) : _open.add(m.id)),
        onReply: () => _reply(m),
        onMore: () => showActions(context, actions: [
          PxAction('Reply', () => _reply(m)),
          PxAction('Reply all', () => _reply(m, all: true)),
          PxAction('Forward', () => _forward(m)),
        ]),
      ));
    }
    return out;
  }

  Widget _moreRow(int n) {
    final c = context.px;
    return GestureDetector(
      key: const ValueKey('mail-thread-more-msgs'),
      onTap: () => setState(() => _all = true),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 3),
        height: 34,
        child: Row(children: [
          Expanded(child: Divider(color: c.separator)),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: Space.s),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(20)),
            child: Text('$n more', style: PxType.footnote.copyWith(color: c.label, fontWeight: FontWeight.w600)),
          ),
          Expanded(child: Divider(color: c.separator)),
        ]),
      ),
    );
  }

  Widget _replyButtons(MailMsg last) {
    final c = context.px;
    final many = [...last.to, ...last.cc].length > 1;
    Widget b(String label, IconData icon, VoidCallback onTap, Key key) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: CupertinoButton(
              key: key,
              padding: const EdgeInsets.symmetric(vertical: 11),
              color: c.fill,
              borderRadius: BorderRadius.circular(14),
              onPressed: onTap,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 18, color: c.label),
                const SizedBox(width: 6),
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600))),
              ]),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.m, Space.l, Space.m, 0),
      child: Row(children: [
        b('Reply', CupertinoIcons.reply, () => _reply(last), const ValueKey('mail-reply')),
        if (many || last.kind == 'sent') b('Reply all', CupertinoIcons.reply_all, () => _reply(last, all: true), const ValueKey('mail-reply-all')),
        b('Forward', CupertinoIcons.arrowshape_turn_up_right, () => _forward(last), const ValueKey('mail-forward')),
      ]),
    );
  }
}

IconData _folderIcon(String f) => switch (f) {
      'inbox' => CupertinoIcons.tray,
      'archive' => CupertinoIcons.archivebox,
      'spam' => CupertinoIcons.xmark_shield,
      'trash' => CupertinoIcons.trash,
      _ => CupertinoIcons.folder,
    };

String _esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

/// The inside of an HTML document (no <html>, <head> or scripts).
String _stripDoc(String html) {
  var h = html.replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '');
  final body = RegExp(r'<body[^>]*>([\s\S]*?)(</body>|$)', caseSensitive: false).firstMatch(h);
  if (body != null) {
    final styles = RegExp(r'<style[\s\S]*?</style>', caseSensitive: false).allMatches(h).map((m) => m[0]).join();
    h = '$styles${body[1]}';
  }
  return h;
}

/// One email in a conversation: folded (sender and a line) or open.
class _MailCard extends StatefulWidget {
  final MailMsg msg;
  final bool open;
  final bool original;
  final Future<MimeMessage?> Function(String id) load;
  final VoidCallback onToggle, onReply, onMore;
  const _MailCard({super.key, required this.msg, required this.open, required this.original, required this.load, required this.onToggle, required this.onReply, required this.onMore});
  @override
  State<_MailCard> createState() => _MailCardState();
}

class _MailCardState extends State<_MailCard> {
  bool _details = false;

  String _toLine(MailMsg m) {
    final mine = MailService.instance.sendable.toSet();
    final all = [...m.to, ...m.cc];
    if (all.isEmpty) return 'to undisclosed';
    final names = [for (final x in all) mine.contains(addrIn(x)) || mine.contains(m.rcpt) && addrIn(x) == m.rcpt ? 'me' : nameIn(x).split(' ').first];
    if (m.kind == 'in' && !names.contains('me') && m.rcpt.isNotEmpty) names.insert(0, 'me');
    return 'to ${names.toSet().join(', ')}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final m = widget.msg;
    final mine = m.kind == 'sent';
    final name = mine ? 'Me' : m.who;
    final header = Padding(
      padding: EdgeInsets.fromLTRB(Space.m, Space.m, Space.xs, widget.open ? Space.xs : Space.m),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        MailAvatar(name: name, addr: m.fromAddr, size: 38),
        const SizedBox(width: Space.m),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.body.copyWith(color: c.label, fontWeight: FontWeight.w600))),
              if (m.e2e) Padding(padding: const EdgeInsets.only(left: 5), child: Icon(CupertinoIcons.lock_fill, size: 12, color: c.success)),
              if (m.unverified && !mine) Padding(padding: const EdgeInsets.only(left: 5), child: Icon(CupertinoIcons.exclamationmark_shield_fill, size: 13, color: c.warning)),
              const Spacer(),
              if (m.attachments > 0 && !widget.open) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(CupertinoIcons.paperclip, size: 13, color: c.secondaryLabel)),
              Text(mailTime(m.date), style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            ]),
            const SizedBox(height: 1),
            if (!widget.open)
              Text(m.snippet.isEmpty ? '(No text)' : m.snippet, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.secondaryLabel))
            else
              GestureDetector(
                key: ValueKey('mail-details-${m.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _details = !_details),
                child: Row(children: [
                  Flexible(child: Text(_toLine(m), maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.secondaryLabel))),
                  Icon(_details ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down, size: 13, color: c.secondaryLabel),
                ]),
              ),
          ]),
        ),
        if (widget.open) ...[
          CupertinoButton(padding: const EdgeInsets.symmetric(horizontal: 6), minSize: 30, onPressed: widget.onReply, child: Icon(CupertinoIcons.reply, size: 20, color: c.secondaryLabel)),
          CupertinoButton(padding: const EdgeInsets.only(left: 2, right: 6), minSize: 30, onPressed: widget.onMore, child: Icon(CupertinoIcons.ellipsis, size: 20, color: c.secondaryLabel)),
        ],
      ]),
    );
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: Space.s, vertical: 4),
      decoration: BoxDecoration(
        color: c.isDark ? c.cell : c.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.separator.withOpacity(c.isDark ? 0.4 : 0.6), width: 0.6),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onToggle, child: header),
        if (widget.open && _details) _detailRows(m),
        if (widget.open) _MessageBody(msg: m, load: widget.load, original: widget.original),
        if (widget.open) const SizedBox(height: Space.m),
      ]),
    );
  }

  Widget _detailRows(MailMsg m) {
    final c = context.px;
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 50, child: Text(k, style: PxType.footnote.copyWith(color: c.secondaryLabel))),
            Expanded(child: SelectableText(v, style: PxType.footnote.copyWith(color: c.label))),
          ]),
        );
    return Container(
      margin: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.m, Space.s),
      padding: const EdgeInsets.all(Space.m),
      decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        row('From', m.fromName.isEmpty ? m.fromAddr : '${m.fromName} <${m.fromAddr}>'),
        if (m.to.isNotEmpty) row('To', m.to.join('\n')),
        if (m.cc.isNotEmpty) row('Cc', m.cc.join('\n')),
        row('Date', mailFullTime(m.date)),
        if (m.e2e) row('', 'End-to-end encrypted'),
        if (m.unverified && m.kind != 'sent') row('', 'The sender could not be verified'),
      ]),
    );
  }
}

/// An email's banners, body and attachments.
class _MessageBody extends StatefulWidget {
  final MailMsg msg;
  final bool original;
  final Future<MimeMessage?> Function(String id) load;
  const _MessageBody({required this.msg, required this.load, this.original = false});
  @override
  State<_MessageBody> createState() => _MessageBodyState();
}

class _MessageBodyState extends State<_MessageBody> {
  bool _images = false;
  bool _quote = false;
  late final Future<MimeMessage?> _future = widget.load(widget.msg.id);

  @override
  void initState() {
    super.initState();
    final s = MailService.instance;
    _images = s.loadImages || s.imagesFrom.contains(widget.msg.fromAddr) || widget.msg.kind == 'sent';
  }

  /// Plain text splits into what's new and the quoted earlier email.
  static (String, String) splitQuote(String t) {
    final lines = t.replaceAll('\r\n', '\n').split('\n');
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i].trim();
      final starts = RegExp(r'^On .{4,200}wrote:\s*$').hasMatch(l) || l.startsWith('---------- Forwarded message') || RegExp(r'^-{2,}\s*Original Message').hasMatch(l);
      final quoted = l.startsWith('>') && lines.skip(i).where((x) => x.trim().isNotEmpty).every((x) => x.trim().startsWith('>'));
      if ((starts || quoted) && i > 0) return (lines.take(i).join('\n').trim(), lines.skip(i).join('\n').trim());
    }
    return (t.trim(), '');
  }

  /// Simple HTML (no pictures, tables or styling) reads better as native text.
  static bool _simple(String html) => !RegExp(r'<img|<table|<style|background|color\s*[:=]|font-size|<h[1-6]|<ul|<ol|<blockquote', caseSensitive: false).hasMatch(html);

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final m = widget.msg;
    return FutureBuilder<MimeMessage?>(
      future: _future,
      builder: (context, snap) {
        // Until it opens, the text kept in the list shows at once.
        if (snap.connectionState != ConnectionState.done) {
          return Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0), child: Text(splitQuote(m.text).$1, style: PxType.body.copyWith(color: c.label, height: 1.4)));
        }
        final mime = snap.data;
        if (mime == null) return Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0), child: _TextWithLinks(text: m.text, color: c.label));
        final html = mime.decodeTextHtmlPart();
        final plain = (mime.decodeTextPlainPart() ?? '').trim();
        final useHtml = html != null && html.trim().isNotEmpty && (plain.isEmpty || !_simple(html));
        final hasRemote = useHtml && RegExp(r'''<img[^>]+src\s*=\s*["']?https?:|url\(\s*["']?https?:''', caseSensitive: false).hasMatch(html);
        final hasQuote = useHtml && RegExp(r'''class\s*=\s*["']?[^"'>]*(gmail_quote|px-quote|yahoo_quoted)|<blockquote[^>]+type\s*=\s*["']?cite|id\s*=\s*["']?(divRplyFwdMsg|appendonsend)''', caseSensitive: false).hasMatch(html);
        final (fresh, quoted) = useHtml ? ('', '') : splitQuote(plain.isEmpty ? htmlToText(html ?? '') : plain);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (m.unverified && m.kind != 'sent') _Banner(icon: CupertinoIcons.exclamationmark_shield_fill, text: 'Unverified sender. Be careful with links and files.', color: c.warning),
          if (hasRemote && !_images)
            Container(
              margin: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.m, Space.xs),
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                Icon(CupertinoIcons.photo, size: 16, color: c.secondaryLabel),
                const SizedBox(width: 8),
                Expanded(child: Text('Images hidden', style: PxType.footnote.copyWith(color: c.secondaryLabel))),
                CupertinoButton(key: const ValueKey('mail-load-images'), padding: const EdgeInsets.symmetric(horizontal: 8), minSize: 34, onPressed: () => setState(() => _images = true), child: Text('Load', style: PxType.footnote.copyWith(color: c.accent, fontWeight: FontWeight.w600))),
                CupertinoButton(
                  padding: const EdgeInsets.only(left: 4, right: 12),
                  minSize: 34,
                  onPressed: () async {
                    await MailService.instance.allowImagesFrom(m.fromAddr);
                    if (mounted) setState(() => _images = true);
                  },
                  child: Text('Always', style: PxType.footnote.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
                ),
              ]),
            ),
          if (useHtml)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, 0),
              child: MailHtml(
                key: ValueKey('${m.id}-$_images-${widget.original}-${c.isDark}-$_quote'),
                html: _withInline(mime, _stripDoc(html)),
                images: _images,
                dark: c.isDark && !widget.original,
                showQuote: _quote,
                text: c.label,
                link: c.accent,
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0),
              child: _TextWithLinks(text: fresh.isEmpty && quoted.isEmpty ? '(No text)' : fresh, color: c.label),
            ),
          if (hasQuote || quoted.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0),
                child: GestureDetector(
                  key: ValueKey('mail-quote-${m.id}'),
                  onTap: () => setState(() => _quote = !_quote),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
                    decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(8)),
                    child: Text('•••', style: PxType.body.copyWith(color: c.secondaryLabel, fontWeight: FontWeight.w700, letterSpacing: 1)),
                  ),
                ),
              ),
            ),
          if (_quote && quoted.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0),
              padding: const EdgeInsets.only(left: 10),
              decoration: BoxDecoration(border: Border(left: BorderSide(color: c.separator, width: 2))),
              child: _TextWithLinks(text: quoted.split('\n').map((l) => l.replaceFirst(RegExp(r'^>\s?'), '')).join('\n'), color: c.secondaryLabel),
            ),
          _Attachments(mime: mime),
        ]);
      },
    );
  }

  /// Pictures inside the email itself (cid:) shown from its own parts.
  String _withInline(MimeMessage mime, String html) {
    return html.replaceAllMapped(RegExp(r'''src\s*=\s*(["'])cid:([^"']+)\1''', caseSensitive: false), (x) {
      try {
        final part = mime.getPartWithContentId(x[2]!);
        final data = part?.decodeContentBinary();
        final type = part?.getHeaderContentType()?.mediaType.text ?? 'image/png';
        if (data == null || data.length > 4 * 1024 * 1024) return 'src=""';
        return 'src="data:$type;base64,${base64Encode(data)}"';
      } catch (_) {
        return 'src=""';
      }
    });
  }
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;
  const _Banner({required this.icon, required this.text, required this.color});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.m, Space.xs),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: color.withOpacity(0.13), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: PxType.footnote.copyWith(color: color, fontWeight: FontWeight.w600))),
        ]),
      );
}

/// Colours an email to suit dark mode: light backgrounds go dark, dark text
/// goes light, keeping each colour's hue. Pictures keep their real colours.
const mailDarkJs = r'''
function pxDark(root){
function p(c){var m=/rgba?\(([^)]+)\)/.exec(c);if(!m)return null;var a=m[1].split(/[ ,\/]+/).filter(function(x){return x}).map(parseFloat);return{r:a[0],g:a[1],b:a[2],a:a.length>3?a[3]:1}}
function hsl(r,g,b){r/=255;g/=255;b/=255;var mx=Math.max(r,g,b),mn=Math.min(r,g,b),h=0,s=0,l=(mx+mn)/2;if(mx!=mn){var d=mx-mn;s=l>.5?d/(2-mx-mn):d/(mx+mn);h=mx==r?(g-b)/d+(g<b?6:0):mx==g?(b-r)/d+2:(r-g)/d+4;h/=6}return[h,s,l]}
function css(h,s,l,a){return'hsla('+Math.round(h*360)+','+Math.round(s*100)+'%,'+Math.round(l*100)+'%,'+a+')'}
var els=[root].concat(Array.prototype.slice.call(root.querySelectorAll('*'),0,4000));
var plan=[];
for(var i=0;i<els.length;i++){var e=els[i],t=e.tagName;if(t=='IMG'||t=='SVG'||t=='VIDEO'||t=='PICTURE'||t=='CANVAS')continue;
var cs=getComputedStyle(e),bg=p(cs.backgroundColor),fg=p(cs.color),ch={};
var hasImg=cs.backgroundImage&&cs.backgroundImage!='none';
if(bg&&bg.a>0.05&&!hasImg){var b=hsl(bg.r,bg.g,bg.b);
 if(b[2]>0.88&&b[1]<0.35)ch.bg='transparent';
 else if(b[2]>0.5)ch.bg=css(b[0],Math.min(b[1],0.6),Math.max(0.1,1.02-b[2]-(b[1]>0.4?0.05:0.3)),bg.a);}
if(fg){var f=hsl(fg.r,fg.g,fg.b);if(f[2]<0.6)ch.fg=css(f[0],f[1],f[1]<0.2?0.88:Math.max(0.68,1-f[2]),fg.a);}
var bc=p(cs.borderTopColor);if(bc&&cs.borderTopStyle!='none'){var q=hsl(bc.r,bc.g,bc.b);if(q[2]>0.6)ch.bd=css(q[0],q[1],0.3,bc.a)}
plan.push([e,ch]);}
for(var j=0;j<plan.length;j++){var e2=plan[j][0],c2=plan[j][1];if(c2.bg)e2.style.setProperty('background-color',c2.bg,'important');if(c2.fg)e2.style.setProperty('color',c2.fg,'important');if(c2.bd)e2.style.setProperty('border-color',c2.bd,'important');}
var as=root.querySelectorAll('a');for(var k=0;k<as.length;k++){var ac=p(getComputedStyle(as[k]).color);if(ac){var h3=hsl(ac.r,ac.g,ac.b);if(h3[2]<0.55)as[k].style.setProperty('color',css(h3[0],h3[1],0.7,1),'important')}}
}
''';

/// An email's formatted body. Scripts never run (only PeerX's own, which
/// measures the height and adapts colours); remote images and styles load
/// only when allowed; a tapped link shows where it really goes before opening.
class MailHtml extends StatefulWidget {
  final String html;
  final bool images;
  final bool dark;
  final bool showQuote;
  final Color text;
  final Color link;
  const MailHtml({super.key, required this.html, required this.images, this.dark = false, this.showQuote = true, this.text = const Color(0xFF111111), this.link = const Color(0xFF0A84FF)});
  @override
  State<MailHtml> createState() => _MailHtmlState();
}

String _hex(Color c) => '#${(c.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

class _MailHtmlState extends State<MailHtml> {
  late final WebViewController _web;
  double _height = 60;
  bool _loaded = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    final nonce = base64Url.encode(List.generate(12, (_) => Random.secure().nextInt(256)));
    final csp = "default-src 'none'; style-src 'unsafe-inline'${widget.images ? ' https: http:' : ''}; img-src data:${widget.images ? ' https: http:' : ''}; font-src data:; script-src 'nonce-$nonce'";
    final dark = widget.dark;
    final hideQuote = widget.showQuote ? '' : '.gmail_quote,.px-quote,.yahoo_quoted,blockquote[type=cite],#divRplyFwdMsg,#divRplyFwdMsg~*,#appendonsend~*{display:none!important}';
    final style = 'html,body{margin:0;padding:0;background:${dark ? 'transparent' : '#fff'}}'
        'body{padding:8px 12px;font:16px/1.45 -apple-system,system-ui,sans-serif;color:${dark ? _hex(widget.text) : '#111'};word-wrap:break-word;overflow-wrap:anywhere;-webkit-text-size-adjust:100%}'
        'a{color:${_hex(widget.link)}}img{max-width:100%!important;height:auto!important}table{max-width:100%!important}pre{white-space:pre-wrap}blockquote{margin-left:.8ex}'
        '${dark ? ':root{color-scheme:dark}' : ':root{color-scheme:light}'}$hideQuote';
    final js = 'function px(){PxH.postMessage(String(Math.ceil(document.body.getBoundingClientRect().height+16)))}'
        '${dark ? '$mailDarkJs;try{pxDark(document.body)}catch(e){}' : ''}document.body.style.visibility="visible";px();PxR.postMessage("1");'
        'window.addEventListener("load",px);setTimeout(px,50);setTimeout(px,400);setTimeout(px,1500);try{new ResizeObserver(px).observe(document.body)}catch(e){}';
    final doc = '<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
        '<meta http-equiv="Content-Security-Policy" content="$csp"><style>$style</style>'
        '</head><body style="visibility:hidden">${widget.html}<script nonce="$nonce">$js</script></body></html>';
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(dark ? Colors.transparent : Colors.white)
      ..addJavaScriptChannel('PxH', onMessageReceived: (m) {
        final h = double.tryParse(m.message);
        if (h != null && mounted && (h - _height).abs() > 2) setState(() => _height = h.clamp(30, 40000));
      })
      ..addJavaScriptChannel('PxR', onMessageReceived: (_) {
        if (mounted && !_ready) setState(() => _ready = true);
      })
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) {
          _loaded = true;
          if (mounted && !_ready) setState(() => _ready = true);
        },
        onNavigationRequest: (r) {
          if (!_loaded || r.url == 'about:blank') return NavigationDecision.navigate;
          unawaited(_openLink(r.url));
          return NavigationDecision.prevent;
        },
      ))
      ..loadHtmlString(doc);
  }

  Future<void> _openLink(String url) async {
    if (url.startsWith('peerx-copy:')) {
      await Clipboard.setData(ClipboardData(text: url.substring('peerx-copy:'.length)));
      Haptics.tap();
      if (mounted) showToast(context, 'Copied');
      return;
    }
    final u = Uri.tryParse(url);
    if (u == null || !mounted) return;
    if (u.scheme == 'mailto') {
      await pushPage(context, MailComposePage(draft: MailDraft(to: [u.path])), fullscreen: true);
      return;
    }
    if (u.scheme != 'https' && u.scheme != 'http') return;
    final ok = await showConfirm(context, title: 'Open link?', message: u.toString(), confirm: 'Open');
    if (ok) await launchUrl(u, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: _ready ? 1 : 0,
        duration: const Duration(milliseconds: 150),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.dark ? 0 : 12),
          child: SizedBox(
            height: _height,
            // Long-press goes to the email itself, so its text can be selected.
            child: WebViewWidget(controller: _web, gestureRecognizers: {Factory<LongPressGestureRecognizer>(() => LongPressGestureRecognizer())}),
          ),
        ),
      );
}

/// Plain text where links can be tapped (after showing where they go).
class _TextWithLinks extends StatefulWidget {
  final String text;
  final Color color;
  const _TextWithLinks({required this.text, required this.color});
  @override
  State<_TextWithLinks> createState() => _TextWithLinksState();
}

/// Plain text you can select (long-press, drag the handles, Copy / Look Up /
/// Share), where links are part of the text and open with a tap.
class _TextWithLinksState extends State<_TextWithLinks> {
  final _taps = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final t in _taps) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _open(String v) async {
    if (v.contains('@') && !v.startsWith('http')) {
      await pushPage(context, MailComposePage(draft: MailDraft(to: [v])), fullscreen: true);
      return;
    }
    final ok = await showConfirm(context, title: 'Open link?', message: v, confirm: 'Open');
    if (ok) await launchUrl(Uri.parse(v), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
    final text = widget.text;
    final re = RegExp(r'(https?://[^\s<>]+)|([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})');
    final style = PxType.body.copyWith(color: widget.color, height: 1.4);
    final link = context.px.accent;
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in re.allMatches(text)) {
      if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
      final v = m[0]!.replaceAll(RegExp(r'[.,;:!?)]+$'), '');
      final tap = TapGestureRecognizer()..onTap = () => _open(v);
      _taps.add(tap);
      spans.add(TextSpan(text: v, style: TextStyle(color: link), recognizer: tap));
      if (v.length < m[0]!.length) spans.add(TextSpan(text: m[0]!.substring(v.length)));
      at = m.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return SelectableText.rich(TextSpan(style: style, children: spans), contextMenuBuilder: (context, state) => AdaptiveTextSelectionToolbar.editableText(editableTextState: state));
  }
}

String _safe(String s) {
  final t = s.replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1f]'), '_').trim();
  return t.isEmpty ? 'file' : (t.length > 120 ? t.substring(0, 120) : t);
}

List<ContentInfo> _infos(MimeMessage mime) {
  try {
    return mime.findContentInfo();
  } catch (_) {
    return const [];
  }
}

String mailSize(int b) => b < 1024 ? '$b B' : b < 1024 * 1024 ? '${(b / 1024).round()} KB' : '${(b / 1024 / 1024).toStringAsFixed(1)} MB';

/// An email's files as tiles: tap opens, hold for Save to Cloud.
class _Attachments extends StatelessWidget {
  final MimeMessage mime;
  const _Attachments({required this.mime});

  Future<File?> _file(ContentInfo info) async {
    final data = mime.getPart(info.fetchId)?.decodeContentBinary();
    if (data == null) return null;
    final dir = Directory('${(await getTemporaryDirectory()).path}/mailatt/${mime.hashCode}');
    await dir.create(recursive: true);
    final f = File('${dir.path}/${_safe(info.fileName ?? 'file')}');
    await f.writeAsBytes(data, flush: true);
    return f;
  }

  static (IconData, Color) _kind(String name, String type) {
    final ext = name.contains('.') ? name.substring(name.lastIndexOf('.') + 1).toLowerCase() : '';
    if (type.startsWith('image/')) return (CupertinoIcons.photo, const Color(0xFF30B0C7));
    if (type.startsWith('video/')) return (CupertinoIcons.film, const Color(0xFFAF52DE));
    if (type.startsWith('audio/')) return (CupertinoIcons.music_note, const Color(0xFFFF2D55));
    if (ext == 'pdf') return (CupertinoIcons.doc_text, const Color(0xFFFF3B30));
    if (['zip', 'rar', '7z', 'gz', 'tar'].contains(ext)) return (CupertinoIcons.archivebox, const Color(0xFF8E8E93));
    if (['xls', 'xlsx', 'csv', 'numbers'].contains(ext)) return (CupertinoIcons.table, const Color(0xFF34C759));
    if (['ppt', 'pptx', 'key'].contains(ext)) return (CupertinoIcons.chart_bar_square, const Color(0xFFFF9500));
    return (CupertinoIcons.doc, const Color(0xFF007AFF));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final infos = _infos(mime);
    if (infos.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.m, Space.m, Space.m, 0),
      child: LayoutBuilder(builder: (context, box) {
        final w = (box.maxWidth - 8) / 2;
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final info in infos) _tile(context, c, info, w),
        ]);
      }),
    );
  }

  Widget _tile(BuildContext context, PxColors c, ContentInfo info, double w) {
    final name = info.fileName ?? 'File';
    final type = info.contentType?.mediaType.text ?? '';
    final data = mime.getPart(info.fetchId)?.decodeContentBinary();
    final (icon, col) = _kind(name, type);
    final thumb = type.startsWith('image/') && data != null && data.length < 6 * 1024 * 1024;
    return GestureDetector(
      onTap: () async {
        final f = await _file(info);
        if (f != null) await OpenFilex.open(f.path);
      },
      onLongPress: () async {
        Haptics.lift();
        await showActions(context, title: name, actions: [
          if (CloudStore.instance.loggedIn)
            PxAction('Save to Cloud', () async {
              final f = await _file(info);
              if (f == null) return;
              final err = await CloudStore.instance.upload(f.path, name: name, mime: type.isEmpty ? 'application/octet-stream' : type);
              if (context.mounted) showToast(context, err ?? 'Saving to PeerX Cloud');
            }),
          PxAction('Open', () async {
            final f = await _file(info);
            if (f != null) await OpenFilex.open(f.path);
          }),
          PxAction('Share', () async {
            final f = await _file(info);
            if (f != null) await SharePlus.instance.share(ShareParams(files: [XFile(f.path)]));
          }),
        ]);
      },
      child: Container(
        width: w,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: thumb
                ? Image.memory(data, width: 38, height: 38, fit: BoxFit.cover, cacheWidth: 120, errorBuilder: (_, __, ___) => _icon(icon, col))
                : _icon(icon, col),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: c.label, fontWeight: FontWeight.w600)),
              if (data != null) Text(mailSize(data.length), style: PxType.caption.copyWith(color: c.secondaryLabel)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _icon(IconData i, Color col) => Container(width: 38, height: 38, color: col.withOpacity(0.16), alignment: Alignment.center, child: Icon(i, size: 20, color: col));
}
