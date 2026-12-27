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

/// A tap on a link: it takes the tap as soon as the finger lifts, so the
/// bubble around it (which waits to see if a second tap follows) never holds
/// it back or swallows it.
class LinkTapRecognizer extends TapGestureRecognizer {
  LinkTapRecognizer({super.debugOwner});

  @override
  void handlePrimaryPointer(PointerEvent event) {
    super.handlePrimaryPointer(event);
    if (event is PointerUpEvent && state == GestureRecognizerState.possible) {
      resolve(GestureDisposition.accepted);
    }
  }
}

class _LinkifiedTextState extends State<LinkifiedText> {
  // Made again only when the text changes: a redraw while a tap is under way
  // must not throw its recognizer away.
  final _recognizers = <LinkTapRecognizer>[];
  List<LinkMatch> _links = const [];
  String? _for;

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  void _prepare() {
    if (_for == widget.text) return;
    _disposeRecognizers();
    _for = widget.text;
    _links = findLinks(widget.text);
    for (final l in _links) {
      _recognizers.add(LinkTapRecognizer(debugOwner: this)..onTap = () => _open(l.url));
    }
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
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not open link')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    _prepare();
    final links = _links;
    if (links.isEmpty) return Text(widget.text, style: widget.style);

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (var i = 0; i < links.length; i++) {
      final l = links[i];
      if (l.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, l.start)));
      }
      spans.add(TextSpan(
        text:       widget.text.substring(l.start, l.end),
        style:      widget.linkStyle,
        recognizer: _recognizers[i],
      ));
      cursor = l.end;
    }
    if (cursor < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(cursor)));
    }

    return Text.rich(TextSpan(style: widget.style, children: spans));
  }
}
