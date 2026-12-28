// Notes are stored as a small, fixed kind of HTML (what the website's editor
// writes and what older notes hold), and edited on the phone as a Quill
// document. This converts between the two, for exactly that kind of HTML:
// paragraphs, three heading sizes, bold, italic, underline, strikethrough,
// links, bullets, numbers, checklists, quotes, code and photos.
import 'package:flutter_quill/quill_delta.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// One piece of a line: text with its styles, or a photo (stored file name).
class NoteSeg {
  final String text;
  final String? photo;
  final Map<String, dynamic> attrs;
  const NoteSeg(this.text, [this.attrs = const {}]) : photo = null;
  const NoteSeg.photo(String this.photo) : text = '', attrs = const {};
}

/// A line: its pieces, and what kind of line it is (heading, list item...).
class NoteLine {
  final List<NoteSeg> segs;
  final Map<String, dynamic> block;
  NoteLine(this.segs, [Map<String, dynamic>? block]) : block = block ?? {};
  String get text => segs.map((s) => s.text).join();
  bool get isEmpty => segs.every((s) => s.photo == null && s.text.isEmpty);
}

const _inlineKeys = {'bold', 'italic', 'underline', 'strike', 'link'};
const _blockKeys = {'header', 'list', 'blockquote', 'code-block', 'indent'};

// ── HTML → lines ───────────────────────────────────────────────────────────

List<NoteLine> noteLinesFromHtml(String html) {
  final lines = <NoteLine>[];
  var cur = <NoteSeg>[];
  var open = false; // the current line has something on it

  void endLine(Map<String, dynamic> block) {
    lines.add(NoteLine(cur, Map.of(block)));
    cur = <NoteSeg>[];
    open = false;
  }

  void walk(dom.Node node, Map<String, dynamic> inl, Map<String, dynamic> block, String listKind, int depth) {
    if (node is dom.Text) {
      var t = node.text.replaceAll(RegExp(r'[\r\n\t]+'), ' ');
      if (!open && t.trim().isEmpty) return;
      if (!open) t = t.trimLeft();
      if (t.isEmpty) return;
      cur.add(NoteSeg(t, Map.of(inl)));
      open = true;
      return;
    }
    if (node is! dom.Element) {
      for (final ch in node.nodes) {
        walk(ch, inl, block, listKind, depth);
      }
      return;
    }
    final tag = node.localName ?? '';
    switch (tag) {
      case 'br':
        endLine(block);
        return;
      case 'img':
        final f = node.attributes['data-f'];
        if (f == null || f.isEmpty) return;
        if (open) endLine(block);
        cur.add(NoteSeg.photo(f));
        endLine(const {});
        return;
      case 'script':
      case 'style':
      case 'head':
        return;
    }
    var inl2 = inl;
    void add(String k, Object v) => inl2 = {...inl2, k: v};
    switch (tag) {
      case 'b':
      case 'strong':
        add('bold', true);
      case 'i':
      case 'em':
        add('italic', true);
      case 'u':
        add('underline', true);
      case 's':
      case 'strike':
      case 'del':
        add('strike', true);
      case 'a':
        final h = node.attributes['href'];
        if (h != null && h.isNotEmpty) add('link', h);
    }
    final style = (node.attributes['style'] ?? '').toLowerCase();
    if (RegExp(r'font-weight\s*:\s*(bold|[6-9]00)').hasMatch(style)) add('bold', true);
    if (style.contains('font-style: italic') || style.contains('font-style:italic')) add('italic', true);

    final isList = tag == 'ul' || tag == 'ol';
    final isBlock = isList || const {'p', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'li', 'blockquote', 'pre'}.contains(tag);
    if (!isBlock) {
      for (final ch in node.nodes) {
        walk(ch, inl2, block, listKind, depth);
      }
      return;
    }
    if (isList) {
      if (open) endLine(block);
      final kind = tag == 'ol' ? 'ordered' : (node.classes.contains('px-check') ? 'check' : 'bullet');
      for (final ch in node.nodes) {
        walk(ch, inl2, block, kind, depth + 1);
      }
      if (open) endLine(block);
      return;
    }
    var b2 = block;
    switch (tag) {
      case 'h1':
        b2 = {'header': 1};
      case 'h2':
        b2 = {'header': 2};
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        b2 = {'header': 3};
      case 'blockquote':
        b2 = {'blockquote': true};
      case 'pre':
        b2 = {'code-block': true};
      case 'li':
        b2 = {
          'list': listKind == 'check' ? (node.classes.contains('done') || node.attributes['data-checked'] == 'true' ? 'checked' : 'unchecked') : listKind,
          if (depth > 1) 'indent': depth - 1,
        };
    }
    if (open) endLine(block);
    final before = lines.length;
    for (final ch in node.nodes) {
      walk(ch, inl2, b2, listKind, depth);
    }
    // A block that held nothing is still a line (an empty paragraph).
    if (open || lines.length == before) endLine(b2);
  }

  final frag = html_parser.parseFragment(html);
  for (final n in frag.nodes) {
    walk(n, const {}, const {}, 'bullet', 0);
  }
  if (open) endLine(const {});
  // No trailing empty lines.
  while (lines.isNotEmpty && lines.last.isEmpty && lines.last.block.isEmpty) {
    lines.removeLast();
  }
  return lines;
}

