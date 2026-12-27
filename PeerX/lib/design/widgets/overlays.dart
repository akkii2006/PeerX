import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/settings/app_prefs.dart';
import '../glass.dart';
import '../haptics.dart';
import '../tokens.dart';

OverlayEntry? _toast;
Timer? _toastTimer;

/// A short glass message near the top of the screen.
void showToast(BuildContext context, String text, {IconData? icon}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _toastTimer?.cancel();
  _toast?.remove();
  final entry = OverlayEntry(builder: (ctx) => _Toast(text: text, icon: icon));
  _toast = entry;
  overlay.insert(entry);
  Haptics.tap();
  _toastTimer = Timer(Duration(milliseconds: (AppPrefs.instance.d('toastSeconds') * 1000).round()), () {
    if (_toast == entry) {
      entry.remove();
      _toast = null;
    }
  });
}

class _Toast extends StatelessWidget {
  final String text;
  final IconData? icon;
  const _Toast({required this.text, this.icon});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final atTop = AppPrefs.instance.b('toastTop');
    final inset = atTop ? MediaQuery.of(context).padding.top + Space.s : MediaQuery.of(context).padding.bottom + 90;
    return Positioned(
      top: atTop ? inset : null,
      bottom: atTop ? null : inset,
      left: Space.xxl,
      right: Space.xxl,
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Motion.normal,
          curve: Motion.spring,
          builder: (context, v, child) => Opacity(
            opacity: v.clamp(0, 1),
            child: Transform.translate(offset: Offset(0, (1 - v) * (AppPrefs.instance.b('toastTop') ? -24 : 24)), child: child),
          ),
          child: Center(
            child: GlassSurface(
              borderRadius: BorderRadius.circular(100),
              padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[Icon(icon, size: 18, color: c.accent), const SizedBox(width: Space.s)],
                  Flexible(
                    child: Text(
                      text,
                      textAlign: TextAlign.center,
                      style: PxType.subhead.copyWith(color: c.label, fontWeight: FontWeight.w500, decoration: TextDecoration.none),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A yes/no question. Returns true when the main action is chosen.
Future<bool> showConfirm(
  BuildContext context, {
  required String title,
  String? message,
  required String confirm,
  bool destructive = false,
  String cancel = 'Cancel',
}) async {
  final r = await showCupertinoDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(title),
      content: message == null ? null : Padding(padding: const EdgeInsets.only(top: 4), child: Text(message)),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: Text(cancel)),
        CupertinoDialogAction(
          isDefaultAction: !destructive,
          isDestructiveAction: destructive,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return r == true;
}

/// Asks for a line of text. Returns null if cancelled.
Future<String?> showTextInput(
  BuildContext context, {
  required String title,
  String? message,
  String initial = '',
  String placeholder = '',
  String confirm = 'Save',
  int maxLength = 60,
  int maxLines = 1,
}) async {
  final ctrl = TextEditingController(text: initial);
  final r = await showCupertinoDialog<String>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (message != null) Padding(padding: const EdgeInsets.only(top: 4, bottom: 8), child: Text(message)),
          const SizedBox(height: 8),
          CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: placeholder,
            maxLength: maxLength,
            minLines: 1,
            maxLines: maxLines,
            textCapitalization: TextCapitalization.sentences,
            onSubmitted: maxLines == 1 ? (v) => Navigator.pop(ctx, v) : null,
          ),
        ],
      ),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, ctrl.text), child: Text(confirm)),
      ],
    ),
  );
  ctrl.dispose();
  return r;
}

class PxAction {
  final String label;
  final IconData? icon;
  final bool destructive;
  final VoidCallback onTap;
  const PxAction(this.label, this.onTap, {this.icon, this.destructive = false});
}

/// A list of choices sliding up from the bottom, iOS style.
Future<void> showActions(BuildContext context, {String? title, String? message, required List<PxAction> actions}) {
  Haptics.tick();
  return showCupertinoModalPopup<void>(
    context: context,
    builder: (ctx) => Padding(
     padding: EdgeInsets.only(bottom: AppPrefs.instance.bottomGap(ctx)),
     child: CupertinoActionSheet(
      title: title == null ? null : Text(title),
      message: message == null ? null : Text(message),
      actions: [
        for (final a in actions)
          CupertinoActionSheetAction(
            isDestructiveAction: a.destructive,
            onPressed: () {
              Navigator.pop(ctx);
              a.onTap();
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (a.icon != null) ...[Icon(a.icon, size: 22), const SizedBox(width: 10)],
                Flexible(child: Text(a.label, overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('Cancel'),
      ),
     ),
    ),
  );
}

/// A rounded sheet that rises from the bottom, can be as tall as it needs,
/// and scrolls when its content is longer than the screen.
Future<T?> showPxSheet<T>(BuildContext context, {required WidgetBuilder builder, bool grabber = true}) {
  final c = context.px;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: c.isDark ? c.cell : c.groupedBackground,
    elevation: 0,
    barrierColor: Colors.black.withOpacity(0.35),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppPrefs.instance.d('sheetCorner')))),
    builder: (ctx) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.94),
      child: NotificationListener<ScrollUpdateNotification>(
       onNotification: (n) {
        // Pulling the sheet down past its top closes it.
        if (n.depth == 0 && n.metrics.pixels < -60 && n.dragDetails != null && MediaQuery.of(ctx).viewInsets.bottom == 0) {
          Navigator.of(ctx).maybePop();
        }
        return false;
       },
       child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom + AppPrefs.instance.bottomGap(ctx)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (grabber)
              Padding(
                padding: const EdgeInsets.only(top: Space.s, bottom: Space.xs),
                child: Container(
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(color: c.tertiaryLabel, borderRadius: BorderRadius.circular(3)),
                ),
              ),
            builder(ctx),
          ],
        ),
       ),
      ),
    ),
  );
}
