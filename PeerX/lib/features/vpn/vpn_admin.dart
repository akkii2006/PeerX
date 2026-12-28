import 'dart:async';
import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/settings/settings_service.dart';
import '../../core/vpn/vpn.dart';
import '../../design/tokens.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import '../cloud/cloud_browser.dart';

/// Names the admin gives accounts, kept only on the admin's phone.
class AdminNicks {
  static Map<String, String> all() {
    try {
      return {for (final e in (jsonDecode(SettingsService().rawString('admin_nicks') ?? '{}') as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {
      return {};
    }
  }

  static String? of(String id) => all()[id];

  static Future<void> set(String id, String name) async {
    final m = all();
    if (name.trim().isEmpty) {
      m.remove(id);
    } else {
      m[id] = name.trim();
    }
    await SettingsService().putString('admin_nicks', jsonEncode(m));
  }
}

String gbText(int? gb) => gb == null ? 'Default' : (gb == 0 ? 'No limit' : '$gb GB');
String mbpsText(int? m) => m == null ? 'Default' : (m == 0 ? 'No limit' : '$m Mbit/s');

/// Picks a number from a few choices, a custom one, or (for a person) the default.
Future<({bool picked, int? value})> pickAmount(BuildContext context, {required String title, required List<int> choices, required String Function(int?) label, required String unit, bool withDefault = true}) async {
  var out = (picked: false, value: null as int?);
  await showActions(context, title: title, actions: [
    for (final c in choices) PxAction(label(c), () => out = (picked: true, value: c)),
    PxAction('Custom', () => out = (picked: true, value: -1)),
    if (withDefault) PxAction('Default', () => out = (picked: true, value: null)),
  ]);
  if (out.picked && out.value == -1) {
    if (!context.mounted) return (picked: false, value: null);
    final v = await showTextInput(context, title: title, placeholder: unit, confirm: 'Save', maxLength: 6);
    final n = int.tryParse((v ?? '').trim());
    if (n == null || n < 0) return (picked: false, value: null);
    return (picked: true, value: n);
  }
  return out;
}

/// The VPN part of a person's admin sheet.
class VpnPersonSection extends StatefulWidget {
  final Map person;
  const VpnPersonSection({super.key, required this.person});
  @override
  State<VpnPersonSection> createState() => _VpnPersonSectionState();
}

class _VpnPersonSectionState extends State<VpnPersonSection> {
  late bool _off = widget.person['vpnOff'] == true;
  late int? _gb = (widget.person['vpnGb'] as num?)?.toInt();
  late int? _mbps = (widget.person['vpnMbps'] as num?)?.toInt();
  late int? _devices = (widget.person['vpnDevices'] as num?)?.toInt();
  String get _id => widget.person['id'] as String;

  Future<bool> _set(Map<String, dynamic> body) => cloudTry(context, () => CloudStore.instance.api.mailJson('POST', '/vpn/admin/account', {'id': _id, ...body}));

  @override
  Widget build(BuildContext context) {
    return PxSection(header: 'VPN', children: [
      PxSwitchRow(
        key: const ValueKey('admin-person-vpn'),
        title: 'VPN',
        value: !_off,
        onChanged: (v) async {
          if (await _set({'off': !v})) setState(() => _off = !v);
        },
      ),
      PxRow(
        title: 'Data',
        value: gbText(_gb),
        chevron: true,
        onTap: () async {
          final r = await pickAmount(context, title: 'Data each month', choices: const [50, 100, 150, 300, 500, 0], label: (v) => gbText(v), unit: 'GB');
          if (r.picked && await _set({'gb': r.value})) setState(() => _gb = r.value);
        },
      ),
      PxRow(
        title: 'Speed',
        value: mbpsText(_mbps),
        chevron: true,
        onTap: () async {
          final r = await pickAmount(context, title: 'Speed', choices: const [10, 25, 50, 100, 200, 0], label: (v) => mbpsText(v), unit: 'Mbit/s');
          if (r.picked && await _set({'mbps': r.value})) setState(() => _mbps = r.value);
        },
      ),
      PxRow(
        title: 'Devices',
        value: _devices == null ? 'Default' : '$_devices',
        chevron: true,
        onTap: () async {
          final r = await pickAmount(context, title: 'Devices', choices: const [1, 2, 3, 5], label: (v) => '$v', unit: 'Devices');
          if (r.picked && (r.value == null || r.value! >= 1) && await _set({'devices': r.value})) setState(() => _devices = r.value);
        },
      ),
    ]);
  }
}

/// Admin › VPN: on for everyone or not, the defaults, and the locations.
class VpnAdminPage extends StatefulWidget {
  const VpnAdminPage({super.key});
  @override
  State<VpnAdminPage> createState() => _VpnAdminPageState();
}

class _VpnAdminPageState extends State<VpnAdminPage> {
  Map<String, dynamic>? _j;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load([String path = '/vpn/admin', Map<String, dynamic>? body]) async {
    await cloudTry(context, () async {
      final j = body == null ? await CloudStore.instance.api.mailJson('GET', path) : await CloudStore.instance.api.mailJson('POST', path, body);
      if (mounted) setState(() => _j = j);
    });
    unawaited(Vpn.instance.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final j = _j;
    final c = context.px;
    final d = (j?['defaults'] as Map?) ?? const {};
    final servers = [for (final s in j?['servers'] as List? ?? const []) s as Map];
    return PxListPage(title: 'VPN', children: [
      if (j == null) const Padding(padding: EdgeInsets.all(Space.xl), child: Center(child: CupertinoActivityIndicator())),
      if (j != null) ...[
        PxSection(children: [
          PxSwitchRow(key: const ValueKey('admin-vpn-on'), title: 'VPN for everyone', value: j['on'] == true, onChanged: (v) => _load('/vpn/admin', {'on': v})),
        ]),
        PxSection(header: 'For everyone', children: [
          PxRow(
            title: 'Data',
            value: gbText((d['gb'] as num?)?.toInt()),
            chevron: true,
            onTap: () async {
              final r = await pickAmount(context, title: 'Data each month', choices: const [50, 100, 150, 300, 500, 0], label: (v) => gbText(v), unit: 'GB', withDefault: false);
              if (r.picked && r.value != null) await _load('/vpn/admin', {'defaults': {'gb': r.value}});
            },
          ),
          PxRow(
            title: 'Speed',
            value: mbpsText((d['mbps'] as num?)?.toInt()),
            chevron: true,
            onTap: () async {
              final r = await pickAmount(context, title: 'Speed', choices: const [10, 25, 50, 100, 200, 0], label: (v) => mbpsText(v), unit: 'Mbit/s', withDefault: false);
              if (r.picked && r.value != null) await _load('/vpn/admin', {'defaults': {'mbps': r.value}});
            },
          ),
          PxRow(
            title: 'Devices',
            value: '${d['devices'] ?? 3}',
            chevron: true,
            onTap: () async {
              final r = await pickAmount(context, title: 'Devices', choices: const [1, 2, 3, 5], label: (v) => '$v', unit: 'Devices', withDefault: false);
              if (r.picked && r.value != null && r.value! >= 1) await _load('/vpn/admin', {'defaults': {'devices': r.value}});
            },
          ),
        ]),
        PxSection(header: 'Locations', children: [
          for (final s in servers)
            PxRow(
              leading: Text(VpnServer.from(s).flag, style: const TextStyle(fontSize: 24)),
              title: '${s['name']}',
              value: s['paused'] == true ? 'Paused' : null,
              chevron: true,
              onTap: () => showActions(context, title: '${s['name']}', actions: [
                PxAction('Rename', () async {
                  final v = await showTextInput(context, title: 'Rename', initial: '${s['name']}', confirm: 'Save', maxLength: 40);
                  if (v != null && v.trim().isNotEmpty) await _load('/vpn/admin/server/edit', {'id': s['id'], 'name': v.trim()});
                }),
                PxAction(s['paused'] == true ? 'Resume' : 'Pause', () => _load('/vpn/admin/server/edit', {'id': s['id'], 'paused': s['paused'] != true})),
                PxAction('Remove', () async {
                  final ok = await showConfirm(context, title: 'Remove ${s['name']}?', confirm: 'Remove', destructive: true);
                  if (ok) await _load('/vpn/admin/server/remove', {'id': s['id']});
                }, destructive: true),
              ]),
            ),
          PxRow(
            key: const ValueKey('admin-vpn-add'),
            title: 'Add server',
            accentTitle: true,
            onTap: () async {
              final v = await showTextInput(context, title: 'Add server', placeholder: 'PXVPN1:…', confirm: 'Add', maxLength: 2000);
              if (v != null && v.trim().isNotEmpty) await _load('/vpn/admin/server/add', {'code': v.trim()});
            },
          ),
        ]),
        if (servers.isEmpty) Padding(padding: const EdgeInsets.all(Space.xl), child: Text('No locations yet', style: PxType.subhead.copyWith(color: c.secondaryLabel))),
      ],
    ]);
  }
}
