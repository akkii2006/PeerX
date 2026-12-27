import 'dart:convert';
import '../relay/control_messages.dart';
import 'rates.dart';

// A payment card travels as a normal message so it shows in the chat on both
// phones. The text is a marker plus a small JSON note that the card reads.
const payPrefix = '\u000epay:';

enum PayKind { request, payment }

/// open: waiting. sent: the payer says it's sent. done: seen on the network.
enum PayStatus { open, sent, done, declined }

class PayCard {
  final PayKind kind;
  final Coin coin;
  final BigInt amount;     // sats or wei
  final String note;
  final String address;    // where the money goes
  final bool real;         // real network, or the practice one
  final PayStatus status;
  final String? tx;
  const PayCard({
    required this.kind,
    required this.coin,
    required this.amount,
    required this.address,
    required this.real,
    this.note = '',
    this.status = PayStatus.open,
    this.tx,
  });

  PayCard copyWith({PayStatus? status, String? tx}) => PayCard(
        kind: kind, coin: coin, amount: amount, address: address, real: real, note: note,
        status: status ?? this.status, tx: tx ?? this.tx,
      );
}

String payMessage(PayCard c) => payPrefix +
    jsonEncode({
      'k': c.kind.name,
      'c': c.coin.name,
      'a': c.amount.toString(),
      'ad': c.address,
      'r': c.real,
      if (c.note.isNotEmpty) 'n': c.note,
      's': c.status.name,
      if (c.tx != null) 'tx': c.tx,
    });

PayCard? parsePay(String? plaintext) {
  if (plaintext == null || !plaintext.startsWith(payPrefix)) return null;
  try {
    final j = jsonDecode(plaintext.substring(payPrefix.length)) as Map<String, dynamic>;
    final amount = BigInt.parse(j['a'] as String);
    final address = j['ad'] as String;
    if (amount <= BigInt.zero || address.length > 100) return null;
    final note = (j['n'] as String? ?? '').replaceAll(RegExp(r'[\u0000-\u001F]'), '');
    return PayCard(
      kind: PayKind.values.firstWhere((v) => v.name == j['k']),
      coin: Coin.values.firstWhere((v) => v.name == j['c']),
      amount: amount,
      address: address,
      real: j['r'] == true,
      note: note.length > 140 ? note.substring(0, 140) : note,
      status: PayStatus.values.firstWhere((v) => v.name == j['s'], orElse: () => PayStatus.open),
      tx: j['tx'] as String?,
    );
  } catch (_) {
    return null;
  }
}

// ── Notes between phones (not shown in the chat) ─────────────────────────────

/// Whether I accept payments, and where. Sent only to my contacts.
class WalletInfo {
  final bool on;
  final bool real;
  final String? btc;
  final String? eth;
  const WalletInfo({required this.on, required this.real, this.btc, this.eth});

  String? addressFor(Coin c) => c == Coin.btc ? btc : eth;
  bool get any => on && (btc != null || eth != null);

  Map<String, dynamic> toJson() => {'on': on, 'r': real, if (btc != null) 'b': btc, if (eth != null) 'e': eth};

  static WalletInfo? fromJson(dynamic j) {
    if (j is! Map) return null;
    final b = j['b'], e = j['e'];
    return WalletInfo(
      on: j['on'] == true,
      real: j['r'] == true,
      btc: b is String && b.length <= 100 ? b : null,
      eth: e is String && e.length <= 100 ? e : null,
    );
  }
}

String walletSignal(WalletInfo i) => '${controlPrefix}wallet:${jsonEncode(i.toJson())}';

WalletInfo? parseWallet(String s) {
  const head = '${controlPrefix}wallet:';
  if (!s.startsWith(head)) return null;
  try {
    return WalletInfo.fromJson(jsonDecode(s.substring(head.length)));
  } catch (_) {
    return null;
  }
}

/// "I paid your request" (with the transaction) or "I declined it".
String payAnswerSignal(String requestId, PayStatus status, {String? tx}) =>
    '${controlPrefix}payans:${jsonEncode({'m': requestId, 's': status.name, if (tx != null) 'tx': tx})}';

({String requestId, PayStatus status, String? tx})? parsePayAnswer(String s) {
  const head = '${controlPrefix}payans:';
  if (!s.startsWith(head)) return null;
  try {
    final j = jsonDecode(s.substring(head.length)) as Map<String, dynamic>;
    final st = PayStatus.values.firstWhere((v) => v.name == j['s']);
    if (st != PayStatus.sent && st != PayStatus.declined) return null;
    final id = j['m'] as String;
    final tx = j['tx'] as String?;
    if (id.isEmpty || (tx != null && tx.length > 100)) return null;
    return (requestId: id, status: st, tx: tx);
  } catch (_) {
    return null;
  }
}

/// One line for lists and notifications.
String payPreview(PayCard c) {
  final what = c.coin == Coin.btc ? 'Bitcoin' : 'Ether';
  switch (c.kind) {
    case PayKind.request:
      return 'Payment request ($what)';
    case PayKind.payment:
      return 'Payment ($what)';
  }
}

// ── Sharing how much I hold ──────────────────────────────────────────────────

/// What a person chose to tell their contacts about their holdings. Amounts
/// are sats and wei as text. An empty note means "I stopped sharing".
class Holdings {
  final BigInt? btc;
  final BigInt? eth;
  const Holdings({this.btc, this.eth});
  bool get any => btc != null || eth != null;
}

String balanceSignal(Holdings h) =>
    '${controlPrefix}bal:${jsonEncode({if (h.btc != null) 'b': h.btc.toString(), if (h.eth != null) 'e': h.eth.toString()})}';

Holdings? parseBalance(String s) {
  const head = '${controlPrefix}bal:';
  if (!s.startsWith(head)) return null;
  try {
    final j = jsonDecode(s.substring(head.length)) as Map<String, dynamic>;
    BigInt? get(String k) {
      final v = j[k];
      if (v is! String || v.length > 40) return null;
      final b = BigInt.tryParse(v);
      return (b == null || b < BigInt.zero) ? null : b;
    }
    return Holdings(btc: get('b'), eth: get('e'));
  } catch (_) {
    return null;
  }
}
