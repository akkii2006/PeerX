import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/server/server_registry.dart';
import '../../core/identity/add_link.dart';
import '../../core/identity/identity_service.dart';
import '../../core/profile/avatar_store.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/settings/settings_service.dart';
import '../../design/glass.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';

/// First launch: what PeerX is, your name and picture, and your code.
class OnboardingPage extends StatefulWidget {
  final VoidCallback onDone;
  const OnboardingPage({super.key, required this.onDone});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _pages = PageController();
  final _name = TextEditingController(text: SettingsService().displayName);
  int _i = 0;

  @override
  void dispose() {
    _pages.dispose();
    _name.dispose();
    super.dispose();
  }

  void _next() {
    Haptics.tap();
    FocusScope.of(context).unfocus();
    if (_i == 0 && _name.text.trim().isNotEmpty) SettingsService().setDisplayName(_name.text);
    if (_i == 1) {
      AppPrefs.instance.setOnboarded();
      Haptics.success();
      widget.onDone();
      return;
    }
    _pages.nextPage(duration: Motion.slow, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final pad = MediaQuery.of(context).padding;
    return Scaffold(
      backgroundColor: c.background,
      body: Stack(children: [
        Padding(
          padding: EdgeInsets.fromLTRB(Space.xxl, pad.top + Space.xl, Space.xxl, pad.bottom + Space.l),
          child: Column(children: [
            Expanded(
              child: PageView(
                controller: _pages,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (i) => setState(() => _i = i),
                children: [_profile(c), _code(c)],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(2, (i) => AnimatedContainer(
                    duration: Motion.normal,
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: _i == i ? 22 : 7,
                    height: 7,
                    decoration: BoxDecoration(color: _i == i ? c.accent : c.fill, borderRadius: BorderRadius.circular(4)),
                  )),
            ),
            const SizedBox(height: Space.xl),
            PxButton(_i == 0 ? 'Continue' : 'Start chatting', onPressed: _i == 0 && _name.text.trim().isEmpty ? null : _next),
          ]),
        ),
      ]),
    );
  }

  Widget _welcome(PxColors c) {
    Widget point(IconData i, String t, String s) => Padding(
          padding: const EdgeInsets.only(bottom: Space.xl),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, color: c.accent, size: 28),
            const SizedBox(width: Space.l),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: PxType.headline.copyWith(color: c.label)),
                const SizedBox(height: 2),
                Text(s, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
              ]),
            ),
          ]),
        );
    return SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: Space.xxxl),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.6, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: Curves.elasticOut,
          builder: (context, v, child) => Transform.scale(scale: v, alignment: Alignment.centerLeft, child: child),
          child: GlassSurface(
            borderRadius: BorderRadius.circular(26),
            tint: c.accent,
            child: const SizedBox(width: 84, height: 84, child: Icon(CupertinoIcons.chat_bubble_2_fill, color: Colors.white, size: 44)),
          ),
        ),
        const SizedBox(height: Space.xxl),
        Text('Talk freely.', style: PxType.largeTitle.copyWith(color: c.label, fontSize: 40)),
        Text('Nobody else can listen.', style: PxType.largeTitle.copyWith(color: c.secondaryLabel, fontSize: 40)),
        const SizedBox(height: Space.xxxl),
        point(CupertinoIcons.lock_shield_fill, 'Encrypted end to end', 'Messages, photos, voice notes and calls. Only you and them can read them.'),
        point(CupertinoIcons.person_crop_circle_badge_xmark, 'No phone number, no account', 'You get a private ID that lives only on this phone.'),
        point(CupertinoIcons.sparkles, 'Made for real conversations', 'Reactions, replies, voice notes, video calls and chats you can make your own.'),
      ]),
    );
  }

  Widget _profile(PxColors c) {
    final me = IdentityService().deviceId;
    return ListenableBuilder(
      listenable: AvatarStore.changes,
      builder: (context, _) => SingleChildScrollView(
        child: Column(children: [
          const SizedBox(height: Space.xxxl),
          Text('What should people call you?', textAlign: TextAlign.center, style: PxType.title1.copyWith(color: c.label)),
          const SizedBox(height: Space.s),
          Text('People see this when you send them a request.', textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
          const SizedBox(height: Space.xxl),
          GestureDetector(
            onTap: () => AvatarStore.choose(me),
            child: Stack(clipBehavior: Clip.none, children: [
              PxAvatar(id: me, name: _name.text.isEmpty ? '?' : _name.text, size: 112),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle, border: Border.all(color: c.background, width: 3)),
                  child: Icon(CupertinoIcons.camera_fill, size: 16, color: c.onAccent),
                ),
              ),
            ]),
          ),
          const SizedBox(height: Space.xxl),
          TextField(
            controller: _name,
            autofocus: false,
            maxLength: 40,
            textAlign: TextAlign.center,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            style: PxType.title3.copyWith(color: c.label),
            decoration: const InputDecoration(hintText: 'Your name', counterText: ''),
          ),
        ]),
      ),
    );
  }

  Widget _code(PxColors c) {
    final id = IdentityService().deviceId;
    return SingleChildScrollView(
      child: Column(children: [
        const SizedBox(height: Space.xxl),
        Text("You're all set", textAlign: TextAlign.center, style: PxType.title1.copyWith(color: c.label)),
        const SizedBox(height: Space.s),
        Text('To add someone, have them scan your code, or scan theirs from the pencil button in Chats.',
            textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
        const SizedBox(height: Space.xxl),
        Container(
          padding: const EdgeInsets.all(Space.l),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Radii.card)),
          child: QrImageView(
            data: buildAddLink(id, _name.text, servers: ServerRegistry.instance.forInvite()),
            size: 210,
            backgroundColor: Colors.white,
            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.circle, color: Colors.black),
            dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.circle, color: Colors.black),
          ),
        ),
        const SizedBox(height: Space.l),
        Text(id.substring(0, 8).toUpperCase(), style: PxType.title2.copyWith(color: c.label, letterSpacing: 3)),
      ]),
    );
  }
}
