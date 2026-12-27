import '../settings/app_prefs.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:peerx/core/worker/bg.dart';

/// A newer build, as the server describes it.
class Release {
  final int build, size, ios;
  final String sha256, notes;
  const Release(this.build, this.size, this.sha256, this.notes, this.ios);

  static Release? parse(String body) {
    try {
      final j = jsonDecode(body) as Map<String, dynamic>;
      final build = j['build'] as int, size = j['size'] as int, sum = (j['sha256'] as String).toLowerCase();
      // 1 GB is far beyond any real build.
      if (build < 1 || size < 1 || size > 1 << 30 || !RegExp(r'^[0-9a-f]{64}$').hasMatch(sum)) return null;
      var notes = '${j['notes'] ?? ''}';
      if (notes.length > 500) notes = notes.substring(0, 500);
      return Release(build, size, sum, notes, (j['ios'] as int?) ?? 0);
    } catch (_) {
      return null;
    }
  }
}

/// Fetches [url] into [part], carrying on from whatever is already there.
/// [onProgress] gets bytes so far and the total. [stop] ends it early.
/// The server is reached through one of several front doors, and some are
/// far slower; [slowBelow] (bytes a second) means: crawling along like that,
/// give up this connection so a new one can land on a better door.
Future<void> fetchResuming(Uri url, String token, File part, int size, void Function(int got, int size) onProgress, {http.Client? client, bool Function()? stop, int slowBelow = 0}) async {
  final c = client ?? http.Client();
  try {
    var have = await part.exists() ? await part.length() : 0;
    if (have > size) {
      await part.delete();
      have = 0;
    }
    onProgress(have, size);
    if (have == size) return;
    final req = http.Request('GET', url)..headers['Authorization'] = 'Bearer $token';
    if (have > 0) req.headers['Range'] = 'bytes=$have-';
    final res = await c.send(req).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200 && res.statusCode != 206) throw HttpException('HTTP ${res.statusCode}');
    if (res.statusCode == 200) have = 0; // the server sent it all again
    final out = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
    final clock = Stopwatch()..start();
    var windowAt = 0, windowFrom = have;
    try {
      await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
        if (stop?.call() ?? false) throw const HttpException('Stopped');
        out.add(chunk);
        have += chunk.length;
        // Every few seconds: is this connection crawling?
        final ms = clock.elapsedMilliseconds;
        if (slowBelow > 0 && ms - windowAt >= 4000) {
          final rate = (have - windowFrom) * 1000 / (ms - windowAt);
          windowAt = ms;
          windowFrom = have;
          if (ms >= 4000 && rate < slowBelow && have < size) throw const HttpException('Slow');
        }
        if (have > size) throw const HttpException('Too long');
        onProgress(have, size);
      }
    } finally {
      await out.close();
    }
    if (have != size) throw const HttpException('Cut off');
  } finally {
    if (client == null) c.close();
  }
}

/// Whether [f] is exactly the build described, worked out off the screen's
/// thread (124 MB takes a few seconds).
Future<bool> apkMatches(File f, Release r) async {
  if (!await f.exists() || await f.length() != r.size) return false;
  final path = f.path;
  final sum = await bg(() async => (await sha256.bind(File(path).openRead()).first).toString());
  return sum == r.sha256;
}

/// Looks for a newer build on the servers I use and, on Android, installs it.
class AppUpdate extends ChangeNotifier {
  AppUpdate._();
  static final instance = AppUpdate._();
  static const _native = MethodChannel('peerx/share');

  Release? available;
  /// idle | connecting | downloading | checking | ready | permission | error
  String stage = 'idle';
  int got = 0, total = 0, resumedFrom = 0;
  double speed = 0; // bytes a second
  String? error;
  bool _stop = false;
  int _switches = 0; // slow connections given up this download
  http.Client? _client;
  /// Tests run the Android steps on a computer.
  @visibleForTesting
  bool pretendAndroid = false;
  bool get _android => Platform.isAndroid || pretendAndroid;
  String _base = '', _token = '';
  final _checked = <String, DateTime>{}; // per server
  int _current = 0;
  double? get progress => stage == 'downloading' || stage == 'connecting' ? (total == 0 ? 0 : got / total) : null;
  /// Called whenever a server signs me in.
  Future<void> offer(String serverUrl, String token, {bool force = false}) async {
    final base = serverUrl.startsWith('http') ? serverUrl : serverUrl.replaceFirst(RegExp(r'^ws'), 'http');
    if (_base.isEmpty) {
      _base = base;
      _token = token;
      unawaited(syncBackground());
    }
    if (stage != 'idle' && stage != 'error') return;
    if (base == _base) _token = token; // keep the newest one
    final last = _checked[base];
    if (last != null && DateTime.now().difference(last) < const Duration(minutes: 30)) return;
    _checked[base] = DateTime.now();
    try {
      _current = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
      final res = await http.get(Uri.parse('$base/app/latest'), headers: {'Authorization': 'Bearer $token'}).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return;
      final r = Release.parse(res.body);
      if (r == null) return;
      final newer = _android ? r.build : r.ios;
      if (newer <= _current) {
        await _tidy();
        if (force) available = null;
        return;
      }
      if (available != null && newer < (Platform.isAndroid ? available!.build : available!.ios)) return;
      available = r;
      _base = base;
      _token = token;
      notifyListeners();
    } catch (_) {}
  }

