import 'dart:async';
import 'dart:convert';
import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'activity_log.dart';
import 'btc_proof.dart';
import 'chain_servers.dart';
import 'rates.dart' show Coin;
import '../settings/settings_service.dart';
import 'wallet_keys.dart';

class BtcTx {
  final String txid;
  final int sats;      // net change for this wallet; negative when sent
  final bool confirmed;
  final DateTime? time;
  const BtcTx(this.txid, this.sats, this.confirmed, this.time);
}

class BtcFees {
  final int slow, normal, fast; // sat per virtual byte
  const BtcFees(this.slow, this.normal, this.fast);
}

class BtcSendPlan {
  final String to;
  final int sats;
  final int fee;
  final bool all;
  final int satPerVb;
  final List<UtxoWithAddress> inputs;
  final ({int chain, int index})? change;
  const BtcSendPlan({required this.to, required this.sats, required this.fee, required this.all, required this.satPerVb, required this.inputs, this.change});
  int get total => sats + fee;
}

class BtcException implements Exception {
  final String message;
  const BtcException(this.message);
  @override
  String toString() => message;
}

class BtcState {
  final int confirmed;   // sats
  final int pending;     // sats waiting for a block (incoming minus outgoing)
  final List<BtcTx> txs;
  final String receiveAddress;
  final bool loading;
  final String? error;
  final String? warning;
  const BtcState({this.confirmed = 0, this.pending = 0, this.txs = const [], this.receiveAddress = '', this.loading = false, this.error, this.warning});
  int get total => confirmed + pending;
  BtcState copyWith({int? confirmed, int? pending, List<BtcTx>? txs, String? receiveAddress, bool? loading, String? error, bool clearError = false}) => BtcState(
        warning: warning,
        confirmed: confirmed ?? this.confirmed,
        pending: pending ?? this.pending,
        txs: txs ?? this.txs,
        receiveAddress: receiveAddress ?? this.receiveAddress,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
      );
}

/// A Bitcoin wallet on the native segwit path. It asks a public Esplora
/// server about this wallet's own addresses; keys never leave the phone.
class BtcWallet {
  BtcWallet._();
  static final BtcWallet instance = BtcWallet._();

  static const dust = 546;
  static const gap = 5;

  final state = ValueNotifier<BtcState>(const BtcState());
  final _client = http.Client();

  // address -> where it came from in the key tree
  final _where = <String, ({int chain, int index})>{};
  final _utxos = <UtxoWithAddress>[];
  int _nextChange = 0;
  String _forNet = '';
  final _usedReceive = <int>{}; // receiving address numbers that have been paid
  bool _scanned = false; // the first scan looks further ahead than later ones

  WalletKeys get _k => WalletKeys.instance;
  BitcoinNetwork get _net => _k.btcNetwork;
  bool get _real => true;
  String get explorer => 'https://mempool.space';

  String _addr(int chain, int index) =>
      _k.btcKey(chain, index).getPublic().toSegwitAddress().toAddress(_net);

  // ── Addresses ─────────────────────────────────────────────────────────────
  // Every address comes from the same recovery phrase.

  static const _kCount = 'btc_addr_count';
  static const _kSel = 'btc_addr_sel';
  static const _kHidden = 'btc_addr_hidden';

  int get count => (int.tryParse(SettingsService().rawString(_kCount) ?? '') ?? 1).clamp(1, 200);
  int get selected => (int.tryParse(SettingsService().rawString(_kSel) ?? '') ?? 0).clamp(0, 199);

  /// Addresses the person has deleted from the list (only ones never paid).
  Set<int> get hidden {
    try {
      final raw = SettingsService().rawString(_kHidden);
      if (raw == null) return {};
      return {for (final v in jsonDecode(raw) as List) (v as num).toInt()};
    } catch (_) {
      return {};
    }
  }

  int get _top => [count, selected + 1, if (_usedReceive.isNotEmpty) _usedReceive.reduce((a, b) => a > b ? a : b) + 1].reduce((a, b) => a > b ? a : b);

