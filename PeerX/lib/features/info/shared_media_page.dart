import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/attachments/attachment.dart';
import '../../core/chats/formatting.dart';
import '../../core/messages/reply.dart';
import '../../data/db/database.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/linkified_text.dart';
import '../../design/widgets/nav.dart';
import '../chat/parts/attachments.dart';

/// Everything shared in a chat: photos, links and documents.
class SharedMediaPage extends StatefulWidget {
  final String conversationId;
  const SharedMediaPage({super.key, required this.conversationId});

  @override
  State<SharedMediaPage> createState() => _SharedMediaPageState();
}

class _SharedMediaPageState extends State<SharedMediaPage> {
  int _tab = 0;
  late final Future<List<Message>> _all = database.messagesDao.recentForBrowsing(widget.conversationId, limit: 3000);

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.background,
      appBar: PxTopBar(
        title: SizedBox(
          width: 250,
          child: CupertinoSlidingSegmentedControl<int>(
            groupValue: _tab,
            onValueChanged: (v) => setState(() => _tab = v ?? 0),
            children: const {0: Text('Media'), 1: Text('Links'), 2: Text('Docs')},
          ),
        ),
      ),
      body: FutureBuilder<List<Message>>(
        future: _all,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CupertinoActivityIndicator());
          final msgs = snap.data!.reversed.toList();
          final media = <(Message, AttachmentInfo)>[];
          final docs = <(Message, AttachmentInfo)>[];
          final links = <(Message, String)>[];
          for (final m in msgs) {
            final a = AttachmentInfo.fromRef(m.plaintext);
            if (a != null && !a.pending) {
              if (a.kind == 'image') {
                media.add((m, a));
              } else if (a.kind != 'audio') {
                docs.add((m, a));
              }
            } else if (a == null && !isDeleted(m.plaintext)) {
              for (final l in findLinks(messageBody(m.plaintext))) {
                links.add((m, l.url));
              }
            }
          }
          if (_tab == 0) {
            if (media.isEmpty) return const PxEmptyState(icon: CupertinoIcons.photo_on_rectangle, title: 'No photos yet');
            return GridView.builder(
              padding: const EdgeInsets.all(2),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2),
              itemCount: media.length,
              itemBuilder: (context, i) {
                final (m, a) = media[i];
                return GestureDetector(
                  onTap: () => a.kind == 'video'
                      ? Navigator.of(context).push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => VideoPlayerPage(info: a)))
                      : Navigator.of(context).push(PageRouteBuilder(
                    opaque: false,
                    pageBuilder: (_, __, ___) {
                      final photos = [for (final (_, x) in media) if (x.kind == 'image') x];
                      final at = photos.indexWhere((x) => x.path == a.path);
                      return MediaViewer(items: at < 0 ? [a] : photos, index: at < 0 ? 0 : at, heroTag: 'grid-${m.messageId}');
                    },
                    transitionsBuilder: (_, an, __, child) => FadeTransition(opacity: an, child: child),
                  )),
                  child: Hero(
                    tag: 'grid-${m.messageId}',
                    child: Image.file(File(a.path), fit: BoxFit.cover, cacheWidth: 300, errorBuilder: (_, __, ___) => ColoredBox(color: c.fill)),
                  ),
                );
              },
            );
          }
          if (_tab == 1) {
            if (links.isEmpty) return const PxEmptyState(icon: CupertinoIcons.link, title: 'No links yet');
            return ListView.separated(
              itemCount: links.length,
              separatorBuilder: (_, __) => Container(height: 0.5, color: c.separator, margin: const EdgeInsets.only(left: 64)),
              itemBuilder: (context, i) {
                final (m, url) = links[i];
                final host = Uri.tryParse(url)?.host ?? url;
                return ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(10)),
                    child: Icon(CupertinoIcons.link, color: c.accent),
                  ),
                  title: Text(host, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.body.copyWith(color: c.label)),
                  subtitle: Text(url, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: c.secondaryLabel)),
                  trailing: Text(listTime(context, m.sentAt), style: PxType.caption.copyWith(color: c.tertiaryLabel)),
                  onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                );
              },
            );
          }
          if (docs.isEmpty) return const PxEmptyState(icon: CupertinoIcons.doc, title: 'No documents yet');
          return ListView.separated(
            padding: const EdgeInsets.all(Space.page),
            itemCount: docs.length,
            separatorBuilder: (_, __) => const SizedBox(height: Space.m),
            itemBuilder: (context, i) {
              final (m, a) = docs[i];
              return Container(
                padding: const EdgeInsets.all(Space.m),
                decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(child: FileContent(info: a, foreground: c.label)),
                  Text(listTime(context, m.sentAt), style: PxType.caption.copyWith(color: c.tertiaryLabel)),
                ]),
              );
            },
          );
        },
      ),
    );
  }
}
