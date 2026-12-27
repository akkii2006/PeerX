import 'dart:convert';
import '../relay/control_messages.dart';

// A PeerX Pay request travels as a normal message, so it shows in the chat on
// both phones. The text is a marker plus a small JSON note that the card reads.
const ppPrefix = '\u000fpp:';

/// open: waiting. paid: the payer says they paid. done: the requester has it.
enum PpStatus { open, paid, done, declined }

const ppMinPaise = 100; // ₹1
const ppMaxPaise = 10000000; // ₹1,00,000
const ppLargePaise = 1000000; // ₹10,000: asks for an extra look

class PpCard {
  final int paise;
  final String note;
  final String payeeName; // who gets the money (the one who asked)
  final String payId; // where it goes: used only to open the payment, never shown on the card
  final PpStatus status;
  final String ref; // the payer's reference number, if they gave one
  final bool pay; // a payment already made (not a request)
  final String splitConv; // asked from a Split balance: the Split chat to record it in when received
  const PpCard({
    required this.paise,
    required this.payeeName,
    required this.payId,
    this.note = '',
    this.status = PpStatus.open,
    this.ref = '',
    this.splitConv = '',
    this.pay = false,
  });

  PpCard copyWith({PpStatus? status, String? ref}) => PpCard(
        paise: paise, payeeName: payeeName, payId: payId, note: note,
        status: status ?? this.status, ref: ref ?? this.ref, splitConv: splitConv, pay: pay,
      );
}

final _payIdPattern = RegExp(r'^[A-Za-z0-9._\-]{2,64}@[A-Za-z0-9]{2,32}$');
bool isValidPayId(String s) => _payIdPattern.hasMatch(s.trim());

String _clean(String s, int max) {
  final t = s.replaceAll(RegExp(r'[\u0000-\u001F]'), '').trim();
  return t.length > max ? t.substring(0, max) : t;
}

String ppMessage(PpCard c) => ppPrefix +
    jsonEncode({
      'a': c.paise,
      'pn': c.payeeName,
      'id': c.payId,
      if (c.note.isNotEmpty) 'n': c.note,
      's': c.status.name,
      if (c.ref.isNotEmpty) 'rf': c.ref,
      if (c.splitConv.isNotEmpty) 'sx': c.splitConv,
      if (c.pay) 'k': 'pay',
    });

PpCard? parsePp(String? plaintext) {
  if (plaintext == null || !plaintext.startsWith(ppPrefix)) return null;
  try {
    final j = jsonDecode(plaintext.substring(ppPrefix.length)) as Map<String, dynamic>;
    final paise = (j['a'] as num).toInt();
    final id = (j['id'] as String).trim();
    final isPay = j['k'] == 'pay';
    // A payment made elsewhere may have no ID to show.
    if (paise < ppMinPaise || paise > ppMaxPaise || (id.isEmpty ? !isPay : !isValidPayId(id))) return null;
    return PpCard(
      paise: paise,
      payeeName: _clean(j['pn'] as String? ?? '', 40),
      payId: id,
      note: _clean(j['n'] as String? ?? '', 80),
      status: PpStatus.values.firstWhere((v) => v.name == j['s'], orElse: () => PpStatus.open),
      ref: _clean(j['rf'] as String? ?? '', 24),
      pay: j['k'] == 'pay',
      splitConv: _clean(j['sx'] is String ? j['sx'] as String : '', 100),
    );
  } catch (_) {
    return null;
  }
}

// ── Notes between phones (not shown in the chat) ─────────────────────────────

/// The payer says paid (with a reference) or declined; the requester says
/// they got it.
String ppAnswerSignal(String requestId, PpStatus status, {String ref = '', int paise = 0}) =>
    '${controlPrefix}ppans:${jsonEncode({'m': requestId, 's': status.name, if (ref.isNotEmpty) 'rf': ref, if (paise > 0) 'a': paise})}';

({String requestId, PpStatus status, String ref})? parsePpAnswer(String s) {
  const head = '${controlPrefix}ppans:';
  if (!s.startsWith(head)) return null;
  try {
    final j = jsonDecode(s.substring(head.length)) as Map<String, dynamic>;
    final st = PpStatus.values.firstWhere((v) => v.name == j['s']);
    if (st == PpStatus.open) return null;
    final id = j['m'] as String;
    if (id.isEmpty || id.length > 64) return null;
    return (requestId: id, status: st, ref: _clean(j['rf'] as String? ?? '', 24));
  } catch (_) {
    return null;
  }
}

String ppPreview(PpCard c) => c.pay ? 'Sent ${rupees(c.paise)} with PeerX Pay' : 'Requested ${rupees(c.paise)} with PeerX Pay';

/// "Send me your payment ID": asked when I want to pay someone and do not have it.
const ppAskSignal = '${controlPrefix}ppask:1';

/// My payment ID, passed to a contact so they can pay me without asking.
/// An empty id means I have none yet. [off] means PeerX Pay is off between
/// us: they should show none of it for me.
String ppIdSignal(String id, String name, {bool off = false}) =>
    '${controlPrefix}ppid:${jsonEncode({'id': off ? '' : id, 'n': name, if (off) 'off': true})}';

({String id, String name, bool off})? parsePpId(String s) {
  const head = '${controlPrefix}ppid:';
  if (!s.startsWith(head)) return null;
  try {
    final j = jsonDecode(s.substring(head.length)) as Map<String, dynamic>;
    final id = ((j['id'] as String?) ?? '').trim();
    if (id.isNotEmpty && !isValidPayId(id)) return null;
    return (id: id, name: _clean((j['n'] as String?) ?? '', 40), off: j['off'] == true);
  } catch (_) {
    return null;
  }
}

// ── Rupees ───────────────────────────────────────────────────────────────────

/// 123456 paise -> "₹1,234.56"; whole amounts drop the decimals. Lakhs group
/// the Indian way (12,34,567).
String rupees(int paise) {
  final neg = paise < 0;
  final p = paise.abs();
  final whole = (p ~/ 100).toString();
  final frac = p % 100;
  String grouped;
  if (whole.length <= 3) {
    grouped = whole;
  } else {
    final tail = whole.substring(whole.length - 3);
    var head = whole.substring(0, whole.length - 3);
    final parts = <String>[];
    while (head.length > 2) {
      parts.insert(0, head.substring(head.length - 2));
      head = head.substring(0, head.length - 2);
    }
    if (head.isNotEmpty) parts.insert(0, head);
    grouped = '${parts.join(',')},$tail';
  }
  final f = frac == 0 ? '' : '.${frac.toString().padLeft(2, '0')}';
  return '${neg ? '-' : ''}₹$grouped$f';
}

/// "1,200.5" -> 120050. Null if it isn't an amount.
int? parseRupees(String text) {
  final t = text.trim().replaceAll(',', '');
  if (!RegExp(r'^\d{1,8}(\.\d{0,2})?$').hasMatch(t)) return null;
  final parts = t.split('.');
  final whole = int.parse(parts[0]);
  final frac = parts.length > 1 && parts[1].isNotEmpty ? int.parse(parts[1].padRight(2, '0')) : 0;
  return whole * 100 + frac;
}
