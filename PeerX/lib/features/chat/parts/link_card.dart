import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/links/link_preview.dart';
import '../../../core/settings/settings_service.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/linkified_text.dart';

/// A small card under a message with a link: picture, title, site.
class LinkCard extends StatelessWidget {
  final String text;
  final Color background;
  final Color foreground;
  const LinkCard({super.key, required this.text, required this.background, required this.foreground});

  @override
  Widget build(BuildContext context) {
    if (!SettingsService().linkPreviews) return const SizedBox.shrink();
    final links = findLinks(text);
    if (links.isEmpty) return const SizedBox.shrink();
    return FutureBuilder<LinkPreview?>(
      future: LinkPreviewService().preview(links.first.url),
      builder: (context, snap) {
        final p = snap.data;
        if (p == null) return const SizedBox.shrink();
        return GestureDetector(
          onTap: () => launchUrl(Uri.parse(p.url), mode: LaunchMode.externalApplication),
          child: Container(
            margin: const EdgeInsets.only(top: Space.s),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(14)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (p.imageUrl != null)
                  Image.network(
                    p.imageUrl!,
                    height: 140,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.m, Space.s + 2, Space.m, Space.m),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (p.title != null)
                        Text(p.title!, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: PxType.subhead.copyWith(color: foreground, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(p.host, style: PxType.footnote.copyWith(color: foreground.withOpacity(0.65))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
