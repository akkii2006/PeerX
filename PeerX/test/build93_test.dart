// Build 93: Mail polish. The welcome email, the time at the right edge, no
// repeated "More", plain menus, the Chats envelope before the server answers.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/mail/mail_box.dart';
import 'package:peerx/core/mail/mail_service.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/features/mail/mail_home.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List b(String s) => Uint8List.fromList(utf8.encode(s.replaceAll('\n', '\r\n')));

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    AppPrefs.instance.load();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 3)));
  });

  Future<void> ready() async {
    final dir = await Directory.systemTemp.createTemp('mail93');
    final s = MailService.instance;
    s.box = MailBox(dir, List.filled(32, 7));
    s.status = MailStatus.ready;
    s.addresses = [const MailAddr('akhil', 'mail', '')];
    s.aliases = [];
    await s.setMainInbox('akhil');
  }

  Widget app(Widget home) => MaterialApp(theme: buildPxTheme(Brightness.light, Colors.blue), home: home);

  test('a new address starts with a short welcome email, its address ready to copy', () async {
    await ready();
    final s = MailService.instance;
    await s.welcome('akhil@peerx.win');
    final m = s.box!.msgs.values.single;
    expect(m.subject, 'Welcome to PeerX Mail');
    expect(m.fromName, 'PeerX Mail');
    expect(m.folder, 'inbox');
    expect(m.read, isFalse);
    expect(m.text, contains('akhil@peerx.win'));
    expect(m.text, contains('private key'));
    expect(m.text, contains('as many addresses and aliases as you like'));
    expect(m.text, contains('end-to-end encrypted'));
    expect(m.text, contains('spam'));
    expect(m.text.toLowerCase(), isNot(contains('gmail')));
    final mime = await s.open(m.id);
    expect(mime!.decodeTextHtmlPart(), contains('href="peerx-copy:akhil@peerx.win"'));
  });

  testWidgets('the time sits at the right edge; picking shows no "More"', (t) async {
    await t.runAsync(() async {
      await ready();
      const raw = 'From: Akhil <a@x.com>\nTo: akhil@peerx.win\nSubject: Testing...\nMessage-ID: <t1@x.com>\n\nHello!!!\n';
      await MailService.instance.box!.add(parseMail(b(raw), id: 't1', folder: 'inbox', kind: 'in', rcpt: 'akhil@peerx.win'), b(raw));
    });
    await t.pumpWidget(app(const MailInbox(inTab: true)));
    await t.pump();
    final width = t.getSize(find.byType(MailInbox)).width;
    final time = t.getRect(find.byKey(const ValueKey('mail-row-time')));
    expect(time.right, closeTo(width - 16, 1));
    await t.longPress(find.text('Testing...'));
    await t.pumpAndSettle();
    expect(find.text('More'), findsNothing);
    expect(find.byKey(const ValueKey('mail-pick-archive')), findsOneWidget);
  });

  test('Chats keeps the envelope while Mail starts, if it was set up before', () async {
    await ready();
    final s = MailService.instance;
    await SettingsService().putString('mail_set_up', '1'); // set up last time
    s.status = MailStatus.off;
    expect(s.known, isTrue);
    s.status = MailStatus.ready;
  });
}
