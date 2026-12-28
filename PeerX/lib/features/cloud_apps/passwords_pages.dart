import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/auth/auth_store.dart';
import '../../core/auth/otp.dart';
import '../../core/cloud/cloud_apps.dart';
import '../../core/cloud/cloud_records.dart';
import '../../core/lock/app_lock.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';

Timer? _clipTimer;

/// Copies, and clears it from the clipboard after a minute (if unchanged).
void copySecret(BuildContext context, String value, String what) {
  Clipboard.setData(ClipboardData(text: value));
  Haptics.tick();
  showToast(context, '$what copied');
  _clipTimer?.cancel();
  _clipTimer = Timer(const Duration(seconds: 60), () async {
    final now = await Clipboard.getData('text/plain');
    if (now?.text == value) await Clipboard.setData(const ClipboardData(text: ''));
  });
}

/// Cloud › Passwords. Opens with Face ID / fingerprint / passcode.
class PasswordsHome extends StatefulWidget {
  final Widget header;
  final bool active;
  const PasswordsHome({super.key, required this.header, required this.active});
  @override
  State<PasswordsHome> createState() => _PasswordsHomeState();
}

class _PasswordsHomeState extends State<PasswordsHome> with WidgetsBindingObserver {
  bool _open = false;
  bool _asking = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.active) WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void didUpdateWidget(PasswordsHome old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _unlock();
    if (!widget.active && old.active) _lock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _lock();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lock();
    super.dispose();
  }

  void _lock() {
    if (!_open) return;
    AppLock.instance.secureScreen(false, key: 'pw');
    if (mounted) setState(() => _open = false);
  }

  Future<void> _unlock() async {
    if (_open || _asking) return;
    _asking = true;
    final ok = await confirmUnlessLocked('Open Passwords');
    _asking = false;
    if (!mounted || !ok) return;
    AppLock.instance.secureScreen(true, key: 'pw');
    setState(() => _open = true);
  }

  Future<void> _import() async {
    final r = await FilePicker.pickFiles(type: FileType.any, withData: true);
    final data = r?.files.firstOrNull?.bytes;
    if (data == null || !mounted) return;
    final rows = parsePasswordCsv(utf8.decode(data, allowMalformed: true));
    if (rows.isEmpty) {
      showToast(context, 'No passwords in that file');
      return;
    }
    final have = {for (final j in CloudApps.pw.items.values) '${Login(j).host}|${Login(j).user}|${Login(j).pass}'};
    var n = 0;
    for (final row in rows) {
      final l = Login({'id': '', ...row});
      if (!have.add('${l.host}|${l.user}|${l.pass}')) continue;
      await CloudApps.pw.put({'id': CloudRecords.newId(), ...row});
      n++;
    }
    if (mounted) showToast(context, n == 0 ? 'Nothing new' : 'Imported $n');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: PxTopBar(title: const Text('Passwords'), back: false, actions: [
        if (_open) ...[
          CupertinoButton(padding: const EdgeInsets.symmetric(horizontal: 6), onPressed: () => showActions(context, actions: [
                PxAction('Import from a file', _import),
                PxAction('Use for AutoFill', () async {
                  if (defaultTargetPlatform == TargetPlatform.android) {
                    await PasswordsShare.androidEnable();
                  } else {
                    await showConfirm(context, title: 'Use for AutoFill', message: 'Settings › General › AutoFill & Passwords › PeerX', confirm: 'OK', cancel: 'Close');
                  }
                }),
              ]), child: const Icon(CupertinoIcons.ellipsis_circle)),
          CupertinoButton(key: const ValueKey('pw-new'), padding: const EdgeInsets.only(right: Space.m, left: 4), onPressed: () => pushPage(context, const LoginEditPage(), fullscreen: true), child: const Icon(CupertinoIcons.add)),
        ],
      ]),
      body: !_open
          ? ListView(padding: const EdgeInsets.only(top: Space.m), children: [
              widget.header,
              const SizedBox(height: 80),
              Icon(CupertinoIcons.lock_fill, size: 52, color: c.tertiaryLabel),
              const SizedBox(height: Space.l),
              Center(child: PxButton('Unlock', key: const ValueKey('pw-unlock'), expand: false, onPressed: _unlock)),
            ])
          : ListenableBuilder(
              listenable: CloudApps.pw,
              builder: (context, _) {
                final all = [for (final j in CloudApps.pw.items.values) Login(j)]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
                final q = _query.toLowerCase();
                final list = q.isEmpty ? all : all.where((l) => l.title.toLowerCase().contains(q) || l.user.toLowerCase().contains(q) || l.host.contains(q)).toList();
                final reused = PasswordCheck.reused(all);
                final weak = all.where((l) => l.pass.isNotEmpty && PasswordCheck.weak(l.pass)).length;
                final risky = all.where((l) => reused.contains(l.pass)).length;
                return RefreshIndicator(
                  onRefresh: CloudApps.pw.sync,
                  child: ListView(padding: const EdgeInsets.only(top: Space.m, bottom: 120), children: [
                    widget.header,
                    Padding(padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.s), child: CupertinoSearchTextField(key: const ValueKey('pw-search'), onChanged: (v) => setState(() => _query = v))),
                    if (weak + risky > 0 && q.isEmpty)
                      Container(
                        margin: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.s),
                        padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 10),
                        decoration: BoxDecoration(color: c.warning.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
                        child: Row(children: [
                          Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 16, color: c.warning),
                          const SizedBox(width: 8),
                          Expanded(child: Text([if (weak > 0) '$weak weak', if (risky > 0) '$risky reused'].join(' · '), style: PxType.subhead.copyWith(color: c.warning, fontWeight: FontWeight.w600))),
                        ]),
                      ),
                    if (list.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 70),
                        child: Column(children: [
                          Icon(CupertinoIcons.lock_shield, size: 48, color: c.tertiaryLabel),
                          const SizedBox(height: Space.s),
                          Text(q.isEmpty ? 'No passwords' : 'Nothing found', style: PxType.body.copyWith(color: c.secondaryLabel)),
                        ]),
                      ),
                    if (list.isNotEmpty)
                      PxSection(children: [
                        for (final l in list)
                          PxRow(
                            key: ValueKey('pw-${l.id}'),
                            leading: _Badge(l.title),
                            title: l.title,
                            subtitle: l.user.isEmpty ? null : l.user,
                            trailing: PasswordCheck.weak(l.pass) || reused.contains(l.pass) ? Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 15, color: c.warning) : null,
                            chevron: true,
                            onTap: () => pushPage(context, LoginPage(id: l.id)),
                          ),
                      ]),
                  ]),
                );
              },
            ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String title;
  const _Badge(this.title);
  static const _cols = [Color(0xFF3D7BFF), Color(0xFF30D158), Color(0xFFFF9F0A), Color(0xFFFF375F), Color(0xFF5E5CE6), Color(0xFF64D2FF), Color(0xFFBF5AF2), Color(0xFFFF6B35)];
  @override
  Widget build(BuildContext context) {
    final col = _cols[title.toLowerCase().hashCode.abs() % _cols.length];
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: col.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8)),
      child: Text(title.isEmpty ? '?' : title.characters.first.toUpperCase(), style: TextStyle(color: col, fontWeight: FontWeight.w800)),
    );
  }
}

