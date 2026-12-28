import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../crypto/secure_options.dart';
import 'cloud_records.dart';
import 'cloud_store.dart';

/// Notes, calendar and passwords in PeerX Cloud: each a [CloudRecords] kind,
/// sealed on the phone with its own key.
class CloudApps {
  static final notes = CloudRecords('notes', onConflict: Note.conflictCopy);
  static final cal = CloudRecords('cal');
  static final pw = CloudRecords('pw');

  static bool _started = false;
  static bool _wasIn = false;

  static Future<void> start() async {
    if (!_started) {
      _started = true;
      _wasIn = CloudStore.instance.loggedIn;
      CloudStore.instance.addListener(() {
        final now = CloudStore.instance.loggedIn;
        if (now == _wasIn) return;
        _wasIn = now;
        if (!now) {
          for (final r in [notes, cal, pw]) {
            unawaited(r.forget());
          }
          unawaited(Reminders.reschedule(const []));
          unawaited(PasswordsShare.write(const []));
        } else {
          unawaited(sync());
        }
      });
      cal.addListener(() => unawaited(Reminders.reschedule(cal.items.values.toList())));
      pw.addListener(() => unawaited(PasswordsShare.write(pw.items.values.toList())));
    }
    if (!CloudStore.instance.loggedIn) return;
    await sync();
  }

  static Future<void> sync() async {
    if (!CloudStore.instance.loggedIn) return;
    await Future.wait([notes.sync(), cal.sync(), pw.sync()]);
    await purgeNotes();
  }

  /// Notes in Recently Deleted for more than 30 days go for good, with their files.
  static Future<void> purgeNotes() async {
    final cut = DateTime.now().subtract(noteKeepDeleted).millisecondsSinceEpoch;
    final old = [for (final j in notes.items.values) Note(j)].where((n) => n.deleted && n.deletedAt < cut).toList();
    if (old.isEmpty) return;
    final names = {for (final n in old) for (final f in n.files) f['f'] as String? ?? ''};
    for (final n in old) {
      await notes.remove(n.id);
    }
    final gone = CloudStore.instance.hiddenItems.where((i) => names.contains(i.name)).toList();
    if (gone.isNotEmpty) unawaited(CloudStore.instance.delete(gone));
  }
}

// ── Notes ────────────────────────────────────────────────────────────────

class Note {
  final Map<String, dynamic> j;
  Note(this.j);
  String get id => j['id'] as String;
  String get html => j['html'] as String? ?? '';
  String get text => j['text'] as String? ?? '';
  bool get pinned => j['pin'] == true;
  int get color => (j['col'] as num?)?.toInt() ?? 0;
  String get folder => j['fold'] as String? ?? '';
  int get changed => (j['u'] as num?)?.toInt() ?? 0;
  List<Map<String, dynamic>> get files => [for (final f in (j['files'] as List? ?? const [])) Map<String, dynamic>.from(f as Map)];

  /// Locked: opens with Face ID; nothing of it shows in the list.
  bool get locked => j['lock'] == true;

  /// In Recently Deleted since (ms), or 0.
  int get deletedAt => (j['del'] as num?)?.toInt() ?? 0;
  bool get deleted => deletedAt > 0;

  /// Notes from before titles had their own field keep the title in the text.
  bool get hasTitleField => j['ti'] is String;

  String get title {
    if (hasTitleField) {
      final t = (j['ti'] as String).trim();
      if (t.isNotEmpty) return t;
      final first = text.trim().split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
      return first.isNotEmpty ? first.trim() : (files.isNotEmpty ? files.first['n'] as String? ?? 'New note' : 'New note');
    }
    final t = text.trim().split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    return t.isEmpty ? (files.isNotEmpty ? files.first['n'] as String? ?? 'Note' : 'New note') : t.trim();
  }

  String get preview {
    final lines = text.trim().split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (hasTitleField) {
      final t = (j['ti'] as String).trim();
      return (t.isEmpty && lines.isNotEmpty ? lines.skip(1) : lines).join(' ').trim();
    }
    return lines.length > 1 ? lines.skip(1).join(' ').trim() : '';
  }

  /// Everything searchable.
  String get searchText => '${hasTitleField ? j['ti'] : ''}\n$text';

  bool get isEmpty => (hasTitleField ? (j['ti'] as String).trim().isEmpty : true) && text.trim().isEmpty && files.isEmpty;

