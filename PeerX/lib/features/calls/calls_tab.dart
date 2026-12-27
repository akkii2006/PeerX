import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/calls/call_service.dart';
import '../../core/chats/formatting.dart';
import '../../core/messages/call_log.dart';
import '../../core/people/people.dart';
import '../../data/db/database.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../info/contact_info_page.dart';
import 'voicemail_views.dart';
import '../../core/calls/voicemail.dart';

/// Recent voice and video calls. Tap to call back.
class CallsTab extends StatefulWidget {
  final double bottomInset;
  const CallsTab({super.key, this.bottomInset = 0});

  @override
  State<CallsTab> createState() => _CallsTabState();
}

class _CallsTabState extends State<CallsTab> {
  int _filter = 0; // 0 all, 1 missed, 2 voicemail
  final _calls = database.callsDao.watchRecent();

  Future<void> _call(String id, {bool video = false}) async {
    Haptics.tap();
    final err = await CallService().startCall(id, video: video);
    if (err != null && mounted) showToast(context, err);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ColoredBox(
      color: c.background,
      child: ListenableBuilder(
        listenable: People.instance,
        builder: (context, _) => StreamBuilder<List<CallRecord>>(
          stream: _calls,
          builder: (context, snap) {
            final all = snap.data ?? const <CallRecord>[];
            final rows = _filter == 0 ? all : all.where((r) => r.result == CallResult.missed.name).toList();
            return CustomScrollView(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              slivers: [
                PxLargeTitleBar(
                  title: 'Calls',
                  trailing: all.isEmpty
                      ? null
                      : CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: () async {
                            final ok = await showConfirm(context, title: 'Clear call history?', confirm: 'Clear', destructive: true);
                            if (ok) database.callsDao.clear();
                          },
                          child: const Text('Clear'),
                        ),
                  bottomHeight: 48,
                  bottom: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.xs, Space.page, Space.s),
                    child: SizedBox(
                      width: double.infinity,
                      child: CupertinoSlidingSegmentedControl<int>(
                        groupValue: _filter,
                        onValueChanged: (v) {
                          Haptics.tick();
                          setState(() => _filter = v ?? 0);
                        },
                        children: {
                          0: const Text('All'),
                          1: const Text('Missed'),
                          2: ListenableBuilder(
                            listenable: Voicemails.instance,
                            builder: (context, _) {
                              final n = Voicemails.instance.unheard;
                              return Text(n > 0 ? 'Voicemail ($n)' : 'Voicemail');
                            },
                          ),
                        },
                      ),
                    ),
                  ),
                ),
                if (_filter == 2)
                  VoicemailList(bottomInset: widget.bottomInset)
                else if (snap.hasData && rows.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: widget.bottomInset + 40),
                      child: PxEmptyState(
                        icon: CupertinoIcons.phone_fill,
                        title: _filter == 1 ? 'No missed calls' : 'No calls yet',
                        message: 'Voice and video calls are end-to-end encrypted and go straight between phones.',
                      ),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) => _CallRow(
                      r: rows[i],
                      onCall: () => _call(rows[i].peerId, video: rows[i].video),
                      onInfo: () => pushPage(context, ContactInfoPage(contactId: rows[i].peerId)),
                    ),
                  ),
                SliverToBoxAdapter(child: SizedBox(height: widget.bottomInset + Space.xxl)),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CallRow extends StatelessWidget {
  final CallRecord r;
  final VoidCallback onCall;
  final VoidCallback onInfo;
  const _CallRow({required this.r, required this.onCall, required this.onInfo});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final name = People.instance.nameOf(r.peerId);
    final missed = r.result == CallResult.missed.name;
    final result = CallResult.values.firstWhere((x) => x.name == r.result, orElse: () => CallResult.done);
    final kind = r.video ? 'Video' : 'Voice';
    final detail = result == CallResult.done
        ? '${r.outgoing ? 'Outgoing' : 'Incoming'} $kind · ${formatCallLength(r.seconds)}'
        : '${CallLog(r.outgoing, result, 0).title} · $kind';
    return Pressable(
      onTap: onCall,
      scale: 0.99,
      child: Container(
        color: c.background,
        padding: const EdgeInsets.only(left: Space.page),
        child: Row(children: [
          PxAvatar(id: r.peerId, name: name, size: 44),
          const SizedBox(width: Space.m),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: Space.m),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.separator.withOpacity(0.5), width: 0.5))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.headline.copyWith(color: missed ? c.destructive : c.label)),
                    const SizedBox(height: 2),
                    Row(children: [
                      Icon(r.video ? CupertinoIcons.video_camera_solid : (r.outgoing ? CupertinoIcons.phone_fill_arrow_up_right : CupertinoIcons.phone_fill_arrow_down_left),
                          size: 13, color: c.secondaryLabel),
                      const SizedBox(width: 5),
                      Flexible(child: Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: c.secondaryLabel))),
                    ]),
                  ]),
                ),
                Text(listTime(context, r.at), style: PxType.subhead.copyWith(color: c.secondaryLabel)),
                PxIconButton(CupertinoIcons.info, size: 22, onPressed: onInfo),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
