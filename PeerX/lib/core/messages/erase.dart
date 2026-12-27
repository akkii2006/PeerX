/// A request to erase a whole chat on both phones. It travels as a normal
/// message so it shows up in the chat; the text is a marker plus its state,
/// which the card on screen reads. The answer goes back as a control note.
const erasePrefix = '\u0008erase:';

enum EraseState { pending, accepted, declined }

String eraseMessage(EraseState s) => '$erasePrefix${s.name}';

/// The request's state if [plaintext] is an erase request card, else null.
EraseState? parseErase(String? plaintext) {
  if (plaintext == null || !plaintext.startsWith(erasePrefix)) return null;
  final name = plaintext.substring(erasePrefix.length);
  for (final s in EraseState.values) {
    if (s.name == name) return s;
  }
  return null;
}
