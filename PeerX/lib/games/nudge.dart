import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'app.dart';
import 'icons.dart';
import 'registry.dart';
import 'ui.dart';

OverlayEntry? _showing;
Timer? _gone;

/// "Sam is waiting in Chess": a banner over whatever is on screen.
void showGameNudges(GlobalKey<NavigatorState> nav) {
  Games.showNudge = (from, game, match) async {
    final overlay = nav.currentState?.overlay;
    if (overlay == null) return;
    final m = Games.store.matches[match];
    var who = m?.names[from];
    if (who == null) {
      try {
        who = await Games.store.host.nameOf(from);
      } catch (_) {
        who = 'Someone';
      }
    }
    void close() {
      _gone?.cancel();
      _showing?.remove();
      _showing = null;
    }

    close();
    final info = gameList.where((g) => g.name == game).firstOrNull;
    final entry = OverlayEntry(
      builder: (context) => Positioned(
        left: 12,
        right: 12,
        top: MediaQuery.of(context).padding.top + 8,
        child: Material(
          color: gameBg,
          elevation: 8,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              close();
              // A game I haven't opened yet is joined from its card in the chat.
              if (Games.store.matches[match] != null) nav.currentState?.push(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => MatchPage(match: match)));
            },
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                GameIcon(info?.id ?? '', info?.kind ?? '', size: 40),
                const SizedBox(width: 12),
                Expanded(child: Text('$who is waiting in $game', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15))),
                Text(Games.store.matches[match] != null ? 'Join' : '', style: const TextStyle(color: Color(0xFF30D158), fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ),
      ),
    );
    _showing = entry;
    overlay.insert(entry);
    _gone = Timer(const Duration(seconds: 7), close);
  };
}