  /// Changed on this phone and somewhere else at once: theirs keeps the note;
  /// mine becomes a copy, so nothing is lost.
  static Map<String, dynamic>? conflictCopy(Map<String, dynamic> mine, Map<String, dynamic> theirs) {
    if (mine['del'] != null && theirs['del'] == null) return null; // deleted here, changed there: keep theirs
    if (mine['html'] == theirs['html'] && mine['ti'] == theirs['ti']) return null;
    final m = Note(mine);
    return {...mine, 'id': CloudRecords.newId(), 'ti': '${m.title} (copy)', 'pin': false}..remove('del');
  }
}

/// Deleted notes stay in Recently Deleted this long.
const noteKeepDeleted = Duration(days: 30);

const noteColors = [0x00000000, 0xFFFFD60A, 0xFF30D158, 0xFF0A84FF, 0xFFBF5AF2, 0xFFFF375F, 0xFFFF9F0A];

// ── Calendar ─────────────────────────────────────────────────────────────

/// An event: {id, t:'ev', title, start, end (ms), all (all-day), calId, place,
/// notes, rep ('' | daily | weekly | monthly | yearly), until, rem [minutes]}.
/// A calendar: {id, t:'cal', name, col}.
class CalEvent {
  final Map<String, dynamic> j;
  CalEvent(this.j);
  String get id => j['id'] as String;
  String get title => (j['title'] as String? ?? '').trim().isEmpty ? 'New event' : j['title'] as String;
  DateTime get start => DateTime.fromMillisecondsSinceEpoch((j['start'] as num?)?.toInt() ?? 0);
  DateTime get end => DateTime.fromMillisecondsSinceEpoch((j['end'] as num?)?.toInt() ?? (j['start'] as num?)?.toInt() ?? 0);
  bool get allDay => j['all'] == true;
  String get calId => j['calId'] as String? ?? '';
  String get place => j['place'] as String? ?? '';
  String get notes => j['notes'] as String? ?? '';
  String get repeat => j['rep'] as String? ?? '';
  DateTime? get until => j['until'] == null ? null : DateTime.fromMillisecondsSinceEpoch((j['until'] as num).toInt());
  List<int> get reminders => [for (final m in (j['rem'] as List? ?? const [])) (m as num).toInt()];
  Duration get length => end.difference(start).isNegative ? Duration.zero : end.difference(start);

  /// The times this event starts that overlap [from]..[to] (repeats included).
  List<DateTime> occurrences(DateTime from, DateTime to) {
    final out = <DateTime>[];
    var s = start;
    final last = until;
    // Daily and weekly: jump close to the window first.
    final step = repeat == 'daily' ? 1 : (repeat == 'weekly' ? 7 : 0);
    if (step > 0 && s.isBefore(from)) {
      final days = from.difference(s).inDays ~/ step * step - step;
      if (days > 0) s = DateTime(s.year, s.month, s.day + days, s.hour, s.minute);
    }
    for (var n = 0; n < 5000; n++) {
      if (!s.isBefore(to)) break;
      if (last != null && s.isAfter(last)) break;
      final e = s.add(length);
      if (e.isAfter(from) || (!s.isBefore(from))) out.add(s);
      final next = switch (repeat) {
        'daily' => DateTime(s.year, s.month, s.day + 1, s.hour, s.minute),
        'weekly' => DateTime(s.year, s.month, s.day + 7, s.hour, s.minute),
        'monthly' => _addMonths(start, _months(start, s) + 1),
        'yearly' => _addMonths(start, _months(start, s) + 12),
        _ => null,
      };
      if (next == null) break;
      s = next;
    }
    return out;
  }

  static int _months(DateTime a, DateTime b) => (b.year - a.year) * 12 + b.month - a.month;

  /// The same day next month (or the last day, when that month is shorter).
  static DateTime _addMonths(DateTime d, int months) {
    final y = d.year + (d.month - 1 + months) ~/ 12;
    final m = (d.month - 1 + months) % 12 + 1;
    final last = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, d.day > last ? last : d.day, d.hour, d.minute);
  }
}

class CalCalendar {
  final Map<String, dynamic> j;
  CalCalendar(this.j);
  String get id => j['id'] as String;
  String get name => j['name'] as String? ?? 'Calendar';
  int get color => (j['col'] as num?)?.toInt() ?? 0xFF0A84FF;
}

const calColors = [0xFF0A84FF, 0xFF30D158, 0xFFFF9F0A, 0xFFFF375F, 0xFFBF5AF2, 0xFF64D2FF, 0xFFFFD60A, 0xFF8E8E93];

