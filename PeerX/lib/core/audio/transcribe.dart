import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import '../../data/db/database.dart';
import '../attachments/attachment.dart';

/// Why a voice message couldn't be turned into text.
class TranscribeFailed implements Exception {
  final String message;
  const TranscribeFailed(this.message);
  @override
  String toString() => message;
}

/// Voice messages to text, done by the phone itself (Apple's or Google's
/// on-device recognizer). The audio and the words never leave the phone; the
/// text is kept inside the message, so it is deleted with it.
class Transcriber {
  Transcriber._();

  static const _ch = MethodChannel('peerx/speech');

  /// Replaced in tests.
  static Future<String> Function(String path, String lang) run = _native;

  static Future<String> _native(String path, String lang) async {
    final r = await _ch.invokeMethod<String>('transcribe', {'path': path, 'lang': lang});
    return r ?? '';
  }

  static String _lang() {
    final l = ui.PlatformDispatcher.instance.locale;
    return l.countryCode == null || l.countryCode!.isEmpty ? l.languageCode : '${l.languageCode}-${l.countryCode}';
  }

  /// Turns the voice message into text and saves it with the message.
  /// Throws [TranscribeFailed] with a line to show.
  static Future<String> transcribe(String messageId, AttachmentInfo info) async {
    if (info.transcript.isNotEmpty) return info.transcript;
    String text;
    try {
      text = (await run(info.path, _lang())).trim();
    } on PlatformException catch (e) {
      throw TranscribeFailed(switch (e.code) {
        'denied' => 'Allow speech recognition in Settings to use this',
        'unavailable' => 'Not available on this phone',
        'downloading' => 'Getting the speech model ready. Try again in a minute.',
        'empty' => 'No words heard',
        _ => 'Could not transcribe this',
      });
    } on MissingPluginException {
      throw const TranscribeFailed('Not available on this phone');
    }
    if (text.isEmpty) throw const TranscribeFailed('No words heard');
    final m = await database.messagesDao.getByMessageId(messageId);
    final current = AttachmentInfo.fromRef(m?.plaintext);
    if (current != null) await database.messagesDao.savePlaintext(messageId, current.withTranscript(text).toRef());
    return text;
  }
}
