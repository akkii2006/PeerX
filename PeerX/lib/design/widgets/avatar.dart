import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/people/people.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/profile/avatar_store.dart';
import '../tokens.dart';
import '../../core/news/peerx_news.dart';

/// A round picture: the photo you set, the group's picture, or initials on
/// the person's colour. Optional green dot for online and a ring for moments.
class PxAvatar extends StatelessWidget {
  final String id;
  final String name;
  final double size;
  final bool group;
  final bool online;
  final bool ring;

  const PxAvatar({
    super.key,
    required this.id,
    required this.name,
    this.size = 52,
    this.group = false,
    this.online = false,
    this.ring = false,
  });

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1 || AppPrefs.instance.b('singleInitial')) return parts.first.characters.first.toUpperCase();
    return (parts.first.characters.first + parts.last.characters.first).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: Listenable.merge([AvatarStore.changes, People.instance]),
      builder: (context, _) {
        final path = AvatarStore.pathFor(id) ?? AvatarStore.sharedPathFor(id);
        final color = People.instance.colorOf(id);
        Widget face;
        if (isPeerXNews(id)) {
          face = ClipRRect(
            borderRadius: BorderRadius.circular(size * AppPrefs.instance.d('avatarRound')),
            child: Image.asset('assets/icons/icon.png', width: size, height: size, fit: BoxFit.cover, cacheWidth: (size * 3).round()),
          );
        } else if (path != null) {
          face = ClipRRect(
            borderRadius: BorderRadius.circular(size * AppPrefs.instance.d('avatarRound')),
            child: Image.file(
              File(path),
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * 3).round(),
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => _initialsFace(color),
            ),
          );
        } else {
          face = _initialsFace(color);
        }
        if (ring) {
          face = Container(
            padding: EdgeInsets.all(size * 0.05),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: SweepGradient(colors: [c.accent, const Color(0xFFAF52DE), c.accent]),
            ),
            child: Container(
              padding: EdgeInsets.all(size * 0.035),
              decoration: BoxDecoration(shape: BoxShape.circle, color: c.background),
              child: face,
            ),
          );
        }
        if (!online) return SizedBox(width: size, height: size, child: face);
        final dot = (size * 0.26).clamp(10.0, 18.0);
        return SizedBox(
          width: size,
          height: size,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: face),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: dot,
                  height: dot,
                  decoration: BoxDecoration(
                    color: c.online,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.background, width: 2.5),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _initialsFace(Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * AppPrefs.instance.d('avatarRound')),
        color: color,
      ),
      alignment: Alignment.center,
      child: group
          ? Icon(CupertinoIcons.person_2_fill, color: Colors.white, size: size * 0.46)
          : Text(
              _initials,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.4,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.5,
              ),
            ),
    );
  }
}

/// Opens someone's picture full screen (pinch to zoom, tap to close).
/// Does nothing if they have no picture.
void showAvatarPicture(BuildContext context, String id, String name) {
  final path = AvatarStore.pathFor(id) ?? AvatarStore.sharedPathFor(id);
  if (path == null) return;
  Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
    opaque: false,
    barrierColor: Colors.black,
    transitionDuration: const Duration(milliseconds: 260),
    reverseTransitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (ctx, anim, _) => FadeTransition(
      opacity: anim,
      child: _AvatarViewer(id: id, name: name, path: path),
    ),
  ));
}

class _AvatarViewer extends StatelessWidget {
  final String id;
  final String name;
  final String path;
  const _AvatarViewer({required this.id, required this.name, required this.path});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    void close() => Navigator.of(context).pop();
    return Material(
      color: Colors.black,
      child: Stack(children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: close,
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0).abs() > 300) close();
            },
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              child: Center(
                child: Hero(
                  tag: 'avatar-$id',
                  child: Image.file(File(path), fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: top + 4,
          left: 4,
          right: 16,
          child: Row(children: [
            CupertinoButton(
              padding: const EdgeInsets.all(12),
              onPressed: close,
              child: const Icon(CupertinoIcons.xmark, color: Colors.white, size: 22),
            ),
            Expanded(
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600, decoration: TextDecoration.none)),
            ),
          ]),
        ),
      ]),
    );
  }
}
