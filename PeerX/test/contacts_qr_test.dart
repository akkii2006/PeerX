import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/wallet/contacts_qr.dart';

void main() {
  List<MovedContact> sample(int n) => [
        for (var i = 0; i < n; i++)
          MovedContact(i.toRadixString(16).padLeft(32, '0'), 'KEY${i}abcdefghijklmnopqrstuvwxyz0123456789ABCDEF==', 'Friend $i'),
      ];

  test('contacts become a few QR frames and come back in any order', () {
    final list = sample(60);
    final frames = buildContactFrames(list);
    expect(frames.length, greaterThan(1));
    expect(frames.every((f) => f.length < 700), true); // small enough to scan
    final parts = <int, String>{};
    int? total;
    for (final f in frames.reversed) {
      final p = parseContactFrame(f)!;
      parts[p.index] = p.data;
      total = p.total;
    }
    final back = assembleContacts(parts, total!)!;
    expect(back.length, 60);
    expect(back[7].deviceId, list[7].deviceId);
    expect(back[7].publicKey, list[7].publicKey);
    expect(back[7].name, 'Friend 7');
  });

  test('a missing frame, or junk, gives nothing', () {
    final frames = buildContactFrames(sample(60));
    final parts = <int, String>{};
    int? total;
    for (final f in frames.skip(1)) {
      final p = parseContactFrame(f)!;
      parts[p.index] = p.data;
      total = p.total;
    }
    expect(assembleContacts(parts, total!), isNull);
    expect(parseContactFrame('hello'), isNull);
    expect(parseContactFrame('${contactsPrefix}abc:9/3:xx'), isNull);
    expect(parseContactFrame('${contactsPrefix}abc:1/999:xx'), isNull);
  });

  test('contacts with a bad ID are skipped', () {
    final frames = buildContactFrames([const MovedContact('not-an-id', 'k', 'x'), MovedContact('a' * 32, 'k', 'ok')]);
    final parts = {for (final f in frames) parseContactFrame(f)!.index: parseContactFrame(f)!.data};
    final back = assembleContacts(parts, frames.length)!;
    expect(back.length, 1);
    expect(back.first.name, 'ok');
  });

  test('no contacts still makes one valid frame', () {
    final frames = buildContactFrames(const []);
    expect(frames.length, 1);
    final p = parseContactFrame(frames.first)!;
    expect(assembleContacts({p.index: p.data}, p.total), isEmpty);
  });
}
