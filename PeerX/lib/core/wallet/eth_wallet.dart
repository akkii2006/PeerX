import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:wallet/wallet.dart' show EthereumAddress, EtherAmount;
import 'package:web3dart/web3dart.dart';
import 'activity_log.dart';
import 'chain_servers.dart';
import 'rates.dart' show Coin;
import '../settings/settings_service.dart';
import 'wallet_keys.dart';
import 'package:blockchain_utils/blockchain_utils.dart' show BytesUtils, QuickCrypto;

class EthTx {
  final String hash;
  final BigInt wei;      // value moved
  final bool incoming;
  final bool confirmed;
  final DateTime? time;
  const EthTx(this.hash, this.wei, this.incoming, this.confirmed, this.time);
}

/// A token (ERC-20) held at one of the wallet's addresses. Shown and received
/// only; PeerX does not send tokens.
class EthToken {
  final String contract;
  final String name;
  final String symbol;
  final int decimals;
  final BigInt raw;
  const EthToken(this.contract, this.name, this.symbol, this.decimals, this.raw);

  String get amount {
    if (decimals == 0) return raw.toString();
    final base = BigInt.from(10).pow(decimals);
    final whole = raw ~/ base;
    final shown = decimals < 6 ? decimals : 6;
    final frac = (raw % base).toString().padLeft(decimals, '0').substring(0, shown).replaceFirst(RegExp(r'0+$'), '');
    return frac.isEmpty ? '$whole' : '$whole.$frac';
  }
}

class EthState {
  final BigInt balance;            // wei, all addresses together
  final List<BigInt> perAddress;   // wei, one per address
  final List<EthTx> txs;
  final List<EthToken> tokens;
  final bool loading;
  final String? error;
  const EthState({required this.balance, this.perAddress = const [], this.txs = const [], this.tokens = const [], this.loading = false, this.error});
  EthState copyWith({BigInt? balance, List<BigInt>? perAddress, List<EthTx>? txs, List<EthToken>? tokens, bool? loading, String? error, bool clearError = false}) => EthState(
        balance: balance ?? this.balance,
        perAddress: perAddress ?? this.perAddress,
        txs: txs ?? this.txs,
        tokens: tokens ?? this.tokens,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
      );
}

/// A fee choice: the most per unit of gas it can cost, the tip to miners, and
/// what it will most likely cost per unit.
class EthFeeTier {
  final BigInt maxFee;
  final BigInt priority;
  final BigInt perGas;
  const EthFeeTier(this.maxFee, this.priority, this.perGas);
  BigInt get expectedFee => perGas * BigInt.from(21000);
  BigInt get maxFeeTotal => maxFee * BigInt.from(21000);
  double get gwei => perGas.toDouble() / 1e9;
}

class EthPlan {
  final String to;
  final BigInt wei;
  final BigInt feeWei;
  final BigInt maxFeePerGas;
  final BigInt priorityFee;
  final bool all;
  final int from; // which of the wallet's addresses pays
  final BigInt? expected; // what the fee will most likely be (feeWei is the most it can be)
  /// Gas for this payment: 21000 to a plain address, more to a contract wallet.
  final int gas;
  const EthPlan({required this.to, required this.wei, required this.feeWei, required this.maxFeePerGas, required this.priorityFee, required this.all, this.from = 0, this.expected, this.gas = 21000});
  BigInt get expectedFee => expected ?? feeWei;
  BigInt get total => wei + expectedFee;
}

class EthException implements Exception {
  final String message;
  const EthException(this.message);
  @override
  String toString() => message;
}

/// An Ethereum wallet (native ETH only). Signing happens on the phone; a
/// public node is asked for the balance, the fee and to pass the payment on.
class EthWallet {
  EthWallet._();
  static final EthWallet instance = EthWallet._();

  static final _gwei = BigInt.from(1000000000);
  static final _wei18 = BigInt.from(10).pow(18);
  static final _gas = BigInt.from(21000);

  final state = ValueNotifier<EthState>(EthState(balance: BigInt.zero));
  final _http = http.Client();

  WalletKeys get _k => WalletKeys.instance;
  bool get _real => true;
  int get chainId => 1;
  String get _scan => 'https://eth.blockscout.com';
  String get explorer => _scan;

  final _clients = <String, Web3Client>{};
  Web3Client _client(String url) => _clients.putIfAbsent(url, () => Web3Client(url, _http));

  // ── Asking several servers ────────────────────────────────────────────────

