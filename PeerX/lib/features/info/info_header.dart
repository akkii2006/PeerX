import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/settings/app_prefs.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';

/// The top of an info page: a big picture, the name, a line under it, and a
/// row of quick actions.
class InfoHeader extends StatelessWidget {
  final String id;
  final String name;
  final String subtitle;
  final bool group;
  final List<InfoAction> actions;
  final VoidCallback? onAvatarTap;
  const InfoHeader({super.key, required this.id, required this.name, required this.subtitle, this.group = false, required this.actions, this.onAvatarTap});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.section),
      child: Column(children: [
        GestureDetector(
          onTap: onAvatarTap,
          child: Hero(tag: 'avatar-$id', child: PxAvatar(id: id, name: name, size: 108, group: group)),
        ),
        const SizedBox(height: Space.m),
        Text(name, textAlign: TextAlign.center, style: PxType.title1.copyWith(color: c.label)),
        const SizedBox(height: 2),
        Text(subtitle, textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
        if (AppPrefs.instance.b('infoActions')) const SizedBox(height: Space.xl),
        if (AppPrefs.instance.b('infoActions')) Row(children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: Space.s),
            Expanded(child: _ActionTile(actions[i])),
          ],
        ]),
      ]),
    );
  }
}

class InfoAction {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;
  const InfoAction(this.icon, this.label, this.onTap, {this.active = false});
}

class _ActionTile extends StatelessWidget {
  final InfoAction a;
  const _ActionTile(this.a);

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Pressable(
      onTap: a.onTap,
      child: Container(
        height: 64,
        decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(14)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(a.icon, color: a.active ? c.warning : c.accent, size: 24),
          const SizedBox(height: 4),
          Text(a.label, style: PxType.caption.copyWith(color: a.active ? c.warning : c.accent, fontWeight: FontWeight.w500)),
        ]),
      ),
    );
  }
}

/// Small helper for the "ID" row with copy.
class IdLine extends StatelessWidget {
  final String id;
  const IdLine(this.id, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Text(
      id,
      textAlign: TextAlign.center,
      style: PxType.caption.copyWith(color: c.tertiaryLabel, fontFamily: 'monospace', letterSpacing: 0.5),
    );
  }
}

const shieldIcon = CupertinoIcons.lock_shield_fill;
