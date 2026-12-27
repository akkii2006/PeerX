import 'dart:convert';
import 'dart:math' as math;

/// What kind of post something is, for learning what someone likes to see.
enum PzKind { photo, video, blog }

/// One post or blog, as the ranking sees it.
class PzRankItem {
  final String id, from;
  final int at;
  final PzKind kind;
  final bool seen, mine;
  final int likes, comments;
  const PzRankItem({required this.id, required this.from, required this.at, required this.kind, this.seen = false, this.mine = false, this.likes = 0, this.comments = 0});
}

/// What this phone has learned from how I use For You. It never leaves the
/// phone. Everything fades: a month-old signal counts half.
class PzSignals {
  static const halfLifeMs = 30 * 86400000;

  final Map<String, (double, int)> _people = {}; // id -> (score, when)
  final Map<PzKind, (double, int)> _kinds = {};

  static double _decay(double v, int from, int to) => to <= from ? v : v * math.pow(0.5, (to - from) / halfLifeMs).toDouble();

  void _add(Map<dynamic, (double, int)> m, Object key, double by, int now, {double lo = -3, double hi = 12}) {
    final old = m[key];
    final v = old == null ? 0.0 : _decay(old.$1, old.$2, now);
    m[key] = ((v + by).clamp(lo, hi), now);
  }

  /// How close I seem to be to [id] from what I do: -3 to 12.
  double person(String id, int now) {
    final v = _people[id];
    return v == null ? 0 : _decay(v.$1, v.$2, now);
  }

  /// How much more (or less) than usual I go for this kind: -1 to 1.
  double kindLean(PzKind k, int now) {
    final all = {for (final x in PzKind.values) x: math.max(0.0, _kinds[x] == null ? 0.0 : _decay(_kinds[x]!.$1, _kinds[x]!.$2, now))};
    final total = all.values.fold<double>(0, (a, b) => a + b);
    if (total < 4) return 0; // not enough to tell yet
    return ((all[k]! / total) - 1 / PzKind.values.length).clamp(-1.0, 1.0) * 3;
  }

  /// Looked at a post for [ms]: a long look is a good sign, a flick past a
  /// small bad one.
  void looked(String from, PzKind kind, int ms, int now) {
    if (ms >= 1500) {
      final by = math.min(ms / 4000, 1.5);
      _add(_people, from, by, now);
      _add(_kinds, kind, by, now, lo: 0, hi: 60);
    } else if (ms > 0 && ms < 600) {
      _add(_people, from, -0.12, now);
    }
  }

  void liked(String from, PzKind kind, int now) {
    _add(_people, from, 1.0, now);
    _add(_kinds, kind, 1.0, now, lo: 0, hi: 60);
  }

  void commented(String from, PzKind kind, int now) {
    _add(_people, from, 1.5, now);
    _add(_kinds, kind, 1.5, now, lo: 0, hi: 60);
  }

  void opened(String from, PzKind kind, int now) {
    _add(_people, from, 0.5, now);
    _add(_kinds, kind, 0.8, now, lo: 0, hi: 60);
  }

  void storyWatched(String from, int now) => _add(_people, from, 0.8, now);
  void profileOpened(String id, int now) => _add(_people, id, 0.6, now);

  void forget(String id) => _people.remove(id);

  String encode() => jsonEncode({
        'p': {for (final e in _people.entries) e.key: [double.parse(e.value.$1.toStringAsFixed(3)), e.value.$2]},
        'k': {for (final e in _kinds.entries) e.key.name: [double.parse(e.value.$1.toStringAsFixed(3)), e.value.$2]},
      });

  static PzSignals decode(String raw) {
    final s = PzSignals();
    if (raw.isEmpty) return s;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      (j['p'] as Map<String, dynamic>? ?? const {}).forEach((k, v) {
        final l = v as List;
        s._people[k] = ((l[0] as num).toDouble(), (l[1] as num).toInt());
      });
      (j['k'] as Map<String, dynamic>? ?? const {}).forEach((k, v) {
        final kind = PzKind.values.where((x) => x.name == k).firstOrNull;
        final l = v as List;
        if (kind != null) s._kinds[kind] = ((l[0] as num).toDouble(), (l[1] as num).toInt());
      });
    } catch (_) {}
    return s;
  }
}

