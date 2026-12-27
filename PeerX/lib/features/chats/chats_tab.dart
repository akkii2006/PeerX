import '../../core/mail/mail_service.dart';
import '../mail/mail_home.dart';
import 'dart:io';
import 'offline_dot.dart';
import '../../core/update/app_update.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import '../../core/chats/chat_actions.dart';
import '../../core/chats/formatting.dart';
import '../../core/people/people.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/relay/relay_service.dart';
import '../../core/people/presence.dart';
import '../../core/server/server_health.dart';
import '../../data/db/database.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../chat/chat_page.dart';
import '../contacts/compose_sheet.dart';
import '../contacts/requests_page.dart';
import 'chat_list_data.dart';
import 'chat_row.dart';
import 'message_results.dart';
import '../chatlinks/chat_links_page.dart';
import '../../core/chatlinks/chat_link_service.dart';

enum ChatFilter { all, unread, groups, favourites }

/// Opens a chat from anywhere.
void openChat(BuildContext context, ChatItem item) {
  pushPage(context, ChatPage(conversationId: item.id, isGroup: item.isGroup));
}

class ChatsTab extends StatefulWidget {
  final double bottomInset;
  const ChatsTab({super.key, this.bottomInset = 0});

  @override
  State<ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends State<ChatsTab> {
  final _items = watchChatItems();
  final _search = TextEditingController();
  String _query = '';
  ChatFilter _filter = ChatFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(ChatItem i) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return i.name.toLowerCase().contains(q) || previewLine(i.last?.plaintext).toLowerCase().contains(q);
  }

  bool _passesFilter(ChatItem i) => switch (_filter) {
        ChatFilter.all => true,
        ChatFilter.unread => i.unread > 0,
        ChatFilter.groups => i.isGroup,
        ChatFilter.favourites => i.favourite,
      };