  @visibleForTesting
  Directory? dirForTests;
  Future<Directory> _dir() async => dirForTests ??  Directory('${(await getApplicationSupportDirectory()).path}/update').create(recursive: true);

  /// Removes downloads that are already installed.
  /// Removes downloaded builds that are already installed (or older).
  Future<void> tidy() async {
    try {
      final d = await _dir();
      final now = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
      await for (final f in d.list()) {
        final b = int.tryParse(RegExp(r'PeerX-(\d+)\.apk').firstMatch(f.path)?.group(1) ?? '');
        if (b != null && b <= now) await f.delete();
      }
    } catch (_) {}
  }

  /// Asks the server straight away. Says what it found: 'new', 'none' or 'off'.
  Future<String> checkNow() async {
    if (_base.isEmpty || _token.isEmpty) return 'off';
    _checked.clear();
    final had = available;
    await offer(_base, _token, force: true);
    if (available != null) return 'new';
    available = had;
    return 'none';
  }

  Future<void> _tidy() async {
    try {
      final d = await _dir();
      await d.delete(recursive: true);
    } catch (_) {}
  }

  /// Cancel: stops at once, even before the first byte, keeping what came.
  void stop() {
    _stop = true;
    _client?.close();
    _client = null;
    stage = 'idle';
    error = null;
    notifyListeners();
  }