  /// The receiving addresses, in order, with whether each has been paid.
  List<({int index, String address, bool used})> receiveList() {
    if (!_k.hasWallet) return const [];
    final h = hidden;
    return [for (var i = 0; i < _top; i++) if (!h.contains(i) || _usedReceive.contains(i)) (index: i, address: _addr(0, i), used: _usedReceive.contains(i))];
  }

  /// Deletes an address from the list. Returns a message if it can't be.
  Future<String?> deleteAddress(int index) async {
    if (_usedReceive.contains(index)) return 'This address has received Bitcoin, so it stays';
    final visible = receiveList();
    if (visible.length <= 1) return 'Keep at least one address';
    final h = {...hidden, index};
    await SettingsService().putString(_kHidden, jsonEncode(h.toList()));
    if (selected == index) {
      final next = visible.firstWhere((a) => a.index != index);
      await SettingsService().putString(_kSel, '${next.index}');
      state.value = state.value.copyWith(receiveAddress: next.address);
    }
    unawaited(refresh());
    return null;
  }

  /// Makes a new receiving address and starts using it.
  Future<void> newAddress() async {
    final next = _top;
    if (next >= 200) return;
    await SettingsService().putString(_kCount, '${next + 1}');
    await SettingsService().putString(_kSel, '$next');
    state.value = state.value.copyWith(receiveAddress: _addr(0, next));
    unawaited(refresh());
  }

  /// Use this address for receiving from now on.
  Future<void> select(int index) async {
    await SettingsService().putString(_kSel, '$index');
    state.value = state.value.copyWith(receiveAddress: _addr(0, index));
    unawaited(refresh());
  }

  // ── Network ───────────────────────────────────────────────────────────────

  /// One question to one named server. Records how it went.
  Future<http.Response> _on(ChainServer srv, String path, {String? post}) async {
    final sw = Stopwatch()..start();
    try {
      final uri = Uri.parse('${srv.url}$path');
      const h = {'user-agent': 'PeerX'};
      final r = post == null
          ? await _client.get(uri, headers: h).timeout(const Duration(seconds: 8))
          : await _client.post(uri, headers: h, body: post).timeout(const Duration(seconds: 15));
      // A 404 or 400 is an answer about the thing asked for, not a broken server.
      final fine = r.statusCode == 200 || r.statusCode == 404 || r.statusCode == 400;
      ChainServers.instance.report(Coin.btc, _real, srv.url, fine, sw.elapsedMilliseconds);
      return r;
    } catch (e) {
      ChainServers.instance.report(Coin.btc, _real, srv.url, false, sw.elapsedMilliseconds);
      rethrow;
    }
  }

  /// A question to the best working server, moving on to the next if it fails.
  Future<http.Response> _request(String path, {String? post}) async {
    Object? last;
    final servers = ChainServers.instance.ordered(Coin.btc, _real);
    for (final srv in servers.take(6)) {
      try {
        final r = await _on(srv, path, post: post);
        if (r.statusCode == 200) return r;
        // A refusal of the payment itself is final; other answers try elsewhere.
        if (post != null && r.statusCode >= 400 && r.statusCode < 500 && r.statusCode != 429) return r;
        if (r.statusCode == 404 || r.statusCode == 400) return r;
        last = r.statusCode;
      } catch (e) {
        last = e;
      }
    }
    throw BtcException('The network did not answer${last is int ? ' ($last)' : ''}');
  }

  Future<dynamic> _get(String path) async {
    final r = await _request(path);
    if (r.statusCode != 200) throw BtcException('The network did not answer (${r.statusCode})');
    return jsonDecode(r.body);
  }

  Future<bool> _used(String address) async {
    final j = await _get('/address/$address') as Map;
    final c = j['chain_stats'] as Map, m = j['mempool_stats'] as Map;
    return ((c['tx_count'] as int?) ?? 0) + ((m['tx_count'] as int?) ?? 0) > 0;
  }