  void _showPinnedMenu(ChatItem item) {
    showActions(context, title: item.name, actions: [
      PxAction('Unpin', () => ChatActions.setPinned(item.id, false), icon: CupertinoIcons.pin_slash),
      PxAction(item.unread > 0 ? 'Mark as read' : 'Mark as unread',
          () => item.unread > 0 ? ChatActions.markRead(item.id, isGroup: item.isGroup) : ChatActions.markUnread(item.id),
          icon: CupertinoIcons.chat_bubble),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ColoredBox(
      color: c.background,
      child: ListenableBuilder(
        listenable: People.instance,
        builder: (context, _) => StreamBuilder<List<ChatItem>>(
          stream: _items,
          builder: (context, snap) {
            final all = snap.data ?? const <ChatItem>[];
            final visible = all.where((i) => !i.hidden).toList();
            final archived = visible.where((i) => i.archived).toList();
            final active = visible.where((i) => !i.archived).toList();
            final searching = _query.isNotEmpty;
            final tiles = AppPrefs.instance.b('pinnedTiles');
            final pinned = !tiles || searching || _filter != ChatFilter.all
                ? <ChatItem>[]
                : (active.where((i) => i.pinned).toList()
                  ..sort((a, b) => (a.prefs?.pinnedAt ?? 0).compareTo(b.prefs?.pinnedAt ?? 0)));
            final rows = active
                .where((i) => !pinned.contains(i))
                .where(_passesFilter)
                .where(_matches)
                .toList()
              ..sort((a, b) {
                // Pinned chats stay on top when they are shown as rows.
                if (a.isSelf != b.isSelf) return a.isSelf ? -1 : 1;
                if (!tiles && a.pinned != b.pinned) return a.pinned ? -1 : 1;
                if (AppPrefs.instance.b('unreadFirst') && (a.unread > 0) != (b.unread > 0)) return a.unread > 0 ? -1 : 1;
                if (AppPrefs.instance.b('sortAlpha')) return a.name.toLowerCase().compareTo(b.name.toLowerCase());
                return b.activity.compareTo(a.activity);
              });

            return SlidableAutoCloseBehavior(
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                slivers: [
                  PxLargeTitleBar(
                    title: 'Chats',
                    titleTrailing: const OfflineDot(),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      // Web chats, only once there is a chat link.
                      ListenableBuilder(
                        listenable: ChatLinkService.instance,
                        builder: (context, _) => !ChatLinkService.instance.hasAny
                            ? const SizedBox.shrink()
                            : Stack(clipBehavior: Clip.none, children: [
                                PxIconButton(CupertinoIcons.globe, key: const ValueKey('web-chats'), tooltip: 'Web chats', onPressed: () => pushPage(context, const WebChatsPage())),
                                if (ChatLinkService.instance.unread > 0) Positioned(top: 0, right: 0, child: PxBadge(ChatLinkService.instance.unread)),
                              ]),
                      ),
                      // PeerX Mail, when it isn't in the bottom bar: worked out
                      // on this phone, nothing about Mail reaches PeerX.
                      ListenableBuilder(
                        listenable: MailService.instance,
                        builder: (context, _) {
                          final m = MailService.instance;
                          if (!m.known || m.inBottomBar) return const SizedBox.shrink();
                          return Stack(clipBehavior: Clip.none, children: [
                            PxIconButton(CupertinoIcons.envelope, key: const ValueKey('chats-mail'), tooltip: 'Mail', onPressed: () => pushPage(context, const MailPage())),
                            if (m.unreadTotal > 0)
                              Positioned(top: 6, right: 6, child: Container(width: 9, height: 9, decoration: BoxDecoration(color: context.px.destructive, shape: BoxShape.circle))),
                          ]);
                        },
                      ),
                      PxIconButton(
                        CupertinoIcons.square_pencil,
                        tooltip: 'New',
                        onPressed: () => showComposeSheet(context),
                      ),
                    ]),
                    bottomHeight: AppPrefs.instance.b('searchBar') ? 52 : 0,
                    bottom: AppPrefs.instance.b('searchBar')
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(Space.page, Space.xs, Space.page, Space.s),
                            child: PxSearchField(
                              controller: _search,
                              onChanged: (v) => setState(() => _query = v.trim()),
                            ),
                          )
                        : null,
                  ),
                  CupertinoSliverRefreshControl(
                    onRefresh: () async {
                      Haptics.tick();
                      RelayService().resume();
                      RelayService().refreshSubscriptions();
                      ServerInfo().refresh();
                      await Future<void>.delayed(const Duration(milliseconds: 900));
                      Haptics.tap();
                    },
                  ),
                  SliverToBoxAdapter(child: _StatusStrip()),
                  SliverToBoxAdapter(child: _RequestsRow()),
                  if (!searching && AppPrefs.instance.b('filterChips'))
                    SliverToBoxAdapter(
                      child: _FilterChips(
                        value: _filter,
                        onChanged: (f) {
                          Haptics.tick();
                          setState(() => _filter = f);
                        },
                      ),
                    ),
                  if (pinned.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(Space.s, Space.s, Space.s, Space.m),
                        child: Wrap(
                          alignment: WrapAlignment.spaceEvenly,
                          runSpacing: Space.l,
                          children: [
                            for (final p in pinned)
                              PinnedTile(item: p, onOpen: () => openChat(context, p), onLongPress: () => _showPinnedMenu(p)),
                          ],
                        ),
                      ),
                    ),
                  if (snap.hasData && rows.isEmpty && pinned.isEmpty && _query.length < 2)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Padding(
                        padding: EdgeInsets.only(bottom: widget.bottomInset + 40),
                        child: searching
                            ? PxEmptyState(icon: CupertinoIcons.search, title: 'No results', message: 'Nothing matches "$_query".')
                            : _filter != ChatFilter.all
                                ? PxEmptyState(icon: CupertinoIcons.line_horizontal_3_decrease, title: 'Nothing here', message: 'No chats match this filter.')
                                : PxEmptyState(
                                    icon: CupertinoIcons.chat_bubble_2_fill,
                                    title: 'Start a conversation',
                                    message: 'Everything you send is end-to-end encrypted. Add someone by scanning their code.',
                                    action: PxButton('Add someone', icon: CupertinoIcons.person_badge_plus, expand: false, onPressed: () => showComposeSheet(context)),
                                  ),
                      ),
                    )
                  else
                    SliverList.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, i) => ChatRow(
                        key: ValueKey(rows[i].id),
                        item: rows[i],
                        onOpen: () => openChat(context, rows[i]),
                      ),
                    ),
                  if (_query.length >= 2) SliverToBoxAdapter(child: MessageResults(query: _query)),
                  if (archived.isNotEmpty && !searching && _filter == ChatFilter.all && !AppPrefs.instance.b('hideArchivedRow'))
                    SliverToBoxAdapter(
                      child: PxRow(
                        leading: Icon(CupertinoIcons.archivebox, color: c.secondaryLabel),
                        title: 'Archived',
                        value: '${archived.length}',
                        chevron: true,
                        onTap: () => pushPage(context, const ArchivedPage()),
                      ),
                    ),
                  SliverToBoxAdapter(child: SizedBox(height: widget.bottomInset + Space.xxl)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FilterChips extends StatelessWidget {
  final ChatFilter value;
  final ValueChanged<ChatFilter> onChanged;
  const _FilterChips({required this.value, required this.onChanged});

  static const _labels = {
    ChatFilter.all: 'All',
    ChatFilter.unread: 'Unread',
    ChatFilter.groups: 'Groups',
    ChatFilter.favourites: 'Favourites',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.xs),
        children: [
          for (final f in ChatFilter.values)
            Padding(
              padding: const EdgeInsets.only(right: Space.s),
              child: Pressable(
                onTap: () => onChanged(f),
                haptic: false,
                child: AnimatedContainer(
                  duration: Motion.fast,
                  padding: const EdgeInsets.symmetric(horizontal: Space.l - 2),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: f == value ? c.accent.withOpacity(c.isDark ? 0.24 : 0.12) : c.fill,
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: Text(
                    _labels[f]!,
                    style: PxType.subhead.copyWith(
                      color: f == value ? c.accent : c.label,
                      fontWeight: f == value ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Connecting..." when the link to the server is down, and the server's
/// notice when there is one.
class _StatusStrip extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: Listenable.merge([Presence.instance, ServerInfo().latest, AppUpdate.instance]),
      builder: (context, _) {
        final notice = ServerInfo().latest.value?.notice;
        final children = <Widget>[];
        // Not connected shows as a small dot by the title (after a few
        // seconds), not a bar here.
        if (AppUpdate.instance.available != null) children.add(const UpdateCard());
        if (notice != null && notice.isNotEmpty) {
          children.add(Container(
            margin: const EdgeInsets.only(bottom: Space.s),
            padding: const EdgeInsets.all(Space.m),
            decoration: BoxDecoration(
              color: c.accent.withOpacity(c.isDark ? 0.18 : 0.08),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(CupertinoIcons.speaker_2_fill, size: 18, color: c.accent),
                const SizedBox(width: Space.m),
                Expanded(child: Text(notice, style: PxType.subhead.copyWith(color: c.label))),
              ],
            ),
          ));
        }
        if (children.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, Space.xs, Space.page, 0),
          child: Column(children: children),
        );
      },
    );
  }
}

/// A newer PeerX. On Android: a button that becomes a progress bar, then
/// the installer. Every step says what is happening.
class UpdateCard extends StatefulWidget {
  const UpdateCard({super.key});
  @override
  State<UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends State<UpdateCard> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from the install setting: carry on.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && AppUpdate.instance.stage == 'permission') AppUpdate.instance.openInstaller();
  }

  static String _mb(int b) => (b / (1024 * 1024)).toStringAsFixed(b < 10 * 1024 * 1024 ? 1 : 0);

  // Its own listener: the row around it is built once and doesn't redraw it.
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: AppUpdate.instance, builder: (context, _) => _card(context));

  Widget _card(BuildContext context) {
    final c = context.px, u = AppUpdate.instance, r = u.available;
    if (r == null) return const SizedBox.shrink();
    final android = Platform.isAndroid || AppUpdate.instance.pretendAndroid;
    final title = 'PeerX update';
    String line;
    Widget? action;
    double? bar;
    switch (android ? u.stage : 'ios') {
      case 'ios':
        line = 'A new version is on TestFlight';
      case 'connecting':
        line = u.error == 'Reconnecting' ? 'Connection dropped. Reconnecting' : (u.resumedFrom > 0 ? 'Continuing from ${(u.resumedFrom * 100 / r.size).floor()}%' : 'Connecting');
        bar = u.resumedFrom > 0 ? u.resumedFrom / r.size : null; // moving bar until bytes come
        action = PxButton('Cancel', style: PxButtonStyle.tinted, onPressed: u.stop);
      case 'downloading':
        final pct = (u.got * 100 / r.size).floor();
        line = '$pct%  ·  ${_mb(u.got)} of ${_mb(r.size)} MB${u.speed > 0 ? '  ·  ${_mb(u.speed.round())} MB/s' : ''}';
        bar = u.got / r.size;
        action = PxButton('Cancel', style: PxButtonStyle.tinted, onPressed: u.stop);
      case 'checking':
        line = 'Checking the download';
        bar = null;
      case 'ready':
        line = u.error ?? 'Downloaded. Tap Install';
        action = PxButton('Install', icon: CupertinoIcons.arrow_down_to_line, onPressed: u.openInstaller);
      case 'permission':
        line = 'Allow PeerX to install updates, then come back';
        action = PxButton('Allow installs', icon: CupertinoIcons.lock_open_fill, onPressed: u.allowInstalls);
      case 'error':
        line = u.error ?? 'Something went wrong';
        action = PxButton('Try again', icon: CupertinoIcons.arrow_clockwise, onPressed: u.install);
      default:
        line = r.notes.isEmpty ? '${_mb(r.size)} MB' : r.notes;
        action = PxButton('Download and update', icon: CupertinoIcons.arrow_down_circle_fill, onPressed: u.install);
    }
    final busy = android && (u.stage == 'connecting' || u.stage == 'downloading' || u.stage == 'checking');
    return Container(
      margin: const EdgeInsets.only(bottom: Space.s),
      padding: const EdgeInsets.all(Space.m),
      decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.accent.withValues(alpha: 0.5))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(CupertinoIcons.arrow_down_circle_fill, color: c.accent, size: 28),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: PxType.headline.copyWith(color: c.label)),
              Text(line, maxLines: 3, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: u.stage == 'error' ? c.destructive : c.secondaryLabel)),
            ]),
          ),
        ]),
        if (busy)
          Padding(
            padding: const EdgeInsets.only(top: Space.m),
            child: ClipRRect(borderRadius: BorderRadius.circular(100), child: LinearProgressIndicator(value: bar, minHeight: 8, color: c.accent, backgroundColor: c.fill)),
          ),
        if (action != null) Padding(padding: const EdgeInsets.only(top: Space.m), child: action),
      ]),
    );
  }
}

