import 'dart:async';
import '../../design/widgets/nav.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/cloud/cloud_invite.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/server/server_health.dart';
import '../../core/people/people.dart';
import '../../core/share/send_shared.dart';
import '../../data/db/database.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import '../contacts/contact_picker.dart';
import 'cloud_browser.dart';
import '../vpn/vpn_admin.dart';

const _gb = 1024 * 1024 * 1024;

/// Only the admin: the drive, who has what, and invites.
class CloudInvitesPage extends StatefulWidget {
  const CloudInvitesPage({super.key});
  @override
  State<CloudInvitesPage> createState() => _CloudInvitesPageState();
}

class _CloudInvitesPageState extends State<CloudInvitesPage> {
  Map<String, dynamic>? _ov;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await cloudTry(context, () async {
      final ov = await CloudStore.instance.api.overview();
      if (mounted) setState(() => _ov = ov);
    });
  }

  int _n(String k) => ((_ov?[k] as num?) ?? 0).toInt();

  /// Who an account or code is, as far as this phone knows.
  String _nameFor({String code = '', String id = ''}) {
    if (id == CloudStore.instance.id) return 'You';
    final nick = id.isEmpty ? null : AdminNicks.of(id);
    if (nick != null) return nick;
    final to = CloudStore.instance.sentInvites[code];
    if (to != null) return People.instance.nameOf(to);
    return id.isNotEmpty ? id : code;
  }

  Future<void> _invite() async {
    final made = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.px.groupedBackground,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet))),
      builder: (ctx) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom), child: CloudInviteSheet(left: _n('left'))),
    );
    if (made == true) _load();
  }

  Future<void> _person(Map p) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.px.groupedBackground,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet))),
      builder: (ctx) => _PersonSheet(person: p, name: _nameFor(code: p['code'] as String? ?? '', id: p['id'] as String), left: _n('left')),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final ov = _ov;
    if (ov == null) return const PxListPage(title: 'People', children: [Padding(padding: EdgeInsets.all(40), child: CupertinoActivityIndicator())]);
    final people = (ov['people'] as List).cast<Map>();
    final waiting = (ov['invites'] as List).cast<Map>().where((i) => i['used'] != true).toList();
    final cap = _n('capacity');
    final given = _n('given');
    return PxListPage(title: 'People', children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.section),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Drive ${cloudSize(_n('driveTotal'))}', style: PxType.headline.copyWith(color: c.label)),
          const SizedBox(height: Space.s),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(value: cap == 0 ? 0 : (given / cap).clamp(0.0, 1.0), minHeight: 10, backgroundColor: c.fill, color: c.accent),
          ),
          const SizedBox(height: 6),
          Text('Given out ${cloudSize(given)} · Left to give ${cloudSize(_n('left'))}', key: const ValueKey('cloud-left'), style: PxType.footnote.copyWith(color: c.secondaryLabel)),
          const SizedBox(height: Space.l),
          PxButton('Invite someone', key: const ValueKey('cloud-invite-someone'), icon: CupertinoIcons.person_badge_plus, onPressed: _invite),
        ]),
      ),
      PxSection(header: 'People', children: [
        for (final p in people)
          PxRow(
            title: _nameFor(code: p['code'] as String? ?? '', id: p['id'] as String),
            value: '${cloudSize((p['used'] as num).toInt())} of ${cloudSize((p['quota'] as num).toInt())}',
            chevron: true,
            onTap: () => _person(p),
          ),
      ]),
      if (waiting.isNotEmpty)
        PxSection(header: 'Codes not used yet', children: [
          for (final i in waiting)
            PxRow(
              title: _nameFor(code: i['code'] as String),
              subtitle: '${cloudSize((i['quota'] as num).toInt())} · ${i['expired'] == true ? 'expired' : 'expires in ${Duration(milliseconds: (i['expires'] as num).toInt() - DateTime.now().millisecondsSinceEpoch).inDays}d'} · ${i['code']}',
              trailing: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () async {
                  if (await cloudTry(context, () => CloudStore.instance.api.cancelInvite(i['code'] as String))) _load();
                },
                child: Text('Cancel', style: PxType.subhead.copyWith(color: c.destructive)),
              ),
            ),
        ]),
    ]);
  }
}

/// Make an invite: how much storage, and who it goes to.
class CloudInviteSheet extends StatefulWidget {
  final int left;
  /// Send straight to this PeerX contact (from a chat's + menu).
  final Contact? to;
  const CloudInviteSheet({super.key, required this.left, this.to});
  @override
  State<CloudInviteSheet> createState() => _CloudInviteSheetState();
}

