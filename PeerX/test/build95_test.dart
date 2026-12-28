// Build 95: PeerX Cloud and Mail on a computer. The phone side: reading a
// computer's sign-in code, and choosing how long it stays signed in.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/web/web_login.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/features/web/web_login_pages.dart';

void main() {
  test("a computer's code is read; anything else is not", () {
    const pub = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
    final l = WebLink.parse('pxweb:1:c:abcdefghijklmnopqrstuv:$pub')!;
    expect(l.kind, 'c');
    expect(l.mail, false);
    expect(l.pub.length, 32);
    expect(WebLink.parse('pxweb:1:m:abcdefghijklmnopqrstuv:$pub')!.mail, true);
    for (final bad in ['pxweb:2:c:abcdefghijklmnopqrstuv:$pub', 'pxweb:1:z:abcdefghijklmnopqrstuv:$pub', 'pxweb:1:c:short:$pub', 'pxweb:1:c:abcdefghijklmnopqrstuv:AAAA', 'https://peerx.win', 'peerx://add?id=x']) {
      expect(WebLink.parse(bad), isNull, reason: bad);
    }
  });

  testWidgets('how long: six choices, a day to start with, a note only for Forever', (t) async {
    (String, Duration?, bool)? picked;
    await t.pumpWidget(MaterialApp(
      theme: buildPxTheme(Brightness.light, Colors.blue),
      home: Builder(builder: (context) => TextButton(onPressed: () async => picked = await showModalBottomSheet<(String, Duration?, bool)>(context: context, isScrollControlled: true, builder: (_) => const WebApproveSheet(mail: true)), child: const Text('go'))),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    for (final s in ['5 min', '1 hour', '1 day', '1 week', '1 month', 'Forever']) {
      expect(find.text(s), findsOneWidget);
    }
    expect(find.textContaining('PeerX Mail'), findsOneWidget);
    expect(find.text('Only on your own computer'), findsNothing);
    await t.tap(find.byKey(const ValueKey('web-approve')));
    await t.pumpAndSettle();
    expect(picked!.$2, const Duration(days: 1));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.text('Forever'));
    await t.pumpAndSettle();
    expect(find.text('Only on your own computer'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('web-approve')));
    await t.pumpAndSettle();
    expect(picked!.$1, 'Forever');
    expect(picked!.$2, isNull);
  });
}
