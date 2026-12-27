import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/notifications/sounds.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/page.dart';

/// Pick a notification sound. Tapping one plays it. For a single chat, the
/// first choice is "Same as the app".
class SoundPage extends StatefulWidget {
  final String title;
  final String? chat; // null: the sound for the whole app
  const SoundPage({super.key, required this.title, this.chat});

  @override
  State<SoundPage> createState() => _SoundPageState();
}

class _SoundPageState extends State<SoundPage> {
  late String _now = widget.chat == null ? Sounds.app : Sounds.chatChoice(widget.chat!);

  Future<void> _pick(String id) async {
    Haptics.tick();
    setState(() => _now = id);
    Sounds.preview(id == '' ? Sounds.app : id);
    if (widget.chat == null) {
      await Sounds.setApp(id);
    } else {
      await Sounds.setChat(widget.chat!, id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    Widget row(String id, String label) => PxRow(
          title: label,
          trailing: _now == id ? Icon(CupertinoIcons.checkmark_alt, color: c.accent, size: 22) : null,
          onTap: () => _pick(id),
        );
    return PxListPage(title: widget.title, children: [
      PxSection(children: [
        if (widget.chat != null) row('', 'Same as the app'),
        for (final s in notifSounds) row(s.id, s.label),
      ]),
    ]);
  }
}
