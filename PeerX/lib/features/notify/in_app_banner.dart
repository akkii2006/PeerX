import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/chats/open_chat.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/settings/settings_service.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';

/// A message arrived while PeerX is open but you are somewhere else (another
/// chat, the chat list, PeerZ, settings): a card slides down from the top.
/// Tap it to open the chat; swipe it up to dismiss; it goes by itself.
class InAppBanner {
  InAppBanner._();

  /// Where banners are drawn. Set by the app at start.
  static GlobalKey<NavigatorState>? navigator;

  /// Opens a PeerX chat (set by the app at start).
  static Future<void> Function(String conversationId)? openChat;

  static OverlayEntry? _entry;
  static _BannerData? _data;
  static final _changes = ValueNotifier<int>(0);
  static Timer? _hide;

  static const showFor = Duration(seconds: 4);

  /// A PeerX message. Nothing shows for the chat you are in, for muted chats,
  /// or with banners turned off.
  static void message({
    required String conversationId,
    required String title,
    required String body,
    required String avatarId,
    required String avatarName,
    bool group = false,
    VoidCallback? onTap,
  }) {
    if (OpenChats.isOpen(conversationId)) return;
    if (SettingsService().isMuted(conversationId)) return;
    _show(_BannerData(key: conversationId, title: title, body: body, avatarId: avatarId, avatarName: avatarName, group: group, onTap: onTap ?? () => openChat?.call(conversationId)));
  }

  /// A PeerZ message. Nothing shows if that PeerZ chat is open.
  static void peerz({required String peer, required String title, required String body, required VoidCallback onTap}) {
    if (OpenChats.isOpenPz(peer)) return;
    _show(_BannerData(key: 'pz:$peer', title: title, body: body, avatarId: peer, avatarName: title, peerz: true, onTap: onTap));
  }

  /// A message on one of my chat links.
  static void web({required String key, required String title, required String body, required VoidCallback onTap}) {
    _show(_BannerData(key: 'web:$key', title: title, body: body, avatarId: '', avatarName: title, onTap: onTap));
  }

  static bool get _on => AppPrefs.instance.b('inAppBanners');

  static void _show(_BannerData d) {
    if (!_on) return;
    // With the app lock on, a banner says nothing about who or what.
    final hide = SettingsService().rawString('app_lock_on') == '1';
    final shown = hide ? _BannerData(key: d.key, title: 'PeerX', body: 'New message', avatarId: '', avatarName: '', onTap: d.onTap, plain: true) : d;
    final overlay = navigator?.currentState?.overlay;
    if (overlay == null) return;
    // Several quick messages update the one banner instead of stacking.
    final again = _data?.key == shown.key;
    _data = again ? shown.copyWithCount((_data!.count) + 1) : shown;
    _changes.value++;
    if (_entry == null) {
      _entry = OverlayEntry(builder: (_) => _BannerHost(changes: _changes));
      overlay.insert(_entry!);
    }
    Haptics.tap();
    _hide?.cancel();
    _hide = Timer(showFor, dismiss);
  }

  static void dismiss() {
    _hide?.cancel();
    _hide = null;
    _entry?.remove();
    _entry = null;
    _data = null;
  }

  @visibleForTesting
  static String? get shownTitle => _data?.title;
  @visibleForTesting
  static String? get shownBody => _data?.body;
}

class _BannerData {
  final String key, title, body, avatarId, avatarName;
  final bool group, peerz, plain;
  final int count;
  final VoidCallback onTap;
  const _BannerData({required this.key, required this.title, required this.body, required this.avatarId, required this.avatarName, this.group = false, this.peerz = false, this.plain = false, this.count = 1, required this.onTap});
  _BannerData copyWithCount(int n) => _BannerData(key: key, title: title, body: body, avatarId: avatarId, avatarName: avatarName, group: group, peerz: peerz, plain: plain, count: n, onTap: onTap);
}

class _BannerHost extends StatefulWidget {
  final ValueNotifier<int> changes;
  const _BannerHost({required this.changes});
  @override
  State<_BannerHost> createState() => _BannerHostState();
}

class _BannerHostState extends State<_BannerHost> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 260))..forward();
  double _drag = 0;

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    await _anim.reverse();
    InAppBanner.dismiss();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Positioned(
      left: 10,
      right: 10,
      top: top + 6,
      child: ValueListenableBuilder<int>(
        valueListenable: widget.changes,
        builder: (context, _, __) {
          final d = InAppBanner._data;
          if (d == null) return const SizedBox.shrink();
          final c = context.px;
          return SlideTransition(
            position: Tween(begin: const Offset(0, -1.4), end: Offset.zero).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic)),
            child: Transform.translate(
              offset: Offset(0, _drag < 0 ? _drag : 0),
              child: GestureDetector(
                key: const ValueKey('in-app-banner'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  final tap = d.onTap;
                  InAppBanner.dismiss();
                  tap();
                },
                onVerticalDragUpdate: (e) => setState(() => _drag += e.delta.dy),
                onVerticalDragEnd: (e) {
                  if (_drag < -24 || (e.primaryVelocity ?? 0) < -300) {
                    _close();
                  } else {
                    setState(() => _drag = 0);
                  }
                },
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
                    decoration: BoxDecoration(
                      color: c.elevated,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: c.separator.withValues(alpha: 0.6), width: 0.5),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: 18, offset: const Offset(0, 6))],
                    ),
                    child: Row(children: [
                      if (d.plain)
                        Icon(CupertinoIcons.chat_bubble_fill, color: c.accent, size: 30)
                      else if (d.peerz)
                        Icon(CupertinoIcons.camera_fill, color: c.accent, size: 30)
                      else
                        PxAvatar(id: d.avatarId, name: d.avatarName, size: 38, group: d.group),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(d.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 1),
                          Text(d.count > 1 ? '${d.body}  (+${d.count - 1})' : d.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
