import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/links/link_preview.dart';
import '../../../core/settings/settings_service.dart';
import '../../../shared/theme/app_theme.dart';
import 'linkified_text.dart';

/// A preview card under a message that contains a link. Shows nothing if
/// previews are off or the page has nothing to show.
class LinkPreviewCard extends StatelessWidget {
  final String text;
  const LinkPreviewCard({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    if (!SettingsService().linkPreviews) return const SizedBox.shrink();
    final links = findLinks(text);
    if (links.isEmpty) return const SizedBox.shrink();
    final url = links.first.url;

    return FutureBuilder<LinkPreview?>(
      future: LinkPreviewService().preview(url),
      builder: (context, snap) {
        final p = snap.data;
        if (p == null) return const SizedBox.shrink();
        return GestureDetector(
          onTap: () => launchUrl(Uri.parse(p.url), mode: LaunchMode.externalApplication),
          child: Container(
            margin: const EdgeInsets.only(top: 8),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.22),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (p.imageUrl != null)
                  Image.network(
                    p.imageUrl!,
                    height: 130,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.host,
                        style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                      ),
                      if (p.title != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          p.title!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                      if (p.description != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          p.description!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: Colors.white70),
                        ),
                      ],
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
