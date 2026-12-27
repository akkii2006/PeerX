import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// A contact travels as an ordinary .vcf file, so any app (and an older PeerX)
/// can open it. This reads enough of one to draw a card.
class ContactCard {
  final String name;
  final List<String> phones, emails;
  const ContactCard(this.name, this.phones, this.emails);

  static ContactCard? parse(String vcf) {
    if (!vcf.contains('BEGIN:VCARD')) return null;
    var name = '', fallback = '';
    final phones = <String>[], emails = <String>[];
    // Long lines are folded onto the next with a leading space.
    final text = vcf.replaceAll('\r\n', '\n').replaceAll(RegExp(r'\n[ \t]'), '');
    for (final line in text.split('\n')) {
      if (line == 'END:VCARD') break; // the first card only
      final colon = line.indexOf(':');
      if (colon < 0) continue;
      var key = line.substring(0, colon).split(';').first.toUpperCase();
      final dot = key.indexOf('.'); // "item1.TEL"
      if (dot >= 0) key = key.substring(dot + 1);
      final value = line.substring(colon + 1).replaceAll(r'\,', ',').replaceAll(r'\;', ';').trim();
      if (value.isEmpty) continue;
      if (key == 'FN') name = value;
      if (key == 'N') fallback = value.split(';').reversed.where((e) => e.isNotEmpty).join(' ');
      if (key == 'ORG' && fallback.isEmpty) fallback = value.replaceAll(';', ' ').trim();
      if (key == 'TEL' && phones.length < 6) phones.add(value);
      if (key == 'EMAIL' && emails.length < 4) emails.add(value);
    }
    if (name.isEmpty) name = fallback;
    if (name.isEmpty && phones.isEmpty && emails.isEmpty) return null;
    return ContactCard(name.isEmpty ? 'Contact' : name, phones, emails);
  }
}

bool isContactFile(String name, String mime) => name.toLowerCase().endsWith('.vcf') || mime.contains('vcard');

/// Asks the phone for one contact and writes it as a .vcf file.
Future<File?> pickContactFile() async {
  final card = await const MethodChannel('peerx/share').invokeMethod<String>('pickContact');
  if (card == null) return null;
  final parsed = ContactCard.parse(card);
  var name = (parsed?.name ?? 'Contact').replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ').trim();
  if (name.length > 60) name = name.substring(0, 60);
  final dir = await (await getTemporaryDirectory()).createTemp('contact');
  return File('${dir.path}/${name.isEmpty ? 'Contact' : name}.vcf').writeAsString(card);
}
