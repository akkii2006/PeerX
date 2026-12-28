import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import '../core/settings/settings_service.dart';

/// The bottom bar as each person likes it: the order of the tabs, which ones
/// show, and each one's icon. Kept on this phone only.
class BarPrefs extends ChangeNotifier {
  BarPrefs._();
  static final instance = BarPrefs._();

  /// Every tab there can be, in the default order.
  static const all = ['chats', 'calls', 'you', 'peerz', 'cloud', 'mail', 'vpn'];
  /// Always in the bar (so Settings can always be reached).
  static const fixed = {'chats', 'you'};
  static const most = 7;
  /// More than this many tabs: icons only (no room for the words).
  static const withLabels = 6;

  static const names = {'chats': 'Chats', 'calls': 'Calls', 'you': 'You', 'peerz': 'PeerZ', 'cloud': 'Cloud', 'mail': 'Mail', 'vpn': 'VPN'};

  /// The icon choices for each tab: (outline, filled). VPN's first is its own mark.
  static const icons = <String, List<(IconData, IconData)>>{
    'chats': [(CupertinoIcons.chat_bubble_2, CupertinoIcons.chat_bubble_2_fill), (CupertinoIcons.chat_bubble, CupertinoIcons.chat_bubble_fill), (CupertinoIcons.chat_bubble_text, CupertinoIcons.chat_bubble_text_fill)],
    'calls': [(CupertinoIcons.phone, CupertinoIcons.phone_fill), (CupertinoIcons.phone_arrow_up_right, CupertinoIcons.phone_fill_arrow_up_right), (CupertinoIcons.phone_circle, CupertinoIcons.phone_circle_fill)],
    'you': [(CupertinoIcons.person_crop_circle, CupertinoIcons.person_crop_circle_fill), (CupertinoIcons.person, CupertinoIcons.person_fill), (CupertinoIcons.gear, CupertinoIcons.gear_solid)],
    'cloud': [(CupertinoIcons.cloud, CupertinoIcons.cloud_fill), (CupertinoIcons.cloud_upload, CupertinoIcons.cloud_upload_fill), (CupertinoIcons.folder, CupertinoIcons.folder_fill)],
    'mail': [(CupertinoIcons.envelope, CupertinoIcons.envelope_fill), (CupertinoIcons.envelope_open, CupertinoIcons.envelope_open_fill), (CupertinoIcons.tray, CupertinoIcons.tray_fill)],
    'vpn': [(CupertinoIcons.globe, CupertinoIcons.globe), (CupertinoIcons.globe, CupertinoIcons.globe), (CupertinoIcons.shield, CupertinoIcons.shield_fill)],
  };

  List<String> _order = const [];
  Set<String> _hidden = {};
  Map<String, int> _icon = {};
  bool _vpn = false;
  bool _loaded = false;

  void _load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final o = [for (final x in jsonDecode(SettingsService().rawString('bar_order') ?? '[]') as List) '$x'].where(all.contains).toList();
      _order = [...o, ...all.where((x) => !o.contains(x))];
    } catch (_) {
      _order = [...all];
    }
    try {
      _hidden = {for (final x in jsonDecode(SettingsService().rawString('bar_hidden') ?? '[]') as List) '$x'};
    } catch (_) {}
    try {
      _icon = {for (final e in (jsonDecode(SettingsService().rawString('bar_icons') ?? '{}') as Map).entries) '${e.key}': (e.value as num).toInt()};
    } catch (_) {}
    _vpn = SettingsService().rawString('vpn_tab') == '1';
  }

  List<String> get order {
    _load();
    return _order;
  }

  /// Hidden by the person (Calls and PeerZ; the others have their own switches).
  bool hidden(String id) {
    _load();
    return _hidden.contains(id);
  }

  int iconOf(String id) {
    _load();
    final n = _icon[id] ?? 0;
    return n.clamp(0, (icons[id]?.length ?? 1) - 1);
  }

  /// VPN as a tab (instead of a row in You).
  bool get vpnTab {
    _load();
    return _vpn;
  }

  Future<void> setOrder(List<String> v) async {
    _order = [...v.where(all.contains), ...all.where((x) => !v.contains(x))];
    await SettingsService().putString('bar_order', jsonEncode(_order));
    notifyListeners();
  }

  Future<void> setHidden(String id, bool v) async {
    _load();
    if (v) {
      _hidden.add(id);
    } else {
      _hidden.remove(id);
    }
    await SettingsService().putString('bar_hidden', jsonEncode(_hidden.toList()));
    notifyListeners();
  }

  Future<void> setIcon(String id, int i) async {
    _load();
    _icon[id] = i;
    await SettingsService().putString('bar_icons', jsonEncode(_icon));
    notifyListeners();
  }

  Future<void> setVpnTab(bool v) async {
    _load();
    _vpn = v;
    await SettingsService().putString('vpn_tab', v ? '1' : '0');
    notifyListeners();
  }

  Future<void> reset() async {
    _order = [...all];
    _hidden = {};
    _icon = {};
    await SettingsService().putString('bar_order', '[]');
    await SettingsService().putString('bar_hidden', '[]');
    await SettingsService().putString('bar_icons', '{}');
    notifyListeners();
  }

  @visibleForTesting
  void forgetForTests() => _loaded = false;
}

/// PeerX VPN's mark: the letters VPN in a small rounded square (like iPhone Settings).
class VpnMark extends StatelessWidget {
  final double size;
  final Color color;
  final bool filled;
  const VpnMark({super.key, this.size = 26, required this.color, this.filled = false});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size * 0.78,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: filled ? color : null,
          border: filled ? null : Border.all(color: color, width: 1.6),
          borderRadius: BorderRadius.circular(size * 0.2),
        ),
        child: Text('VPN',
            style: TextStyle(fontSize: size * 0.34, fontWeight: FontWeight.w800, letterSpacing: -0.2, height: 1, color: filled ? CupertinoColors.white : color)),
      );
}
