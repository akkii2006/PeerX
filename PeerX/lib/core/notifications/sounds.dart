import 'dart:io';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import '../identity/shared_push_store.dart';
import '../settings/settings_service.dart';

/// One notification sound the person can pick.
class NotifSound {
  final String id; // 'default' (the phone's own), 'none' (silent), or a bundled one
  final String label;
  const NotifSound(this.id, this.label);
}

const notifSounds = <NotifSound>[
  NotifSound('default', 'Default'),
  NotifSound('ding', 'Ding'),
  NotifSound('chime', 'Chime'),
  NotifSound('glow', 'Glow'),
  NotifSound('pop', 'Pop'),
  NotifSound('bubble', 'Bubble'),
  NotifSound('marimba', 'Marimba'),
  NotifSound('bell', 'Bell'),
  NotifSound('harp', 'Harp'),
  NotifSound('drop', 'Drop'),
  NotifSound('note', 'Note'),
  NotifSound('glass', 'Glass'),
  NotifSound('crystal', 'Crystal'),
  NotifSound('kalimba', 'Kalimba'),
  NotifSound('musicbox', 'Music box'),
  NotifSound('vibes', 'Vibraphone'),
  NotifSound('xylo', 'Xylophone'),
  NotifSound('pluck', 'Pluck'),
  NotifSound('strum', 'Strum'),
  NotifSound('steel', 'Steel drum'),
  NotifSound('woodblock', 'Wood block'),
  NotifSound('tick', 'Tick'),
  NotifSound('droplet', 'Droplet'),
  NotifSound('water', 'Water'),
  NotifSound('sonar', 'Sonar'),
  NotifSound('coin', 'Coin'),
  NotifSound('blip', 'Blip'),
  NotifSound('laser', 'Laser'),
  NotifSound('sparkle', 'Sparkle'),
  NotifSound('glissando', 'Glissando'),
  NotifSound('keys', 'Keys'),
  NotifSound('rise', 'Rise'),
  NotifSound('fizz', 'Fizz'),
  NotifSound('whoosh', 'Whoosh'),
  NotifSound('trio', 'Trio'),
  NotifSound('doorbell', 'Doorbell'),
  NotifSound('gong', 'Gong'),
  NotifSound('windchimes', 'Wind chimes'),
  NotifSound('pizz', 'Pizzicato'),
  NotifSound('flute', 'Flute'),
  NotifSound('fanfare', 'Fanfare'),
  NotifSound('levelup', 'Level up'),
  NotifSound('arcade', 'Arcade'),
  NotifSound('bowl', 'Singing bowl'),
  NotifSound('none', 'Silent'),
];

/// PeerX Mail's own: new mail (its default differs from PeerX's and PeerZ's).
const mailSounds = <NotifSound>[
  NotifSound('mail_letter', 'Letter'),
  NotifSound('mail_post', 'Post'),
  NotifSound('mail_bloom', 'Bloom'),
  NotifSound('mail_drop', 'Drop'),
  NotifSound('mail_ping', 'Ping'),
  NotifSound('default', 'Default'),
  NotifSound('none', 'Silent'),
];

/// The sound when an email goes.
const sentSounds = <NotifSound>[
  NotifSound('sent_swoosh', 'Swoosh'),
  NotifSound('sent_whisk', 'Whisk'),
  NotifSound('sent_paper', 'Paper'),
  NotifSound('sent_pop', 'Pop'),
  NotifSound('none', 'None'),
];

String soundLabel(String id) => [...mailSounds, ...sentSounds, ...notifSounds].where((s) => s.id == id).map((s) => s.label).firstOrNull ?? 'Default';

/// Which sound a message notification plays: the one set for that person,
/// else the one set for the whole app.
class Sounds {
  static const _kApp = 'snd_app';
  static String _kChat(String id) => 'snd_chat_$id';
  static final _player = AudioPlayer();

  static String get app => SettingsService().rawString(_kApp) ?? 'default';
  static Future<void> setApp(String id) async {
    await SettingsService().putString(_kApp, id);
    SharedPushStore.sync();
  }

  /// PeerZ has its own, and starts on the one made for it.
  static String get pz => SettingsService().rawString('snd_pz') ?? 'peerz';
  static Future<void> setPz(String id) async {
    await SettingsService().putString('snd_pz', id);
    SharedPushStore.sync();
  }

  static const pzChoices = [NotifSound('peerz', 'PeerZ'), ...notifSounds];

  /// '' when the chat just follows the app-wide sound.
  static String chatChoice(String chat) => SettingsService().rawString(_kChat(chat)) ?? '';
  static Future<void> setChat(String chat, String id) async {
    await SettingsService().putString(_kChat(chat), id);
    SharedPushStore.sync();
  }

  static String forChat(String chat) {
    final c = chatChoice(chat);
    return c.isEmpty ? app : c;
  }

  /// iPhone plays custom sounds from the app's Library/Sounds folder, so the
  /// bundled ones are copied there once.
  static Future<void> install() async {
    if (!Platform.isIOS) return;
    try {
      final lib = await getLibraryDirectory();
      final dir = Directory('${lib.path}/Sounds');
      if (!await dir.exists()) await dir.create(recursive: true);
      for (final s in [...notifSounds.where((s) => s.id != 'default' && s.id != 'none').map((s) => s.id), 'peerz', ...mailSounds.where((s) => s.id.startsWith('mail_')).map((s) => s.id)]) {
        final f = File('${dir.path}/snd_$s.wav');
        if (await f.exists()) continue;
        final data = await rootBundle.load('assets/sounds/snd_$s.wav');
        await f.writeAsBytes(data.buffer.asUint8List(), flush: true);
      }
    } catch (_) {}
  }

  static Future<void> preview(String id) async {
    if (id == 'default' || id == 'none') {
      SystemSound.play(SystemSoundType.alert);
      return;
    }
    try {
      await _player.setAsset('assets/sounds/snd_$id.wav');
      await _player.seek(Duration.zero);
      await _player.play();
    } catch (_) {}
  }
}