  /// Asks the chosen servers, moving on to others if some fail, until
  /// [want] have answered. Records how each one did.
  Future<List<T>> _collect<T>(Future<T> Function(Web3Client c) f, {int? want}) async {
    final n = want ?? ChainServers.instance.count;
    final servers = ChainServers.instance.ordered(Coin.eth, _real);
    final answers = <T>[];
    var next = 0;
    Future<T?> ask(ChainServer s) async {
      final sw = Stopwatch()..start();
      try {
        final v = await f(_client(s.url)).timeout(const Duration(seconds: 8));
        ChainServers.instance.report(Coin.eth, _real, s.url, true, sw.elapsedMilliseconds);
        return v;
      } catch (_) {
        ChainServers.instance.report(Coin.eth, _real, s.url, false, sw.elapsedMilliseconds);
        return null;
      }
    }
    while (answers.length < n && next < servers.length) {
      final batch = servers.skip(next).take(n - answers.length).toList();
      next += batch.length;
      final got = await Future.wait(batch.map(ask));
      for (final g in got) {
        if (g != null) answers.add(g);
      }
    }
    return answers;
  }

  /// An answer that at least two servers agree on (when two or more are chosen).
  /// With [strict] a single answer is not enough, for things that decide whether
  /// money arrived.
  Future<T> _agree<T>(Future<T> Function(Web3Client c) f, {bool strict = false}) async {
    final want = ChainServers.instance.count;
    var answers = await _collect(f, want: want);
    if (answers.isEmpty) throw const EthException('Could not reach the network');
    if (want == 1) return answers.first;
    T? winner;
    var best = 0;
    void tally() {
      for (final a in answers) {
        final c = answers.where((b) => b == a).length;
        if (c > best) {
          best = c;
          winner = a;
        }
      }
    }
    tally();
    if (best < 2 && answers.length >= 2) {
      // They disagree: ask more servers to break the tie.
      answers = await _collect(f, want: answers.length + 2);
      best = 0;
      tally();
    }
    if (best >= 2) return winner as T;
    if (answers.length == 1 && !strict) return answers.first; // others are down: keep working
    throw const EthException('The servers do not agree');
  }

  // ── Addresses ─────────────────────────────────────────────────────────────
  // Every address comes from the same recovery phrase.

  static const _kCount = 'eth_addr_count';
  static const _kSel = 'eth_addr_sel';
  static const _kHidden = 'eth_addr_hidden';

  int get count => (int.tryParse(SettingsService().rawString(_kCount) ?? '') ?? 1).clamp(1, 50);
  int get selected => (int.tryParse(SettingsService().rawString(_kSel) ?? '') ?? 0).clamp(0, count - 1);

  Set<int> get hidden {
    try {
      final raw = SettingsService().rawString(_kHidden);
      if (raw == null) return {};
      return {for (final v in jsonDecode(raw) as List) (v as num).toInt()};
    } catch (_) {
      return {};
    }
  }

  /// The addresses still in the list, by number.
  List<int> get visibleIndexes {
    final h = hidden;
    return [for (var i = 0; i < count; i++) if (!h.contains(i)) i];
  }

  /// Deletes an address from the list. Returns a message if it can't be.
  Future<String?> deleteAddress(int i) async {
    final per = state.value.perAddress;
    if (i < per.length && per[i] > BigInt.zero) return 'This address holds Ether. Move it first.';
    final vis = visibleIndexes;
    if (vis.length <= 1) return 'Keep at least one address';
    await SettingsService().putString(_kHidden, jsonEncode({...hidden, i}.toList()));
    if (selected == i) await SettingsService().putString(_kSel, '${vis.firstWhere((x) => x != i)}');
    state.value = state.value.copyWith(); // let screens redraw
    return null;
  }

  String addressAt(int i) => _k.hasWallet ? _k.ethKey(i).address.eip55With0x : '';

  /// The address used for receiving and for requests.
  String get address => addressAt(selected);

  bool owns(String a) {
    final l = a.toLowerCase();
    for (var i = 0; i < count; i++) {
      if (addressAt(i).toLowerCase() == l) return true;
    }
    return false;
  }

  Future<void> newAddress() async {
    final n = count + 1;
    if (n > 50) return;
    await SettingsService().putString(_kCount, '$n');
    await SettingsService().putString(_kSel, '${n - 1}');
    state.value = state.value.copyWith(perAddress: [...state.value.perAddress, BigInt.zero]);
    unawaited(refresh());
  }

  Future<void> select(int i) async {
    await SettingsService().putString(_kSel, '${i.clamp(0, count - 1)}');
    state.value = state.value.copyWith(); // let screens redraw
  }

