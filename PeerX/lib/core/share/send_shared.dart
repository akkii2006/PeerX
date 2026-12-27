import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';
import '../attachments/attachment.dart';
import '../attachments/prepare_attachment.dart';
import '../crypto/crypto_service.dart';
import '../identity/identity_service.dart';
import '../relay/relay_service.dart';
import '../../data/db/database.dart';

/// Sending to a chat from outside the chat screen (used by "share to PeerX").
/// Does what the chat screen does for a typed message or a picked file.

/// Sends [text] to a person or group. Returns an error to show, or null.
Future<String?> sendTextTo(String conversationId, String text, {String? messageId}) async {
  final me = IdentityService().deviceId;
  final relay = RelayService();
  try {
    final group = await database.groupsDao.getGroup(conversationId);
    if (group != null) {
      final id = messageId ?? const Uuid().v4();
      final reached = await relay.sendGroupText(groupId: conversationId, messageId: id, text: text);
      if (!reached) return 'No one in the group could be reached';
      await database.messagesDao.insertMessage(MessagesCompanion(
        conversationId: Value(conversationId),
        fromId: Value(me),
        ciphertext: const Value(''),
        plaintext: Value(text),
        sentAt: Value(DateTime.now().millisecondsSinceEpoch),
        delivered: const Value(false),
        read: const Value(true),
        messageId: Value(id),
        isQueued: const Value(false),
      ));
      return null;
    }
    final peerKey = await relay.getPublicKey(conversationId);
    final shared = await CryptoService().deriveSharedSecret(IdentityService().keyPair, peerKey);
    final ciphertext = await CryptoService().encrypt(text, shared);
    final sentId = await relay.sendMessage(to: conversationId, ciphertext: ciphertext, messageId: messageId);
    await database.messagesDao.insertMessage(MessagesCompanion(
      conversationId: Value(conversationId),
      fromId: Value(me),
      ciphertext: Value(ciphertext),
      plaintext: Value(text),
      sentAt: Value(DateTime.now().millisecondsSinceEpoch),
      delivered: const Value(false),
      read: const Value(true),
      messageId: Value(sentId),
      isQueued: const Value(false),
    ));
    return null;
  } catch (_) {
    return 'Could not send';
  }
}

/// Sends a prepared file or photo to a person or group. Returns an error to
/// show, or null. [onProgress] is 0..1 for this one file.
Future<String?> sendPreparedTo(
  String conversationId,
  PreparedAttachment a, {
  String? album,
  void Function(double)? onProgress,
}) async {
  final me = IdentityService().deviceId;
  final relay = RelayService();
  final transferId = const Uuid().v4();
  String? localPath;
  try {
    localPath = await saveAttachmentBytes(a.name, a.data);
    final audience = await relay.audienceOf(conversationId);
    var sentToAny = false;
    var everyoneOnline = true;
    for (var i = 0; i < audience.peers.length; i++) {
      final r = await relay.sendAttachment(
        peerId: audience.peers[i],
        transferId: transferId,
        kind: a.kind,
        name: a.name,
        mime: a.mime,
        wireData: a.wireData,
        compressed: a.compressed,
        originalSize: a.data.length,
        groupId: audience.isGroup ? conversationId : null,
        durationMs: a.durationMs,
        album: album,
        onProgress: (v) => onProgress?.call((i + v) / audience.peers.length),
      );
      if (r.ok) sentToAny = true;
      if (!r.delivered) everyoneOnline = false;
    }
    if (!sentToAny) {
      await deleteAttachmentFile(AttachmentInfo(kind: a.kind, name: a.name, mime: a.mime, size: 0, path: localPath).toRef());
      return 'Connection lost. Try again.';
    }
    await database.messagesDao.insertMessage(MessagesCompanion(
      conversationId: Value(conversationId),
      fromId: Value(me),
      ciphertext: const Value(''),
      plaintext: Value(AttachmentInfo(
        kind: a.kind,
        name: a.name,
        mime: a.mime,
        size: a.data.length,
        path: localPath,
        durationMs: a.durationMs,
        album: album ?? '',
      ).toRef()),
      sentAt: Value(DateTime.now().millisecondsSinceEpoch),
      delivered: Value(everyoneOnline),
      read: const Value(true),
      messageId: Value(transferId),
      isQueued: const Value(false),
    ));
    return null;
  } catch (_) {
    return 'Could not send';
  }
}
