import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../design/tokens.dart';
import '../../../peerz/pz_store.dart';
import '../../../peerz/pz_theme.dart';

Widget _shell(List<Widget> below) => Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s, horizontal: Space.xl),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(Space.l),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.card), color: const Color(0xFF0A0A0C)),
        child: Column(children: [
          const Row(mainAxisSize: MainAxisSize.min, children: [
            PzLogo(size: 30),
            SizedBox(width: 8),
            Text('PeerZ', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
          ]),
          const SizedBox(height: 4),
          ...below,
        ]),
      ),
    );

Widget _line(String t) => Text(t, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700));

Widget _pill(String label, VoidCallback? onTap, {bool quiet = false}) => GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
        decoration: BoxDecoration(color: quiet || onTap == null ? Colors.white24 : kGold, borderRadius: BorderRadius.circular(100)),
        child: Text(label, style: TextStyle(color: quiet || onTap == null ? Colors.white : Colors.black, fontWeight: FontWeight.w900)),
      ),
    );

/// Runs [act] and says what went wrong, if anything did.
Future<void> _do(BuildContext context, Future<String?> Function() act) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final err = await act();
  if (err != null) messenger?.showSnackBar(SnackBar(content: Text(err)));
}

/// "Join me on PeerZ", in a PeerX chat. Someone without PeerZ can turn it on
/// right from it; someone who has it can add the sender as a friend.
class PzNudgeCard extends StatelessWidget {
  final String name;
  final bool mine;
  final String? from; // their PeerZ ID, when the card carries it
  final String peer; // who on PeerX sent or got it
  const PzNudgeCard({super.key, required this.name, required this.mine, this.from, this.peer = ''});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: PeerZ.instance,
        builder: (context, _) {
          final pz = PeerZ.instance;
          Widget? button;
          if (!mine) {
            final id = from;
            if (!pz.enabled) {
              button = _pill('Turn on', () => pz.setEnabled(true));
            } else if (id != null && pz.registered && id != pz.me) {
              button = pz.isFriend(id)
                  ? _pill('You\'re friends', null)
                  : (pz.friends[id]?.mine == 'req'
                      ? _pill('Requested', null)
                      : _pill('Add friend', () => _do(context, () async {
                            await pz.linkContact(id, peer);
                            return pz.follow(id);
                          })));
            }
          }
          return _shell([
            _line(mine ? 'You invited them' : '${name.isEmpty ? 'Someone' : name} invited you'),
            const SizedBox(height: 2),
            const Text('Stories, posts and chats', style: TextStyle(color: Colors.white70)),
            if (button != null) ...[const SizedBox(height: Space.m), button],
          ]);
        },
      );
}

/// A PeerZ friend request, answered without leaving the PeerX chat.
class PzRequestCard extends StatefulWidget {
  final String id, username, peer;
  final bool mine;
  const PzRequestCard({super.key, required this.id, required this.username, required this.peer, required this.mine});
  @override
  State<PzRequestCard> createState() => _PzRequestCardState();
}

class _PzRequestCardState extends State<PzRequestCard> {
  bool _declined = false;

  @override
  void initState() {
    super.initState();
    // So the card knows where things stand.
    if (PeerZ.instance.enabled && PeerZ.instance.registered) unawaited(PeerZ.instance.refresh());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: PeerZ.instance,
        builder: (context, _) {
          final pz = PeerZ.instance;
          final id = widget.id;
          final other = widget.mine ? (pz.contacts.entries.where((e) => e.value == widget.peer).map((e) => e.key).firstOrNull ?? '') : id;
          final friends = other.isNotEmpty && pz.isFriend(other);
          final Widget? below;
          if (friends) {
            below = _pill('You\'re friends', null);
          } else if (widget.mine) {
            below = null;
          } else if (!pz.enabled) {
            below = _pill('Turn on PeerZ', () => pz.setEnabled(true));
          } else if (_declined) {
            below = _pill('Declined', null);
          } else {
            below = Row(mainAxisSize: MainAxisSize.min, children: [
              _pill('Decline', () => _do(context, () async {
                    final err = await pz.decline(id);
                    if (err == null && mounted) setState(() => _declined = true);
                    return err;
                  }), quiet: true),
              const SizedBox(width: Space.m),
              _pill('Accept', () => _do(context, () async {
                    await pz.linkContact(id, widget.peer);
                    return pz.approve(id);
                  })),
            ]);
          }
          return _shell([
            _line(widget.mine ? 'You sent a friend request' : '${widget.username.isEmpty ? 'Someone' : '@${widget.username}'} wants to be friends'),
            if (below != null) ...[const SizedBox(height: Space.m), below],
          ]);
        },
      );
}