/// Newest first.
List<PzRankItem> rankLatest(List<PzRankItem> items) => [...items]..sort((a, b) => b.at.compareTo(a.at));

/// "Top": a score for each post, then an order that keeps the feed varied.
///
/// The score is freshness (a day-old post counts half), how close I am to
/// the person ([closeness], from chats, likes and so on, plus what [signals]
/// learned), how much my friends are liking and commenting (fast activity on
/// a new post counts most, and it is squashed so one busy post can't take
/// over), the kinds I lean to, and new over seen.
///
/// Then: never the same person twice in a row, nobody over a third of the
/// first 20, a blog every few posts when there are any, and about one place
/// in six for a friend I rarely see.
List<PzRankItem> rankTop(List<PzRankItem> items, {required int now, required double Function(String id) closeness, PzSignals? signals}) {
  if (items.isEmpty) return const [];
  final sig = signals ?? PzSignals();
  final close = <String, double>{};
  double closeOf(String id) => close[id] ??= (closeness(id).clamp(0.0, 10.0) * 0.6 + sig.person(id, now).clamp(-3.0, 12.0) * 0.6).clamp(-2.0, 10.0);

  double score(PzRankItem p) {
    final hours = math.max(0, now - p.at) / 3600000;
    var s = 10 * math.pow(0.5, hours / 24).toDouble() + 1.0;
    if (!p.mine) {
      if (!p.seen) s += hours < 72 ? 3 : 1.5;
      s += closeOf(p.from) * 0.9;
    }
    final e = p.likes + 2 * p.comments;
    s += 2.2 * math.log(1 + e / (1 + hours / 12)) + 0.6 * math.log(1 + e);
    s += 1.5 * sig.kindLean(p.kind, now);
    if (p.seen && !p.mine) s *= 0.55;
    if (p.mine) s -= 4;
    return s;
  }

  final scored = {for (final p in items) p.id: score(p)};
  final left = [...items]..sort((a, b) {
      final c = scored[b.id]!.compareTo(scored[a.id]!);
      return c != 0 ? c : b.at.compareTo(a.at);
    });
  final out = <PzRankItem>[];
  final shown = <String, int>{};
  final authors = {for (final p in items) p.from}.length;

  bool allowed(PzRankItem p) {
    if (out.isNotEmpty && out.last.from == p.from) return false;
    if (out.length < 20 && authors > 2 && (shown[p.from] ?? 0) >= 6) return false;
    return true;
  }

  while (left.isNotEmpty) {
    var pick = -1;
    final slot = out.length;
    // A friend I rarely see, now and then.
    if (slot % 6 == 5) {
      pick = left.indexWhere((p) => !p.mine && closeOf(p.from) < 1.5 && allowed(p));
    }
    // A blog when there hasn't been one for a while and a good one is waiting.
    if (pick < 0 && out.length >= 3 && !out.skip(math.max(0, out.length - 3)).any((p) => p.kind == PzKind.blog)) {
      final best = scored[left.first.id]!;
      final b = left.indexWhere((p) => p.kind == PzKind.blog && allowed(p) && scored[p.id]! >= best * 0.5);
      if (b >= 0) pick = b;
    }
    if (pick < 0) pick = left.indexWhere(allowed);
    // Nobody else is left: the rule gives way.
    if (pick < 0) pick = left.indexWhere((p) => out.isEmpty || out.last.from != p.from);
    if (pick < 0) pick = 0;
    final p = left.removeAt(pick);
    out.add(p);
    shown[p.from] = (shown[p.from] ?? 0) + 1;
  }
  return out;
}

/// "On this day": my own posts from this date in an earlier year, newest
/// year first.
List<T> onThisDay<T>(List<T> mine, int Function(T) at, DateTime today) {
  final hits = [
    for (final p in mine)
      if (_sameDay(DateTime.fromMillisecondsSinceEpoch(at(p)), today)) p,
  ]..sort((a, b) => at(b).compareTo(at(a)));
  return hits;
}

bool _sameDay(DateTime d, DateTime today) => d.year < today.year && d.month == today.month && d.day == today.day;