/// One login: copy, show, open, its code.
class LoginPage extends StatefulWidget {
  final String id;
  const LoginPage({super.key, required this.id});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  bool _show = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: Listenable.merge([CloudApps.pw, AuthStore.instance]),
      builder: (context, _) {
        final j = CloudApps.pw.items[widget.id];
        if (j == null) return const PxListPage(title: '', children: []);
        final l = Login(j);
        final otp = AuthStore.instance.accounts.where((a) => a.id == l.authId).firstOrNull;
        final reused = PasswordCheck.reused([for (final x in CloudApps.pw.items.values) Login(x)]).contains(l.pass);
        return PxListPage(
          title: l.title,
          actions: [CupertinoButton(padding: const EdgeInsets.only(right: Space.m), onPressed: () => pushPage(context, LoginEditPage(id: l.id), fullscreen: true), child: const Text('Edit'))],
          children: [
            PxSection(children: [
              if (l.user.isNotEmpty) PxRow(key: const ValueKey('pw-user'), title: 'Username', value: l.user, onTap: () => copySecret(context, l.user, 'Username')),
              PxRow(
                key: const ValueKey('pw-pass'),
                title: 'Password',
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(_show ? l.pass : '••••••••••', style: PxType.body.copyWith(color: c.secondaryLabel, fontFamily: _show ? 'monospace' : null)),
                  CupertinoButton(padding: const EdgeInsets.only(left: 8), minSize: 28, onPressed: () => setState(() => _show = !_show), child: Icon(_show ? CupertinoIcons.eye_slash : CupertinoIcons.eye, size: 20)),
                ]),
                onTap: () => copySecret(context, l.pass, 'Password'),
              ),
              if (otp != null)
                PxRow(
                  key: const ValueKey('pw-code'),
                  title: 'Code',
                  trailing: Text(otp.codeAt(AuthStore.instance.now), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: c.accent, fontFeatures: const [FontFeature.tabularFigures()])),
                  onTap: () => copySecret(context, otp.codeAt(AuthStore.instance.now), 'Code'),
                ),
              if (l.url.isNotEmpty)
                PxRow(title: 'Website', value: l.host, chevron: true, onTap: () => launchUrl(Uri.parse(l.url.contains('://') ? l.url : 'https://${l.url}'), mode: LaunchMode.externalApplication)),
            ]),
            if (PasswordCheck.weak(l.pass) || reused)
              PxSection(children: [
                PxRow(leading: Icon(CupertinoIcons.exclamationmark_triangle_fill, color: c.warning), title: [if (PasswordCheck.weak(l.pass)) 'Weak password', if (reused) 'Used for other logins too'].join(' · ')),
              ]),
            if (l.notes.isNotEmpty) PxSection(header: 'Notes', children: [Padding(padding: const EdgeInsets.all(Space.l), child: SelectableText(l.notes, style: PxType.body.copyWith(color: c.label)))]),
          ],
        );
      },
    );
  }
}

