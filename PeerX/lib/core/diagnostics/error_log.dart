import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../settings/app_prefs.dart';

/// A short list of what went wrong on this phone, kept in one small file here.
/// Nothing is sent anywhere: it is only read on the Error log screen, and
/// shared if the person chooses to. It holds the kind of error and where it
/// happened, never message text, names or numbers.
class ErrorLog {
  ErrorLog._();
  static final ErrorLog instance = ErrorLog._();

  static const _keep = 150;
  File? _file;
  final _pending = <String>[];
  bool _writing = false;

  Future<File> _open() async {
    if (_file != null) return _file!;
    final dir = await getApplicationDocumentsDirectory();
    return _file = File('${dir.path}/error_log.txt');
  }

  bool get on => AppPrefs.instance.b('errorLog');

  /// Catches errors nobody else handled.
  void start() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      note('app', details.exception, details.stack);
      previous?.call(details);
    };
    final handler = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      note('async', error, stack);
      return handler?.call(error, stack) ?? false;
    };
  }

  /// Remembers one problem. [where] is a short word like "send" or "call".
  static void note(String where, Object error, [StackTrace? stack]) {
    try {
      instance._add(where, error, stack);
    } catch (_) {}
  }

  /// Keeps the text free of anything personal: one line, no long codes,
  /// no addresses.
  static String clean(String s, [int max = 200]) {
    var t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    t = t.replaceAll(RegExp(r'[A-Za-z0-9+/=_-]{32,}'), '…');
    t = t.replaceAll(RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+'), '…');
    t = t.replaceAll(RegExp(r'(file|content|https?|wss?)://\S+'), '…');
    // Server names and network addresses never go in the log.
    t = t.replaceAll(RegExp(r'\b\d{1,3}(\.\d{1,3}){3}(:\d+)?\b'), '…');
    t = t.replaceAll(RegExp(r'\[?[0-9a-fA-F]{1,4}(:[0-9a-fA-F]{0,4}){3,7}\]?'), '…');
    t = t.replaceAll(RegExp(r'\b(?:[A-Za-z0-9-]+\.)+(?!dart\b)[A-Za-z]{2,}(:\d+)?\b'), '…');
    return t.length > max ? '${t.substring(0, max)}…' : t;
  }

  void _add(String where, Object error, StackTrace? stack) {
    if (!on) return;
    final top = stack == null
        ? ''
        : stack.toString().split('\n').where((l) => l.contains('package:peerx')).take(2).map((l) => clean(l, 90)).join(' < ');
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp = '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
    _pending.add('$stamp | ${clean(where, 20)} | ${error.runtimeType}: ${clean(error.toString())}${top.isEmpty ? '' : ' | $top'}');
    unawaited(_flush());
  }

  Future<void> _flush() async {
    if (_writing) return;
    _writing = true;
    try {
      while (_pending.isNotEmpty) {
        final batch = List<String>.of(_pending);
        _pending.clear();
        final f = await _open();
        var lines = await f.exists() ? (await f.readAsString()).split('\n').where((l) => l.isNotEmpty).toList() : <String>[];
        lines = [...lines, ...batch];
        if (lines.length > _keep) lines = lines.sublist(lines.length - _keep);
        await f.writeAsString('${lines.join('\n')}\n');
      }
    } catch (_) {
    } finally {
      _writing = false;
    }
  }

  /// Newest first.
  Future<List<String>> read() async {
    try {
      final f = await _open();
      if (!await f.exists()) return const [];
      return (await f.readAsString()).split('\n').where((l) => l.isNotEmpty).toList().reversed.toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> clear() async {
    try {
      final f = await _open();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
