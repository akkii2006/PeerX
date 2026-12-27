import '../../shared/widgets/wallpaper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../data/db/database.dart';
import '../../core/relay/relay_service.dart';
import '../../shared/theme/app_theme.dart';
import 'widgets/conversation_tile.dart';
import 'widgets/group_tile.dart';
import '../groups/new_group_screen.dart';
import '../../data/db/daos/groups_dao.dart';
import '../../core/server/server_health.dart';
import '../add_peer/add_peer_screen.dart';
import '../settings/settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: const [
          _ChatsTab(),
          AddPeerScreen(),
          SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (i) => setState(() => _selectedIndex = i),
        destinations: const [
          NavigationDestination(
            icon:          Icon(Icons.chat_bubble_outline_rounded),
            selectedIcon:  Icon(Icons.chat_bubble_rounded),
            label:         'Chats',
            tooltip:       '',
          ),
          NavigationDestination(
            icon:          Icon(Icons.person_add_outlined),
            selectedIcon:  Icon(Icons.person_add_rounded),
            label:         'Add',
            tooltip:       '',
          ),
          NavigationDestination(
            icon:          Icon(Icons.settings_outlined),
            selectedIcon:  Icon(Icons.settings_rounded),
            label:         'Settings',
            tooltip:       '',
          ),
        ],
      ),
    );
  }
}

// ── Chats Tab ─────────────────────────────────────────────────────────────────

class _ChatsTab extends StatefulWidget {
  const _ChatsTab();

  @override
  State<_ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends State<_ChatsTab> {
  final _relay = RelayService();

  // The chat list: contacts and groups together, by latest activity.
  late final Stream<List<_ChatItem>> _items =
      database.groupsDao.watchChatList().asyncMap((entries) async {
    final out = <_ChatItem>[];
    for (final e in entries) {
      if (e.isGroup) {
        final g = await database.groupsDao.getGroup(e.id);
        if (g != null) out.add(_ChatItem(group: g));
      } else {
        final c = await database.contactsDao.getContact(e.id);
        if (c != null) out.add(_ChatItem(contact: c));
      }
    }
    return out;
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffold,
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            backgroundColor: AppTheme.header,
            surfaceTintColor:    Colors.transparent,
            expandedHeight:      120,
            pinned:              true,
            flexibleSpace:       FlexibleSpaceBar(
              titlePadding:      const EdgeInsets.only(left: 20, bottom: 16),
              title:             Text(
                'PeerX',
                style: TextStyle(
                  fontSize:     28,
                  fontWeight:   FontWeight.w800,
                  color:        AppTheme.onHeader,
                  letterSpacing: -1,
                ),
              ),
              background:        const AppHeaderBackground(),
            ),
            automaticallyImplyLeading: false,
            leadingWidth:        40,
            // Connection indicator, top left
            leading: StreamBuilder<bool>(
              stream:       _relay.onConnected,
              initialData:  _relay.isConnected,
              builder:      (context, snap) {
                final connected = snap.data ?? false;
                return Align(
                  alignment: Alignment.centerRight,
                  child: AnimatedContainer(
                    duration:     const Duration(milliseconds: 500),
                    width:        8,
                    height:       8,
                    decoration:   BoxDecoration(
                      shape: BoxShape.circle,
                      color: connected ? AppTheme.online : AppTheme.textMuted,
                      boxShadow: connected ? [
                        BoxShadow(
                          color:       AppTheme.online.withOpacity(0.5),
                          blurRadius:  6,
                          spreadRadius: 1,
                        ),
                      ] : null,
                    ),
                  ),
                );
              },
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.group_add_outlined),
                tooltip: '',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const NewGroupScreen()),
                ),
              ),
            ],
          ),

          // Server notice (hidden when there is none)
          SliverToBoxAdapter(
            child: ValueListenableBuilder<ServerHealth?>(
              valueListenable: ServerInfo().latest,
              builder: (context, info, _) {
                final notice = info?.notice;
                if (notice == null || notice.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Container(
                    padding:    const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color:        AppTheme.primary.withOpacity(0.10),
                      borderRadius: BorderRadius.circular(16),
                      border:       Border.all(color: AppTheme.primary.withOpacity(0.35)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.campaign_outlined,
                            color: AppTheme.primary, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            notice,
                            style: const TextStyle(
                              fontSize: 14,
                              height:   1.35,
                              color:    Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // People and groups, most recent first
          StreamBuilder<List<_ChatItem>>(
            stream: _items,
            builder: (context, snap) {
              if (!snap.hasData) {
                return const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator()),
                );
              }

              final items = snap.data!;

              if (items.isEmpty) {
                return SliverFillRemaining(
                  child: _EmptyState(),
                );
              }

              return SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                sliver:  SliverList.separated(
                  itemCount:    items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 4),
                  itemBuilder:  (context, i) {
                    final item = items[i];
                    return item.group != null
                        ? GroupTile(key: ValueKey('g-${item.group!.id}'), group: item.group!)
                        : ConversationTile(key: ValueKey('c-${item.contact!.deviceId}'), contact: item.contact!);
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ChatItem {
  final Contact? contact;
  final Group?   group;
  const _ChatItem({this.contact, this.group});
}

// ── Empty State ───────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width:      80,
            height:     80,
            decoration: BoxDecoration(
              color:        AppTheme.surfaceRaised,
              borderRadius: BorderRadius.circular(24),
            ),
            child: const Icon(
              Icons.chat_bubble_outline_rounded,
              size:  36,
              color: AppTheme.textMuted,
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'No conversations yet',
            style: TextStyle(
              fontSize:   18,
              fontWeight: FontWeight.w600,
              color:      Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Add someone to start chatting',
            style: TextStyle(
              fontSize: 14,
              color:    AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}