class _CloudInviteSheetState extends State<CloudInviteSheet> {
  static const _options = [1, 5, 20];
  int _gbs = 5;
  final _custom = TextEditingController();
  bool _useCustom = false;
  Contact? _to;
  bool _busy = false;
  String _error = '';
  String? _code;

  @override
  void initState() {
    super.initState();
    _to = widget.to;
  }

  int get _bytes {
    if (!_useCustom) return _gbs * _gb;
    final v = double.tryParse(_custom.text.trim().replaceAll(',', '.')) ?? 0;
    return (v * _gb).round();
  }

  bool get _tooMuch => _bytes > widget.left;

  Future<void> _pick() async {
    final r = await pickContacts(context, title: 'Invite', max: 1, done: 'Choose');
    if (r != null && r.isNotEmpty && mounted) setState(() => _to = r.first);
  }

  Future<void> _send() async {
    if (_bytes < _gb ~/ 10) {
      setState(() => _error = 'Give at least 0.1 GB');
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    final ok = await cloudTry(context, () async {
      final r = await CloudStore.instance.api.makeInvite(_bytes);
      final code = r['code'] as String;
      final to = _to;
      if (to != null) {
        await CloudStore.instance.noteInviteSent(code, to.deviceId);
        final err = await sendTextTo(to.deviceId, CloudInvite(code, _bytes).encode());
        if (err != null) throw Exception(err);
        if (mounted) showToast(context, 'Invite sent to ${People.instance.nameOf(to.deviceId)}');
        if (mounted) Navigator.of(context).pop(true);
      } else if (mounted) {
        setState(() => _code = code);
      }
    });
    if (!ok && mounted) setState(() => _error = "Couldn't make the invite");
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    if (_code != null) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Invite code', style: PxType.headline.copyWith(color: c.label)),
            const SizedBox(height: Space.m),
            SelectableText(_code!, key: const ValueKey('cloud-new-code'), style: PxType.title1.copyWith(color: c.label, fontFamily: 'monospace')),
            Text('${cloudSize(_bytes)} · works once · 30 days', style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            const SizedBox(height: Space.l),
            Row(children: [
              Expanded(
                child: PxButton('Copy', style: PxButtonStyle.tinted, onPressed: () {
                  Clipboard.setData(ClipboardData(text: _code!));
                  showToast(context, 'Code copied');
                }),
              ),
              const SizedBox(width: Space.m),
              Expanded(child: PxButton('Share', onPressed: () => SharePlus.instance.share(ShareParams(text: 'PeerX Cloud invite code: $_code')))),
            ]),
            const SizedBox(height: Space.m),
            PxButton('Done', style: PxButtonStyle.plain, onPressed: () => Navigator.of(context).pop(true)),
          ]),
        ),
      );
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Invite someone', style: PxType.title3.copyWith(color: c.label)),
          const SizedBox(height: Space.l),
          PxSection(margin: EdgeInsets.zero, children: [
            PxRow(
              title: 'To',
              value: _to == null ? 'Just make a code' : People.instance.nameOf(_to!.deviceId),
              chevron: widget.to == null,
              onTap: widget.to == null ? _pick : null,
            ),
          ]),
          const SizedBox(height: Space.l),
          Text('Storage', style: PxType.headline.copyWith(color: c.label)),
          const SizedBox(height: Space.s),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final g in _options)
              ChoiceChip(
                label: Text('$g GB'),
                selected: !_useCustom && _gbs == g,
                onSelected: (_) => setState(() {
                  _useCustom = false;
                  _gbs = g;
                }),
              ),
            ChoiceChip(label: const Text('Custom'), selected: _useCustom, onSelected: (_) => setState(() => _useCustom = true)),
          ]),
          if (_useCustom) ...[
            const SizedBox(height: Space.s),
            CupertinoTextField(
              key: const ValueKey('cloud-custom-gb'),
              controller: _custom,
              placeholder: 'GB',
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              padding: const EdgeInsets.all(14),
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: Space.s),
          Text(
            _tooMuch ? 'Only ${cloudSize(widget.left)} left to give' : '${cloudSize(widget.left)} left to give',
            key: const ValueKey('cloud-left-note'),
            style: PxType.footnote.copyWith(color: _tooMuch ? c.destructive : c.secondaryLabel),
          ),
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Space.s), child: Text(_error, style: PxType.subhead.copyWith(color: c.destructive))),
          const SizedBox(height: Space.xl),
          PxButton(_to == null ? 'Make code' : 'Send invite', key: const ValueKey('cloud-send-invite'), busy: _busy, onPressed: _busy || _tooMuch || _bytes <= 0 ? null : _send),
        ]),
      ),
    );
  }
}