  /// Looks at the wallet's addresses, finds the money and the history.
  Future<void> refresh() async {
    if (!_k.hasWallet) return;
    if (_forNet != _net.toString()) {
      _where.clear();
      _forNet = _net.toString();
      _scanned = false;
    }
    state.value = state.value.copyWith(loading: true, clearError: true);
    try {
      final used = <String>[];
      var receive = '';
      _usedReceive.clear();
      final firstWanted = selected; // never hand out an address before this one
      for (final chain in [0, 1]) {
        var i = 0, misses = 0;
        final look = _scanned ? 2 : gap;
        // Go at least as far as the addresses the person has created.
        final floor = chain == 0 ? (count > firstWanted + 1 ? count : firstWanted + 1) : 0;
        while ((i < floor || misses < look) && i < 200) {
          final a = _addr(chain, i);
          _where[a] = (chain: chain, index: i);
          if (await _used(a)) {
            used.add(a);
            if (chain == 0) _usedReceive.add(i);
            misses = 0;
          } else {
            if (chain == 0 && receive.isEmpty && i >= firstWanted && !hidden.contains(i)) receive = a;
            if (chain == 1 && misses == 0) _nextChange = i; // first unused change address after a used one
            misses++;
          }
          i++;
        }
      }
      if (receive.isEmpty) receive = _addr(0, 0);

      _utxos.clear();
      var confirmed = 0, pending = 0;
      final txs = <String, BtcTx>{};
      for (final a in used) {
        final u = await _get('/address/$a/utxo') as List;
        for (final e in u) {
          final value = (e['value'] as num).toInt();
          final ok = (e['status'] as Map)['confirmed'] == true;
          ok ? confirmed += value : pending += value;
          _utxos.add(_utxo(a, e['txid'] as String, e['vout'] as int, value));
        }
      }
      final mine = {...used};
      for (final a in used) {
        final list = await _get('/address/$a/txs') as List;
        for (final t in list) {
          final id = t['txid'] as String;
          if (txs.containsKey(id)) continue;
          var delta = 0;
          for (final o in (t['vout'] as List)) {
            if (mine.contains(o['scriptpubkey_address'])) delta += (o['value'] as num).toInt();
          }
          for (final v in (t['vin'] as List)) {
            final p = v['prevout'] as Map?;
            if (p != null && mine.contains(p['scriptpubkey_address'])) delta -= (p['value'] as num).toInt();
          }
          final st = t['status'] as Map;
          txs[id] = BtcTx(id, delta, st['confirmed'] == true,
              st['block_time'] == null ? null : DateTime.fromMillisecondsSinceEpoch((st['block_time'] as int) * 1000));
        }
      }
      final sorted = txs.values.toList()
        ..sort((a, b) => (b.time ?? DateTime.now()).compareTo(a.time ?? DateTime.now()));
      _scanned = true;
      final warn = await _crossCheck(used, confirmed + pending);
      state.value = BtcState(confirmed: confirmed, pending: pending, txs: sorted, receiveAddress: receive, warning: warn);
    } catch (e) {
      state.value = state.value.copyWith(loading: false, error: e is BtcException ? e.message : 'Could not reach the network');
    }
  }

  UtxoWithAddress _utxo(String address, String txid, int vout, int value) {
    final loc = _where[address]!;
    final key = _k.btcKey(loc.chain, loc.index);
    final pub = key.getPublic();
    return UtxoWithAddress(
      utxo: BitcoinUtxo(txHash: txid, value: BigInt.from(value), vout: vout, scriptType: SegwitAddressType.p2wpkh, blockHeight: 0),
      ownerDetails: UtxoAddressDetails(publicKey: pub.toHex(), address: pub.toSegwitAddress()),
    );
  }

  Future<BtcFees> fees() async {
    int g(num? v, int d) => (v?.ceil() ?? d).clamp(1, 5000);
    try {
      final j = await _get('/v1/fees/recommended') as Map;
      return BtcFees(g(j['hourFee'] as num?, 2), g(j['halfHourFee'] as num?, 5), g(j['fastestFee'] as num?, 10));
    } catch (_) {}
    try {
      final j = await _get('/fee-estimates') as Map;
      return BtcFees(g(j['6'] as num?, 2), g(j['3'] as num?, 5), g(j['1'] as num?, 10));
    } catch (_) {
      return const BtcFees(2, 5, 10);
    }
  }

  // ── Addresses ─────────────────────────────────────────────────────────────

