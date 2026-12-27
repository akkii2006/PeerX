import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../glass.dart';
import '../tokens.dart';

/// Pushes a page with the iOS slide and swipe-back, on every platform.
Future<T?> pushPage<T>(BuildContext context, Widget page, {bool fullscreen = false}) {
  return Navigator.of(context).push<T>(
    CupertinoPageRoute<T>(builder: (_) => page, fullscreenDialog: fullscreen),
  );
}

/// The large-title bar that collapses into a glass bar as you scroll.
class PxLargeTitleBar extends StatelessWidget {
  final String title;
  final Widget? leading;
  final Widget? trailing;
  final Widget? bottom; // e.g. a search field
  final double bottomHeight;
  final String? previousTitle;
  /// Something small right after the title (e.g. a status dot).
  final Widget? titleTrailing;

  const PxLargeTitleBar({super.key, required this.title, this.leading, this.trailing, this.bottom, this.bottomHeight = 0, this.previousTitle, this.titleTrailing});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ValueListenableBuilder<bool>(
      valueListenable: GlassQuality.instance.liveBlur,
      builder: (context, live, _) => CupertinoSliverNavigationBar(
        largeTitle: titleTrailing == null ? Text(title) : Row(mainAxisSize: MainAxisSize.min, children: [Text(title), titleTrailing!]),
        leading: leading,
        trailing: trailing,
        previousPageTitle: previousTitle,
        backgroundColor: live ? c.glassTint : c.background,
        border: Border(bottom: BorderSide(color: c.separator.withOpacity(0.5), width: 0.0)),
        stretch: true,
        transitionBetweenRoutes: false,
        bottom: bottom == null
            ? null
            : PreferredSize(
                preferredSize: Size.fromHeight(bottomHeight),
                child: SizedBox(height: bottomHeight, child: bottom),
              ),
        bottomMode: bottom == null ? null : NavigationBarBottomMode.automatic,
      ),
    );
  }
}

/// A plain glass top bar for pushed pages (title in the middle, back on the
/// left), placed above content that scrolls under it.
class PxTopBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget? title;
  final Widget? leading;
  final List<Widget> actions;
  final bool back;
  const PxTopBar({super.key, this.title, this.leading, this.actions = const [], this.back = true});

  @override
  Size get preferredSize => const Size.fromHeight(52);

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final top = MediaQuery.of(context).padding.top;
    final canPop = Navigator.of(context).canPop();
    return GlassSurface(
      border: false,
      child: Container(
        padding: EdgeInsets.only(top: top),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.separator.withOpacity(0.6), width: 0.5))),
        child: SizedBox(
          height: 52,
          child: NavigationToolbar(
            leading: leading ??
                (back && canPop
                    ? CupertinoButton(
                        padding: const EdgeInsets.only(left: Space.s),
                        onPressed: () => Navigator.maybePop(context),
                        child: Icon(CupertinoIcons.chevron_back, color: c.accent, size: 28),
                      )
                    : null),
            middle: title == null
                ? null
                : DefaultTextStyle(style: PxType.headline.copyWith(color: c.label), child: title!),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [...actions, const SizedBox(width: Space.xs)]),
            middleSpacing: Space.s,
          ),
        ),
      ),
    );
  }
}
