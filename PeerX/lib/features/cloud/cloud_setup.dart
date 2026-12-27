import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/cloud/cloud_api.dart';
import '../../core/cloud/cloud_invite.dart';
import '../../core/cloud/cloud_keys.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/people/people.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/inputs.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../money/qr_scan_page.dart';
import 'cloud_browser.dart';
import 'shared_folder_page.dart';

/// You > PeerX Cloud: the files once logged in, else a way in.
class CloudPage extends StatelessWidget {
  /// An invite code to start Create with (from a chat card).
  final String? inviteCode;
  const CloudPage({super.key, this.inviteCode});

  @override
  Widget build(BuildContext context) {
    final store = CloudStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => store.loggedIn ? const CloudBrowser(folder: '') : CloudWelcome(inviteCode: inviteCode),
    );
  }
}

class CloudWelcome extends StatelessWidget {
  final String? inviteCode;
  const CloudWelcome({super.key, this.inviteCode});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: const PxTopBar(title: Text('PeerX Cloud')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Space.xxl),
          child: Column(children: [
            const Spacer(),
            Icon(CupertinoIcons.cloud_fill, size: 72, color: c.accent),
            const SizedBox(height: Space.l),
            Text('PeerX Cloud', style: PxType.title2.copyWith(color: c.label), textAlign: TextAlign.center),
            const SizedBox(height: Space.s),
            Text('Your files, encrypted on this phone before upload.', style: PxType.callout.copyWith(color: c.secondaryLabel), textAlign: TextAlign.center),
            const Spacer(),
            PxButton('Create account', key: const ValueKey('cloud-create'), onPressed: () => pushPage(context, CloudCreatePage(inviteCode: inviteCode))),
            const SizedBox(height: Space.m),
            PxButton('Log in', key: const ValueKey('cloud-login'), style: PxButtonStyle.tinted, onPressed: () => pushPage(context, const CloudLoginPage())),
            const SizedBox(height: Space.l),
            const SharedWithMe(),
          ]),
        ),
      ),
    );
  }
}

// ── Create: 1, the invite ───────────────────────────────────────────────────

class CloudCreatePage extends StatefulWidget {
  final String? inviteCode;
  const CloudCreatePage({super.key, this.inviteCode});
  @override
  State<CloudCreatePage> createState() => _CloudCreatePageState();
}

class _CloudCreatePageState extends State<CloudCreatePage> {
  final _code = TextEditingController();
  bool _busy = false;
  bool _open = false; // the first account on the server needs no code
  String _status = '';
  bool _good = false;
  int _quota = 0;
  String _from = '';

  @override
  void initState() {
    super.initState();
    final got = ReceivedInvites.all();
    if (widget.inviteCode != null) {
      _code.text = widget.inviteCode!;
      _from = got.where((g) => g.code == widget.inviteCode).firstOrNull?.from ?? '';
    } else if (got.isNotEmpty) {
      // An invite that came in a chat: offer it.
      WidgetsBinding.instance.addPostFrameCallback((_) => _offer(got.first));
    }
    _start();
  }

  Future<void> _start() async {
    try {
      _open = await CloudStore.instance.api.setupOpen();
    } catch (_) {}
    if (!mounted) return;
    setState(() {});
    if (_code.text.isNotEmpty) _check();
  }

  Future<void> _offer(({String code, int quota, String from, int at}) g) async {
    final name = People.instance.nameOf(g.from);
    final yes = await showConfirm(context, title: 'You have an invite from $name', message: '${cloudSize(g.quota)} of PeerX Cloud. Use it?', confirm: 'Use it');
    if (!yes || !mounted) return;
    _code.text = g.code;
    _from = g.from;
    _check();
  }

  Future<void> _check() async {
    final code = _code.text.trim();
    if (CloudApi.normCode(code).length != 8) {
      setState(() => _status = '');
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await CloudStore.instance.api.checkInvite(code);
      _good = r.ok;
      _quota = r.quota;
      if (!r.ok) await ReceivedInvites.forget(code);
      _status = r.ok ? (_from.isEmpty ? 'Invite works · ${cloudSize(r.quota)}' : 'Invite from ${People.instance.nameOf(_from)} · ${cloudSize(r.quota)}') : "That code doesn't work";
    } on CloudError catch (e) {
      _good = false;
      _status = e.message;
    } catch (_) {
      _good = false;
      _status = "Can't reach PeerX Cloud. Check your connection";
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    try {
      // Straight in: the key stays on this phone (Cloud account > Private key
      // shows it, to log in somewhere else).
      await CloudStore.instance.register(_open ? '' : _code.text.trim(), remember: true);
      await ReceivedInvites.forget(_code.text.trim());
      await CloudStore.instance.refresh();
      if (!mounted) return;
      Haptics.tap();
      Navigator.of(context).pop();
    } on CloudError catch (e) {
      if (mounted) setState(() => _status = e.message);
    } catch (_) {
      if (mounted) setState(() => _status = "Can't reach PeerX Cloud. Check your connection");
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: const PxTopBar(title: Text('Create account')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(Space.xxl), children: [
          if (_open) ...[
            Text('You are the first here', style: PxType.title3.copyWith(color: c.label)),
            const SizedBox(height: Space.s),
            Text('The first account needs no invite and looks after everyone else\'s.', style: PxType.callout.copyWith(color: c.secondaryLabel)),
          ] else ...[
            Text('Invite code', style: PxType.headline.copyWith(color: c.label)),
            const SizedBox(height: Space.s),
            PxField(key: const ValueKey('cloud-code'), controller: _code, hint: 'XXXX-XXXX', maxLength: 12, onChanged: (_) => _check()),
            const SizedBox(height: Space.s),
            if (_status.isNotEmpty)
              Row(children: [
                Icon(_good ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.xmark_circle_fill, size: 18, color: _good ? c.success : c.destructive),
                const SizedBox(width: 6),
                Expanded(child: Text(_status, style: PxType.subhead.copyWith(color: _good ? c.label : c.destructive))),
              ]),
          ],
          const SizedBox(height: Space.xxl),
          PxButton('Continue', key: const ValueKey('cloud-continue'), busy: _busy, onPressed: _busy || !(_open || _good) ? null : _create),
        ]),
      ),
    );
  }
}

