import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class LinkMatch {
  final int    start;
  final int    end;
  final String url; // always has a scheme, ready to open
  const LinkMatch(this.start, this.end, this.url);
}

// http(s):// and www. links, plus bare domains on common endings
// (mistyoz.com, github.io/x). The lookbehind keeps emails and the middle of
// words from matching.
final _linkPattern = RegExp(
  r'(?<![@\w.\-/])'
  r'(?:(?:https?:\/\/|www\.)[^\s<>]+'
  r'|(?:[a-z0-9\-]+\.)+(?:com|org|net|io|in|co|dev|app|ai|me|edu|gov|info|xyz|ly|tv|gg|us|uk|so|to)\b(?:\/[^\s<>]*)?)',
  caseSensitive: false,
);

const _trailing = '.,!?;:\'"';

List<LinkMatch> findLinks(String text) {
  final out = <LinkMatch>[];
  for (final m in _linkPattern.allMatches(text)) {
    var raw = m.group(0)!;

    // Punctuation right after a link belongs to the sentence, not the URL.
    while (raw.isNotEmpty) {
      final last = raw[raw.length - 1];
      final unmatchedParen = last == ')' && !raw.contains('(');
      if (_trailing.contains(last) || unmatchedParen) {
        raw = raw.substring(0, raw.length - 1);
      } else {
        break;
      }
    }
    if (raw.isEmpty) continue;

    final hasScheme = raw.toLowerCase().startsWith('http://') ||
        raw.toLowerCase().startsWith('https://');
    out.add(LinkMatch(m.start, m.start + raw.length, hasScheme ? raw : 'https://$raw'));
  }
  return out;
}

/// Text where links can be tapped to open in the browser.
class LinkifiedText extends StatefulWidget {
  final String    text;
  final TextStyle style;
  final TextStyle linkStyle;

  const LinkifiedText({
    super.key,
    required this.text,
    required this.style,
    required this.linkStyle,
  });

  @override
  State<LinkifiedText> createState() => _LinkifiedTextState();
}

class _LinkifiedTextState extends State<LinkifiedText> {
  final _recognizers = <TapGestureRecognizer>[];

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  Future<void> _open(String url) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)
        .catchError((_) => false);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open link')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();

    final links = findLinks(widget.text);
    if (links.isEmpty) return Text(widget.text, style: widget.style);

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final l in links) {
      if (l.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, l.start)));
      }
      final recognizer = TapGestureRecognizer()..onTap = () => _open(l.url);
      _recognizers.add(recognizer);
      spans.add(TextSpan(
        text:       widget.text.substring(l.start, l.end),
        style:      widget.linkStyle,
        recognizer: recognizer,
      ));
      cursor = l.end;
    }
    if (cursor < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(cursor)));
    }

    return Text.rich(TextSpan(style: widget.style, children: spans));
  }
}
