import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/profile/avatar_store.dart';

/// A contact's picture if you've set one, otherwise their initial on a
/// colour that stays the same for that person.
class ContactAvatar extends StatelessWidget {
  final String deviceId;
  final String name;
  final double size;
  final double radius;

  /// Shown instead of an initial when there is no picture (used for groups).
  final IconData? icon;

  const ContactAvatar({
    super.key,
    required this.deviceId,
    required this.name,
    this.size = 52,
    this.radius = 16,
    this.icon,
  });

  static const _colors = [
    Color(0xFF14B8A6),
    Color(0xFF00BCD4),
    Color(0xFF4CAF50),
    Color(0xFFFF5722),
    Color(0xFF3B82F6),
    Color(0xFFFF9800),
  ];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AvatarStore.changes,
      builder: (context, _, __) {
        final path = AvatarStore.pathFor(deviceId) ?? AvatarStore.sharedPathFor(deviceId);
        final color = _colors[deviceId.codeUnitAt(0) % _colors.length];

        if (path != null) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Image.file(
              File(path),
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * 3).round(),
              errorBuilder: (_, __, ___) => _initial(color),
            ),
          );
        }
        return _initial(color);
      },
    );
  }

  Widget _initial(Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color.withOpacity(0.15),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Center(
          child: icon != null
              ? Icon(icon, size: size * 0.5, color: color)
              : Text(
            (name.isEmpty ? '?' : name[0]).toUpperCase(),
            style: TextStyle(
              fontSize: size * 0.38,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      );
}
