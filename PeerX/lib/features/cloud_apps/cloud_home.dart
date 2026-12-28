import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/cloud/cloud_apps.dart';
import '../../core/settings/app_prefs.dart';
import '../../design/tokens.dart';
import '../cloud/cloud_browser.dart';
import 'calendar_pages.dart';
import 'notes_pages.dart';
import 'passwords_pages.dart';

/// PeerX Cloud: Files · Notes · Calendar · Passwords.
class CloudHome extends StatefulWidget {
  const CloudHome({super.key});
  @override
  State<CloudHome> createState() => _CloudHomeState();
}

class _CloudHomeState extends State<CloudHome> {
  // Never reopens on Passwords: that would ask for Face ID every time Cloud opens.
  late int _i = AppPrefs.instance.i('cloudSection').clamp(0, 3) == 3 ? 0 : AppPrefs.instance.i('cloudSection').clamp(0, 3);

  @override
  void initState() {
    super.initState();
    unawaited(CloudApps.start());
  }

  void _go(int i) {
    setState(() => _i = i);
    AppPrefs.instance.set('cloudSection', i);
  }

  @override
  Widget build(BuildContext context) {
    final bar = CloudSwitcher(index: _i, onChanged: _go);
    return IndexedStack(index: _i, children: [
      CloudBrowser(folder: '', header: bar),
      NotesHome(header: bar),
      CalendarHome(header: bar),
      PasswordsHome(header: bar, active: _i == 3),
    ]);
  }
}

class CloudSwitcher extends StatelessWidget {
  final int index;
  final ValueChanged<int> onChanged;
  const CloudSwitcher({super.key, required this.index, required this.onChanged});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.m),
        child: SizedBox(
          width: double.infinity,
          child: CupertinoSlidingSegmentedControl<int>(
            key: const ValueKey('cloud-switcher'),
            groupValue: index,
            children: const {0: Text('Files'), 1: Text('Notes'), 2: Text('Calendar'), 3: Text('Passwords')},
            onValueChanged: (v) => v == null ? null : onChanged(v),
          ),
        ),
      );
}
