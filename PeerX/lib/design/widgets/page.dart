import 'package:flutter/material.dart';
import '../../core/settings/app_prefs.dart';
import '../tokens.dart';
import 'nav.dart';

/// A scrolling page of sections under a glass top bar, like the settings pages.
class PxListPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final List<Widget> actions;
  const PxListPage({super.key, required this.title, required this.children, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: PxTopBar(title: Text(title), actions: actions),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.xl, bottom: Space.xxxl + AppPrefs.instance.bottomGap(context)),
        children: children,
      ),
    );
  }
}
