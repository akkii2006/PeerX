import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../attachments/attachment.dart';
import '../attachments/prepare_attachment.dart';
import '../identity/identity_service.dart';
import '../settings/settings_service.dart';
import '../share/send_shared.dart';
import '../../data/db/database.dart';

/// Voicemail: up to a minute, left after a call that wasn't picked up.
///
/// It travels like a voice message (end-to-end encrypted, the same way
/// photos and files do) with a name starting "voicemail_", so the phone it
/// reaches files it under Calls > Voicemail. Only message IDs are listed
/// here; the recording stays in the chat's encrypted storage.
const voicemailPrefix = 'voicemail_';
const voicemailMax = Duration(seconds: 60);

bool isVoicemail(AttachmentInfo? a) => a != null && a.kind == 'audio' && a.name.startsWith(voicemailPrefix);

class VoicemailEntry {
  final String id, from;
  final int at;
  bool heard;
  VoicemailEntry({required this.id, required this.from, required this.at, this.heard = false});
  Map<String, dynamic> toJson() => {'i': id, 'f': from, 't': at, 'h': heard};
  static VoicemailEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return VoicemailEntry(id: j['i'] as String, from: j['f'] as String, at: (j['t'] as num).toInt(), heard: j['h'] == true);
    } catch (_) {
      return null;
    }
  }
}

class Voicemails extends ChangeNotifier {
  Voicemails._();
  static final instance = Voicemails._();
  static const _key = 'voicemails_v1';

  List<VoicemailEntry> all() {
    try {
      final l = jsonDecode(SettingsService().rawString(_key) ?? '[]') as List;
      return [for (final j in l) VoicemailEntry.fromJson(j)].whereType<VoicemailEntry>().toList()..sort((a, b) => b.at.compareTo(a.at));
    } catch (_) {
      return [];
    }
  }

  int get unheard => all().where((v) => !v.heard).length;

  Future<void> _save(List<VoicemailEntry> l) async {
    await SettingsService().putString(_key, jsonEncode([for (final v in l.take(200)) v.toJson()]));
    notifyListeners();
  }

  /// Every message saved on this phone passes here: a voicemail from
  /// someone else is listed. Never throws.
  void noticeSaved({required String? plaintext, required String? fromId, required String? messageId, int? at}) {
    try {
      if (plaintext == null || fromId == null || messageId == null) return;
      if (!plaintext.startsWith(attachmentPrefix)) return;
      if (!isVoicemail(AttachmentInfo.fromRef(plaintext))) return;
      if (fromId == IdentityService().deviceId) return;
      final l = all();
      if (l.any((v) => v.id == messageId)) return;
      unawaited(_save([VoicemailEntry(id: messageId, from: fromId, at: at ?? DateTime.now().millisecondsSinceEpoch), ...l]));
    } catch (_) {}
  }

  Future<void> markHeard(String id) async {
    final l = all();
    for (final v in l) {
      if (v.id == id) v.heard = true;
    }
    await _save(l);
  }

  /// Deletes it from the list and the chat.
  Future<void> delete(String id) async {
    await _save(all().where((v) => v.id != id).toList());
    try {
      await database.messagesDao.deleteMessage(id);
    } catch (_) {}
  }

  /// The recording and its details, or null if it's gone from the chat.
  Future<AttachmentInfo?> info(String id) async {
    final m = await database.messagesDao.getByMessageId(id);
    return AttachmentInfo.fromRef(m?.plaintext);
  }

  /// Sends a recorded voicemail to [to]. Returns an error to show, or null.
  static Future<String?> send(String to, String path, int durationMs) async {
    final bytes = await File(path).readAsBytes();
    return sendPreparedTo(to, PreparedAttachment(
      kind: 'audio',
      name: '$voicemailPrefix${DateTime.now().millisecondsSinceEpoch}.m4a',
      mime: 'audio/mp4',
      data: bytes,
      wireData: bytes,
      compressed: false,
      durationMs: durationMs,
    ));
  }
}