  /// Reads any Bitcoin address for the current network, or null.
  BitcoinBaseAddress? parseAddress(String raw) {
    final a = raw.trim();
    final tries = <BitcoinBaseAddress Function()>[
      () => P2wpkhAddress.fromAddress(address: a, network: _net),
      () => P2trAddress.fromAddress(address: a, network: _net),
      () => P2wshAddress.fromAddress(address: a, network: _net),
      () => P2pkhAddress.fromAddress(address: a, network: _net),
      () => P2shAddress.fromAddress(address: a, network: _net),
    ];
    for (final t in tries) {
      try {
        return t();
      } catch (_) {}
    }
    return null;
  }

  // ── Sending ───────────────────────────────────────────────────────────────

  /// Virtual size of a payment from this wallet's own (native segwit)
  /// inputs. [toBytes] is the size of the payee's output, which depends on
  /// their kind of address (taproot and script outputs are bigger); a change
  /// output back to this wallet is 31.
  static int _vsize(int inputs, {required int toBytes, bool change = false}) => 11 + 68 * inputs + toBytes + (change ? 31 : 0);

  /// Bytes of an output paying [to].
  int _outBytes(String to) {
    final a = parseAddress(to);
    if (a is P2trAddress || a is P2wshAddress) return 43;
    if (a is P2pkhAddress) return 34;
    if (a is P2shAddress) return 32;
    return 31;
  }

  /// Works out inputs and fee for sending [sats] (or everything when [all]).
  Future<BtcSendPlan> plan(String to, int sats, int satPerVb, {bool all = false}) async {
    if (parseAddress(to) == null) throw const BtcException('That is not a Bitcoin address for this network');
    if (_utxos.isEmpty) await refresh();
    final pool = [..._utxos]..sort((a, b) => b.utxo.value.compareTo(a.utxo.value));
    if (pool.isEmpty) throw const BtcException('Nothing to send yet');
    final outBytes = _outBytes(to);
    if (all) {
      final sum = pool.fold<int>(0, (s, u) => s + u.utxo.value.toInt());
      final fee = _vsize(pool.length, toBytes: outBytes) * satPerVb;
      if (sum - fee < dust) throw const BtcException('Not enough to cover the fee');
      return BtcSendPlan(to: to, sats: sum - fee, fee: fee, all: true, satPerVb: satPerVb, inputs: pool);
    }
    if (sats < dust) throw const BtcException('That amount is too small to send');
    final picked = <UtxoWithAddress>[];
    var sum = 0;
    for (final u in pool) {
      picked.add(u);
      sum += u.utxo.value.toInt();
      final feeTwo = _vsize(picked.length, toBytes: outBytes, change: true) * satPerVb;
      final feeOne = _vsize(picked.length, toBytes: outBytes) * satPerVb;
      if (sum >= sats + feeTwo) {
        final change = sum - sats - feeTwo;
        if (change >= dust) {
          return _checked(BtcSendPlan(to: to, sats: sats, fee: feeTwo, all: false, satPerVb: satPerVb, inputs: picked, change: (chain: 1, index: _nextChange)));
        }
        // too small for a change output: it goes to the miner
        return _checked(BtcSendPlan(to: to, sats: sats, fee: sum - sats, all: false, satPerVb: satPerVb, inputs: picked));
      }
      // Enough without a change output (what is left over is under the dust
      // limit, so it goes to the fee).
      if (sum >= sats + feeOne && sum - sats - feeOne < dust) {
        return _checked(BtcSendPlan(to: to, sats: sats, fee: sum - sats, all: false, satPerVb: satPerVb, inputs: picked));
      }
    }
    throw const BtcException('Not enough Bitcoin (the fee is included)');
  }

  /// A fee bigger than the payment itself is almost always a mistake.
  BtcSendPlan _checked(BtcSendPlan p) {
    if (p.fee > p.sats) throw const BtcException('The fee would be more than the amount. Try a lower fee or a bigger amount');
    return p;
  }

  /// The most that can be sent at this fee: everything, minus the fee.
  Future<int> maxSendable(int satPerVb, {String? to}) async {
    if (_utxos.isEmpty) await refresh();
    if (_utxos.isEmpty) return 0;
    final sum = _utxos.fold<int>(0, (s, u) => s + u.utxo.value.toInt());
    final fee = _vsize(_utxos.length, toBytes: to == null ? 43 : _outBytes(to)) * satPerVb;
    return sum - fee > 0 ? sum - fee : 0;
  }