class CalData {
  static List<CalCalendar> calendars() {
    final list = [for (final j in CloudApps.cal.items.values) if (j['t'] == 'cal') CalCalendar(j)];
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  static List<CalEvent> events() => [for (final j in CloudApps.cal.items.values) if (j['t'] == 'ev') CalEvent(j)];

  /// Personal and Birthdays exist from the start.
  static Future<void> ensureDefaults() async {
    await CloudApps.cal.load();
    final have = calendars();
    if (have.isEmpty) {
      await CloudApps.cal.put({'id': 'cal-personal-0001', 't': 'cal', 'name': 'Personal', 'col': calColors[0]});
      await CloudApps.cal.put({'id': 'cal-birthdays-01', 't': 'cal', 'name': 'Birthdays', 'col': calColors[3]});
    }
  }

  static int colorOf(String calId) {
    for (final c in calendars()) {
      if (c.id == calId) return c.color;
    }
    return calColors[0];
  }

  /// Everything happening on [day] (local), sorted, all-day first.
  static List<(CalEvent, DateTime)> on(DateTime day) {
    final from = DateTime(day.year, day.month, day.day), to = from.add(const Duration(days: 1));
    final out = <(CalEvent, DateTime)>[];
    for (final e in events()) {
      for (final s in e.occurrences(from, to)) {
        if (s.isBefore(to)) out.add((e, s));
      }
    }
    out.sort((a, b) => a.$1.allDay != b.$1.allDay ? (a.$1.allDay ? -1 : 1) : a.$2.compareTo(b.$2));
    return out;
  }
}

/// Event reminders as phone notifications (set on this phone; nothing goes
/// through any server). The next 30 days, up to 50 at a time.
class Reminders {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static const _base = 700000;

  static Future<void> reschedule(List<Map<String, dynamic>> items) async {
    try {
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (p.id >= _base && p.id < _base + 1000) await _plugin.cancel(p.id);
      }
      final now = DateTime.now();
      final alerts = <(DateTime, String, String)>[];
      for (final j in items) {
        if (j['t'] != 'ev') continue;
        final e = CalEvent(j);
        for (final mins in e.reminders) {
          for (final s in e.occurrences(now, now.add(const Duration(days: 30)))) {
            final at = e.allDay ? DateTime(s.year, s.month, s.day, 9).subtract(Duration(minutes: mins)) : s.subtract(Duration(minutes: mins));
            if (at.isAfter(now)) alerts.add((at, e.title, e.allDay ? 'Today' : _when(s, mins)));
          }
        }
      }
      alerts.sort((a, b) => a.$1.compareTo(b.$1));
      const details = NotificationDetails(
        android: AndroidNotificationDetails('calendar', 'Calendar', channelDescription: 'Event reminders', importance: Importance.high, priority: Priority.high, category: AndroidNotificationCategory.event),
        iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true, threadIdentifier: 'calendar'),
      );
      for (var i = 0; i < alerts.length && i < 50; i++) {
        final a = alerts[i];
        try {
          await _plugin.zonedSchedule(_base + i, a.$2, a.$3, tz.TZDateTime.from(a.$1.toUtc(), tz.UTC), details,
              uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime, androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle);
        } catch (_) {}
      }
    } catch (_) {}
  }

  static String _when(DateTime s, int mins) {
    if (mins == 0) return 'Now';
    if (mins < 60) return 'In $mins min';
    if (mins < 1440) return 'In ${mins ~/ 60} h';
    return 'In ${mins ~/ 1440} days';
  }
}

// ── Passwords ────────────────────────────────────────────────────────────

/// A login: {id, title, url, user, pass, notes, auth (an authenticator id)}.
class Login {
  final Map<String, dynamic> j;
  Login(this.j);
  String get id => j['id'] as String;
  String get url => j['url'] as String? ?? '';
  String get user => j['user'] as String? ?? '';
  String get pass => j['pass'] as String? ?? '';
  String get notes => j['notes'] as String? ?? '';
  String get authId => j['auth'] as String? ?? '';
  String get title {
    final t = (j['title'] as String? ?? '').trim();
    if (t.isNotEmpty) return t;
    final h = host;
    return h.isEmpty ? (user.isEmpty ? 'Login' : user) : h;
  }

  String get host {
    final u = url.trim();
    if (u.isEmpty) return '';
    final p = Uri.tryParse(u.contains('://') ? u : 'https://$u');
    return (p?.host ?? '').replaceFirst(RegExp(r'^www\.'), '');
  }
}

