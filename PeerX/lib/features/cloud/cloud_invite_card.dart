import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/cloud/cloud_invite.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/people/people.dart';
import '../../core/settings/app_prefs.dart';
import '../../design/tokens.dart';
import '../../design/widgets/nav.dart';
import 'cloud_setup.dart';
import '../../design/widgets/overlays.dart';
import '../../data/db/database.dart';

/// A PeerX Cloud invite in a chat. The sender sees what they gave; the one
/// it is for gets a Set up button that fills the code in for them.
class CloudInviteCard extends StatefulWidget {
  final CloudInvite invite;
  final bool mine;
  final String from;
  /// The chat message it came in (double tap removes it).
  final String? messageId;
  const CloudInviteCard({super.key, required this.invite, required this.mine, required this.from, this.messageId});
  @override
  State<CloudInviteCard> createState() => _CloudInviteCardState();
}

/// What the server said about each code shown, for this run of the app.
final _checked = <String, bool>{};

class _CloudInviteCardState extends State<CloudInviteCard> {
  @override
  void initState() {
    super.initState();
    if (!widget.mine && !_checked.containsKey(widget.invite.code)) _check();
  }

  Future<void> _check() async {
    try {
      final r = await CloudStore.instance.api.checkInvite(widget.invite.code);
      _checked[widget.invite.code] = r.ok;
      if (!r.ok) await ReceivedInvites.forget(widget.invite.code);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  /// Double tap: decline it, or (used up or ended) dismiss it.
  Future<void> _remove() async {
    final id = widget.messageId;
    if (widget.mine || id == null) return;
    final ended = _checked[widget.invite.code] == false;
    final ok = await showConfirm(context,
        title: ended ? 'Dismiss this invite?' : 'Decline this invite?', confirm: ended ? 'Dismiss' : 'Decline', destructive: !ended);
    if (!ok) return;
    await ReceivedInvites.forget(widget.invite.code);
    await database.messagesDao.deleteMessage(id);
  }

  void _setUp() {
    // The person it was for can use it, even before turning the Beta on.
    if (!AppPrefs.instance.b('cloudBeta')) AppPrefs.instance.set('cloudBeta', true);
    pushPage(context, CloudPage(inviteCode: widget.invite.code));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final store = CloudStore.instance;
    final works = _checked[widget.invite.code];
    final String status;
    Widget? action;
    if (widget.mine) {
      status = '${cloudSize(widget.invite.quota)} · ${widget.invite.code}';
    } else if (store.loggedIn) {
      status = 'From ${People.instance.nameOf(widget.from)} · ${cloudSize(widget.invite.quota)}';
      action = Text('You already have PeerX Cloud', style: PxType.footnote.copyWith(color: c.secondaryLabel));
    } else if (works == false) {
      status = 'From ${People.instance.nameOf(widget.from)}';
      action = Text('This invite was used or has ended', style: PxType.footnote.copyWith(color: c.secondaryLabel));
    } else {
      status = 'From ${People.instance.nameOf(widget.from)} · ${cloudSize(widget.invite.quota)}';
      action = SizedBox(
        width: double.infinity,
        child: CupertinoButton.filled(key: const ValueKey('cloud-card-setup'), padding: const EdgeInsets.symmetric(vertical: 10), onPressed: _setUp, child: const Text('Set up')),
      );
    }
    return Align(
      alignment: widget.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onDoubleTap: widget.mine ? null : _remove,
        child: Container(
        width: 250,
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(Space.m),
        decoration: BoxDecoration(
          color: widget.mine ? c.sent : c.received,
          borderRadius: BorderRadius.circular(Radii.bubble),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Icon(CupertinoIcons.cloud_fill, color: widget.mine ? c.onSent : c.accent),
            const SizedBox(width: Space.s),
            Expanded(child: Text('PeerX Cloud invite', style: PxType.headline.copyWith(color: widget.mine ? c.onSent : c.onReceived))),
          ]),
          const SizedBox(height: 4),
          Text(status, style: PxType.subhead.copyWith(color: (widget.mine ? c.onSent : c.onReceived).withValues(alpha: 0.8))),
          if (action != null) ...[const SizedBox(height: Space.s), action],
        ]),
      ),
      ),
    );
  }
}
