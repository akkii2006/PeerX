import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/cloud/note_format.dart';

void main() {
  test('website and older notes read right, and come back the same', () {
    const html = '<div>Shopping <b>list</b></div><ul class="px-check"><li class="done">Milk</li><li>Eggs</li></ul><div><br></div><h2>Later</h2><ol><li>One</li><li><i>Two</i></li></ol><blockquote>quote</blockquote><div><a href="https://x.com">link</a></div><div><img data-f="nf-1-a.jpg" alt=""></div>';
    final lines = noteLinesFromHtml(html);
    expect(lines.map((l) => l.text).toList(), ['Shopping list', 'Milk', 'Eggs', '', 'Later', 'One', 'Two', 'quote', 'link', '']);
    expect(lines[1].block['list'], 'checked');
    expect(lines[2].block['list'], 'unchecked');
    expect(lines[4].block['header'], 2);
    expect(lines[9].segs.single.photo, 'nf-1-a.jpg');
    final back = noteLinesToHtml(noteLinesFromDelta(noteLinesToDelta(lines)));
    expect(back, '<div>Shopping <b>list</b></div><ul class="px-check"><li class="done">Milk</li><li>Eggs</li></ul><div><br></div><h2>Later</h2><ol><li>One</li><li><i>Two</i></li></ol><blockquote>quote</blockquote><div><a href="https://x.com">link</a></div><div><img data-f="nf-1-a.jpg" alt=""></div>');
    // Quill takes it as a document.
    final doc = Document.fromDelta(noteLinesToDelta(lines));
    expect(doc.toPlainText().startsWith('Shopping list\nMilk\nEggs'), true);
  });

  test('a phone-written note (divs, brs, plain text) and an empty one', () {
    final l = noteLinesFromHtml('Hello<div>world</div><div><br></div><div>end</div>');
    expect(l.map((e) => e.text).toList(), ['Hello', 'world', '', 'end']);
    expect(noteLinesFromHtml(''), isEmpty);
    expect(Document.fromDelta(noteLinesToDelta(const [])).toPlainText(), '\n');
    expect(noteLinesToText(l), 'Hello\nworld\n\nend');
  });

  test('older notes: first line becomes the title', () {
    final s = noteSplitLegacy('<div><br></div><div>Trip ideas</div><div><br></div><div>Goa in <b>March</b></div>');
    expect(s.title, 'Trip ideas');
    expect(noteLinesToHtml(s.body), '<div>Goa in <b>March</b></div>');
  });

  test('text that looks like HTML stays text', () {
    final html = noteLinesToHtml([NoteLine([const NoteSeg('<script>x</script> & "q"')])]);
    expect(html, '<div>&lt;script&gt;x&lt;/script&gt; &amp; &quot;q&quot;</div>');
    expect(noteLinesFromHtml(html).single.text, '<script>x</script> & "q"');
  });
}
