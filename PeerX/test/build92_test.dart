// Build 92: PeerX Mail fixes and the new classic look. Sending really sends
// after Undo time, swipes follow the folder, the spam filter, suggestions,
// rich text, main address, the reading view.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:enough_mail/enough_mail.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/mail/mail_box.dart';
import 'package:peerx/core/mail/mail_service.dart';
import 'package:peerx/core/mail/mail_spam.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/features/mail/mail_compose.dart';
import 'package:peerx/features/mail/mail_home.dart';
import 'package:peerx/features/mail/mail_thread.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List b(String s) => Uint8List.fromList(utf8.encode(s.replaceAll('\n', '\r\n')));

MimeMessage mime(String s) => MimeMessage.parseFromData(b(s));

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    AppPrefs.instance.load();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 3)));
  });

  late Directory dir;
  Future<void> ready() async {
    dir = await Directory.systemTemp.createTemp('mail92');
    final s = MailService.instance;
    s.box = MailBox(dir, List.filled(32, 7));
    s.status = MailStatus.ready;
    s.addresses = [const MailAddr('akhil', 'mail', ''), const MailAddr('work', 'mail', '')];
    s.aliases = [];
    await s.setMainInbox('akhil');
    await s.setSendFrom('akhil');
  }

  Future<void> add(String id, String raw, {String folder = 'inbox', String kind = 'in', int? date}) async {
    final m = parseMail(b(raw), id: id, folder: folder, kind: kind, rcpt: 'akhil@peerx.win', fallbackDate: date);
    await MailService.instance.box!.add(m, b(raw));
  }

  Widget app(Widget home, {Brightness br = Brightness.light}) => MaterialApp(theme: buildPxTheme(br, Colors.blue), home: home);

  group('defaults', () {
    test('images load by default; main address sets inbox and send-from', () async {
      await ready();
      final s = MailService.instance;
      expect(s.loadImages, isTrue);
      await s.makeMain('work');
      expect(s.mainInbox, 'work');
      expect(s.sendFrom, 'work');
    });

    test('the Mail tab is remembered for the next start, and forgotten on log out', () async {
      await ready();
      final s = MailService.instance;
      await s.setInBottomBar(true);
      expect(MailService.tabRemembered, isTrue);
      await s.setInBottomBar(false);
      expect(MailService.tabRemembered, isFalse);
      await s.setInBottomBar(true);
      await s.loggedOut();
      await Future<void>.delayed(Duration.zero);
      expect(MailService.tabRemembered, isFalse);
    });

    test('unread counts from the phone before the server answers, plus mail waiting there', () async {
      await ready();
      final s = MailService.instance;
      await add('u1', 'From: A <a@x.com>\nTo: akhil@peerx.win\nSubject: One\nMessage-ID: <u1@x.com>\n\nhi\n');
      await s.setInBottomBar(true);
      expect(s.unreadTotal, 1);
      s.waitingCount = 2;
      expect(s.unreadTotal, 3, reason: 'mail still on the server counts too');
      s.waitingCount = 0;
      s.status = MailStatus.off; // just started: no answer yet
      expect(s.unreadTotal, 1);
      s.status = MailStatus.ready;
    });
  });

  group('spam filter', () {
    final f = SpamFilter(() => '{}', (_) async {});

    test('clean mail passes', () {
      final r = f.check(mime('From: Asha <asha@gmail.com>\nSubject: Dinner\n\nAre we still on for Friday?\n'), fromAddr: 'asha@gmail.com', unverified: false, text: 'Are we still on for Friday?');
      expect(r.score, lessThan(SpamFilter.threshold));
    });

    test('lookalike domains, fake names, failed checks, links that lie, risky files', () {
      expect(SpamFilter.lookalike('paypa1.com'), isTrue);
      expect(SpamFilter.lookalike('apple-id-secure.com'), isTrue);
      expect(SpamFilter.lookalike('paypal.com'), isFalse);
      expect(SpamFilter.lookalike('gmail.com'), isFalse);
      final r = f.check(mime('From: "support@paypal.com" <x@paypa1.com>\nSubject: Account suspended\n\nverify your account\n'), fromAddr: 'x@paypa1.com', unverified: false, text: 'verify your account');
      expect(r.score, greaterThanOrEqualTo(SpamFilter.threshold));
      expect(r.why, contains('The name shows a different address'));
      final link = f.check(
        mime('From: Bank <a@bank.com>\nSubject: Hi\nContent-Type: text/html\n\n<a href="https://evil.ru/x">https://bank.com/login</a>\n'),
        fromAddr: 'a@bank.com',
        unverified: true,
        text: 'https://bank.com/login',
      );
      expect(link.why, contains('A link goes somewhere other than it says'));
      expect(link.score, greaterThanOrEqualTo(SpamFilter.threshold));
      final file = f.check(
        mime('From: A <a@b.com>\nSubject: Invoice\nContent-Type: multipart/mixed; boundary=x\n\n--x\nContent-Type: text/plain\n\nsee file\n--x\nContent-Type: application/octet-stream\nContent-Disposition: attachment; filename="invoice.exe"\n\nAAAA\n--x--\n'),
        fromAddr: 'a@b.com',
        unverified: false,
        text: 'see file',
      );
      expect(file.why, contains('It has a risky attachment'));
    });

    test('learns from Spam and Not spam', () async {
      var store = '{}';
      final g = SpamFilter(() => store, (v) async => store = v);
      for (var i = 0; i < 6; i++) {
        await g.learn('cheap watches replica discount $i', spam: true);
        await g.learn('lunch tomorrow with the team $i', spam: false);
      }
      expect(g.learned('cheap replica watches')!, greaterThan(0.9));
      expect(g.learned('team lunch tomorrow')!, lessThan(0.1));
      final again = SpamFilter(() => store, (_) async {});
      expect(again.learned('cheap replica watches')!, greaterThan(0.9), reason: 'kept on the phone');
    });

    test('incoming spam goes to Spam, but never from people I wrote to', () async {
      await ready();
      final s = MailService.instance;
      const bad = 'From: "support@paypal.com" <x@paypa1.com>\nTo: akhil@peerx.win\nSubject: Account suspended\nMessage-ID: <s1@x.com>\n\nverify your account now\n';
      final m = parseMail(b(bad), id: 's1', folder: 'inbox', kind: 'in', rcpt: 'akhil@peerx.win');
      expect(s.debugIsSpam(m, b(bad)), isTrue);
      await add('me1', 'From: akhil@peerx.win\nTo: x@paypa1.com\nSubject: Hi\nMessage-ID: <me1@peerx.win>\n\nhello\n', folder: 'sent', kind: 'sent');
      expect(s.debugIsSpam(m, b(bad)), isFalse, reason: 'I emailed them');
    });
  });

  group('suggestions', () {
    test('ranked by how often and how lately; my own addresses left out', () async {
      await ready();
      final s = MailService.instance;
      final now = DateTime.now().millisecondsSinceEpoch;
      for (var i = 0; i < 3; i++) {
        await add('a$i', 'From: akhil@peerx.win\nTo: Asha <asha@gmail.com>\nSubject: A$i\nMessage-ID: <a$i@peerx.win>\n\nx\n', folder: 'sent', kind: 'sent', date: now - i * 1000);
      }
      await add('b0', 'From: akhil@peerx.win\nTo: Bob <bob@gmail.com>\nSubject: B\nMessage-ID: <b0@peerx.win>\n\nx\n', folder: 'sent', kind: 'sent', date: now);
      await add('c0', 'From: Old <old@gmail.com>\nTo: akhil@peerx.win\nSubject: C\nMessage-ID: <c0@x.com>\n\nx\n', date: now - 200 * 86400000);
      final all = s.suggestions('');
      expect(all.first, 'Asha <asha@gmail.com>');
      expect(all, contains('Bob <bob@gmail.com>'));
      expect(all.any((x) => x.contains('peerx.win')), isFalse);
      expect(s.suggestions('bo'), ['Bob <bob@gmail.com>']);
      expect(s.suggestions('', skip: {'asha@gmail.com'}).first, 'Bob <bob@gmail.com>');
    });

    testWidgets('shown as soon as To is tapped; tapping one adds a chip', (t) async {
      await t.runAsync(() async {
        await ready();
        await add('a1', 'From: akhil@peerx.win\nTo: Asha <asha@gmail.com>\nSubject: A\nMessage-ID: <a1@peerx.win>\n\nx\n', folder: 'sent', kind: 'sent');
      });
      await t.pumpWidget(app(const MailComposePage()));
      await t.pump();
      expect(find.byKey(const ValueKey('mail-suggest-asha@gmail.com')), findsNothing);
      await t.tap(find.byKey(const ValueKey('mail-compose-to')));
      await t.pump();
      expect(find.byKey(const ValueKey('mail-suggest-asha@gmail.com')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('mail-suggest-asha@gmail.com')));
      await t.pump();
      expect(find.text('Asha'), findsWidgets);
      expect(find.byKey(const ValueKey('mail-suggest-asha@gmail.com')), findsNothing, reason: 'already added');
    });
  });

  group('sending', () {
    testWidgets('Send really sends after the Undo time, and the draft goes', (t) async {
      await t.runAsync(ready);
      final sent = <MailDraft>[];
      debugSend = (d) async {
        sent.add(d);
        await MailService.instance.dropDraft(d.id);
        return null;
      };
      addTearDown(() => debugSend = null);
      await SettingsService().putString('mail_spam_hint', '1');
      await t.pumpWidget(app(Builder(builder: (context) => CupertinoButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MailComposePage())), child: const Text('go')))));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('mail-compose-to')), 'friend@gmail.com,');
      await t.enterText(find.byKey(const ValueKey('mail-compose-subject')), 'Hello');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('mail-compose-send')));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('mail-undo-send')), findsOneWidget);
      expect(sent, isEmpty);
      await t.pump(const Duration(seconds: 5));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump();
      expect(sent.single.subject, 'Hello');
      expect(sent.single.to, ['friend@gmail.com']);
      expect(find.byKey(const ValueKey('mail-undo-send')), findsNothing);
      expect(MailService.instance.drafts, isEmpty);
    });

    testWidgets('Undo stops it and opens it again', (t) async {
      await t.runAsync(ready);
      final sent = <MailDraft>[];
      debugSend = (d) async {
        sent.add(d);
        return null;
      };
      addTearDown(() => debugSend = null);
      await SettingsService().putString('mail_spam_hint', '1');
      await t.pumpWidget(app(const Scaffold(body: SizedBox())));
      final nav = t.state<NavigatorState>(find.byType(Navigator));
      sendWithUndo(nav, MailDraft(id: '1', from: 'akhil@peerx.win', to: ['a@b.com'], subject: 'S'), send: debugSend);
      await t.pump();
      await t.tap(find.byKey(const ValueKey('mail-undo-send')));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 6));
      expect(sent, isEmpty);
      expect(find.byType(MailComposePage), findsOneWidget);
    });

    test('formatted mail goes out as HTML and plain text, with the quote', () async {
      await ready();
      final d = MailDraft(
        from: 'akhil@peerx.win',
        to: ['a@b.com'],
        subject: 'Hi',
        html: '<div><b>Bold</b> and <span style="color:#ff3b30">red</span></div><ul><li>one</li></ul>',
        quote: '<div class="px-quote">On Mon, A wrote:<blockquote type="cite">Earlier</blockquote></div>',
      );
      final raw = await MailService.instance.build(d);
      final m = MimeMessage.parseFromData(raw);
      final html = m.decodeTextHtmlPart()!;
      expect(html, contains('<b>Bold</b>'));
      expect(html, contains('px-quote'));
      final plain = m.decodeTextPlainPart()!;
      expect(plain, contains('Bold and red'));
      expect(plain, contains('• one'));
      expect(plain, contains('Earlier'));
      expect(plain, isNot(contains('<')));
      // Drafts keep the formatting.
      final back = MailDraft.fromJson(jsonDecode(jsonEncode(d.toJson())) as Map<String, dynamic>);
      expect(back.html, d.html);
      expect(back.quote, d.quote);
    });

    test('htmlToText keeps words apart and lists readable', () {
      expect(htmlToText('Hello <b>there</b>, <i>you</i>'), 'Hello there, you');
      expect(htmlToText('<table><tr><td>a</td><td>b</td></tr></table>'), 'a b');
      expect(htmlToText('<ol><li>x</li><li>y</li></ol>'), '• x\n• y');
    });
  });

  group('inbox', () {
    Future<void> two() async {
      await ready();
      await add('i1', 'From: Asha <asha@x.com>\nTo: akhil@peerx.win\nSubject: Dinner\nMessage-ID: <i1@x.com>\n\nFriday?\n');
      await add('r1', 'From: Ravi <ravi@x.com>\nTo: akhil@peerx.win\nSubject: Trip\nMessage-ID: <r1@x.com>\n\nPlans\n', folder: 'archive');
    }

    testWidgets('all six folders on one line, no scrolling', (t) async {
      await t.runAsync(two);
      await t.pumpWidget(app(const MailInbox(inTab: true)));
      await t.pump();
      for (final f in MailService.folders) {
        expect(find.byKey(ValueKey('mail-folder-$f')), findsOneWidget);
        final r = t.getRect(find.byKey(ValueKey('mail-folder-$f')));
        expect(r.right, lessThanOrEqualTo(800), reason: '$f fits on screen');
      }
      expect(find.descendant(of: find.byKey(const ValueKey('mail-folder-slide')), matching: find.byType(Scrollable)), findsNothing);
    });

    testWidgets('swipes follow the folder: Archive swipes back to Inbox, with their own colours', (t) async {
      await t.runAsync(two);
      await t.pumpWidget(app(const MailInbox(inTab: true)));
      await t.pump();
      // Inbox: left archives.
      await t.drag(find.text('Dinner'), const Offset(-600, 0));
      await t.pump();
      expect(find.byKey(const ValueKey('mail-swipe-left-archive')), findsOneWidget);
      await t.pump(const Duration(milliseconds: 500));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await t.pumpAndSettle();
      expect(MailService.instance.box!.msgs['i1']!.folder, 'archive');
      // Archive: left brings it back, not archive again.
      await t.tap(find.byKey(const ValueKey('mail-folder-archive')));
      await t.pumpAndSettle();
      await t.drag(find.text('Dinner'), const Offset(-600, 0));
      await t.pump();
      expect(find.byKey(const ValueKey('mail-swipe-left-inbox')), findsOneWidget);
      await t.pump(const Duration(milliseconds: 500));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await t.pumpAndSettle();
      expect(MailService.instance.box!.msgs['i1']!.folder, 'inbox');
      // Each pair has two different colours.
      for (final pair in [('archive', 'read'), ('inbox', 'read'), ('notspam', 'delete'), ('forever', 'restore')]) {
        expect(MailInbox.swipeColour(pair.$1), isNot(MailInbox.swipeColour(pair.$2)), reason: '$pair');
      }
    });

    testWidgets('long press selects; the bar acts on all picked', (t) async {
      await t.runAsync(two);
      await t.pumpWidget(app(const MailInbox(inTab: true)));
      await t.pump();
      await t.longPress(find.text('Dinner'));
      await t.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('mail-pick-archive')));
      // The mailbox writes to disk, step by step.
      for (var i = 0; i < 20; i++) {
        await t.pump();
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      }
      await t.pumpAndSettle();
      expect(MailService.instance.box!.msgs['i1']!.folder, 'archive');
      expect(find.text('1 selected'), findsNothing);
    });
  });

  group('reading', () {
    testWidgets('a long thread folds into "N more"; plain mail reads natively in dark mode', (t) async {
      await t.runAsync(() async {
        await ready();
        for (var i = 0; i < 5; i++) {
          await add('t$i', 'From: Asha <asha@x.com>\nTo: akhil@peerx.win\nSubject: Plans\nMessage-ID: <t$i@x.com>\n${i > 0 ? 'In-Reply-To: <t${i - 1}@x.com>\nReferences: <t${i - 1}@x.com>\n' : ''}\nMessage number $i\n',
              date: DateTime.now().millisecondsSinceEpoch - (5 - i) * 60000);
        }
      });
      final thread = MailService.instance.box!.msgs['t0']!.thread;
      await t.pumpWidget(app(MailThreadPage(thread: thread), br: Brightness.dark));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump();
      expect(find.text('Plans'), findsWidgets);
      expect(find.text('2 more'), findsOneWidget);
      expect(find.textContaining('Message number 4'), findsWidgets);
      expect(find.byType(MailHtml), findsNothing, reason: 'plain mail is drawn natively, no white box');
      await t.tap(find.byKey(const ValueKey('mail-thread-more-msgs')));
      await t.pump();
      expect(find.text('2 more'), findsNothing);
      expect(find.byKey(const ValueKey('mail-reply')), findsOneWidget);
      expect(find.byKey(const ValueKey('mail-forward')), findsOneWidget);
    });

    test('quoted history splits off plain mail', () {
      final (fresh, quoted) = debugSplitQuote('Sounds good!\n\nOn Mon, 1 Dec 2026, Asha wrote:\n> Friday?\n');
      expect(fresh, 'Sounds good!');
      expect(quoted, contains('> Friday?'));
    });
  });
}
