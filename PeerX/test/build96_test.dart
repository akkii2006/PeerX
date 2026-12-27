// Build 96: Android kept logging people out of Cloud (and could lose the App
// Lock PIN): the secure stores used two different modes, and the plugin moved
// secrets from one to the other. Also: the PeerX logo on PeerX Mail's own
// email, and no unread dot on Cloud's envelope.
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/mail/mail_box.dart';
import 'package:peerx/core/mail/mail_service.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/features/mail/mail_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('every secure store says which Android store to use (the same one)', () {
    final bad = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (!lines[i].contains('FlutterSecureStorage(')) continue;
        final near = lines.skip(i).take(4).join('\n');
        if (!near.contains('pxAndroidSecure')) bad.add('${f.path}:${i + 1}');
      }
      if (lines.any((l) => l.contains('encryptedSharedPreferences:') && !f.path.endsWith('secure_options.dart'))) bad.add('${f.path}: its own Android options');
    }
    expect(bad, isEmpty);
  });

  group('Mail', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SettingsService().init();
      AppPrefs.instance.load();
      LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 3)));
      final s = MailService.instance;
      s.box = MailBox(await Directory.systemTemp.createTemp('m96'), List.filled(32, 7));
      s.status = MailStatus.ready;
      s.addresses = [const MailAddr('akhil', 'mail', '')];
    });
    Widget app(Widget w) => MaterialApp(theme: buildPxTheme(Brightness.light, Colors.blue), home: Scaffold(body: Center(child: w)));

    testWidgets("PeerX Mail's own email wears the PeerX logo; others their initial", (t) async {
      await t.pumpWidget(app(const MailAvatar(name: 'PeerX Mail', addr: 'hello@peerx.win')));
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('P'), findsNothing);
      await t.pumpWidget(app(const MailAvatar(name: 'Asha', addr: 'asha@x.com')));
      expect(find.byType(Image), findsNothing);
      expect(find.text('A'), findsOneWidget);
    });

    testWidgets("Cloud's envelope has no unread dot", (t) async {
      await t.runAsync(() => MailService.instance.welcome('akhil@peerx.win'));
      expect(MailService.instance.unreadTotal, 1);
      await t.pumpWidget(app(MailIconButton(onTap: () {})));
      expect(find.byType(Container), findsNothing, reason: 'just the envelope');
    });
  });
}