// ── Create: 2, the key ──────────────────────────────────────────────────────

class CloudKeyPage extends StatefulWidget {
  final CloudKeys keys;
  final int quota;
  const CloudKeyPage({super.key, required this.keys, required this.quota});
  @override
  State<CloudKeyPage> createState() => _CloudKeyPageState();
}

class _CloudKeyPageState extends State<CloudKeyPage> {
  String _text = '';

  @override
  void initState() {
    super.initState();
    widget.keys.toText().then((t) {
      if (mounted) setState(() => _text = t);
    });
  }

  Future<void> _saveFile() async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/PeerX Cloud key.txt');
    await f.writeAsString('PeerX Cloud\n\nCloud ID: ${widget.keys.id}\nPrivate key: $_text\n\nKeep this safe. Without it your files can\'t be recovered.\n');
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path)]));
    try {
      await f.delete();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return PopScope(
      canPop: false, // the account exists: finish saving the key first
      child: Scaffold(
        backgroundColor: c.groupedBackground,
        appBar: const PxTopBar(title: Text('Your key'), back: false),
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(Space.xxl), children: [
            _Labeled('Cloud ID', widget.keys.id),
            const SizedBox(height: Space.l),
            Text('Private key', style: PxType.headline.copyWith(color: c.label)),
            const SizedBox(height: Space.s),
            Container(
              padding: const EdgeInsets.all(Space.l),
              decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card)),
              child: Column(children: [
                SelectableText(_text, key: const ValueKey('cloud-key-text'), textAlign: TextAlign.center, style: PxType.callout.copyWith(color: c.label, fontFamily: 'monospace', height: 1.5)),
                const SizedBox(height: Space.l),
                if (_text.isNotEmpty)
                  Container(color: Colors.white, padding: const EdgeInsets.all(8), child: QrImageView(data: _text, size: 170)),
              ]),
            ),
            const SizedBox(height: Space.m),
            Row(children: [
              Expanded(
                child: PxButton('Copy', icon: CupertinoIcons.doc_on_doc, style: PxButtonStyle.tinted, onPressed: () {
                  Clipboard.setData(ClipboardData(text: _text));
                  showToast(context, 'Key copied');
                }),
              ),
              const SizedBox(width: Space.m),
              Expanded(child: PxButton('Save as file', icon: CupertinoIcons.square_arrow_down, style: PxButtonStyle.tinted, onPressed: _saveFile)),
            ]),
            const SizedBox(height: Space.xl),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(CupertinoIcons.exclamationmark_triangle_fill, color: c.warning, size: 20),
              const SizedBox(width: Space.s),
              Expanded(child: Text("Keep this safe. Without it your files can't be recovered, by anyone.", style: PxType.subhead.copyWith(color: c.label))),
            ]),
            const SizedBox(height: Space.xxl),
            PxButton('I saved it', key: const ValueKey('cloud-saved'), onPressed: _text.isEmpty ? null : () => Navigator.of(context).pushReplacement(CupertinoPageRoute(builder: (_) => CloudConfirmPage(keyText: _text)))),
          ]),
        ),
      ),
    );
  }
}

class _Labeled extends StatelessWidget {
  final String label, value;
  const _Labeled(this.label, this.value);
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Row(children: [
      Text(label, style: PxType.headline.copyWith(color: c.label)),
      const SizedBox(width: Space.m),
      Expanded(child: Text(value, style: PxType.callout.copyWith(color: c.secondaryLabel, fontFamily: 'monospace'))),
      CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(32, 32),
        onPressed: () {
          Clipboard.setData(ClipboardData(text: value));
          showToast(context, '$label copied');
        },
        child: const Icon(CupertinoIcons.doc_on_doc, size: 20),
      ),
    ]);
  }
}

