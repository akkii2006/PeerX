import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/mail/mail_pic.dart';
import '../../core/mail/mail_service.dart';
import '../../design/tokens.dart';

/// A round avatar with the first letter, coloured by the address.
class MailAvatar extends StatelessWidget {
  final String name;
  final String addr;
  final double size;
  const MailAvatar({super.key, required this.name, required this.addr, this.size = 40});

  static const _colors = [Color(0xFF3D7BFF), Color(0xFF30D158), Color(0xFFFF9F0A), Color(0xFFFF375F), Color(0xFF5E5CE6), Color(0xFF64D2FF), Color(0xFFBF5AF2), Color(0xFFFF6B35)];

  @override
  Widget build(BuildContext context) {
    // PeerX Mail's own emails (the welcome email) wear the PeerX logo.
    if (addr == 'hello@$mailDomain') {
      return ClipOval(
        child: Container(
          width: size,
          height: size,
          color: Colors.black,
          child: Transform.scale(scale: 1.8, child: Image.asset('assets/icons/icon.png', fit: BoxFit.cover, cacheWidth: 192)),
        ),
      );
    }
    // A PeerX Mail address with a picture shows it; everyone else, their initial.
    if (addr.toLowerCase().endsWith('@$mailDomain')) {
      return ValueListenableBuilder<MailPic?>(
        valueListenable: MailService.instance.picOf(addr),
        builder: (context, pic, _) => pic == null ? _initial(context) : MailPicView(pic: pic, addr: addr, size: size),
      );
    }
    return _initial(context);
  }

  Widget _initial(BuildContext context) {
    final t = (name.isNotEmpty ? name : addr).trim();
    final letter = t.isEmpty ? '?' : t.characters.first.toUpperCase();
    final col = _colors[addr.hashCode.abs() % _colors.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: col, shape: BoxShape.circle),
      child: Text(letter, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * 0.42)),
    );
  }
}

/// "9:41", "Yesterday", "Mon", "12 Mar", "12/03/25".
String mailTime(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  String two(int x) => x.toString().padLeft(2, '0');
  if (diff == 0) return '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${two(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
  if (diff == 1) return 'Yesterday';
  if (diff < 7) return const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1];
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  if (d.year == now.year) return '${d.day} ${m[d.month - 1]}';
  return '${two(d.day)}/${two(d.month)}/${(d.year % 100).toString().padLeft(2, '0')}';
}

/// The full date and time, for a message's header.
String mailFullTime(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${d.day} ${m[d.month - 1]} ${d.year}, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// An envelope that opens Mail (Cloud's top bar). No unread dot here.
class MailIconButton extends StatelessWidget {
  final VoidCallback onTap;
  const MailIconButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) => CupertinoButton(
        key: const ValueKey('mail-open'),
        padding: EdgeInsets.zero,
        minSize: 36,
        onPressed: onTap,
        child: Icon(CupertinoIcons.envelope, color: context.px.accent),
      );
}

/// A picture in a circle: the photo, or the gradient drawn for this address.
class MailPicView extends StatelessWidget {
  final MailPic pic;
  final String addr;
  final double size;
  const MailPicView({super.key, required this.pic, required this.addr, required this.size});

  @override
  Widget build(BuildContext context) => ClipOval(
        child: SizedBox(
          width: size,
          height: size,
          child: pic.kind == 'photo'
              ? Image.memory(pic.photo!, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round())
              : CustomPaint(painter: _GradPainter(addr, pic.style, pic.seed)),
        ),
      );
}

class _GradPainter extends CustomPainter {
  final String addr;
  final int style, seed;
  const _GradPainter(this.addr, this.style, this.seed);
  @override
  void paint(Canvas canvas, Size size) => paintMailGrad(canvas, size, addr, style, seed);
  @override
  bool shouldRepaint(_GradPainter o) => o.addr != addr || o.style != style || o.seed != seed;
}
