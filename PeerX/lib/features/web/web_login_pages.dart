import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/cloud/cloud_api.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/mail/mail_service.dart';
import '../../core/web/web_login.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/page.dart';
import '../../design/widgets/overlays.dart';
import '../money/qr_scan_page.dart';

const _keeps = <(String, Duration?)>[
  ('5 min', Duration(minutes: 5)),
  ('1 hour', Duration(hours: 1)),
  ('1 day', Duration(days: 1)),
  ('1 week', Duration(days: 7)),
  ('1 month', Duration(days: 30)),
  ('Forever', null),
];

/// Opens the camera for a computer's sign-in code.
Future<void> scanWebLogin(BuildContext context) async {
  final raw = await Navigator.of(context).push<String>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const QrScanPage(hint: 'Point at the code on your computer')));
  if (raw == null || !context.mounted) return;
  final link = WebLink.parse(raw);
  if (link == null) {
    showToast(context, "That isn't a PeerX sign-in code");
    return;
  }
  await approveWebLogin(context, link);
}

/// A code copied from the computer's screen (instead of scanning).
Future<void> pasteWebCode(BuildContext context) async {
  var raw = (await Clipboard.getData('text/plain'))?.text?.trim() ?? '';
  if (!raw.toUpperCase().startsWith('PX-')) {
    if (!context.mounted) return;
    raw = (await showTextInput(context, title: 'Code', placeholder: 'PX-…', confirm: 'Next', maxLength: 80))?.trim() ?? '';
  }
  if (raw.isEmpty || !context.mounted) return;
  try {
    final link = await webLinkFromCode(raw, (pid) => CloudStore.instance.api.mailJson('GET', '/web/pub/$pid'));
    if (!context.mounted) return;
    if (link == null) {
      showToast(context, "That isn't a PeerX code");
      return;
    }
    await approveWebLogin(context, link);
  } on FormatException catch (e) {
    if (context.mounted) showToast(context, e.message);
  } on CloudError catch (e) {
    if (context.mounted) showToast(context, e.message);
  } catch (_) {
    if (context.mounted) showToast(context, "Can't reach PeerX Cloud");
  }
}

/// "Sign in on a computer?" with how long. Also from the PeerX scanner.
Future<void> approveWebLogin(BuildContext context, WebLink link) async {
  if (!CloudStore.instance.loggedIn) {
    showToast(context, 'Log in to PeerX Cloud first');
    return;
  }
  if (link.mail) {
    final s = MailService.instance;
    if (!s.setUp) {
      showToast(context, 'Set up PeerX Mail first');
      return;
    }
    if (s.mode != 'cloud') {
      final ok = await showConfirm(context, title: 'Keep mail in PeerX Cloud?', message: 'Mail on a computer needs your mail in PeerX Cloud.', confirm: 'Keep in Cloud');
      if (!ok || !context.mounted) return;
      final err = await s.setMode(true);
      if (!context.mounted) return;
      if (err != null) {
        showToast(context, err);
        return;
      }
    }
  }
  if (link.all) {
    // Every site: Mail comes along only if it's kept in PeerX Cloud.
    final s = MailService.instance;
    if (s.setUp && s.mode != 'cloud') {
      final ok = await showConfirm(context, title: 'Mail on the computer too?', message: 'Mail on a computer needs your mail in PeerX Cloud.', confirm: 'Keep in Cloud', cancel: 'Not now');
      if (!context.mounted) return;
      if (ok) {
        final err = await s.setMode(true);
        if (!context.mounted) return;
        if (err != null) showToast(context, err);
      }
    }
  }
  final keep = await showModalBottomSheet<(String, Duration?, bool)>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => WebApproveSheet(mail: link.mail, all: link.all),
  );
  if (keep == null || !context.mounted) return;
  final err = await WebLogin.approve(link, keep.$2, passwords: keep.$3);
  if (!context.mounted) return;
  if (err != null) {
    Haptics.warning();
    showToast(context, err);
  } else {
    Haptics.success();
    showToast(context, 'Signed in on your computer');
  }
}

class WebApproveSheet extends StatefulWidget {
  final bool mail;
  final bool all;
  const WebApproveSheet({required this.mail, this.all = false});
  @override
  State<WebApproveSheet> createState() => _WebApproveSheetState();
}

