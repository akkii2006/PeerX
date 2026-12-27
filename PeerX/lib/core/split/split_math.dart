/// Money maths for Split. Everything is whole paise, so shares always add up
/// to exactly the total.

/// Splits [total] by [weights] (any non-negative numbers). The leftover paise
/// go to the largest remainders, so the parts sum to [total].
Map<String, int> distribute(int total, Map<String, int> weights) {
  final ids = weights.keys.where((k) => weights[k]! > 0).toList();
  if (ids.isEmpty || total <= 0) return {for (final k in weights.keys) k: 0};
  final sum = ids.fold<int>(0, (a, k) => a + weights[k]!);
  final out = {for (final k in weights.keys) k: 0};
  final rem = <String, int>{};
  var given = 0;
  for (final k in ids) {
    final part = total * weights[k]! ~/ sum;
    out[k] = part;
    rem[k] = total * weights[k]! % sum;
    given += part;
  }
  final order = ids.toList()..sort((a, b) => rem[b]!.compareTo(rem[a]!) != 0 ? rem[b]!.compareTo(rem[a]!) : a.compareTo(b));
  for (var i = 0; i < total - given; i++) {
    out[order[i % order.length]] = out[order[i % order.length]]! + 1;
  }
  return out;
}

Map<String, int> splitEqual(int total, List<String> ids) => distribute(total, {for (final i in ids) i: 1});

/// [percents] in hundredths of a percent (3333 = 33.33%). Must add to 10000.
Map<String, int> splitPercent(int total, Map<String, int> percents) => distribute(total, percents);

Map<String, int> splitShares(int total, Map<String, int> shares) => distribute(total, shares);

class Debt {
  final String from, to;
  final int paise;
  const Debt(this.from, this.to, this.paise);
}

/// Fewest payments that settle everyone. [net] is what each person is owed
/// (positive) or owes (negative); it must add to zero.
List<Debt> simplify(Map<String, int> net) {
  final give = <MapEntry<String, int>>[]; // owe
  final get = <MapEntry<String, int>>[]; // owed
  for (final e in net.entries) {
    if (e.value < 0) give.add(MapEntry(e.key, -e.value));
    if (e.value > 0) get.add(e);
  }
  int cmp(MapEntry<String, int> a, MapEntry<String, int> b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key);
  final out = <Debt>[];
  while (give.isNotEmpty && get.isNotEmpty) {
    give.sort(cmp);
    get.sort(cmp);
    final d = give.first, c = get.first;
    final x = d.value < c.value ? d.value : c.value;
    out.add(Debt(d.key, c.key, x));
    give[0] = MapEntry(d.key, d.value - x);
    get[0] = MapEntry(c.key, c.value - x);
    if (give[0].value == 0) give.removeAt(0);
    if (get[0].value == 0) get.removeAt(0);
  }
  return out;
}

/// The bill after a discount, then tax, both in hundredths of a percent.
int afterTaxAndDiscount(int sub, {int taxBp = 0, int discBp = 0}) {
  final d = (sub * (10000 - discBp) / 10000).round();
  return (d * (10000 + taxBp) / 10000).round();
}

/// "18" or "12.5" -> hundredths of a percent (1800, 1250). Null if not 0..100.
int? parsePercent(String s) {
  final t = s.trim();
  if (t.isEmpty) return 0;
  if (!RegExp(r'^\d{1,3}(\.\d{0,2})?$').hasMatch(t)) return null;
  final v = (double.parse(t) * 100).round();
  return v > 10000 ? null : v;
}

String percentText(int bp) => bp % 100 == 0 ? '${bp ~/ 100}' : (bp / 100).toStringAsFixed(bp % 10 == 0 ? 1 : 2);

const splitCategories = <String, String>{
  'food': 'Food',
  'groceries': 'Groceries',
  'travel': 'Travel',
  'stay': 'Stay',
  'bills': 'Bills',
  'fun': 'Fun',
  'other': 'Other',
};

/// A guess from the title, so most expenses need no tapping.
String guessCategory(String title) {
  final t = title.toLowerCase();
  bool has(List<String> w) => w.any(t.contains);
  if (has(['dinner', 'lunch', 'breakfast', 'cafe', 'coffee', 'pizza', 'restaurant', 'food', 'biryani', 'snack', 'drinks'])) return 'food';
  if (has(['grocer', 'vegetable', 'milk', 'supermarket', 'mart'])) return 'groceries';
  if (has(['cab', 'taxi', 'uber', 'ola', 'fuel', 'petrol', 'flight', 'train', 'bus', 'ticket', 'toll'])) return 'travel';
  if (has(['hotel', 'rent', 'stay', 'airbnb', 'hostel'])) return 'stay';
  if (has(['electric', 'wifi', 'internet', 'bill', 'recharge', 'gas', 'water'])) return 'bills';
  if (has(['movie', 'game', 'party', 'concert', 'show', 'trip'])) return 'fun';
  return 'other';
}
