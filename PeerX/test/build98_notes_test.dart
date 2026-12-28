// Build 98: Notes with their own editor, title, Recently Deleted, swipes,
// drag to select, and both versions kept when edited in two places.
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/cloud/cloud_apps.dart';
import 'package:peerx/core/cloud/cloud_records.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/features/cloud_apps/notes_pages.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    AppPrefs.instance.load();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 9)));
    final dir = Directory.systemTemp.createTempSync('notes');
    CloudRecords.dir = () async => dir;
    await CloudApps.notes.forget();
    for (final ch in ['plugins.it_nomads.com/flutter_secure_storage', 'plugins.flutter.io/local_auth']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(ch), (call) async => null);
    }
  });

  Future<void> settle(WidgetTester t, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Widget app(Widget w, [Brightness b = Brightness.light]) => MaterialApp(theme: buildPxTheme(b, Colors.blue), home: w);

  testWidgets('a new note: title, then the note; saved as the website reads it', (t) async {
    await t.pumpWidget(app(const NotePage(id: 'n1')));
    await settle(t);
    await t.enterText(find.byKey(const ValueKey('note-title')), 'Groceries');
    final q = t.widget<QuillEditor>(find.byType(QuillEditor)).controller;
    q.replaceText(0, 0, 'Milk\nEggs', null);
    q.formatText(0, 4, Attribute.unchecked);
    await settle(t, 30);
    expect(find.byKey(const ValueKey('note-done')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('note-done')));
    await settle(t, 20);
    final j = CloudApps.notes.items['n1']!;
    expect(j['ti'], 'Groceries');
    expect(j['html'], '<ul class="px-check"><li>Milk</li></ul><div>Eggs</div>');
    expect(Note(j).title, 'Groceries');
    expect(Note(j).preview, 'Milk Eggs');
    expect(find.byKey(const ValueKey('note-more')), findsOneWidget); // keyboard away
    expect(t.takeException(), isNull);
  });

  testWidgets('an older note opens with its first line as the title', (t) async {
    await t.runAsync(() => CloudApps.notes.put({'id': 'old', 'html': '<div>Trip ideas</div><div>Goa in <b>March</b></div>', 'text': 'Trip ideas\nGoa in March'}));
    await t.pumpWidget(app(const NotePage(id: 'old')));
    await settle(t);
    expect(find.text('Trip ideas'), findsOneWidget);
    final q = t.widget<QuillEditor>(find.byType(QuillEditor)).controller;
    expect(q.document.toPlainText(), 'Goa in March\n');
    expect(t.takeException(), isNull);
  });

  testWidgets('list: groups, swipe to delete, Recently Deleted, recover; drag selects', (t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => CloudApps.notes.put({'id': 'n$i', 'ti': 'Note $i', 'html': '<div>body $i</div>', 'text': 'body $i'}));
    }
    await t.pumpWidget(app(const Scaffold(body: NotesHome(header: SizedBox()))));
    await settle(t);
    expect(find.text('Today'), findsOneWidget);
    // Swipe left on one: to Recently Deleted.
    await t.drag(find.text('Note 3'), const Offset(-500, 0));
    await settle(t, 20);
    expect(Note(CloudApps.notes.items['n3']!).deleted, true);
    expect(find.text('Note 3'), findsNothing);
    await t.tap(find.byKey(const ValueKey('notes-bin')));
    await settle(t);
    expect(find.text('Note 3'), findsOneWidget);
    await t.drag(find.text('Note 3'), const Offset(500, 0)); // recover
    await settle(t, 20);
    expect(Note(CloudApps.notes.items['n3']!).deleted, false);
    // Hold one and drag down: the ones passed are picked.
    final g = await t.startGesture(t.getCenter(find.text('Note 5')));
    await t.pump(const Duration(milliseconds: 700));
    await g.moveTo(t.getCenter(find.text('Note 2')));
    await t.pump();
    await g.up();
    await settle(t);
    expect(find.text('3 selected'), findsOneWidget); // Note 3 came back on top: 5, 4, 2
    expect(t.takeException(), isNull);
  });

  testWidgets('grid view and dark mode', (t) async {
    AppPrefs.instance.set('notesGrid', true);
    await t.runAsync(() => CloudApps.notes.put({'id': 'g', 'ti': 'Grid', 'html': '<div>hello</div>', 'text': 'hello', 'lock': true}));
    await t.pumpWidget(app(const Scaffold(body: NotesHome(header: SizedBox())), Brightness.dark));
    await settle(t);
    expect(find.text('Grid'), findsOneWidget);
    expect(find.text('hello'), findsNothing); // locked: nothing of it shows
    expect(t.takeException(), isNull);
  });

  test('edited here and elsewhere: theirs keeps the note, mine becomes a copy', () {
    final copy = Note.conflictCopy({'id': 'a', 'ti': 'Plan', 'html': '<div>mine</div>', 'u': 5, 'b': 1}, {'id': 'a', 'ti': 'Plan', 'html': '<div>theirs</div>', 'u': 4});
    expect(copy!['ti'], 'Plan (copy)');
    expect(copy['id'], isNot('a'));
    expect(Note.conflictCopy({'id': 'a', 'ti': 'P', 'html': 'x'}, {'id': 'a', 'ti': 'P', 'html': 'x'}), isNull);
  });
}