class _PersonSheet extends StatefulWidget {
  final Map person;
  final String name;
  final int left;
  const _PersonSheet({required this.person, required this.name, required this.left});
  @override
  State<_PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends State<_PersonSheet> {
  late int _quota = (widget.person['quota'] as num).toInt();
  late bool _linksOff = widget.person['linksOff'] == true;
  late bool _mailOff = widget.person['mailOff'] == true;
  late bool _shieldOff = widget.person['shieldOff'] == true;
  late bool _sharesOff = widget.person['sharesOff'] == true;
  late String? _nick = AdminNicks.of(widget.person['id'] as String);
  int get _used => (widget.person['used'] as num).toInt();
  String get _id => widget.person['id'] as String;

  Future<void> _change() async {
    final now = (widget.person['quota'] as num).toInt();
    final max = now + widget.left;
    final r = await showTextInput(context,
        title: 'Storage in GB', message: 'At least ${cloudSize(_used)} (what they use). At most ${cloudSize(max)}.', initial: (now / _gb).toStringAsFixed(1), confirm: 'Save', maxLength: 8);
    if (r == null || !mounted) return;
    final v = ((double.tryParse(r.trim().replaceAll(',', '.')) ?? -1) * _gb).round();
    if (v < _used || v > max) {
      showToast(context, v < _used ? 'Not below what they use' : 'Only ${cloudSize(widget.left)} left to give');
      return;
    }
    if (await cloudTry(context, () => CloudStore.instance.api.setQuota(_id, v))) {
      setState(() => _quota = v);
      if (_id == CloudStore.instance.id) await CloudStore.instance.refresh();
    }
  }

  Future<void> _delete() async {
    final ok = await showConfirm(context, title: 'Delete ${widget.name}\'s account?', message: "All their files are deleted. This can't be undone.", confirm: 'Delete', destructive: true);
    if (!ok || !mounted) return;
    if (await cloudTry(context, () => CloudStore.instance.api.adminDelete(_id)) && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final me = _id == CloudStore.instance.id;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: Space.xl),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: Space.xl), child: Text(_nick ?? widget.name, style: PxType.title3.copyWith(color: c.label))),
          Padding(padding: const EdgeInsets.fromLTRB(Space.xl, 4, Space.xl, Space.l), child: Text(_id, style: PxType.footnote.copyWith(color: c.secondaryLabel, fontFamily: 'monospace'))),
          PxSection(children: [
            PxRow(
              key: const ValueKey('admin-person-nick'),
              title: 'Nickname',
              value: _nick ?? '',
              chevron: true,
              onTap: () async {
                final v = await showTextInput(context, title: 'Nickname', initial: _nick ?? '', placeholder: 'Only on your phone', confirm: 'Save', maxLength: 30);
                if (v == null) return;
                await AdminNicks.set(_id, v);
                setState(() => _nick = AdminNicks.of(_id));
              },
            ),
            PxRow(title: 'Storage', value: cloudSize(_quota), chevron: true, onTap: _change),
            PxRow(title: 'Used', value: cloudSize(_used)),
            PxSwitchRow(
              title: 'Shared links',
              value: !_linksOff,
              onChanged: (v) async {
                if (await cloudTry(context, () => CloudStore.instance.api.setLinksOff(_id, !v))) setState(() => _linksOff = !v);
              },
            ),
            PxSwitchRow(
              title: 'Mail',
              value: !_mailOff,
              onChanged: (v) async {
                if (await cloudTry(context, () => CloudStore.instance.api.mailJson('POST', '/cloud/admin/mail', {'id': _id, 'off': !v}))) setState(() => _mailOff = !v);
              },
            ),
            PxSwitchRow(
              title: 'Shield',
              value: !_shieldOff,
              onChanged: (v) async {
                if (await cloudTry(context, () => CloudStore.instance.api.mailJson('POST', '/cloud/admin/shield', {'id': _id, 'off': !v}))) setState(() => _shieldOff = !v);
              },
            ),
            PxSwitchRow(
              title: 'Shared folders',
              value: !_sharesOff,
              onChanged: (v) async {
                if (await cloudTry(context, () => CloudStore.instance.api.setSharesOff(_id, !v))) setState(() => _sharesOff = !v);
              },
            ),
          ]),
          VpnPersonSection(person: widget.person),
          if (!me) PxSection(children: [PxRow(title: 'Delete their account', destructive: true, onTap: _delete)]),
        ]),
      ),
      ),
    );
  }
}


