import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_test/flutter_test.dart';

// A model of how the chat opens at the bottom: jump there repeatedly until
// the list stops growing, then keep following if content grows later (a photo
// finishing loading) until the person touches the screen.
void main() {
  testWidgets('repeating the jump reaches the very bottom of a long mixed list', (tester) async {
    final c = ScrollController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView.builder(
          controller: c,
          itemCount: 400,
          itemBuilder: (_, i) => SizedBox(
            height: i % 7 == 0 ? 260.0 : 40.0 + (i % 5) * 18,
            child: Text('message $i'),
          ),
        ),
      ),
    ));

    var last = -1.0;
    for (var i = 0; i < 14; i++) {
      await tester.pump();
      final max = c.position.maxScrollExtent;
      c.jumpTo(max);
      if (max == last && i >= 2) break;
      last = max;
    }
    await tester.pump();

    expect(c.position.maxScrollExtent - c.position.pixels, lessThan(1));
  });

  testWidgets('content that grows after opening is followed, until you scroll', (tester) async {
    final c = ScrollController();
    final lastHeight = ValueNotifier<double>(40); // like a photo before it loads
    var stick = true;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) {
            if (stick && c.hasClients) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (stick && c.hasClients) c.jumpTo(c.position.maxScrollExtent);
              });
            }
            return false;
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is UserScrollNotification && n.direction != ScrollDirection.idle) stick = false;
              return false;
            },
            child: ValueListenableBuilder<double>(
              valueListenable: lastHeight,
              builder: (_, h, __) => ListView.builder(
                controller: c,
                itemCount: 30,
                itemBuilder: (_, i) => SizedBox(height: i == 29 ? h : 60, child: Text('m$i')),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    c.jumpTo(c.position.maxScrollExtent);
    await tester.pump();
    expect(c.position.maxScrollExtent - c.position.pixels, lessThan(1));

    // The last message (a photo) finishes loading and gets much taller.
    lastHeight.value = 320;
    await tester.pump();
    await tester.pump();
    expect(c.position.maxScrollExtent - c.position.pixels, lessThan(1));

    // Once you scroll yourself, it stops following.
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pump();
    lastHeight.value = 600;
    await tester.pump();
    await tester.pump();
    expect(c.position.maxScrollExtent - c.position.pixels, greaterThan(100));
  });
}
