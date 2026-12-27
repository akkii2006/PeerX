import 'package:flutter/foundation.dart';

/// Which chat screens are open right now, so a new message from the chat
/// you are looking at doesn't pop up a banner, and opening a chat that is
/// already open does nothing.
class OpenChats {
  OpenChats._();

  static final _peerx = <String>[];
  static final _peerz = <String>[];

  /// Asks the app to show the Chats tab (a chat was opened from elsewhere).
  static final showChatsTab = ValueNotifier<int>(0);

  static void opened(String id) => _peerx.add(id);
  static void closed(String id) => _peerx.remove(id);
  static void openedPz(String id) => _peerz.add(id);
  static void closedPz(String id) => _peerz.remove(id);

  /// The PeerX chat on top, if one is open.
  static String? get top => _peerx.isEmpty ? null : _peerx.last;

  static bool isOpen(String id) => top == id;
  static bool isOpenPz(String id) => _peerz.isNotEmpty && _peerz.last == id;

  @visibleForTesting
  static void reset() {
    _peerx.clear();
    _peerz.clear();
  }
}
