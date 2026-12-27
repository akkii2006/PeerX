import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../crypto/secure_options.dart';
import 'package:web3dart/web3dart.dart' show EthPrivateKey;

/// One 24-word phrase makes the keys for both wallets. It lives only in this
/// phone's secure storage, separate from the chat identity, and never leaves.
class WalletKeys {
  WalletKeys._();
  static final WalletKeys instance = WalletKeys._();

  static const _kPhrase  = 'wallet_phrase_v1';
  static const _store = FlutterSecureStorage(
    aOptions: pxAndroidSecure,
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  String? _phrase;
  bool _loaded = false;

  /// Reads the phrase into memory. Call once at start.
  Future<void> load() async {
    try {
      _phrase = await _store.read(key: _kPhrase);
    } catch (_) {
      _phrase = null;
    }
    _loaded = true;
  }

  bool get ready => _loaded;

  /// For tests only: use a phrase without touching secure storage.
  void debugSetPhrase(String? p) {
    _phrase = p;
    _loaded = true;
    _forget();
  }
  bool get hasWallet => _phrase != null;

  /// Always the real networks.
  bool get isReal => true;

  // ── Phrase ────────────────────────────────────────────────────────────────

  /// A new random 24-word phrase. Not saved until [save] is called.
  static String generatePhrase() =>
      Bip39MnemonicGenerator().fromWordsNumber(Bip39WordsNum.wordsNum24).toStr();

  /// Tidies spacing and case; returns null if it isn't a valid 12 or 24 word phrase.
  static String? clean(String raw) {
    final words = raw.toLowerCase().trim().split(RegExp(r'\s+'));
    if (words.length != 12 && words.length != 24) return null;
    final phrase = words.join(' ');
    try {
      Bip39MnemonicValidator().validate(phrase);
      return phrase;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String phrase) async {
    await _store.write(key: _kPhrase, value: phrase);
    _phrase = phrase;
    _forget();
  }

  /// The words, for showing once during backup. Handle with care.
  String? get phrase => _phrase;

  /// Removes the wallet from this phone. The money is not touched; it stays
  /// on the network and comes back with the phrase.
  Future<void> wipe() async {
    await _store.delete(key: _kPhrase);
    _phrase = null;
    _forget();
  }

  // The seed takes 2048 rounds of PBKDF2 to make. It was made again for every
  // single address (hundreds while scanning, on the main thread); now once.
  List<int>? _seedCache;
  String? _seedFor;
  final _btcKeys = <String, ECPrivate>{};
  final _ethKeys = <int, EthPrivateKey>{};

  void _forget() {
    _seedCache = null;
    _seedFor = null;
    _btcKeys.clear();
    _ethKeys.clear();
  }

  // ── Derivation ────────────────────────────────────────────────────────────

  List<int> get _seed {
    final p = _phrase!;
    if (_seedCache == null || _seedFor != p) {
      _forget();
      _seedCache = Bip39SeedGenerator(Mnemonic.fromString(p)).generate();
      _seedFor = p;
    }
    return _seedCache!;
  }

  BitcoinNetwork get btcNetwork => BitcoinNetwork.mainnet;

  /// Bitcoin key on the native segwit path m/84'/coin'/0'/chain/index.
  ECPrivate btcKey(int chain, int index) {
    final seed = _seed;
    return _btcKeys.putIfAbsent('$chain/$index', () => _btcKeyFrom(seed, chain, index));
  }

  ECPrivate _btcKeyFrom(List<int> seed, int chain, int index) {
    const coin = Bip84Coins.bitcoin;
    final node = Bip84.fromSeed(seed, coin)
        .purpose
        .coin
        .account(0)
        .change(chain == 0 ? Bip44Changes.chainExt : Bip44Changes.chainInt)
        .addressIndex(index);
    return ECPrivate.fromBytes(node.privateKey.raw);
  }

  /// Ethereum key on m/44'/60'/0'/0/[index].
  EthPrivateKey ethKey([int index = 0]) {
    final seed = _seed;
    return _ethKeys.putIfAbsent(index, () => _ethKeyFrom(seed, index));
  }

  EthPrivateKey _ethKeyFrom(List<int> seed, int index) {
    final node = Bip44.fromSeed(seed, Bip44Coins.ethereum)
        .purpose
        .coin
        .account(0)
        .change(Bip44Changes.chainExt)
        .addressIndex(index);
    return EthPrivateKey.fromHex(BytesUtils.toHexString(node.privateKey.raw));
  }
}
