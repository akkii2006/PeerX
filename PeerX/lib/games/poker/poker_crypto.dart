// The fair deal ("mental poker"): cards locked so that no phone, not even the
// one that started the game, can see a card until its owner (or everyone, for
// the table) is meant to.
//
// Locks are powers modulo a safe prime p (the 1024-bit group of RFC 2409):
// lock(x) = x^k, unlock(x) = x^(1/k). Locks commute, so they can be put on
// and taken off in any order. Cards are squares, so a locked card says
// nothing about which card it is.
//
//  1. Each phone in turn locks every card with its own key and shuffles.
//  2. Each phone in turn swaps its lock on each card for a key of that card's
//     own (no shuffle).
//  3. To show card j to someone, everyone else sends their key for card j;
//     only that person adds the last one. The table's cards: everyone sends.
//  4. When the hand is over, everyone shows every key, so every phone can
//     check the whole deal was honest.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

final BigInt pokerP = BigInt.parse(
  'FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE649286651ECE65381FFFFFFFFFFFFFFFF',
  radix: 16,
);
final BigInt _pm1 = pokerP - BigInt.one;
final BigInt _q = _pm1 >> 1;
const _bytes = 128;

/// Card j (0..51) as a number: (j + 2)², a square.
BigInt cardNumber(int j) => (BigInt.from(j + 2) * BigInt.from(j + 2)) % pokerP;
final Map<BigInt, int> _cardOf = {for (var j = 0; j < 52; j++) cardNumber(j): j};

/// The card a fully unlocked number stands for, or null if it isn't one.
int? cardFrom(BigInt x) => _cardOf[x];

final _rnd = Random.secure();

/// A new lock key: odd, so it has an inverse modulo p-1.
BigInt newKey() {
  for (;;) {
    final b = Uint8List(_bytes);
    for (var i = 0; i < _bytes; i++) {
      b[i] = _rnd.nextInt(256);
    }
    var k = bigFrom(b) % _q;
    if (k.isEven) k += BigInt.one;
    if (k > BigInt.two && k < _q && k.gcd(_pm1) == BigInt.one) return k;
  }
}

BigInt unlockKey(BigInt k) => k.modInverse(_pm1);
BigInt lock(BigInt x, BigInt k) => x.modPow(k, pokerP);

BigInt bigFrom(List<int> b) {
  var x = BigInt.zero;
  for (final v in b) {
    x = (x << 8) | BigInt.from(v);
  }
  return x;
}

Uint8List bytesOf(BigInt x) {
  final out = Uint8List(_bytes);
  var v = x;
  for (var i = _bytes - 1; i >= 0; i--) {
    out[i] = (v & BigInt.from(0xff)).toInt();
    v = v >> 8;
  }
  return out;
}

String enc(BigInt x) => base64Encode(bytesOf(x));
BigInt dec(String s) => bigFrom(base64Decode(s));

/// Step 1 for one phone: lock every card with [k] and shuffle (positions are secret).
List<String> shuffleStep(List<String> deck, String kB64) {
  final k = dec(kB64);
  final out = [for (final c in deck) enc(lock(dec(c), k))];
  for (var i = out.length - 1; i > 0; i--) {
    final j = _rnd.nextInt(i + 1);
    final t = out[i];
    out[i] = out[j];
    out[j] = t;
  }
  return out;
}

/// Step 2 for one phone: its lock on card j swapped for card j's own key.
List<String> lockStep(List<String> deck, String kB64, List<String> cardKeys) {
  final inv = unlockKey(dec(kB64));
  return [for (var j = 0; j < deck.length; j++) enc(lock(dec(deck[j]), (inv * dec(cardKeys[j])) % _pm1))];
}

/// A card unlocked with every key for it (in any order), or null if they don't fit.
int? openCard(String locked, Iterable<String> keys) {
  var x = dec(locked);
  for (final k in keys) {
    x = lock(x, unlockKey(dec(k)));
  }
  return cardFrom(x);
}

/// Everything a phone needs to do its part in one hand (kept on that phone only).
class HandSecrets {
  final String global;
  final List<String> cards;
  HandSecrets(this.global, this.cards);
  factory HandSecrets.fresh() => HandSecrets(enc(newKey()), [for (var i = 0; i < 52; i++) enc(newKey())]);
  Map<String, dynamic> toJson() => {'g': global, 'c': cards};
  factory HandSecrets.fromJson(Map j) => HandSecrets('${j['g']}', [for (final c in j['c'] as List) '$c']);
}

/// The deck before anyone's lock.
List<String> plainDeck() => [for (var j = 0; j < 52; j++) enc(cardNumber(j))];

/// Checks a finished hand: each phone's shuffle used the same cards, and its
/// lock swap matches the keys it showed. [shuffles] and [locks] are each
/// phone's output in order; [keys] each phone's (global, per card) keys.
bool checkDeal(List<List<String>> shuffles, List<List<String>> locks, List<HandSecrets> keys) {
  final n = shuffles.length;
  if (locks.length != n || keys.length != n) return false;
  // Shuffles: unlocking phone i's output with its key gives the input's cards.
  var input = plainDeck();
  for (var i = 0; i < n; i++) {
    final inv = unlockKey(dec(keys[i].global));
    final back = {for (final c in shuffles[i]) enc(lock(dec(c), inv))};
    if (back.length != 52 || !back.containsAll(input.toSet())) return false;
    input = shuffles[i];
  }
  // Lock swaps: each output is the input with the global lock swapped for the card's own.
  var deck = shuffles[n - 1];
  for (var i = 0; i < n; i++) {
    final want = lockStep(deck, keys[i].global, keys[i].cards);
    for (var j = 0; j < 52; j++) {
      if (want[j] != locks[i][j]) return false;
    }
    deck = locks[i];
  }
  return true;
}
