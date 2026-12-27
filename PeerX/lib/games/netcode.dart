// How a phone that isn't running a live game draws it smoothly. The host sends
// pictures twenty times a second; they arrive unevenly, sometimes out of
// order. We show a moment slightly in the past, halfway between two pictures.

/// Between two pictures, [t] from 0 (a) to 1 (b). Numbers with fractions glide;
/// whole numbers (scores, flags), text and anything that jumped a long way
/// simply switch.
dynamic blendJson(dynamic a, dynamic b, double t) {
  if (a is double && b is double) return (b - a).abs() > 1.5 ? b : a + (b - a) * t;
  if (a is num && b is num) {
    if (a is int && b is int) return t < 0.5 ? a : b;
    return (b - a).abs() > 1.5 ? b : a + (b - a) * t;
  }
  if (a is Map && b is Map) {
    return <String, dynamic>{for (final e in b.entries) '${e.key}': a.containsKey(e.key) ? blendJson(a[e.key], e.value, t) : e.value};
  }
  if (a is List && b is List) {
    if (a.length != b.length) return t < 0.5 ? a : b;
    return [for (var i = 0; i < b.length; i++) blendJson(a[i], b[i], t)];
  }
  return t < 0.5 ? a : b;
}

/// The last few pictures from the host, and which moment to show. Times are
/// counted in the host's sixtieths of a second ('~k' in each picture).
class Smoother {
  /// How far behind the newest picture we draw: two pictures' worth.
  static const behind = 6.0;
  double _gap = 3; // sixtieths between pictures, on average
  double get _behind => (_gap * 2).clamp(behind, 30);
  final _buffer = <Map<String, dynamic>>[];
  double _now = -1;

  int get newest => _buffer.isEmpty ? -1 : _buffer.last['~k'] as int;

  /// Takes a picture in; late and repeated ones are dropped.
  bool push(Map<String, dynamic> snap) {
    final k = snap['~k'];
    if (k is! int) return false;
    if (_buffer.isNotEmpty) {
      // The host started over.
      if (k < newest - 300) {
        _buffer.clear();
        _now = -1;
      } else if (k <= newest) {
        return false;
      }
    }
    if (_buffer.isNotEmpty) _gap = _gap * 0.8 + (k - newest).clamp(1, 60) * 0.2;
    _buffer.add(snap);
    if (_buffer.length > 24) _buffer.removeAt(0);
    return true;
  }

  /// Moves on by [frames] sixtieths and says what to draw: the two pictures
  /// around that moment, how far between them, and how many seconds past the
  /// earlier one. Null until something has arrived.
  ({Map<String, dynamic> a, Map<String, dynamic> b, double t, double age})? advance(double frames) {
    if (_buffer.isEmpty) return null;
    final target = newest - _behind;
    if (_now < 0 || (target - _now).abs() > 45) {
      _now = target;
    } else {
      // Drift towards where we should be, never backwards.
      _now += frames * (1 + ((target - _now) * 0.04).clamp(-0.5, 0.5));
    }
    while (_buffer.length > 2 && (_buffer[1]['~k'] as int) <= _now) {
      _buffer.removeAt(0);
    }
    final a = _buffer.first, b = _buffer.length > 1 ? _buffer[1] : _buffer.first;
    final ka = a['~k'] as int, kb = b['~k'] as int;
    final t = kb == ka ? 0.0 : ((_now - ka) / (kb - ka)).clamp(0.0, 1.0);
    // Past the newest picture we hold still rather than guess far ahead.
    return (a: a, b: b, t: t, age: ((_now - ka) / 60).clamp(0.0, 0.15));
  }
}
