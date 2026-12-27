import 'app_sheet.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/settings/settings_service.dart';
import '../theme/app_theme.dart';

/// "Mute notifications" for one chat or group, with a choice of how long.
class MuteButton extends StatefulWidget {
  final String conversationId;
  const MuteButton({super.key, required this.conversationId});

  @override
  State<MuteButton> createState() => _MuteButtonState();
}

class _MuteButtonState extends State<MuteButton> {
  final _settings = SettingsService();

  String _label() {
    final until = _settings.muteUntil(widget.conversationId);
    if (until == null) return 'Mute notifications';
    if (until == -1) return 'Muted (tap to change)';
    final when = DateTime.fromMillisecondsSinceEpoch(until);
    final sameDay = DateUtils.isSameDay(when, DateTime.now());
    return 'Muted until ${sameDay ? DateFormat('HH:mm').format(when) : DateFormat('d MMM, HH:mm').format(when)}';
  }

  Future<void> _choose() async {
    final muted = _settings.muteUntil(widget.conversationId) != null;
    final now = DateTime.now();
    final picked = await showAppSheet<int?>(
      context: context,
      backgroundColor: AppTheme.menu,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheet) {
        Widget opt(String title, int? value, {IconData icon = Icons.notifications_off_outlined}) =>
            ListTile(
              leading: Icon(icon, color: AppTheme.primary),
              title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              onTap: () => Navigator.pop(sheet, value),
            );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              opt('1 hour', now.add(const Duration(hours: 1)).millisecondsSinceEpoch),
              opt('8 hours', now.add(const Duration(hours: 8)).millisecondsSinceEpoch),
              opt('1 week', now.add(const Duration(days: 7)).millisecondsSinceEpoch),
              opt('Until I turn it back on', -1),
              if (muted) opt('Unmute', 0, icon: Icons.notifications_active_outlined),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (picked == null) return; // dismissed
    await _settings.setMute(widget.conversationId, picked == 0 ? null : picked);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final muted = _settings.muteUntil(widget.conversationId) != null;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: _choose,
        icon: Icon(muted ? Icons.notifications_off_rounded : Icons.notifications_none_rounded, size: 18),
        label: Text(_label()),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: BorderSide(color: AppTheme.border),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }
}
