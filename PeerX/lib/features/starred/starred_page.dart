import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/chats/formatting.dart';
import '../../core/messages/marks.dart';
import '../../core/people/people.dart';
import '../../data/db/database.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/nav.dart';
import '../chat/chat_page.dart';

/// Starred messages, across every chat or in one.
class StarredPage extends StatelessWidget {
  final String? conversationId;
  const StarredPage({super.key, this.conversationId});

  Future<List<(StarRef, Message, bool)>> _load() async {
    final out = <(StarRef, Message, bool)>[];
    for (final s in MessageMarks().starred.reversed) {
      if (conversationId != null && s.conversationId != conversationId) continue;
      final m = await database.messagesDao.getByMessageId(s.messageId);
      if (m == null) continue;
      final g = await database.groupsDao.getGroup(s.conversationId);
      out.add((s, m, g != null));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: const PxTopBar(title: Text('Starred')),
      body: ListenableBuilder(
        listenable: MessageMarks(),
        builder: (context, _) => FutureBuilder<List<(StarRef, Message, bool)>>(
          future: _load(),
          builder: (context, snap) {
            final rows = snap.data ?? const [];
            if (snap.hasData && rows.isEmpty) {
              return const PxEmptyState(icon: CupertinoIcons.star, title: 'No starred messages', message: 'Long press a message and tap Star to keep it here.');
            }
            return ListView.separated(
              padding: EdgeInsets.fromLTRB(Space.page, MediaQuery.of(context).padding.top + 52 + Space.l, Space.page, Space.xxxl),
              itemCount: rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: Space.s + 2),
              itemBuilder: (context, i) {
                final (ref, m, isGroup) = rows[i];
                final who = People.instance.nameOf(m.fromId);
                return Pressable(
                  onTap: () => pushPage(context, ChatPage(conversationId: ref.conversationId, isGroup: isGroup, focusMessageId: ref.messageId)),
                  child: Container(
                    padding: const EdgeInsets.all(Space.l),
                    decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(16)),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      PxAvatar(id: m.fromId, name: who, size: 34),
                      const SizedBox(width: Space.m),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(child: Text(who, style: PxType.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600))),
                            Text(listTime(context, m.sentAt), style: PxType.caption.copyWith(color: c.tertiaryLabel)),
                          ]),
                          const SizedBox(height: 3),
                          Text(previewLine(m.plaintext), maxLines: 4, overflow: TextOverflow.ellipsis, style: PxType.body.copyWith(color: c.label)),
                        ]),
                      ),
                      const SizedBox(width: Space.s),
                      GestureDetector(
                        onTap: () => MessageMarks().toggleStar(ref.conversationId, ref.messageId),
                        child: Icon(CupertinoIcons.star_fill, size: 18, color: const Color(0xFFFFCC00)),
                      ),
                    ]),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