  /// Builds and signs the payment; returns the raw transaction in hex.
  String buildRaw(BtcSendPlan p) {
    final outputs = <BitcoinOutput>[
      BitcoinOutput(address: parseAddress(p.to)!, value: BigInt.from(p.sats)),
    ];
    if (p.change != null) {
      final c = _k.btcKey(p.change!.chain, p.change!.index).getPublic().toSegwitAddress();
      final inSum = p.inputs.fold<int>(0, (s, u) => s + u.utxo.value.toInt());
      outputs.add(BitcoinOutput(address: c, value: BigInt.from(inSum - p.sats - p.fee)));
    }
    final byPub = <String, ECPrivate>{
      for (final e in _where.entries)
        _k.btcKey(e.value.chain, e.value.index).getPublic().toHex(): _k.btcKey(e.value.chain, e.value.index),
    };
    final builder = BitcoinTransactionBuilder(
      outPuts: outputs,
      fee: BigInt.from(p.fee),
      network: _net,
      utxos: p.inputs,
      enableRBF: true,
    );
    final tx = builder.buildTransaction((digest, utxo, publicKey, sighash) {
      final key = byPub[publicKey];
      if (key == null) throw const BtcException('Key not found');
      return key.signECDSA(digest, sighash: sighash);
    });
    _lastTxId = tx.txId();
    return tx.serialize();
  }

  /// Signs and sends. Returns the transaction id.
  Future<String> send(BtcSendPlan p) async {
    final id = await _broadcast(buildRaw(p));
    // Change went to this address: the next payment uses a fresh one.
    if (p.change != null && p.change!.index >= _nextChange) _nextChange = p.change!.index + 1;
    unawaited(ActivityLog.instance.add(Coin.btc, id, BigInt.from(p.sats), incoming: false));
    unawaited(refresh());
    return id;
  }

  /// For tests: pretend the wallet holds these coins.
  @visibleForTesting
  void debugSetCoins(List<({int chain, int index, String txid, int vout, int sats})> coins) {
    _utxos.clear();
    for (final c in coins) {
      final a = _addr(c.chain, c.index);
      _where[a] = (chain: c.chain, index: c.index);
      _utxos.add(_utxo(a, c.txid, c.vout, c.sats));
    }
  }

  String? _lastTxId;

  /// Sends a signed payment. The id is worked out here from the payment
  /// itself, never taken on a server's word.
  Future<String> _broadcast(String hex, {String? txid}) async {
    final mine = txid ?? _lastTxId;
    final r = await _request('/tx', post: hex);
    if (r.statusCode != 200) {
      final m = r.body.toLowerCase();
      // Sent already (by an earlier try that timed out): that's fine.
      if (mine != null && (m.contains('already in block chain') || m.contains('txn-already-known') || m.contains('already known'))) return mine;
      if (m.contains('insufficient') || m.contains('fee')) throw const BtcException('The fee was too low for the network');
      throw const BtcException('The network refused the payment');
    }
    final said = r.body.trim();
    if (mine != null && said != mine) throw const BtcException('The server gave a wrong answer. Check the payment on the explorer before trying again');
    return mine ?? said;
  }

  /// Has this transaction been mined?
  Future<bool> isConfirmed(String txid) async {
    try {
      final j = await _get('/tx/$txid/status') as Map;
      return j['confirmed'] == true;
    } catch (_) {
      return false;
    }
  }

  // ── Any public address (watching, no keys) ───────────────────────────────

  /// Balance and recent activity of any Bitcoin address.
  Future<({int total, List<BtcTx> txs})> lookupAddress(String address) async {
    final j = await _get('/address/$address') as Map;
    int net(Map m) => ((m['funded_txo_sum'] as num?)?.toInt() ?? 0) - ((m['spent_txo_sum'] as num?)?.toInt() ?? 0);
    final total = net(j['chain_stats'] as Map) + net(j['mempool_stats'] as Map);
    final list = await _get('/address/$address/txs') as List;
    final txs = <BtcTx>[];
    for (final t in list) {
      var delta = 0;
      for (final o in (t['vout'] as List)) {
        if (o['scriptpubkey_address'] == address) delta += (o['value'] as num).toInt();
      }
      for (final v in (t['vin'] as List)) {
        final p = v['prevout'] as Map?;
        if (p != null && p['scriptpubkey_address'] == address) delta -= (p['value'] as num).toInt();
      }
      final st = t['status'] as Map;
      txs.add(BtcTx(t['txid'] as String, delta, st['confirmed'] == true, st['block_time'] == null ? null : DateTime.fromMillisecondsSinceEpoch((st['block_time'] as int) * 1000)));
    }
    return (total: total, txs: txs);
  }

