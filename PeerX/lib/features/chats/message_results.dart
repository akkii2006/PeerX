import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/chats/formatting.dart';
import '../../core/identity/identity_service.dart';
import '../../core/messages/message_search.dart';
import '../../core/people/people.dart';
import '../../data/db/database.dart';
import '../../design/tokens.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../chat/chat_page.dart';

/// Messages (not chats) that match what was typed in the search box.
class MessageResults extends StatefulWidget {
  final String query;
  const MessageResults({super.key, required this.query});
  @override
  State<MessageResults> createState() => _MessageResultsState();
}

class _MessageResultsState extends State<MessageResults> {
  List<MessageHit>? _hits;
  final _names = <String, ({String name, bool group})>{};
  Timer? _wait;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(MessageResults old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) _schedule();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _run++;
    super.dispose();
  }

  void _schedule() {
    _wait?.cancel();
    setState(() => _hits = null);
    _wait = Timer(const Duration(milliseconds: 350), _search);
  }

  Future<void> _search() async {
    final run = ++_run;
    final hits = await MessageSearch.search(widget.query, IdentityService().deviceId, stale: () => run != _run || !mounted);
    for (final h in hits) {
      if (_names.containsKey(h.conversationId)) continue;
      final g = await database.groupsDao.getGroup(h.conversationId);
      _names[h.conversationId] = g != null ? (name: g.name, group: true) : (name: People.instance.nameOf(h.conversationId), group: false);
    }
    if (mounted && run == _run) setState(() => _hits = hits);
  }

  /// The words around the match.
  String _snippet(String text) {
    final one = text.replaceAll(RegExp(r'\s+'), ' ');
    final at = one.toLowerCase().indexOf(widget.query.trim().toLowerCase());
    if (at < 0 || one.length <= 90) return one.length > 120 ? '${one.substring(0, 120)}…' : one;
    final start = (at - 30).clamp(0, one.length);
    final end = (at + 70).clamp(0, one.length);
    return '${start > 0 ? '…' : ''}${one.substring(start, end)}${end < one.length ? '…' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final hits = _hits;
    if (hits == null) {
      return const Padding(padding: EdgeInsets.all(Space.xl), child: Center(child: CupertinoActivityIndicator()));
    }
    if (hits.isEmpty) return const SizedBox.shrink();
    return PxSection(header: 'Messages', children: [
      for (final h in hits)
        PxRow(
          title: _names[h.conversationId]?.name ?? '',
          subtitle: _snippet(h.text),
          value: listTime(context, h.sentAt),
          onTap: () => pushPage(
            context,
            ChatPage(conversationId: h.conversationId, isGroup: _names[h.conversationId]?.group ?? false, focusMessageId: h.messageId),
          ),
        ),
    ]);
  }
}
