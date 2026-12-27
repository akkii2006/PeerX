import 'package:drift/drift.dart' show Value;
import '../../data/db/database.dart';

/// Messages from "PeerX" itself: the server admin writing to everyone. It is
/// its own ID with its own key (see broadcastAll in the relay), so a message
/// from it is opened like any other and shows as a normal chat. Nobody can
/// reply to it.
const peerxNewsId = '5eed5eed5eed5eed5eed5eed5eed5eed';

bool isPeerXNews(String id) => id == peerxNewsId;

/// Adds the PeerX chat the first time a message from it arrives.
Future<Contact?> ensurePeerXContact(String? key) async {
  final existing = await database.contactsDao.getContact(peerxNewsId);
  if (existing != null || key == null || key.isEmpty) return existing;
  await database.contactsDao.upsertContact(ContactsCompanion.insert(
    deviceId: peerxNewsId,
    publicKey: key,
    createdAt: DateTime.now().millisecondsSinceEpoch,
    nickname: const Value('PeerX'),
  ));
  return database.contactsDao.getContact(peerxNewsId);
}