class _WebApproveSheetState extends State<WebApproveSheet> {
  int _pick = 2; // 1 day
  bool _passwords = false;

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final forever = _keeps[_pick].$2 == null;
    return Container(
      padding: EdgeInsets.fromLTRB(Space.xl, Space.m, Space.xl, MediaQuery.of(context).padding.bottom + Space.l),
      decoration: BoxDecoration(color: c.groupedBackground, borderRadius: const BorderRadius.vertical(top: Radius.circular(22))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 36, height: 5, decoration: BoxDecoration(color: c.tertiaryLabel, borderRadius: BorderRadius.circular(3))),
        const SizedBox(height: Space.l),
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: const LinearGradient(colors: [Color(0xFF5E5CE6), Color(0xFF0A84FF)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
          child: Icon(widget.mail ? CupertinoIcons.envelope_fill : CupertinoIcons.cloud_fill, color: Colors.white, size: 32),
        ),
        const SizedBox(height: Space.m),
        Text('Sign in to ${widget.all ? 'PeerX' : widget.mail ? 'PeerX Mail' : 'PeerX Cloud'}\non a computer?', textAlign: TextAlign.center, style: PxType.title3.copyWith(color: c.label, fontWeight: FontWeight.w700)),
        const SizedBox(height: Space.xl),
        Align(alignment: Alignment.centerLeft, child: Text('Stay signed in for', style: PxType.footnote.copyWith(color: c.secondaryLabel))),
        const SizedBox(height: Space.s),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < _keeps.length; i++)
            GestureDetector(
              key: ValueKey('web-keep-$i'),
              onTap: () {
                Haptics.tick();
                setState(() => _pick = i);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: (MediaQuery.of(context).size.width - Space.xl * 2 - 16) / 3,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: i == _pick ? c.accent : c.cell, borderRadius: BorderRadius.circular(12)),
                child: Text(_keeps[i].$1, style: PxType.subhead.copyWith(color: i == _pick ? c.onAccent : c.label, fontWeight: FontWeight.w600)),
              ),
            ),
        ]),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          child: forever
              ? Padding(padding: const EdgeInsets.only(top: Space.s), child: Text('Only on your own computer', style: PxType.footnote.copyWith(color: c.warning)))
              : const SizedBox(width: double.infinity),
        ),
        if (!widget.mail) ...[
          const SizedBox(height: Space.l),
          Container(
            decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 4),
            child: Row(children: [
              Expanded(child: Text('Include passwords', style: PxType.body.copyWith(color: c.label))),
              CupertinoSwitch(key: const ValueKey('web-passwords'), value: _passwords, onChanged: (v) => setState(() => _passwords = v)),
            ]),
          ),
        ],
        const SizedBox(height: Space.xl),
        PxButton('Sign in', key: const ValueKey('web-approve'), onPressed: () => Navigator.pop(context, (_keeps[_pick].$1, _keeps[_pick].$2, _passwords))),
        const SizedBox(height: Space.s),
        PxButton('Cancel', style: PxButtonStyle.plain, onPressed: () => Navigator.pop(context)),
      ]),
    );
  }
}

/// The computers signed in to Cloud or Mail, and signing in a new one.
class WebSessionsPage extends StatefulWidget {
  const WebSessionsPage({super.key});
  @override
  State<WebSessionsPage> createState() => _WebSessionsPageState();
}

class _WebSessionsPageState extends State<WebSessionsPage> {
  List<WebSession>? _list;
  String _err = '';
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await WebLogin.sessions();
      if (mounted) setState(() => (_list = l, _err = ''));
    } catch (_) {
      if (mounted) setState(() => _err = "Can't reach PeerX Cloud");
    }
  }

  String _ends(WebSession s) {
    if (s.until == 0) return 'Until you sign out';
    final left = DateTime.fromMillisecondsSinceEpoch(s.until).difference(DateTime.now());
    if (left.inMinutes < 1) return 'Ending';
    if (left.inMinutes < 60) return 'Ends in ${left.inMinutes} min';
    if (left.inHours < 48) return 'Ends in ${left.inHours} h';
    return 'Ends in ${left.inDays} days';
  }

  Future<void> _signOut(WebSession s) async {
    final ok = await showConfirm(context, title: 'Sign out this computer?', confirm: 'Sign out', destructive: true);
    if (!ok) return;
    try {
      await WebLogin.end(s.id);
    } catch (_) {
      if (mounted) showToast(context, "Can't reach PeerX Cloud");
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final list = _list;
    return PxListPage(title: 'Computers', children: [
      PxSection(children: [
        PxRow(
          key: const ValueKey('web-scan'),
          leading: PxRowIcon(CupertinoIcons.qrcode_viewfinder, c.accent),
          title: 'Sign in on a computer',
          accentTitle: true,
          onTap: () async {
            await scanWebLogin(context);
            await _load();
          },
        ),
        PxRow(
          key: const ValueKey('web-paste'),
          leading: PxRowIcon(CupertinoIcons.doc_on_clipboard, c.accent),
          title: 'Paste code',
          accentTitle: true,
          onTap: () async {
            await pasteWebCode(context);
            await _load();
          },
        ),
      ]),
      PxSection(
        header: 'Open peerx.win on your computer',
        children: [
          if (list == null && _err.isEmpty) const PxRow(title: '', trailing: CupertinoActivityIndicator()),
          if (_err.isNotEmpty) PxRow(title: _err),
          if (list != null && list.isEmpty) const PxRow(title: 'No computers'),
          for (final s in list ?? const <WebSession>[])
            PxRow(
              key: ValueKey('web-session-${s.id}'),
              leading: PxRowIcon(s.kind == 'm' ? CupertinoIcons.envelope_fill : CupertinoIcons.cloud_fill, s.kind == 'm' ? const Color(0xFF0A84FF) : const Color(0xFF5E5CE6)),
              title: s.label.isEmpty ? 'Computer' : s.label,
              subtitle: '${s.kind == 'm' ? 'Mail' : s.kind == 'a' ? 'Every site' : 'Cloud'} · ${_ends(s)}',
              trailing: Text('Sign out', style: PxType.subhead.copyWith(color: c.destructive)),
              onTap: () => _signOut(s),
            ),
        ],
      ),
      if ((list?.length ?? 0) > 1)
        PxSection(children: [
          PxRow(
            title: 'Sign out of all computers',
            destructive: true,
            onTap: () async {
              final ok = await showConfirm(context, title: 'Sign out of all computers?', confirm: 'Sign out', destructive: true);
              if (!ok) return;
              try {
                await WebLogin.endAll();
              } catch (_) {}
              await _load();
            },
          ),
        ]),
    ]);
  }
}