// ── Lines → HTML ───────────────────────────────────────────────────────────

String _esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

String _inlineHtml(List<NoteSeg> segs) {
  final b = StringBuffer();
  for (final s in segs) {
    if (s.photo != null) {
      b.write('<img data-f="${_esc(s.photo!)}" alt="">');
      continue;
    }
    var t = _esc(s.text);
    final a = s.attrs;
    if (a['strike'] == true) t = '<s>$t</s>';
    if (a['underline'] == true) t = '<u>$t</u>';
    if (a['italic'] == true) t = '<i>$t</i>';
    if (a['bold'] == true) t = '<b>$t</b>';
    final link = a['link'];
    if (link is String && link.isNotEmpty) t = '<a href="${_esc(link)}">$t</a>';
    b.write(t);
  }
  return b.toString();
}

String noteLinesToHtml(List<NoteLine> lines) {
  final b = StringBuffer();
  String? openList;
  void close() {
    if (openList != null) b.write(openList == 'ol' ? '</ol>' : '</ul>');
    openList = null;
  }

  for (final l in lines) {
    final inner = _inlineHtml(l.segs);
    final list = l.block['list'];
    if (list is String) {
      final want = list == 'ordered' ? 'ol' : (list == 'bullet' ? 'ul' : 'check');
      if (openList != want) {
        close();
        b.write(want == 'ol' ? '<ol>' : (want == 'ul' ? '<ul>' : '<ul class="px-check">'));
        openList = want;
      }
      b.write(list == 'checked' ? '<li class="done">' : '<li>');
      b.write(inner.isEmpty ? '<br>' : inner);
      b.write('</li>');
      continue;
    }
    close();
    final h = l.block['header'];
    final body = inner.isEmpty ? '<br>' : inner;
    if (h is int && h >= 1 && h <= 3) {
      b.write('<h$h>$body</h$h>');
    } else if (l.block['blockquote'] == true) {
      b.write('<blockquote>$body</blockquote>');
    } else if (l.block['code-block'] == true) {
      b.write('<pre>$body</pre>');
    } else {
      b.write('<div>$body</div>');
    }
  }
  close();
  return b.toString();
}

String noteLinesToText(List<NoteLine> lines) => lines.where((l) => l.segs.every((s) => s.photo == null)).map((l) => l.text).join('\n').trim();

// ── Lines ↔ Quill ──────────────────────────────────────────────────────────

Delta noteLinesToDelta(List<NoteLine> lines) {
  final d = Delta();
  for (final l in lines) {
    final photo = l.segs.where((s) => s.photo != null).firstOrNull;
    if (photo != null) {
      d.insert({'image': 'pxnote:${photo.photo}'});
      d.insert('\n');
      continue;
    }
    for (final s in l.segs) {
      if (s.text.isEmpty) continue;
      final a = {for (final e in s.attrs.entries) if (_inlineKeys.contains(e.key)) e.key: e.value};
      d.insert(s.text, a.isEmpty ? null : a);
    }
    final blk = {for (final e in l.block.entries) if (_blockKeys.contains(e.key)) e.key: e.value};
    d.insert('\n', blk.isEmpty ? null : blk);
  }
  if (d.isEmpty) d.insert('\n');
  return d;
}

List<NoteLine> noteLinesFromDelta(Delta d) {
  final lines = <NoteLine>[];
  var cur = <NoteSeg>[];
  for (final op in d.toList()) {
    if (!op.isInsert) continue;
    final data = op.data;
    final attrs = op.attributes ?? const <String, dynamic>{};
    if (data is Map) {
      final img = data['image'];
      if (img is String && img.startsWith('pxnote:')) cur.add(NoteSeg.photo(img.substring(7)));
      continue;
    }
    final s = data as String;
    final parts = s.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].isNotEmpty) cur.add(NoteSeg(parts[i], {for (final e in attrs.entries) if (_inlineKeys.contains(e.key)) e.key: e.value}));
      if (i < parts.length - 1) {
        lines.add(NoteLine(cur, {for (final e in attrs.entries) if (_blockKeys.contains(e.key)) e.key: e.value}));
        cur = <NoteSeg>[];
      }
    }
  }
  if (cur.isNotEmpty) lines.add(NoteLine(cur));
  while (lines.isNotEmpty && lines.last.isEmpty && lines.last.block.isEmpty) {
    lines.removeLast();
  }
  return lines;
}

/// A note from before titles had their own field: its first line with words
/// becomes the title; the rest stays as the body.
({String title, List<NoteLine> body}) noteSplitLegacy(String html) {
  final lines = noteLinesFromHtml(html);
  final i = lines.indexWhere((l) => l.text.trim().isNotEmpty);
  if (i < 0) return (title: '', body: lines);
  final title = lines[i].text.trim();
  final body = [...lines.sublist(0, i), ...lines.sublist(i + 1)];
  while (body.isNotEmpty && body.first.isEmpty && body.first.block.isEmpty) {
    body.removeAt(0);
  }
  return (title: title.length > 200 ? title.substring(0, 200) : title, body: body);
}
