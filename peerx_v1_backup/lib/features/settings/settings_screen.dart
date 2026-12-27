import '../../shared/widgets/wallpaper.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/relay/relay_service.dart';
import '../starred/starred_screen.dart';
import '../customize/customize_screen.dart';
import '../../core/server/server_health.dart';
import '../../core/settings/settings_service.dart';
import '../../data/db/database.dart';
import '../../shared/theme/app_theme.dart';
import '../../core/app_info.dart';
import 'contacts_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _settings = SettingsService();
  final _relay    = RelayService();
  late final TextEditingController _nameCtrl;

  ServerHealth? _health;
  bool   _checking = false;
  bool   _saved    = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: _settings.displayName);
    _nameCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _health = ServerInfo().latest.value;
    ServerInfo().latest.addListener(_onInfo);
    _checkHealth();
  }

  // The shared poller refreshes this in the background.
  void _onInfo() {
    if (mounted) setState(() => _health = ServerInfo().latest.value);
  }

  @override
  void dispose() {
    ServerInfo().latest.removeListener(_onInfo);
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkHealth() async {
    setState(() => _checking = true);
    final h = await ServerInfo().refresh();
    if (!mounted) return;
    setState(() {
      _health   = h;
      _checking = false;
    });
  }

  Future<void> _saveName() async {
    FocusScope.of(context).unfocus();
    await _settings.setDisplayName(_nameCtrl.text);
    if (!mounted) return;
    setState(() => _saved = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _saved = false);
    });
  }

  String _uptime(int s) {
    if (s < 90)    return '${s}s';
    if (s < 5400)  return '${(s / 60).round()} min';
    if (s < 172800) return '${(s / 3600).toStringAsFixed(1)} h';
    return '${(s / 86400).toStringAsFixed(1)} days';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffold,
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            backgroundColor: AppTheme.header,
            surfaceTintColor:          Colors.transparent,
            expandedHeight:            120,
            pinned:                    true,
            automaticallyImplyLeading: false,
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsets.only(left: 20, bottom: 16),
              title: const Text(
                'Settings',
                style: TextStyle(
                  fontSize:      28,
                  fontWeight:    FontWeight.w800,
                  color:         Colors.white,
                  letterSpacing: -1,
                ),
              ),
              background: const AppHeaderBackground(),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            sliver:  SliverList(
              delegate: SliverChildListDelegate([
                // ── Profile ──────────────────────────────────────────────
                _Card(
                  title: 'Your name',
                  icon:  Icons.badge_outlined,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Shown to people by default when they receive your '
                        'request.',
                        style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller:      _nameCtrl,
                        maxLength:       40,
                        textInputAction: TextInputAction.done,
                        onSubmitted:     (_) => _saveName(),
                        style:           const TextStyle(color: Colors.white),
                        decoration:      const InputDecoration(
                          counterText: '',
                          prefixIcon:  Icon(Icons.person_outline_rounded,
                              color: AppTheme.textMuted),
                        ),
                      ),
                      if (_nameCtrl.text.trim() != _settings.displayName || _saved) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _saveName,
                          style:     FilledButton.styleFrom(
                            backgroundColor: AppTheme.button,
                            padding:         const EdgeInsets.symmetric(vertical: 14),
                            shape:           RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(_saved ? 'Saved ✓' : 'Save'),
                        ),
                      ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // ── Read receipts ────────────────────────────────────────
                Container(
                  decoration: BoxDecoration(
                    color:        AppTheme.surfaceCard,
                    borderRadius: BorderRadius.circular(20),
                    border:       Border.all(color: AppTheme.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
                    activeColor: AppTheme.button,
                    secondary: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.done_all_rounded, color: AppTheme.primary, size: 18),
                    ),
                    title: const Text(
                      'Read receipts',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                    value: _settings.readReceipts,
                    onChanged: (v) async {
                      await _settings.setReadReceipts(v);
                      if (mounted) setState(() {});
                    },
                  ),
                ),
                const SizedBox(height: 12),

                Container(
                  decoration: BoxDecoration(
                    color:        AppTheme.surfaceCard,
                    borderRadius: BorderRadius.circular(20),
                    border:       Border.all(color: AppTheme.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
                    activeColor: AppTheme.button,
                    secondary: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.schedule_rounded, color: AppTheme.primary, size: 18),
                    ),
                    title: const Text(
                      'Last seen',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                    value: _settings.showLastSeen,
                    onChanged: (v) async {
                      await _settings.setShowLastSeen(v);
                      RelayService().syncPrivacy();
                      if (mounted) setState(() {});
                    },
                  ),
                ),
                const SizedBox(height: 12),

                Container(
                  decoration: BoxDecoration(
                    color:        AppTheme.surfaceCard,
                    borderRadius: BorderRadius.circular(20),
                    border:       Border.all(color: AppTheme.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
                    activeColor: AppTheme.button,
                    secondary: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.link_rounded, color: AppTheme.primary, size: 18),
                    ),
                    title: const Text(
                      'Link previews',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                    value: _settings.linkPreviews,
                    onChanged: (v) async {
                      await _settings.setLinkPreviews(v);
                      if (mounted) setState(() {});
                    },
                  ),
                ),
                const SizedBox(height: 12),

                Container(
                  decoration: BoxDecoration(
                    color:        AppTheme.surfaceCard,
                    borderRadius: BorderRadius.circular(20),
                    border:       Border.all(color: AppTheme.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.palette_rounded, color: AppTheme.primary, size: 18),
                    ),
                    title: const Text(
                      'Customisation',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const CustomizeScreen()),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                Container(
                  decoration: BoxDecoration(
                    color:        AppTheme.surfaceCard,
                    borderRadius: BorderRadius.circular(20),
                    border:       Border.all(color: AppTheme.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.star_rounded, color: AppTheme.primary, size: 18),
                    ),
                    title: const Text(
                      'Starred messages',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const StarredScreen()),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // ── Contacts ─────────────────────────────────────────────
                StreamBuilder<List<Contact>>(
                  stream: database.contactsDao.watchContactList(),
                  builder: (context, snap) {
                    final count = snap.data?.length ?? 0;
                    return Container(
                      decoration: BoxDecoration(
                        color:        AppTheme.surfaceCard,
                        borderRadius: BorderRadius.circular(20),
                        border:       Border.all(color: AppTheme.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                        leading: Container(
                          padding:    const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color:        AppTheme.primary.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.people_outline_rounded,
                              color: AppTheme.primary, size: 18),
                        ),
                        title: const Text(
                          'Contacts',
                          style: TextStyle(
                            fontSize:   15,
                            fontWeight: FontWeight.w600,
                            color:      Colors.white,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('$count',
                                style: const TextStyle(
                                    color: AppTheme.textSecondary, fontSize: 14)),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right_rounded,
                                color: AppTheme.textMuted),
                          ],
                        ),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const ContactsScreen()),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 16),

                // ── Server ───────────────────────────────────────────────
                Container(
                  decoration: BoxDecoration(
                    color:        AppTheme.surfaceCard,
                    borderRadius: BorderRadius.circular(20),
                    border:       Border.all(color: AppTheme.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding:       const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                      childrenPadding:   const EdgeInsets.fromLTRB(18, 0, 18, 18),
                      shape:             const Border(),
                      collapsedShape:    const Border(),
                      iconColor:         AppTheme.textSecondary,
                      collapsedIconColor: AppTheme.textSecondary,
                      leading: Container(
                        padding:    const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color:        AppTheme.primary.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.dns_outlined,
                            color: AppTheme.primary, size: 18),
                      ),
                      title: const Text(
                        'Server',
                        style: TextStyle(
                          fontSize:   15,
                          fontWeight: FontWeight.w600,
                          color:      Colors.white,
                        ),
                      ),
                      children: [
                        _Row(
                          'Status',
                          _health == null
                              ? 'Checking'
                              : (_health!.reachable ? 'Healthy' : 'Unreachable'),
                          dot: _health == null
                              ? AppTheme.textMuted
                              : (_health!.reachable ? AppTheme.online : Colors.redAccent),
                        ),
                        StreamBuilder<bool>(
                          stream:      _relay.onConnected,
                          initialData: _relay.isConnected,
                          builder: (_, snap) => _Row(
                            'Your connection',
                            (snap.data ?? false) ? 'Connected' : 'Offline',
                            dot: (snap.data ?? false)
                                ? AppTheme.online
                                : AppTheme.textMuted,
                          ),
                        ),
                        _Row('Location',
                            _health?.location ?? (_health == null ? '...' : 'Not set')),
                        _Row('Response time',
                            _health?.latencyMs == null ? 'N/A' : '${_health!.latencyMs} ms'),
                        _Row('Uptime',
                            _health?.uptimeSec == null ? 'N/A' : _uptime(_health!.uptimeSec!),
                            last: true),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: _checking ? null : _checkHealth,
                            icon: _checking
                                ? const SizedBox(
                                    width: 14, height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('Check again'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // ── Server description (hidden when there is none) ───────
                if (_health?.desc != null && _health!.desc!.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    width:      double.infinity,
                    padding:    const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color:        AppTheme.surfaceCard,
                      borderRadius: BorderRadius.circular(20),
                      border:       Border.all(color: AppTheme.border),
                    ),
                    child: Text(
                      _health!.desc!,
                      style: const TextStyle(
                        fontSize: 14,
                        height:   1.45,
                        color:    AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ],

                // ── Footer ───────────────────────────────────────────────
                const SizedBox(height: 12),
                Center(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => launchUrl(
                      Uri.parse('https://mistyoz.com'),
                      mode: LaunchMode.externalApplication,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Text.rich(
                        TextSpan(
                          style: TextStyle(fontSize: 13, letterSpacing: 0.3),
                          children: [
                            TextSpan(
                              text:  'Built by ',
                              style: TextStyle(color: AppTheme.textMuted),
                            ),
                            TextSpan(
                              text:  'Mistyoz AI',
                              style: TextStyle(
                                color:      AppTheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const Center(
                  child: Text(
                    'Version: $appVersionLabel',
                    style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final String   title;
  final IconData icon;
  final Widget   child;
  final Widget?  trailing;
  const _Card({
    required this.title,
    required this.icon,
    required this.child,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding:    const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color:        AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(20),
        border:       Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:    const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color:        AppTheme.primary.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: AppTheme.primary, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize:   15,
                    fontWeight: FontWeight.w600,
                    color:      Colors.white,
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  final Color? dot;
  final bool   mono;
  final bool   last;
  const _Row(this.label, this.value, {this.dot, this.mono = false, this.last = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 12),
      child: Row(
        children: [
          Text(label,
              style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
          const SizedBox(width: 16),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (dot != null) ...[
                  Container(
                    width: 8, height: 8,
                    decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    overflow:  TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize:   13,
                      color:      Colors.white,
                      fontWeight: FontWeight.w500,
                      fontFamily: mono ? 'monospace' : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
