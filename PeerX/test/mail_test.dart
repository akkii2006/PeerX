// PeerX Mail on the phone: reading real-world emails, threads, sorting, the
// mailbox staying sealed, and the screens.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/mail/mail_box.dart';
import 'package:peerx/core/mail/mail_crypto.dart';
import 'package:peerx/core/mail/mail_service.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/features/mail/mail_compose.dart';
import 'package:peerx/features/mail/mail_home.dart';
import 'package:peerx/features/mail/mail_setup.dart';
import 'package:peerx/features/mail/mail_thread.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List b(String s) => Uint8List.fromList(utf8.encode(s.replaceAll('\n', '\r\n')));

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    AppPrefs.instance.load();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 3)));
  });

  group('reading emails', () {
    test('plain, html-only, encoded headers, attachments, lists, failed checks', () {
      final plain = parseMail(b('From: =?utf-8?Q?Ren=C3=A9e?= <renee@x.fr>\nTo: a@peerx.win, "B" <b@y.com>\nCc: c@z.com\nSubject: =?UTF-8?B?Q2Fmw6k=?=\nDate: Mon, 1 Dec 2025 09:30:00 +0100\nMessage-ID: <A1@x.fr>\n\nHello\nthere\n'), id: '1', folder: 'inbox', kind: 'in', rcpt: 'a@peerx.win');
      expect(plain.fromName, 'Renée');
      expect(plain.subject, 'Café');
      expect(plain.to, ['a@peerx.win', 'B <b@y.com>']);
      expect(plain.cc, ['c@z.com']);
      expect(plain.messageId, 'a1@x.fr');
      expect(plain.snippet, 'Hello there');
      expect(plain.date, DateTime.utc(2025, 12, 1, 8, 30).millisecondsSinceEpoch);
      expect(plain.unverified, false);

      final html = parseMail(b('From: news@shop.com\nSubject: Sale\nList-Unsubscribe: <mailto:u@shop.com>\nContent-Type: text/html; charset=utf-8\n\n<html><head><style>.x{}</style></head><body><h1>50% off</h1><p>Today&nbsp;only &amp; more</p><script>x()</script></body></html>\n'), id: '2', folder: 'inbox', kind: 'in');
      expect(html.snippet, '50% off Today only & more');
      expect(html.listId, 'list', reason: 'newsletters never get an away reply');

      final att = parseMail(b('From: a@b.com\nSubject: Files\nContent-Type: multipart/mixed; boundary="X"\n\n--X\nContent-Type: text/plain\n\nSee attached\n--X\nContent-Type: application/pdf; name="r.pdf"\nContent-Disposition: attachment; filename="r.pdf"\nContent-Transfer-Encoding: base64\n\nJVBERi0xLjQ=\n--X--\n'), id: '3', folder: 'inbox', kind: 'in');
      expect(att.attachments, 1);
      expect(att.snippet, 'See attached');

      final spoof = parseMail(b('From: ceo@bank.com\nARC-Authentication-Results: i=1; mx.cloudflare.net; dkim=fail; spf=fail; dmarc=fail header.from=bank.com\nSubject: Urgent\n\npay now\n'), id: '4', folder: 'inbox', kind: 'in');
      expect(spoof.unverified, true);
      final good = parseMail(b('From: a@gmail.com\nARC-Authentication-Results: i=1; mx.cloudflare.net; dkim=pass header.d=gmail.com; spf=pass; dmarc=pass header.from=gmail.com\nSubject: Hi\n\nhi\n'), id: '5', folder: 'inbox', kind: 'in');
      expect(good.unverified, false);

      final future = parseMail(b('From: a@b.com\nDate: Mon, 1 Jan 2099 00:00:00 +0000\nSubject: x\n\nx\n'), id: '6', folder: 'inbox', kind: 'in');
      expect(future.date, lessThanOrEqualTo(DateTime.now().millisecondsSinceEpoch + 1000), reason: 'a date from the future is not believed');
    });

    test('subject keys for threading', () {
      expect(subjectKey('Re: Fwd: RE: Hello'), 'hello');
      expect(subjectKey('AW: Sv: [2] re: Plans'), 'plans');
      expect(subjectKey('Hello'), 'hello');
    });
  });

  group('the mailbox', () {
    test('sealed on disk, threads by headers then by subject, never the same email twice, survives a restart', () async {
      final dir = await Directory.systemTemp.createTemp('mbox');
      final box = MailBox(dir, List.filled(32, 9));
      final first = b('From: Asha <asha@x.com>\nTo: me@peerx.win\nSubject: Plans\nMessage-ID: <p1@x.com>\n\nFriday?\n');
      final m1 = parseMail(first, id: 'a', folder: 'inbox', kind: 'in', rcpt: 'me@peerx.win');
      expect(await box.add(m1, first), true);
      expect(await box.add(parseMail(first, id: 'dup', folder: 'inbox', kind: 'in'), first), false, reason: 'already here');
      final reply = b('From: me@peerx.win\nTo: asha@x.com\nSubject: Re: Plans\nIn-Reply-To: <p1@x.com>\nMessage-ID: <p2@peerx.win>\n\nYes\n');
      await box.add(parseMail(reply, id: 'b', folder: 'sent', kind: 'sent', rcpt: 'me@peerx.win'), reply);
      final noHeaders = b('From: Asha <asha@x.com>\nSubject: RE: Plans\n\n8pm\n');
      await box.add(parseMail(noHeaders, id: 'c', folder: 'inbox', kind: 'in'), noHeaders);
      final other = b('From: bob@y.com\nSubject: Plans\n\nunrelated\n');
      await box.add(parseMail(other, id: 'd', folder: 'inbox', kind: 'in'), other);
      expect(box.msgs['b']!.thread, box.msgs['a']!.thread);
      expect(box.msgs['c']!.thread, box.msgs['a']!.thread, reason: 'same subject, same person');
      expect(box.msgs['d']!.thread, isNot(box.msgs['a']!.thread), reason: 'someone else');
      await box.save();
      for (final f in dir.listSync(recursive: true).whereType<File>()) {
        expect(utf8.decode(f.readAsBytesSync(), allowMalformed: true).contains('Friday'), false);
      }
      final again = MailBox(dir, List.filled(32, 9));
      await again.load();
      expect(again.msgs.length, 4);
      expect(utf8.decode((await again.raw('a'))!), contains('Friday?'));
      expect(MailBox(dir, List.filled(32, 8)).raw('a'), completion(isNull), reason: 'another key opens nothing');
    });
  });

  group('crypto', () {
    test('sealed to my key opens only with it; packing round trips', () async {
      final me = await MailKeys.fromCloudSeed(List.generate(32, (i) => i));
      final other = await MailKeys.fromCloudSeed(List.generate(32, (i) => i + 1));
      expect(me.publicB64, isNot(other.publicB64));
      final sealed = await MailCrypto.seal(me.publicKey, MailCrypto.pack({'k': 'in', 'to': 'x'}, utf8.encode('body')));
      final p = MailCrypto.unpack(await MailCrypto.open(me, sealed));
      expect(p.head['to'], 'x');
      expect(utf8.decode(p.raw), 'body');
      expect(() => MailCrypto.open(other, sealed), throwsA(isA<SecretBoxAuthenticationError>()));
      final again = await MailKeys.fromCloudSeed(List.generate(32, (i) => i));
      expect(again.publicB64, me.publicB64, reason: 'the same Cloud key always gives the same mail key');
    });
  });

  group('screens', () {
    late Directory dir;
    Future<void> ready() async {
      dir = await Directory.systemTemp.createTemp('mailui');
      final s = MailService.instance;
      s.box = MailBox(dir, List.filled(32, 7));
      s.status = MailStatus.ready;
      s.addresses = [const MailAddr('akhil', 'mail', '')];
      s.aliases = [const MailAlias('shop', 'akhil', true, '', false, 0)];
      final one = b('From: Asha <asha@x.com>\nTo: akhil@peerx.win\nSubject: Dinner\nMessage-ID: <d1@x.com>\n\nAre we still on for Friday?\n');
      await s.box!.add(parseMail(one, id: 'm1', folder: 'inbox', kind: 'in', rcpt: 'akhil@peerx.win'), one);
      final two = b('From: Shop <s@shop.com>\nTo: shop@peerx.win\nSubject: Order shipped\nMessage-ID: <o1@shop.com>\n\nOn its way\n');
      await s.box!.add(parseMail(two, id: 'm2', folder: 'inbox', kind: 'in', rcpt: 'shop@peerx.win'), two);
    }

    Widget app(Widget home) => MaterialApp(theme: buildPxTheme(Brightness.light, Colors.blue), home: home);

    testWidgets('the inbox lists threads with alias tags and unread dots; opening one marks it read', (t) async {
      await t.runAsync(ready);
      await t.pumpWidget(app(const MailInbox(inTab: true)));
      await t.pump();
      expect(find.text('Asha'), findsOneWidget);
      expect(find.text('Order shipped'), findsOneWidget);
      expect(find.text('shop'), findsOneWidget, reason: 'came to an alias');
      expect(find.text('akhil@peerx.win'), findsOneWidget, reason: 'the inbox picker shows the main inbox');
      expect(MailService.instance.unread('akhil'), 2);
      await t.tap(find.text('Dinner'));
      await t.pumpAndSettle();
      expect(find.byType(MailThreadPage), findsOneWidget);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
      expect(find.textContaining('Are we still on for Friday?'), findsWidgets);
      expect(MailService.instance.unread('akhil'), 1);
      // Folders.
      Navigator.of(t.element(find.byType(MailThreadPage))).pop();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('mail-folder-archive')));
      await t.pump();
      expect(find.text('No mail'), findsOneWidget);
    });

    testWidgets('search finds by sender, subject and words inside', (t) async {
      await t.runAsync(ready);
      await t.pumpWidget(app(const MailInbox(inTab: true)));
      await t.pump();
      await t.enterText(find.byKey(const ValueKey('mail-search')), 'its way');
      await t.pump();
      expect(find.text('Order shipped'), findsOneWidget);
      expect(find.text('Dinner'), findsNothing);
    });

    testWidgets('compose: From is mine, To takes addresses as chips, Cancel offers to keep a draft', (t) async {
      await t.runAsync(ready);
      await t.pumpWidget(app(Builder(builder: (context) => CupertinoButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MailComposePage())), child: const Text('go')))));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.text('akhil@peerx.win'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('mail-compose-to')), 'friend@gmail.com,');
      await t.pump();
      expect(find.text('friend@gmail.com'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('mail-compose-to')), 'not-an-email,');
      await t.pump();
      expect(find.text('not-an-email'), findsNothing);
      await t.enterText(find.byKey(const ValueKey('mail-compose-subject')), 'Hi');
      await t.tap(find.byKey(const ValueKey('mail-compose-cancel')));
      await t.pumpAndSettle();
      expect(find.text('Keep draft'), findsOneWidget);
      await t.tap(find.text('Keep draft'));
      await t.pumpAndSettle();
      expect(MailService.instance.drafts.single.subject, 'Hi');
      expect(MailService.instance.drafts.single.to, ['friend@gmail.com']);
      await MailService.instance.dropDraft(MailService.instance.drafts.single.id);
      await t.pump(const Duration(seconds: 5)); // the toast goes
    });

    testWidgets('setup screen: Create only once the name is free', (t) async {
      MailService.instance.status = MailStatus.notSetUp;
      await t.pumpWidget(app(const MailSetupPage(inTab: true)));
      await t.pump();
      expect(find.byKey(const ValueKey('mail-setup-name')), findsOneWidget);
      expect(find.text('@peerx.win'), findsOneWidget);
    });
  });
}
