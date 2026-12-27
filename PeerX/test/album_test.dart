import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/attachments/attachment.dart';

void main() {
  test('photos sent together carry an album ID', () {
    final info = AttachmentInfo(kind: 'image', name: 'a.jpg', mime: 'image/jpeg', size: 10, path: '/x/a.jpg', album: 'abc-123');
    final back = AttachmentInfo.fromRef(info.toRef())!;
    expect(back.album, 'abc-123');
    // A single photo has none, and older references still read.
    expect(AttachmentInfo.fromRef(AttachmentInfo(kind: 'image', name: 'a.jpg', mime: 'image/jpeg', size: 10, path: '/x/a.jpg').toRef())!.album, '');
  });

  test('the album ID travels in the file header and survives parsing', () {
    final data = Uint8List.fromList(List.generate(50, (i) => i));
    final framed = frameAttachment(kind: 'image', name: 'a.jpg', mime: 'image/jpeg', data: data, album: 'album-1');
    final parsed = parseAttachmentFrame(framed)!;
    expect(parsed.album, 'album-1');
    expect(parsed.name, 'a.jpg');
    expect(parseAttachmentFrame(frameAttachment(kind: 'image', name: 'a.jpg', mime: 'image/jpeg', data: data))!.album, '');
  });

  test('a strange album ID in a received file is ignored', () {
    final data = Uint8List.fromList([1, 2, 3]);
    final bad = frameAttachment(kind: 'image', name: 'a.jpg', mime: 'image/jpeg', data: data, album: 'has spaces & <tags>');
    expect(parseAttachmentFrame(bad)!.album, '');
    final long = frameAttachment(kind: 'image', name: 'a.jpg', mime: 'image/jpeg', data: data, album: 'x' * 80);
    expect(parseAttachmentFrame(long)!.album, '');
  });
}