// ── Create: 3, prove it was saved ───────────────────────────────────────────

class CloudConfirmPage extends StatefulWidget {
  final String keyText;
  const CloudConfirmPage({super.key, required this.keyText});
  @override
  State<CloudConfirmPage> createState() => _CloudConfirmPageState();
}

class _CloudConfirmPageState extends State<CloudConfirmPage> {
  final _last = TextEditingController();
  bool _remember = true;
  bool _wrong = false;

  String get _want => widget.keyText.replaceAll('-', '').substring(widget.keyText.replaceAll('-', '').length - 4);

  Future<void> _done() async {
    if (_last.text.trim().toUpperCase() != _want) {
      setState(() => _wrong = true);
      Haptics.tick();
      return;
    }
    if (!_remember) await CloudStore.saveSeed(null);
    await CloudStore.instance.refresh();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: PxTopBar(title: const Text('Check your key'), leading: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => Navigator.of(context).pushReplacement(CupertinoPageRoute(builder: (_) => _KeyAgain(keyText: widget.keyText))), child: const Icon(CupertinoIcons.back))),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(Space.xxl), children: [
          Text('Type the last 4 characters of your key', style: PxType.headline.copyWith(color: c.label)),
          const SizedBox(height: Space.m),
          SizedBox(width: 140, child: PxField(key: const ValueKey('cloud-last4'), controller: _last, hint: 'XXXX', maxLength: 4, align: TextAlign.center, onChanged: (_) => setState(() => _wrong = false))),
          if (_wrong) Padding(padding: const EdgeInsets.only(top: Space.s), child: Text("That doesn't match. Look at the key you saved", style: PxType.subhead.copyWith(color: c.destructive))),
          const SizedBox(height: Space.l),
          Row(children: [
            Expanded(child: Text('Remember on this phone', style: PxType.body.copyWith(color: c.label))),
            PxSwitch(value: _remember, onChanged: (v) => setState(() => _remember = v)),
          ]),
          const SizedBox(height: Space.xxl),
          PxButton('Done', key: const ValueKey('cloud-done'), onPressed: _done),
        ]),
      ),
    );
  }
}

/// Back from the check: the key again (the account already exists).
class _KeyAgain extends StatelessWidget {
  final String keyText;
  const _KeyAgain({required this.keyText});
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<CloudKeys?>(
      future: CloudKeys.fromText(keyText),
      builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : CloudKeyPage(keys: snap.data!, quota: CloudStore.instance.quota),
    );
  }
}

// ── Log in ──────────────────────────────────────────────────────────────────

class CloudLoginPage extends StatefulWidget {
  const CloudLoginPage({super.key});
  @override
  State<CloudLoginPage> createState() => _CloudLoginPageState();
}

class _CloudLoginPageState extends State<CloudLoginPage> {
  final _id = TextEditingController();
  final _key = TextEditingController();
  bool _remember = true;
  bool _busy = false;
  String _error = '';

  Future<void> _scan() async {
    final raw = await pushPage<String>(context, const QrScanPage(hint: 'Point at your Cloud key'), fullscreen: true);
    if (raw == null) return;
    final k = await CloudKeys.fromText(raw);
    if (!mounted) return;
    if (k == null) {
      setState(() => _error = "That QR code isn't a Cloud key");
      return;
    }
    _key.text = raw;
    _id.text = k.id;
    setState(() => _error = '');
  }

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await CloudStore.instance.login(_key.text, expectId: _id.text, remember: _remember);
      if (!mounted) return;
      Haptics.tap();
      Navigator.of(context).pop();
    } on CloudError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Can't reach PeerX Cloud. Check your connection");
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: const PxTopBar(title: Text('Log in')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(Space.xxl), children: [
          Text('Cloud ID', style: PxType.headline.copyWith(color: c.label)),
          const SizedBox(height: Space.s),
          PxField(key: const ValueKey('cloud-id'), controller: _id, hint: 'c-…'),
          const SizedBox(height: Space.l),
          Text('Private key', style: PxType.headline.copyWith(color: c.label)),
          const SizedBox(height: Space.s),
          PxField(key: const ValueKey('cloud-key'), controller: _key, hint: 'pxk-…'),
          const SizedBox(height: Space.m),
          PxButton('Scan QR', icon: CupertinoIcons.qrcode_viewfinder, style: PxButtonStyle.tinted, onPressed: _scan),
          const SizedBox(height: Space.l),
          Row(children: [
            Expanded(child: Text('Remember on this phone', style: PxType.body.copyWith(color: c.label))),
            PxSwitch(value: _remember, onChanged: (v) => setState(() => _remember = v)),
          ]),
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Space.m), child: Text(_error, style: PxType.subhead.copyWith(color: c.destructive))),
          const SizedBox(height: Space.xxl),
          PxButton('Log in', key: const ValueKey('cloud-login-go'), busy: _busy, onPressed: _busy ? null : _login),
        ]),
      ),
    );
  }
}