  // ── Paper wallet ──────────────────────────────────────────────────────────

  /// Finds the money held by a private key from a paper wallet.
  Future<({List<UtxoWithAddress> inputs, int sats, ECPrivate key})> findPaper(String wif) async {
    final ECPrivate key;
    try {
      key = ECPrivate.fromWif(wif.trim(), netVersion: _net.wifNetVer);
    } catch (_) {
      throw const BtcException('That is not a valid private key for this network');
    }
    final pub = key.getPublic();
    final found = <UtxoWithAddress>[];
    Future<void> look(BitcoinBaseAddress addr, BitcoinAddressType type, String pubHex) async {
      final a = addr.toAddress(_net);
      final list = await _get('/address/$a/utxo') as List;
      for (final e in list) {
        found.add(UtxoWithAddress(
          utxo: BitcoinUtxo(txHash: e['txid'] as String, value: BigInt.from((e['value'] as num).toInt()), vout: e['vout'] as int, scriptType: type, blockHeight: 0),
          ownerDetails: UtxoAddressDetails(publicKey: pubHex, address: addr),
        ));
      }
    }
    final comp = pub.toHex();
    final uncomp = pub.toHex(mode: PublicKeyType.uncompressed);
    try {
      await look(pub.toAddress(), P2pkhAddressType.p2pkh, comp);
      await look(pub.toAddress(mode: PublicKeyType.uncompressed), P2pkhAddressType.p2pkh, uncomp);
      await look(pub.toSegwitAddress(), SegwitAddressType.p2wpkh, comp);
      await look(pub.toP2wpkhInP2sh(), P2shAddressType.p2wpkhInP2sh, comp);
    } catch (_) {
      throw const BtcException('Could not reach the network');
    }
    final sats = found.fold<int>(0, (s, u) => s + u.utxo.value.toInt());
    return (inputs: found, sats: sats, key: key);
  }

  /// Moves everything on the paper wallet into this wallet. Returns the txid.
  Future<String> sweepPaper(List<UtxoWithAddress> inputs, ECPrivate key, int satPerVb) async {
    if (inputs.isEmpty) throw const BtcException('That key holds no Bitcoin');
    final sum = inputs.fold<int>(0, (s, u) => s + u.utxo.value.toInt());
    final dest = await _freshReceive();
    final est = BitcoinTransactionBuilder.estimateTransactionSize(
      utxos: inputs,
      outputs: [BitcoinOutput(address: dest, value: BigInt.from(sum))],
      network: _net,
      enableRBF: true,
    );
    final fee = est * satPerVb;
    if (sum - fee < dust) throw const BtcException('Too little on this key to cover the fee');
    final builder = BitcoinTransactionBuilder(
      outPuts: [BitcoinOutput(address: dest, value: BigInt.from(sum - fee))],
      fee: BigInt.from(fee),
      network: _net,
      utxos: inputs,
      enableRBF: true,
    );
    final tx = builder.buildTransaction((digest, utxo, publicKey, sighash) => key.signECDSA(digest, sighash: sighash));
    final id = await _broadcast(tx.serialize(), txid: tx.txId());
    unawaited(ActivityLog.instance.add(Coin.btc, id, BigInt.from(sum - fee), incoming: true));
    unawaited(refresh());
    return id;
  }

  Future<P2wpkhAddress> _freshReceive() async {
    if (state.value.receiveAddress.isEmpty) await refresh();
    final a = state.value.receiveAddress.isEmpty ? _addr(0, 0) : state.value.receiveAddress;
    return P2wpkhAddress.fromAddress(address: a, network: _net);
  }

