import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/people/people.dart';
import '../../data/db/database.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';

/// Contacts you can message or add to a group: paired, not removed, and with
/// a real key.
Stream<List<Contact>> watchPickableContacts() => database.contactsDao.watchContactList().map((l) {
      final out = l.where((c) => c.publicKey != c.deviceId).toList();
      out.sort((a, b) => People.instance.nameOf(a.deviceId).toLowerCase().compareTo(People.instance.nameOf(b.deviceId).toLowerCase()));
      return out;
    });

/// A sheet to choose several contacts. Returns null if cancelled.
Future<List<Contact>?> pickContacts(BuildContext context, {required String title, Set<String> exclude = const {}, int max = 30, String done = 'Add'}) {
  return Navigator.of(context).push<List<Contact>>(CupertinoPageRoute(
    fullscreenDialog: true,
    builder: (_) => _PickerPage(title: title, exclude: exclude, max: max, done: done),
  ));
}

class _PickerPage extends StatefulWidget {
  final String title;
  final Set<String> exclude;
  final int max;
  final String done;
  const _PickerPage({required this.title, required this.exclude, required this.max, required this.done});

  @override
  State<_PickerPage> createState() => _PickerPageState();
}

class _PickerPageState extends State<_PickerPage> {
  final _picked = <String, Contact>{};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: CupertinoNavigationBar(
        backgroundColor: c.glassTint,
        leading: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        middle: Text(widget.title, style: PxType.headline.copyWith(color: c.label)),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _picked.isEmpty ? null : () => Navigator.pop(context, _picked.values.toList()),
          child: Text(widget.done, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
      body: StreamBuilder<List<Contact>>(
        stream: watchPickableContacts(),
        builder: (context, snap) {
          final all = (snap.data ?? const <Contact>[]).where((x) => !widget.exclude.contains(x.deviceId)).toList();
          final shown = _q.isEmpty ? all : all.where((x) => People.instance.nameOf(x.deviceId).toLowerCase().contains(_q)).toList();
          if (snap.hasData && all.isEmpty) {
            return const PxEmptyState(icon: CupertinoIcons.person_2, title: 'No one to add', message: 'Everyone you know is already here.');
          }
          return ListView(
            padding: const EdgeInsets.only(top: Space.m, bottom: Space.xxxl),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.m),
                child: PxSearchField(onChanged: (v) => setState(() => _q = v.trim().toLowerCase())),
              ),
              if (_picked.isNotEmpty)
                SizedBox(
                  height: 84,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: Space.page),
                    children: [
                      for (final p in _picked.values)
                        Padding(
                          padding: const EdgeInsets.only(right: Space.m),
                          child: GestureDetector(
                            onTap: () => setState(() => _picked.remove(p.deviceId)),
                            child: Column(children: [
                              Stack(clipBehavior: Clip.none, children: [
                                PxAvatar(id: p.deviceId, name: People.instance.nameOf(p.deviceId), size: 52),
                                Positioned(
                                  right: -2,
                                  top: -2,
                                  child: Icon(CupertinoIcons.xmark_circle_fill, size: 20, color: c.secondaryLabel),
                                ),
                              ]),
                              const SizedBox(height: 4),
                              SizedBox(
                                width: 60,
                                child: Text(People.instance.nameOf(p.deviceId), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: PxType.caption.copyWith(color: c.label)),
                              ),
                            ]),
                          ),
                        ),
                    ],
                  ),
                ),
              PxSection(children: [
                for (final x in shown)
                  PxRow(
                    leading: PxAvatar(id: x.deviceId, name: People.instance.nameOf(x.deviceId), size: 40),
                    title: People.instance.nameOf(x.deviceId),
                    trailing: Icon(
                      _picked.containsKey(x.deviceId) ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                      color: _picked.containsKey(x.deviceId) ? c.accent : c.tertiaryLabel,
                      size: 24,
                    ),
                    onTap: () {
                      Haptics.tick();
                      setState(() {
                        if (_picked.remove(x.deviceId) == null && _picked.length < widget.max) _picked[x.deviceId] = x;
                      });
                    },
                  ),
              ]),
            ],
          );
        },
      ),
    );
  }
}