/// You > Admin (the PeerX Cloud admin only): a message to everyone, the
/// server's notice and description, and sharing switches.
class AdminPage extends StatefulWidget {
  const AdminPage({super.key});
  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  Map<String, dynamic>? _ov;
  final _message = TextEditingController();
  final _notice = TextEditingController();
  final _desc = TextEditingController();
  bool _sending = false, _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await cloudTry(context, () async {
      final ov = await CloudStore.instance.api.overview();
      if (!mounted) return;
      setState(() {
        if (_ov == null) {
          _notice.text = ov['notice'] as String? ?? '';
          _desc.text = ov['desc'] as String? ?? '';
        }
        _ov = ov;
      });
    });
  }

  Future<void> _send() async {
    final text = _message.text.trim();
    if (text.isEmpty) return;
    final ok = await showConfirm(context, title: 'Send to everyone?', message: 'It arrives as a chat from PeerX, with a notification.', confirm: 'Send');
    if (!ok || !mounted) return;
    setState(() => _sending = true);
    var sent = -1;
    await cloudTry(context, () async => sent = await CloudStore.instance.api.broadcast(text));
    if (!mounted) return;
    setState(() => _sending = false);
    if (sent >= 0) {
      _message.clear();
      showToast(context, 'Sent to $sent');
    }
  }

  bool _pushing = false;

  /// Every Android phone downloads the newest PeerX now and says it's ready;
  /// people install it themselves.
  Future<void> _pushUpdate() async {
    final ok = await showConfirm(context, title: 'Send the update to Android phones?', message: 'Each one downloads the newest version now. People tap to install it.', confirm: 'Send');
    if (!ok || !mounted) return;
    setState(() => _pushing = true);
    var sent = -1;
    await cloudTry(context, () async => sent = await CloudStore.instance.api.pushUpdate());
    if (!mounted) return;
    setState(() => _pushing = false);
    if (sent >= 0) showToast(context, sent == 1 ? 'Sent to 1 phone' : 'Sent to $sent phones');
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await cloudTry(context, () => CloudStore.instance.api.setServerText(_notice.text.trim(), _desc.text.trim()));
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      ServerInfo().refresh();
      showToast(context, 'Saved');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final ov = _ov;
    Widget box(TextEditingController t, String hint, {int lines = 1, int max = 280, Key? key}) => Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
          child: CupertinoTextField(key: key, controller: t, placeholder: hint, minLines: lines, maxLines: lines + 4, maxLength: max, padding: const EdgeInsets.all(12)),
        );
    return PxListPage(title: 'Admin', children: [
      PxSection(children: [
        PxRow(key: const ValueKey('admin-people'), leading: PxRowIcon(CupertinoIcons.person_2_fill, const Color(0xFF0A84FF)), title: 'People and invites', chevron: true, onTap: () => pushPage(context, const CloudInvitesPage())),
        PxRow(key: const ValueKey('admin-vpn'), leading: PxRowIcon(CupertinoIcons.globe, const Color(0xFF30D158)), title: 'VPN', chevron: true, onTap: () => pushPage(context, const VpnAdminPage())),
        PxRow(key: const ValueKey('admin-shield'), leading: PxRowIcon(CupertinoIcons.checkmark_shield_fill, const Color(0xFF34C759)), title: 'Shield', chevron: true, onTap: () => pushPage(context, const _ShieldAdminPage())),
      ]),
      PxSection(header: 'Message everyone', children: [
        box(_message, 'From PeerX', lines: 3, max: 4000, key: const ValueKey('admin-message')),
        PxRow(title: _sending ? 'Sending…' : 'Send', accentTitle: true, onTap: _sending ? null : _send),
      ]),
      PxSection(header: 'Mail', children: [
        PxRow(key: const ValueKey('admin-mail-reserved'), title: 'Reserved names', chevron: true, onTap: () => pushPage(context, const _ReservedPage())),
        if (ov != null && ov['mailIp'] != null && '${ov['mailIp']}'.isNotEmpty)
          PxRow(title: 'Sending IP', value: '${ov['mailIp']} ${ov['mailSpfOk'] == true ? '✓' : '⚠︎'}'),
      ]),
      PxSection(header: 'Android', children: [
        PxRow(key: const ValueKey('admin-push-update'), title: _pushing ? 'Sending…' : 'Send update to Android phones', accentTitle: true, onTap: _pushing ? null : _pushUpdate),
      ]),
      PxSection(header: 'Notice', children: [box(_notice, 'Short line for everyone', key: const ValueKey('admin-notice'))]),
      PxSection(header: 'Description', children: [
        box(_desc, 'About this server', lines: 3, max: 2000, key: const ValueKey('admin-desc')),
        PxRow(title: _saving ? 'Saving…' : 'Save', accentTitle: true, onTap: _saving ? null : _save),
      ]),
      if (ov != null)
        PxSection(header: 'Sharing', children: [
          PxSwitchRow(
            key: const ValueKey('admin-chatlinks'),
            title: 'Chat links',
            value: ov['chatLinksOff'] != true,
            onChanged: (v) async {
              if (await cloudTry(context, () => CloudStore.instance.api.setChatLinksOff(!v))) _load();
            },
          ),
        ]),
      if (ov == null) Padding(padding: const EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator(color: c.secondaryLabel))),
    ]);
  }
}

