import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../app/bar_prefs.dart';
import '../../core/mail/mail_service.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/shield/shield.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import '../../peerz/pz_store.dart';

/// Appearance › Extra › Bottom bar: the order of the tabs, which show, and their icons.
class BottomBarPage extends StatelessWidget {
  const BottomBarPage({super.key});

  /// The tabs this phone has at all (a feature that's off has no tab to show).
  static List<String> available() => [
        for (final id in BarPrefs.instance.order)
          if (switch (id) {
            'calls' => AppPrefs.instance.b('allowCalls'),
            'peerz' => PeerZ.instance.enabled,
            'cloud' => AppPrefs.instance.b('cloudBeta'),
            'mail' => MailService.instance.setUp,
            'vpn' => Shield.instance.shown.value,
            _ => true,
          })
            id,
      ];

  static bool isOn(String id) => switch (id) {
        'calls' || 'peerz' => !BarPrefs.instance.hidden(id),
        'cloud' => AppPrefs.instance.b('cloudTab'),
        'mail' => MailService.instance.inBottomBar,
        'vpn' => BarPrefs.instance.vpnTab,
        _ => true,
      };

  static Future<void> setOn(String id, bool v) async {
    switch (id) {
      case 'calls':
      case 'peerz':
        await BarPrefs.instance.setHidden(id, !v);
      case 'cloud':
        AppPrefs.instance.set('cloudTab', v);
      case 'mail':
        await MailService.instance.setInBottomBar(v);
      case 'vpn':
        await BarPrefs.instance.setVpnTab(v);
    }
  }

  /// Whether one more tab fits (six at most).
  static bool roomForOne() => available().where(isOn).length < BarPrefs.most;

  Future<void> _icon(BuildContext context, String id) async {
    final choices = BarPrefs.icons[id];
    if (choices == null) return;
    await showActions(context, title: BarPrefs.names[id], actions: [
      for (var i = 0; i < choices.length; i++)
        PxAction(i == BarPrefs.instance.iconOf(id) ? 'Style ${i + 1} ✓' : 'Style ${i + 1}', () => BarPrefs.instance.setIcon(id, i), icon: id == 'vpn' && i == 0 ? CupertinoIcons.textformat : choices[i].$1),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([BarPrefs.instance, AppPrefs.instance, MailService.instance]),
      builder: (context, _) {
        final c = context.px;
        final ids = available();
        return PxListPage(title: 'Bottom bar', children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppPrefs.instance.d('cardRadius')),
              child: ColoredBox(
                color: c.cell,
                child: ReorderableListView(
                  key: const ValueKey('bar-list'),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorder: (from, to) {
                    if (to > from) to--;
                    final list = [...ids];
                    list.insert(to, list.removeAt(from));
                    Haptics.tick();
                    // The ones not shown here keep their places after these.
                    unawaited(BarPrefs.instance.setOrder([...list, ...BarPrefs.instance.order.where((x) => !list.contains(x))]));
                  },
                  children: [
                    for (var i = 0; i < ids.length; i++)
                      Material(
                        key: ValueKey('bar-${ids[i]}'),
                        color: c.cell,
                        child: InkWell(
                          onTap: BarPrefs.icons[ids[i]] == null ? null : () => _icon(context, ids[i]),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 10),
                            child: Row(children: [
                              ReorderableDragStartListener(index: i, child: Padding(padding: const EdgeInsets.only(right: Space.m), child: Icon(CupertinoIcons.line_horizontal_3, color: c.tertiaryLabel))),
                              SizedBox(width: 30, child: Center(child: _preview(c, ids[i]))),
                              const SizedBox(width: Space.m),
                              Expanded(child: Text(BarPrefs.names[ids[i]]!, style: PxType.body.copyWith(color: c.label))),
                              if (!BarPrefs.fixed.contains(ids[i]))
                                CupertinoSwitch(
                                  key: ValueKey('bar-on-${ids[i]}'),
                                  value: isOn(ids[i]),
                                  activeTrackColor: c.accent,
                                  onChanged: (v) {
                                    if (v && !roomForOne()) {
                                      showToast(context, 'Seven tabs at most. Hide one first');
                                      return;
                                    }
                                    Haptics.tick();
                                    unawaited(setOn(ids[i], v));
                                  },
                                ),
                            ]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.section),
          PxSection(children: [
            PxRow(
              key: const ValueKey('bar-reset'),
              title: 'Reset to default',
              destructive: true,
              onTap: () async {
                final ok = await showConfirm(context, title: 'Reset the bottom bar?', confirm: 'Reset', destructive: true);
                if (ok) await BarPrefs.instance.reset();
              },
            ),
          ]),
        ]);
      },
    );
  }

  Widget _preview(PxColors c, String id) {
    if (id == 'peerz') return Icon(CupertinoIcons.camera, color: c.secondaryLabel);
    final v = BarPrefs.instance.iconOf(id);
    if (id == 'vpn' && v == 0) return VpnMark(size: 24, color: c.secondaryLabel);
    final ic = BarPrefs.icons[id];
    return Icon(ic == null ? CupertinoIcons.circle : ic[v].$1, color: c.secondaryLabel);
  }
}