/// Adding or changing a login (with a password maker).
class LoginEditPage extends StatefulWidget {
  final String? id;
  const LoginEditPage({super.key, this.id});
  @override
  State<LoginEditPage> createState() => _LoginEditPageState();
}

class _LoginEditPageState extends State<LoginEditPage> {
  late final Map<String, dynamic> _j = Map<String, dynamic>.from(CloudApps.pw.items[widget.id] ?? {'id': CloudRecords.newId()});
  late final _title = TextEditingController(text: _j['title'] as String? ?? '');
  late final _url = TextEditingController(text: _j['url'] as String? ?? '');
  late final _user = TextEditingController(text: _j['user'] as String? ?? '');
  late final _pass = TextEditingController(text: _j['pass'] as String? ?? '');
  late final _notes = TextEditingController(text: _j['notes'] as String? ?? '');

  @override
  void dispose() {
    for (final t in [_title, _url, _user, _pass, _notes]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_pass.text.isEmpty && _user.text.trim().isEmpty) {
      showToast(context, 'Add a username or password');
      return;
    }
    _j
      ..['title'] = _title.text.trim()
      ..['url'] = _url.text.trim()
      ..['user'] = _user.text.trim()
      ..['pass'] = _pass.text
      ..['notes'] = _notes.text.trim();
    await CloudApps.pw.put(_j);
    Haptics.success();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    Widget field(TextEditingController t, String hint, {Key? key, bool mono = false, TextInputType? type, int lines = 1}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 2),
          child: CupertinoTextField(key: key, controller: t, placeholder: hint, decoration: null, autocorrect: false, enableSuggestions: false, keyboardType: type, minLines: lines, maxLines: lines, padding: const EdgeInsets.symmetric(vertical: 10), style: PxType.body.copyWith(color: c.label, fontFamily: mono ? 'monospace' : null)),
        );
    final otps = AuthStore.instance.accounts;
    final linked = otps.where((a) => a.id == _j['auth']).firstOrNull;
    return PxListPage(
      title: widget.id == null ? 'New login' : 'Edit login',
      actions: [CupertinoButton(key: const ValueKey('pw-save'), padding: const EdgeInsets.only(right: Space.m), onPressed: _save, child: const Text('Save', style: TextStyle(fontWeight: FontWeight.w600)))],
      children: [
        PxSection(children: [
          field(_title, 'Name', key: const ValueKey('pw-title')),
          field(_url, 'Website', type: TextInputType.url),
        ]),
        PxSection(children: [
          field(_user, 'Username or email', key: const ValueKey('pw-user-field'), type: TextInputType.emailAddress),
          field(_pass, 'Password', key: const ValueKey('pw-pass-field'), mono: true),
          PxRow(key: const ValueKey('pw-generate'), title: 'Make a strong password', accentTitle: true, onTap: () {
            Haptics.tick();
            setState(() => _pass.text = PasswordCheck.generate());
          }),
        ]),
        if (otps.isNotEmpty)
          PxSection(children: [
            PxRow(title: 'Code', value: linked?.title ?? 'None', chevron: true, onTap: () => showActions(context, actions: [
                  PxAction('None', () => setState(() => _j.remove('auth'))),
                  for (final a in otps) PxAction(a.label.isEmpty ? a.title : '${a.title} · ${a.label}', () => setState(() => _j['auth'] = a.id)),
                ])),
          ]),
        PxSection(children: [field(_notes, 'Notes', lines: 4)]),
        if (widget.id != null)
          PxSection(children: [
            PxRow(title: 'Delete login', destructive: true, onTap: () async {
              final ok = await showConfirm(context, title: 'Delete this login?', confirm: 'Delete', destructive: true);
              if (!ok) return;
              await CloudApps.pw.remove(widget.id!);
              if (context.mounted) Navigator.of(context)..pop()..pop();
            }),
          ]),
      ],
    );
  }
}

@visibleForTesting
String otpTitle(OtpAccount a) => a.title;
