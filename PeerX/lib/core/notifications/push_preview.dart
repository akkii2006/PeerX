import '../library/media_library.dart' show isStickerName;
import '../messages/group_protocol.dart';
import '../messages/reply.dart';

/// The relay includes a message in its push only up to this size (see
/// MAX_PUSH_CIPHERTEXT in the relay). Anything bigger goes with a preview.
const maxPushCiphertext = 2500;

/// The longest preview text, so it always fits in a push.
const _maxPreviewChars = 200;

String _cut(String s) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > _maxPreviewChars ? '${t.substring(0, _maxPreviewChars)}…' : t;
}

/// What a notification says for a message too big to ride in a push. Group
/// messages keep the group wrapper (without the text) so the notification is
/// titled with the group.
String pushPreview(String plaintext) {
  final g = parseGroupMessage(plaintext);
  if (g != null) return wrapGroupMessage(groupId: g.groupId, messageId: g.messageId, text: _cut(messagePreview(g.text)));
  return _cut(messagePreview(plaintext));
}

/// What a notification says for a photo, video, voice message or file.
String attachmentPushPreview({required String kind, required String name, String? groupId, String? album}) {
  final text = isStickerName(name)
      ? 'Sent a sticker'
      : switch (kind) {
          'image' => '📷 Sent a photo',
          'video' => '🎥 Sent a video',
          'audio' => name.startsWith('voicemail_') ? '📞 Left a voicemail' : '🎤 Sent a voice message',
          _ => '📎 Sent a file: ${_cut(name)}',
        };
  if (groupId == null) return text;
  return wrapGroupMessage(groupId: groupId, messageId: 'preview', text: text);
}