  /// Asks a second server about the same addresses and compares totals.
  Future<String?> _crossCheck(List<String> used, int total) async {
    final servers = ChainServers.instance.active(Coin.btc, _real);
    if (servers.length < 2 || used.isEmpty) return null;
    // Whichever server answered first is probably servers.first; ask another one.
    final other = servers[1];
    try {
      var sum = 0;
      for (final a in used.take(12)) {
        final r = await _on(other, '/address/$a/utxo');
        if (r.statusCode != 200) return null;
        for (final e in jsonDecode(r.body) as List) {
          sum += (e['value'] as num).toInt();
        }
      }
      if (used.length <= 12 && sum != total) return 'Servers disagree about your balance';
    } catch (_) {}
    return null;
  }

  Future<String> _text(ChainServer s, String path) async {
    final r = await _on(s, path);
    if (r.statusCode != 200) throw const BtcException('no answer');
    return r.body.trim();
  }

  /// Proves [txid] is inside a mined block by recomputing its path to the
  /// block's merkle root, using a header fetched from a different server and
  /// checked for real work. Returns the number of confirmations, or 0.
  Future<int> verifyInclusion(String txid) async {
    final servers = ChainServers.instance.active(Coin.btc, _real, limit: 3);
    if (servers.isEmpty) return 0;
    final a = servers[0];
    final b = servers.length > 1 ? servers[1] : servers[0];
    final c = servers.length > 2 ? servers[2] : b;
    try {
      final proof = jsonDecode(await _text(a, '/tx/$txid/merkle-proof')) as Map;
      final height = (proof['block_height'] as num).toInt();
      final siblings = [for (final x in proof['merkle'] as List) x as String];
      final pos = (proof['pos'] as num).toInt();

      final hash = await _text(b, '/block-height/$height');
      final header = BtcProof.parseHeader(await _text(b, '/block/$hash/header'));
      if (header == null || header.hash != hash || !BtcProof.hasWork(header.hash, header.bits)) return 0;
      if (BtcProof.merkleRoot(txid, siblings, pos) != header.merkleRoot) return 0;

      // The chain tip, from another server, must be close and on similar difficulty.
      final tipHeight = int.parse(await _text(c, '/blocks/tip/height'));
      final tipHash = await _text(c, '/blocks/tip/hash');
      final tip = BtcProof.parseHeader(await _text(c, '/block/$tipHash/header'));
      if (tip == null || !BtcProof.hasWork(tip.hash, tip.bits)) return 0;
      if (!BtcProof.similarDifficulty(header.bits, tip.bits)) return 0;
      final depth = tipHeight - height + 1;
      return depth < 1 ? 0 : depth;
    } catch (_) {
      return 0;
    }
  }

  /// Does this payment send at least [sats] to [address], and is it proven mined?
  /// With several servers chosen, they must all agree on what the payment pays.
  Future<({bool found, bool confirmed})> txPays(String txid, String address, int sats) async {
    final servers = ChainServers.instance.active(Coin.btc, _real);
    var answers = 0;
    var allPay = true;
    var confirmed = true;
    for (final srv in servers) {
      try {
        final r = await _on(srv, '/tx/$txid');
        if (r.statusCode != 200) continue;
        final j = jsonDecode(r.body) as Map;
        var sum = 0;
        for (final o in (j['vout'] as List)) {
          if (o['scriptpubkey_address'] == address) sum += (o['value'] as num).toInt();
        }
        answers++;
        if (sum < sats) allPay = false;
        if ((j['status'] as Map)['confirmed'] != true) confirmed = false;
      } catch (_) {}
    }
    if (answers == 0 || !allPay) return (found: false, confirmed: false);
    // "Confirmed" needs the cryptographic check, not just a server's word.
    final proven = confirmed ? await verifyInclusion(txid) >= 1 : false;
    return (found: true, confirmed: proven);
  }

  /// Is [address] one of this wallet's own?
  bool owns(String address) => _where.containsKey(address) || address == receiveAddress;

  /// A receiving address nobody has paid yet.
  String get receiveAddress => state.value.receiveAddress.isEmpty ? (_k.hasWallet ? _addr(0, selected) : '') : state.value.receiveAddress;
}