class _RequestsRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return StreamBuilder<List<PeerRequest>>(
      stream: database.requestsDao.watchPendingRequests(),
      builder: (context, snap) {
        final n = snap.data?.length ?? 0;
        if (n == 0) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, Space.xs, Space.page, Space.s),
          child: Pressable(
            onTap: () => pushPage(context, const RequestsPage()),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
              decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.separator.withOpacity(0.4), width: 0.5)),
              child: Row(
                children: [
                  Icon(CupertinoIcons.person_crop_circle_badge_plus, color: c.accent),
                  const SizedBox(width: Space.m),
                  Expanded(
                    child: Text(n == 1 ? '1 contact request' : '$n contact requests',
                        style: PxType.headline.copyWith(color: c.label)),
                  ),
                  PxBadge(n),
                  const SizedBox(width: Space.s),
                  Icon(CupertinoIcons.chevron_forward, size: 16, color: c.tertiaryLabel),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Chats you've put away. They come back when you unarchive them.
class ArchivedPage extends StatefulWidget {
  const ArchivedPage({super.key});

  @override
  State<ArchivedPage> createState() => _ArchivedPageState();
}

class _ArchivedPageState extends State<ArchivedPage> {
  final _items = watchChatItems();

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.background,
      body: StreamBuilder<List<ChatItem>>(
        stream: _items,
        builder: (context, snap) {
          final rows = (snap.data ?? const <ChatItem>[]).where((i) => i.archived && !i.hidden).toList()
            ..sort((a, b) => b.activity.compareTo(a.activity));
          return SlidableAutoCloseBehavior(
            child: CustomScrollView(
              slivers: [
                const PxLargeTitleBar(title: 'Archived', previousTitle: 'Chats'),
                if (rows.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: PxEmptyState(icon: CupertinoIcons.archivebox, title: 'No archived chats'),
                  )
                else
                  SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) => ChatRow(item: rows[i], onOpen: () => openChat(context, rows[i])),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