class PasswordCheck {
  /// Weak: short, or only one kind of character, or a well-known one.
  static bool weak(String p) {
    if (p.length < 10) return true;
    final kinds = [RegExp(r'[a-z]'), RegExp(r'[A-Z]'), RegExp(r'[0-9]'), RegExp(r'[^A-Za-z0-9]')].where((r) => r.hasMatch(p)).length;
    if (kinds < 2) return true;
    const common = ['password', '123456', 'qwerty', 'letmein', 'welcome', 'iloveyou', 'admin', 'abc123'];
    final l = p.toLowerCase();
    return common.any(l.contains);
  }

  /// Passwords used for more than one login.
  static Set<String> reused(Iterable<Login> all) {
    final seen = <String, int>{};
    for (final l in all) {
      if (l.pass.isNotEmpty) seen[l.pass] = (seen[l.pass] ?? 0) + 1;
    }
    return {for (final e in seen.entries) if (e.value > 1) e.key};
  }

  /// A strong random password.
  static String generate({int length = 20, bool symbols = true, bool numbers = true}) {
    const lower = 'abcdefghijkmnopqrstuvwxyz', upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ', digits = '23456789', sym = '!@#\$%^&*-_=+?';
    final pool = lower + upper + (numbers ? digits : '') + (symbols ? sym : '');
    final r = _secure;
    String one(String s) => s[r.nextInt(s.length)];
    final out = [one(lower), one(upper), if (numbers) one(digits), if (symbols) one(sym)];
    while (out.length < length) {
      out.add(one(pool));
    }
    out.shuffle(r);
    return out.join();
  }
}

final _secure = Random.secure();

/// Reads a CSV export (Chrome, Apple Passwords, 1Password, Bitwarden).
List<Map<String, dynamic>> parsePasswordCsv(String csv) {
  final rows = <List<String>>[];
  var row = <String>[], cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < csv.length; i++) {
    final ch = csv[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < csv.length && csv[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == ',') {
      row.add(cell.toString());
      cell = StringBuffer();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < csv.length && csv[i + 1] == '\n') i++;
      row.add(cell.toString());
      cell = StringBuffer();
      if (row.any((c) => c.isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  row.add(cell.toString());
  if (row.any((c) => c.isNotEmpty)) rows.add(row);
  if (rows.length < 2) return const [];
  final head = [for (final h in rows.first) h.trim().toLowerCase()];
  int col(List<String> names) => head.indexWhere(names.contains);
  final ti = col(['name', 'title']), ui = col(['url', 'website', 'login_uri', 'login uri']), un = col(['username', 'login_username', 'login', 'user', 'email']), pi = col(['password', 'login_password']), ni = col(['note', 'notes', 'extra']);
  if (pi < 0) return const [];
  String at(List<String> r, int i) => i >= 0 && i < r.length ? r[i].trim() : '';
  return [
    for (final r in rows.skip(1))
      if (at(r, pi).isNotEmpty) {'title': at(r, ti), 'url': at(r, ui), 'user': at(r, un), 'pass': at(r, pi), 'notes': at(r, ni)},
  ];
}

/// The phone's AutoFill (iPhone extension, Android service) reads logins from
/// storage only PeerX's own parts can open.
class PasswordsShare {
  static const _shared = FlutterSecureStorage(
    aOptions: pxAndroidSecure,
    iOptions: IOSOptions(groupId: 'F8WG3W8WKS.com.mistyozai.peerx.shared', accountName: 'peerx_shared', accessibility: KeychainAccessibility.first_unlock),
  );

  static Future<void> write(List<Map<String, dynamic>> items) async {
    final list = [
      for (final j in items) {'id': j['id'], 'title': Login(j).title, 'url': j['url'] ?? '', 'host': Login(j).host, 'user': j['user'] ?? '', 'pass': j['pass'] ?? '', 'auth': j['auth'] ?? ''},
    ];
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await _shared.write(key: 'pw_list', value: jsonEncode(list));
        // Names only, for the keyboard's suggestions (the passwords stay in the keychain).
        await const MethodChannel('peerx/autofill').invokeMethod('identities', [for (final x in list) {'id': x['id'], 'host': x['host'], 'user': x['user']}]);
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        await androidWrite(jsonEncode(list));
      }
    } catch (_) {}
  }

  /// Android: handed to the autofill service (sealed with a key only it and
  /// the app can use).
  static Future<void> Function(String json) androidWrite = (json) => const MethodChannel('peerx/autofill').invokeMethod('setList', json);

  /// Android: whether PeerX is the phone's AutoFill, and asking to make it so.
  static Future<bool> androidEnabled() async => await const MethodChannel('peerx/autofill').invokeMethod<bool>('enabled').catchError((_) => false) ?? false;
  static Future<void> androidEnable() => const MethodChannel('peerx/autofill').invokeMethod('enable');
}
