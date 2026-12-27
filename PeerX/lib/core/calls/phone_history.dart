import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import '../settings/app_prefs.dart';
import '../settings/settings_service.dart';

/// PeerX calls in the phone's own call history, only when switched on in
/// Privacy. Off by default: that history is the phone maker's, and is backed
/// up with the phone.
class PhoneHistory {
  static const _native = MethodChannel('peerx/share');
  static const _kWritten = 'phone_history_rows';

  static bool get on => AppPrefs.instance.b('callsInPhone');

  /// Switches it on or off. Turning it on may ask Android for permission;
  /// false if that was refused. Turning it off takes back what PeerX wrote
  /// on Android (iPhone keeps its own Recents).
  static Future<bool> set(bool value) async {
    if (value && Platform.isAndroid) {
      final ok = await _native.invokeMethod<bool>('askCallLog').catchError((_) => false) ?? false;
      if (!ok) return false;
    }
    AppPrefs.instance.set('callsInPhone', value);
    await sync();
    if (!value && Platform.isAndroid) {
      final rows = _rows();
      if (rows.isNotEmpty) await _native.invokeMethod('clearCallLog', {'ids': rows}).catchError((_) => null);
      await SettingsService().putString(_kWritten, '[]');
    }
    return true;
  }

  /// Tells the iPhone side (which rings before the app runs) the setting.
  static Future<void> sync() async {
    if (!Platform.isIOS) return;
    await _native.invokeMethod('setCallsInRecents', {'on': on}).catchError((_) => null);
  }

  static List<int> _rows() {
    try {
      return (jsonDecode(SettingsService().rawString(_kWritten) ?? '[]') as List).cast<int>();
    } catch (_) {
      return [];
    }
  }

  /// One finished call into Android's call history.
  static Future<void> add({required String name, required bool outgoing, required bool missed, required int seconds}) async {
    if (!on || !Platform.isAndroid) return;
    try {
      final id = await _native.invokeMethod<int>('addCallLog', {
        'name': name,
        'type': outgoing ? 2 : (missed ? 3 : 1), // CallLog.Calls: outgoing, missed, incoming
        'seconds': seconds,
        'at': DateTime.now().millisecondsSinceEpoch - seconds * 1000,
      });
      if (id != null && id > 0) {
        final rows = _rows()..add(id);
        await SettingsService().putString(_kWritten, jsonEncode(rows.length > 2000 ? rows.sublist(rows.length - 2000) : rows));
      }
    } catch (_) {}
  }

  /// A call started from the iPhone's Recents: who to call, once.
  static Future<String?> takeCallBack() async {
    if (!Platform.isIOS) return null;
    try {
      return await _native.invokeMethod<String>('takeCallBack');
    } catch (_) {
      return null;
    }
  }
}