  static bool isAddress(String raw) {
    final a = raw.trim();
    if (!RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(a)) return false;
    // Mixed case must carry a valid checksum; all one case is accepted.
    if (a.substring(2) == a.substring(2).toLowerCase() || a.substring(2) == a.substring(2).toUpperCase()) return true;
    try {
      EthereumAddress.fromHex(a, enforceEip55: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  static String toEth(BigInt wei, {int digits = 6}) {
    final whole = wei ~/ _wei18;
    final frac = (wei % _wei18).toString().padLeft(18, '0').substring(0, digits);
    final t = frac.replaceFirst(RegExp(r'0+$'), '');
    return t.isEmpty ? '$whole' : '$whole.$t';
  }

  /// "0.05" -> wei; null if it isn't a number.
  static BigInt? fromEth(String raw) {
    final t = raw.trim().replaceAll(',', '.');
    if (!RegExp(r'^\d*\.?\d{0,18}$').hasMatch(t) || t.isEmpty || t == '.') return null;
    final parts = t.split('.');
    final whole = BigInt.parse(parts[0].isEmpty ? '0' : parts[0]);
    final frac = BigInt.parse((parts.length > 1 ? parts[1] : '').padRight(18, '0').substring(0, 18));
    return whole * _wei18 + frac;
  }

  Future<void> refresh() async {
    if (!_k.hasWallet) return;
    state.value = state.value.copyWith(loading: true, clearError: true);
    try {
      final n = count;
      final per = <BigInt>[];
      for (var i = 0; i < n; i++) {
        final me = _k.ethKey(i).address;
        final bal = await _agree((c) async => (await c.getBalance(me)).getInWei);
        per.add(bal);
      }
      final total = per.fold<BigInt>(BigInt.zero, (a, b) => a + b);
      var txs = state.value.txs;
      var tokens = state.value.tokens;
      try {
        final all = <EthTx>[];
        for (var i = 0; i < n && i < 8; i++) {
          all.addAll(await _history(addressAt(i)));
        }
        final seen = <String>{};
        txs = [for (final t in all..sort((a, b) => (b.time ?? DateTime.now()).compareTo(a.time ?? DateTime.now()))) if (seen.add(t.hash)) t];
      } catch (_) {}
      try {
        tokens = await _tokens(n);
      } catch (_) {}
      state.value = EthState(balance: total, perAddress: per, txs: txs, tokens: tokens);
    } catch (_) {
      state.value = state.value.copyWith(loading: false, error: 'Could not reach the network');
    }
  }

  /// Balance, activity and tokens of any Ethereum address (watching, no keys).
  Future<({BigInt balance, List<EthTx> txs, List<EthToken> tokens})> lookupAddress(String address) async {
    final bal = await _agree((c) async => (await c.getBalance(EthereumAddress.fromHex(address))).getInWei);
    var txs = <EthTx>[];
    var tokens = <EthToken>[];
    try {
      txs = await _history(address);
    } catch (_) {}
    try {
      tokens = await _tokensFor([address]);
    } catch (_) {}
    return (balance: bal, txs: txs, tokens: tokens);
  }

  /// Tokens held at any of the wallet's addresses (Blockscout lists them).
  Future<List<EthToken>> _tokens(int n) => _tokensFor([for (var i = 0; i < n && i < 8; i++) addressAt(i)]);

  Future<List<EthToken>> _tokensFor(List<String> addresses) async {
    final byContract = <String, EthToken>{};
    for (final a in addresses) {
      final r = await _http.get(Uri.parse('$_scan/api/v2/addresses/$a/token-balances'), headers: const {'user-agent': 'PeerX'}).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) continue;
      for (final e in jsonDecode(r.body) as List) {
        final t = (e as Map)['token'] as Map?;
        if (t == null || t['type'] != 'ERC-20') continue;
        if (t['reputation'] == 'scam' || t['is_scam'] == true) continue;
        final raw = BigInt.tryParse('${e['value']}') ?? BigInt.zero;
        if (raw <= BigInt.zero) continue;
        final contract = '${t['address_hash'] ?? t['address']}'.toLowerCase();
        final dec = int.tryParse('${t['decimals']}') ?? 18;
        final name = '${t['name'] ?? 'Token'}';
        final sym = '${t['symbol'] ?? '?'}';
        final prev = byContract[contract];
        byContract[contract] = EthToken(contract, name.length > 40 ? name.substring(0, 40) : name, sym.length > 12 ? sym.substring(0, 12) : sym, dec.clamp(0, 36), (prev?.raw ?? BigInt.zero) + raw);
      }
    }
    return byContract.values.toList()..sort((a, b) => a.symbol.compareTo(b.symbol));
  }

  Future<List<EthTx>> _history(String me) async {
    final r = await _http.get(Uri.parse('$_scan/api/v2/addresses/$me/transactions')).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw const EthException('history');
    final items = (jsonDecode(r.body) as Map)['items'] as List;
    final out = <EthTx>[];
    for (final t in items) {
      final value = BigInt.tryParse('${t['value']}') ?? BigInt.zero;
      if (value == BigInt.zero) continue;
      final from = ((t['from'] as Map?)?['hash'] as String? ?? '').toLowerCase();
      final ok = t['status'] == 'ok' || t['result'] == 'success';
      out.add(EthTx(t['hash'] as String, value, from != me.toLowerCase(), ok, DateTime.tryParse('${t['timestamp']}')?.toLocal()));
    }
    return out;
  }

  /// Low, medium and high fees at today's prices. Medium is near the usual
  /// price; high pays miners more to be picked first.
  Future<List<EthFeeTier>> feeTiers() async {
    final prices = await _collect((c) async => (await c.getGasPrice()).getInWei);
    if (prices.isEmpty) throw const EthException('Could not reach the network');
    prices.sort();
    final base = prices[prices.length ~/ 2]; // the middle one, so one odd server can't set the fee
    BigInt gwei(num g) => BigInt.from((g * 1e9).round());
    EthFeeTier tier(num mult, num tipGwei) {
      final tip = gwei(tipGwei);
      final maxFee = BigInt.from((base.toDouble() * mult).round()) + tip;
      return EthFeeTier(maxFee, tip, base + tip);
    }
    // Low still covers a base fee rising for two blocks in a row (12.5% each),
    // so it doesn't sit stuck.
    return [tier(1.27, 0.1), tier(1.5, 1.0), tier(2.5, 3.0)];
  }

  /// Fee for a plain transfer. [speed] is 0 low, 1 medium, 2 high.
  Future<EthPlan> plan(String to, BigInt wei, {bool all = false, int? from, int speed = 1}) async {
    final src = from ?? selected;
    if (!isAddress(to)) throw const EthException('That is not an Ethereum address');
    try {
      final tier = (await feeTiers())[speed.clamp(0, 2)];
      final gas = await _gasFor(to.trim(), src);
      final fee = tier.maxFee * BigInt.from(gas); // the most it can cost; what the balance must cover
      var amount = wei;
      final per = state.value.perAddress;
      final bal = src < per.length ? per[src] : state.value.balance;
      if (all) amount = bal - fee;
      if (amount <= BigInt.zero) throw const EthException('Not enough Ether to cover the fee');
      if (amount + fee > bal) throw const EthException('Not enough Ether (the fee is included)');
      return EthPlan(to: to.trim(), wei: amount, feeWei: fee, maxFeePerGas: tier.maxFee, priorityFee: tier.priority, all: all, from: src, expected: tier.perGas * BigInt.from(gas), gas: gas);
    } on EthException {
      rethrow;
    } catch (_) {
      throw const EthException('Could not reach the network');
    }
  }

  /// 21000 for a plain address. A contract (a smart wallet, some exchange
  /// deposit addresses) needs more, or the payment fails and the fee is lost:
  /// its need is estimated, with a margin.
  Future<int> _gasFor(String to, int from) async {
    final dest = EthereumAddress.fromHex(to);
    final code = await _agree((c) async => (await c.getCode(dest)).length);
    if (code == 0) return 21000;
    final est = await _collect((c) => c.estimateGas(sender: _k.ethKey(from).address, to: dest, value: EtherAmount.inWei(BigInt.one)));
    if (est.isEmpty) throw const EthException('Could not work out the fee for this address');
    est.sort();
    final g = (est.last.toDouble() * 1.25).ceil();
    if (g > 300000) throw const EthException('This address needs an unusually high fee. Check it before sending');
    return g < 21000 ? 21000 : g;
  }

  /// The most that can be sent from an address: its balance minus the fee.
  Future<BigInt> maxSendable({int? from, int speed = 1}) async {
    final src = from ?? selected;
    final tier = (await feeTiers())[speed.clamp(0, 2)];
    final per = state.value.perAddress;
    final bal = src < per.length ? per[src] : state.value.balance;
    final max = bal - tier.maxFeeTotal;
    return max > BigInt.zero ? max : BigInt.zero;
  }

  Future<String> send(EthPlan p) => _sendWith(_k.ethKey(p.from), p);

  /// Signs here on the phone, then hands the signed payment to several servers.
  Future<String> _sendWith(EthPrivateKey key, EthPlan p, {bool toSelf = false}) async {
    try {
      final nonce = await _agree((c) => c.getTransactionCount(key.address, atBlock: const BlockNum.pending()));
      final tx = Transaction(
        to: EthereumAddress.fromHex(p.to),
        value: EtherAmount.inWei(p.wei),
        nonce: nonce,
        maxGas: p.gas,
        maxFeePerGas: EtherAmount.inWei(p.maxFeePerGas),
        maxPriorityFeePerGas: EtherAmount.inWei(p.priorityFee),
      );
      final raw = await _client(ChainServers.instance.ordered(Coin.eth, _real).first.url).signTransaction(key, tx, chainId: chainId);
      // The payment's id comes from the signed payment itself, not from a server.
      final mine = '0x${BytesUtils.toHexString(QuickCrypto.keccack256Hash(raw))}';
      final errors = <String>[];
      final hashes = await _collect((c) async {
        try {
          return await c.sendRawTransaction(raw);
        } catch (e) {
          errors.add('$e'.toLowerCase());
          rethrow;
        }
      }, want: ChainServers.instance.count.clamp(1, 3));
      // "Already known": an earlier try got through.
      final known = errors.any((e) => e.contains('already known') || e.contains('known transaction'));
      if (hashes.isEmpty && !known) {
        if (errors.any((e) => e.contains('insufficient'))) throw const EthException('Not enough Ether (the fee is included)');
        throw const EthException('The network refused the payment');
      }
      if (hashes.any((h) => h.toLowerCase() != mine)) throw const EthException('The server gave a wrong answer. Check the payment on the explorer before trying again');
      unawaited(ActivityLog.instance.add(Coin.eth, mine, p.wei, incoming: toSelf));
      unawaited(refresh());
      return mine;
    } on EthException {
      rethrow;
    } catch (e) {
      final m = '$e'.toLowerCase();
      if (m.contains('insufficient')) throw const EthException('Not enough Ether (the fee is included)');
      throw const EthException('The network refused the payment');
    }
  }

  // ── Paper wallet ──────────────────────────────────────────────────────────

  /// Reads a private key (64 hex characters, with or without 0x) and finds
  /// what its address holds.
  Future<({EthPrivateKey key, String address, BigInt balance})> findPaper(String raw) async {
    final t = raw.trim().replaceFirst(RegExp(r'^0x', caseSensitive: false), '');
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(t)) throw const EthException('That is not an Ethereum private key');
    final key = EthPrivateKey.fromHex(t);
    final addr = key.address;
    final bal = await _agree((c) async => (await c.getBalance(addr)).getInWei);
    return (key: key, address: addr.eip55With0x, balance: bal);
  }

  /// Everything on the paper wallet, minus the fee, into this wallet. Returns the hash.
  Future<String> sweepPaper(EthPrivateKey key, BigInt balance) async {
    final prices = await _collect((c) async => (await c.getGasPrice()).getInWei);
    if (prices.isEmpty) throw const EthException('Could not reach the network');
    prices.sort();
    final priority = BigInt.from(15) * _gwei ~/ BigInt.from(10);
    final maxFee = prices[prices.length ~/ 2] * BigInt.two + priority;
    final fee = maxFee * _gas;
    final amount = balance - fee;
    if (amount <= BigInt.zero) throw const EthException('Too little on this key to cover the fee');
    final plan = EthPlan(to: address, wei: amount, feeWei: fee, maxFeePerGas: maxFee, priorityFee: priority, all: true);
    return _sendWith(key, plan, toSelf: true);
  }

  /// Does this transaction send at least [wei] to [address], and is it mined?
  /// The servers must agree on what the transaction is and on its result.
  Future<({bool found, bool confirmed})> txPays(String hash, String address, BigInt wei) async {
    try {
      final info = await _agree((c) async {
        final t = await c.getTransactionByHash(hash);
        if (t == null || t.to == null) return 'none';
        return '${t.to!.eip55With0x.toLowerCase()}|${t.value.getInWei}';
      }, strict: true);
      if (info == 'none') return (found: false, confirmed: false);
      final parts = info.split('|');
      final ok = parts[0] == address.toLowerCase() && BigInt.parse(parts[1]) >= wei;
      if (!ok) return (found: false, confirmed: false);
      return (found: true, confirmed: await isConfirmed(hash));
    } catch (_) {
      return (found: false, confirmed: false);
    }
  }

  /// Has this payment been mined successfully? Several servers must agree.
  Future<bool> isConfirmed(String hash) async {
    try {
      return await _agree((c) async {
        final r = await c.getTransactionReceipt(hash);
        return r != null && r.status == true;
      }, strict: true);
    } catch (_) {
      return false;
    }
  }
}
