import 'dart:async';
import '../../core/identity/identity_service.dart';
import '../../core/people/people.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/settings/settings_service.dart';
import '../../data/db/daos/groups_dao.dart';
import '../../data/db/daos/messages_dao.dart';
import '../../data/db/database.dart';

/// One row of the chat list.
class ChatItem {
  final String id;
  final Contact? contact;
  final Group? group;
  final Message? last;
  final int unread;
  final ChatPref? prefs;
  final int activity;
  final bool isSelf;
  const ChatItem({required this.id, this.contact, this.group, this.last, this.unread = 0, this.prefs, required this.activity, this.isSelf = false});

  bool get isGroup => group != null;
  String get name {
    if (isSelf) {
      final n = SettingsService().displayName.trim();
      return '${n.isEmpty ? 'Me' : n} (You)';
    }
    return isGroup ? group!.name : People.instance.nameOf(id);
  }
  bool get pinned => prefs?.pinned ?? false;
  bool get archived => prefs?.archived ?? false;
  bool get favourite => prefs?.favourite ?? false;
  bool get hidden => prefs?.hidden ?? false;
}

/// Everything the chat list needs, from three queries that each update on
/// their own: who has a chat, the latest message and unread count of every
/// chat, and per-chat settings.
Stream<List<ChatItem>> watchChatItems() {
  late StreamController<List<ChatItem>> out;
  List<ChatEntry>? entries;
  Map<String, ChatSummary> summaries = const {};
  Map<String, ChatPref> prefs = const {};
  final contacts = <String, Contact>{};
  final groups = <String, Group>{};
  final subs = <StreamSubscription>[];

  Future<void> emit() async {
    final e = entries;
    if (e == null) return;
    final items = <ChatItem>[];
    for (final entry in e) {
      final s = summaries[entry.id];
      items.add(ChatItem(
        id: entry.id,
        contact: entry.isGroup ? null : contacts[entry.id],
        group: entry.isGroup ? groups[entry.id] : null,
        last: s?.last,
        unread: s?.unread ?? 0,
        prefs: prefs[entry.id],
        activity: entry.lastActivity,
      ));
    }
    items.removeWhere((i) => (i.isGroup && i.group == null) || (!i.isGroup && i.contact == null));
    // Chat with yourself: always the first chat, when switched on.
    if (AppPrefs.instance.b('selfChat')) {
      final me = IdentityService().deviceId;
      final s = summaries[me];
      items.insert(0, ChatItem(id: me, last: s?.last, unread: 0, prefs: prefs[me], activity: 1 << 60, isSelf: true));
    }
    if (!out.isClosed) out.add(items);
  }

  // A burst of arrivals changes several queries at once, many times over:
  // draw the list once for the lot, not once per change.
  var pending = false;
  void later() {
    if (pending) return;
    pending = true;
    Timer(const Duration(milliseconds: 60), () {
      pending = false;
      if (subs.isNotEmpty) emit();
    });
  }

  out = StreamController<List<ChatItem>>(
    onListen: () {
      AppPrefs.instance.addListener(later);
      subs.add(database.groupsDao.watchChatList().listen((v) {
        entries = v;
        later();
      }));
      subs.add(database.messagesDao.watchSummaries().listen((v) {
        summaries = {for (final s in v) s.last.conversationId: s};
        later();
      }));
      subs.add(database.chatPrefsDao.watchAll().listen((v) {
        prefs = {for (final p in v) p.conversationId: p};
        later();
      }));
      subs.add(database.contactsDao.watchAllRows().listen((v) {
        contacts
          ..clear()
          ..addEntries(v.map((c) => MapEntry(c.deviceId, c)));
        later();
      }));
      subs.add(database.select(database.groups).watch().listen((v) {
        groups
          ..clear()
          ..addEntries(v.map((g) => MapEntry(g.id, g)));
        later();
      }));
    },
    onCancel: () {
      AppPrefs.instance.removeListener(later);
      for (final s in subs) {
        s.cancel();
      }
      subs.clear();
    },
  );
  return out.stream;
}
