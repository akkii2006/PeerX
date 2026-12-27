import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../tokens.dart';

/// "Built by Mistyoz AI" (tapping it opens mistyoz.com) with the app version
/// under it, read from the build so it never needs updating by hand.
class MistyozLink extends StatefulWidget {
  final String prefix;
  const MistyozLink({super.key, this.prefix = ''});

  @override
  State<MistyozLink> createState() => _MistyozLinkState();
}

class _MistyozLinkState extends State<MistyozLink> {
  static String? _version;

  @override
  void initState() {
    super.initState();
    if (_version == null) {
      PackageInfo.fromPlatform().then((i) {
        _version = 'Version ${i.version} (${i.buildNumber})';
        if (mounted) setState(() {});
      }).catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => launchUrl(Uri.parse('https://mistyoz.com'), mode: LaunchMode.externalApplication),
          child: Text.rich(
            TextSpan(children: [
              if (widget.prefix.isNotEmpty) TextSpan(text: widget.prefix),
              TextSpan(text: 'Built by Mistyoz AI', style: TextStyle(color: c.accent, fontWeight: FontWeight.w600)),
            ]),
            textAlign: TextAlign.center,
            style: PxType.footnote.copyWith(color: c.tertiaryLabel),
          ),
        ),
        if (_version != null) ...[
          const SizedBox(height: 2),
          Text(_version!, textAlign: TextAlign.center, style: PxType.footnote.copyWith(color: c.tertiaryLabel)),
        ],
      ]),
    );
  }
}