/// Names nobody can take for PeerX Mail, besides the built-in ones.
class _ReservedPage extends StatefulWidget {
  const _ReservedPage();
  @override
  State<_ReservedPage> createState() => _ReservedPageState();
}

class _ReservedPageState extends State<_ReservedPage> {
  List<String>? _list;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final j = await CloudStore.instance.api.mailJson('GET', '/mail/admin/reserved');
      if (mounted) setState(() => _list = [for (final x in j['reserved'] as List? ?? const []) '$x']);
    } catch (_) {
      if (mounted) setState(() => _list = []);
    }
  }

  Future<void> _save(List<String> v) async {
    if (await cloudTry(context, () async {
      final j = await CloudStore.instance.api.mailJson('POST', '/mail/admin/reserved', {'reserved': v});
      _list = [for (final x in j['reserved'] as List? ?? const []) '$x'];
    })) {
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return PxListPage(title: 'Reserved names', children: [
      if (list == null)
        const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
      else
        PxSection(children: [
          for (final n in list) PxRow(title: n, onTap: () => showActions(context, actions: [PxAction('Remove', () => _save([...list]..remove(n)), destructive: true)])),
          PxRow(title: 'Add', accentTitle: true, onTap: () async {
            final v = await showTextInput(context, title: 'Reserve a name', placeholder: 'name', confirm: 'Add', maxLength: 32);
            if (v != null && v.trim().isNotEmpty) await _save([...list, v.trim().toLowerCase()]);
          }),
        ]),
    ]);
  }
}


/// Admin › Shield: on for everyone or not, today's counts, the allow list.
class _ShieldAdminPage extends StatefulWidget {
  const _ShieldAdminPage();
  @override
  State<_ShieldAdminPage> createState() => _ShieldAdminPageState();
}

class _ShieldAdminPageState extends State<_ShieldAdminPage> {
  Map<String, dynamic>? _j;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load([Map<String, dynamic>? body]) async {
    try {
      final j = body == null ? await CloudStore.instance.api.mailJson('GET', '/shield/admin') : await CloudStore.instance.api.mailJson('POST', '/shield/admin', body);
      if (mounted) setState(() => _j = j);
    } catch (e) {
      if (mounted) showToast(context, "Can't reach PeerX Cloud");
    }
  }

  @override
  Widget build(BuildContext context) {
    final j = _j;
    final allow = [for (final x in (j?['allow'] as List? ?? const [])) '$x'];
    final at = (j?['listsAt'] as num?)?.toInt() ?? 0;
    return PxListPage(title: 'Shield', children: [
      if (j == null) const Padding(padding: EdgeInsets.all(Space.xl), child: Center(child: CupertinoActivityIndicator())),
      if (j != null) ...[
        PxSection(children: [
          PxSwitchRow(key: const ValueKey('admin-shield-on'), title: 'Shield for everyone', value: j['on'] == true, onChanged: (v) => _load({'on': v})),
        ]),
        PxSection(header: 'Lists', children: [
          PxRow(title: 'Names on the lists', value: '${j['listSize'] ?? 0}'),
          if (at > 0) PxRow(title: 'Lists updated', value: cloudAgo(at)),
        ]),
        PxSection(header: 'Always allowed', children: [
          for (final d in allow)
            PxRow(title: d, trailing: CupertinoButton(padding: EdgeInsets.zero, minSize: 30, onPressed: () => _load({'allow': [...allow]..remove(d)}), child: const Icon(CupertinoIcons.minus_circle_fill, color: Color(0xFFFF3B30)))),
          PxRow(
            key: const ValueKey('admin-shield-allow'),
            title: 'Allow a website',
            accentTitle: true,
            onTap: () async {
              final v = await showTextInput(context, title: 'Allow a website', placeholder: 'example.com', confirm: 'Allow', maxLength: 253);
              final d = v?.trim().toLowerCase().replaceFirst(RegExp(r'^https?://'), '').split('/').first ?? '';
              if (d.isNotEmpty) await _load({'allow': [...allow, d]});
            },
          ),
        ]),
      ],
    ]);
  }
}