  /// Downloads (or reuses) the build, checks it, keeps a copy in Downloads and
  /// opens Android's install screen. Every step shows.
  Future<void> install() async {
    final r = available;
    if (r == null || !_android || (stage != 'idle' && stage != 'error' && stage != 'ready' && stage != 'permission')) return;
    _stop = false;
    error = null;
    // Show it has started before anything else happens.
    stage = 'connecting';
    got = resumedFrom = 0;
    total = r.size;
    notifyListeners();
    try {
      final d = await _dir();
      final apk = File('${d.path}/PeerX-${r.build}.apk');
      if (!await apk.exists()) {
        final part = File('${apk.path}.part');
        final lock = File('${apk.path}.lock');
        speed = 0;
        // Already coming down in the background: show that, don't start a second.
        while (!_stop && await _fresh(lock) && !await apk.exists()) {
          stage = 'downloading';
          got = await part.exists() ? await part.length() : got;
          notifyListeners();
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        if (_stop) throw const HttpException('Stopped');
        if (!await apk.exists()) {
          // Mine to fetch: say so for the background side, and try a few times.
          final hold = Timer.periodic(const Duration(seconds: 5), (_) => lock.writeAsString('${DateTime.now().millisecondsSinceEpoch}').catchError((_) => lock));
          await lock.writeAsString('${DateTime.now().millisecondsSinceEpoch}');
          try {
            _switches = 0;
            for (var attempt = 0;; attempt++) {
              try {
                await _fetch(part, r);
                break;
              } catch (e) {
                if (e is HttpException && e.message == 'Slow') {
                  // A slow front door: straight onto another, not counted as a failure.
                  _switches++;
                  attempt--;
                  continue;
                }
                // A refusal or a cancel is final; a lost line is worth another go.
                final fatal = e is HttpException && (e.message == 'Stopped' || e.message.startsWith('HTTP 4'));
                if (_stop || fatal || attempt >= 5) rethrow;
                stage = 'connecting';
                error = 'Reconnecting';
                notifyListeners();
                await Future<void>.delayed(Duration(seconds: 2 << attempt));
                error = null;
              }
            }
          } finally {
            hold.cancel();
            await lock.delete().catchError((_) => lock);
          }
          stage = 'checking';
          notifyListeners();
          if (!await apkMatches(part, r)) {
            await part.delete();
            throw const HttpException('Damaged');
          }
          await part.rename(apk.path);
        }
        try {
          await _native.invokeMethod('saveToDownloads', {'path': apk.path, 'name': 'PeerX-${r.build}.apk'});
        } catch (_) {}
      } else {
        stage = 'checking';
        notifyListeners();
        if (!await apkMatches(apk, r)) {
          await apk.delete();
          stage = 'idle';
          return await install();
        }
      }
      stage = 'ready';
      notifyListeners();
      await openInstaller();
    } catch (e) {
      _client = null;
      if (_stop) {
        // Cancelled: stop() has already said so.
        _stop = false;
        return;
      }
      final msg = e is HttpException ? e.message : '';
      stage = msg == 'Stopped' ? 'idle' : 'error';
      error = switch (msg) {
        'Stopped' => null,
        'HTTP 401' => 'Couldn\'t sign in to the server. Try again in a moment',
        'Damaged' => 'The download was damaged. Try again',
        _ => 'The download stopped. Try again to carry on',
      };
      _checked.clear();
      notifyListeners();
    }
  }

  /// Someone (the background side) touched this lock in the last 20 seconds.
  Future<bool> _fresh(File lock) async {
    try {
      if (!await lock.exists()) return false;
      final at = int.tryParse((await lock.readAsString()).trim()) ?? 0;
      return DateTime.now().millisecondsSinceEpoch - at < 20000;
    } catch (_) {
      return false;
    }
  }

  /// One go at fetching the rest of [part], showing it as it comes.
  Future<void> _fetch(File part, Release r) async {
    got = resumedFrom = await part.exists() ? await part.length() : 0;
    stage = 'connecting';
    notifyListeners();
    final clock = Stopwatch()..start();
    var lastAt = 0, lastGot = got, shownAt = -1000;
    final client = _client = http.Client();
    try {
      await fetchResuming(Uri.parse('$_base/app/apk'), _token, part, r.size, client: client, slowBelow: _switches < 15 ? 200 * 1024 : 0, (have, size) {
        if (_stop) return;
        got = have;
        stage = 'downloading';
        final now = clock.elapsedMilliseconds;
        if (now - lastAt >= 1000) {
          final s = (have - lastGot) * 1000 / (now - lastAt);
          speed = speed == 0 ? s : speed * 0.6 + s * 0.4;
          lastAt = now;
          lastGot = have;
        }
        if (now - shownAt >= 100 || have == size) {
          shownAt = now;
          notifyListeners();
        }
      }, stop: () => _stop);
    } finally {
      client.close();
      _client = null;
    }
    if (_stop) throw const HttpException('Stopped');
  }

  /// Opens Android's installer, first asking for permission if it is needed.
  Future<void> openInstaller() async {
    final r = available;
    if (r == null) return;
    var allowed = true;
    try {
      allowed = await _native.invokeMethod<bool>('canInstall') ?? true;
    } catch (_) {}
    if (!allowed) {
      stage = 'permission';
      notifyListeners();
      return;
    }
    final apk = File('${(await _dir()).path}/PeerX-${r.build}.apk');
    if (!Platform.isAndroid) return; // tests stop here
    // Android's own installer for apps: once PeerX has installed itself this
    // way, later updates can go in without asking.
    var ok = false;
    try {
      ok = await _native.invokeMethod<bool>('installApk', {'path': apk.path}) ?? false;
    } catch (_) {}
    if (!ok) {
      final opened = await OpenFilex.open(apk.path, type: 'application/vnd.android.package-archive');
      ok = opened.type == ResultType.done;
    }
    stage = 'ready';
    error = ok ? null : 'Couldn\'t open the installer. PeerX-${r.build}.apk is in your Downloads';
    notifyListeners();
  }

  /// The background check's settings (and the server to ask), to Android.
  Future<void> syncBackground() async {
    if (!Platform.isAndroid) return;
    final p = AppPrefs.instance;
    try {
      await _native.invokeMethod('updateSettings', {
        if (_base.isNotEmpty) 'base': _base,
        'auto': p.b('autoUpdate'),
        'mobile': p.b('updateMobile'),
        'charging': p.b('updateCharging'),
        'hours': p.i('updateHours'),
      });
    } catch (_) {}
  }

  /// Sends them to Android's setting that lets PeerX install updates.
  Future<void> allowInstalls() async {
    try {
      await _native.invokeMethod('allowInstall');
    } catch (_) {}
  }
}
