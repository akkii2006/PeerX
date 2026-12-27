import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import '../../data/db/database.dart';
import '../identity/identity_service.dart';
import '../relay/relay_service.dart';
import '../settings/settings_service.dart';
import 'activity_log.dart';
import 'btc_wallet.dart';
import 'chain_servers.dart';
import 'eth_wallet.dart';
import 'pay_protocol.dart';
import 'rates.dart';
import 'wallet_keys.dart';

/// The glue between the wallet and the chat: who accepts payments, request
/// and payment cards, and checking on the network that money really moved.
class WalletService extends ChangeNotifier {
  WalletService._();
  static final WalletService instance = WalletService._();

  static const _kShareBtc = 'wallet_share_btc';
  static const _kShareEth = 'wallet_share_eth';
  static const _kPeers = 'wallet_peers';
  static const _kWatch = 'wallet_watch';
  static const _kSentInfo = 'wallet_info_sent';

  final _peers = <String, WalletInfo>{};
  final _sentInfo = <String, String>{};
  final _watch = <Map<String, dynamic>>[];
  Timer? _timer;
  Timer? _health;
  Timer? _debounce;
  String _lastReceive = '';

  WalletKeys get keys => WalletKeys.instance;
  bool get hasWallet => keys.hasWallet;
  bool get real => keys.isReal;

  Future<void> init() async {
    await keys.load();
    Rates.instance.load();
    final s = SettingsService();
    try {
      final raw = s.rawString(_kPeers);
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((k, v) {
          final i = WalletInfo.fromJson(v);
          if (i != null) _peers[k as String] = i;
        });
      }
      final w = s.rawString(_kWatch);
      if (w != null) _watch.addAll((jsonDecode(w) as List).map((e) => Map<String, dynamic>.from(e as Map)));
      final gu = s.rawString(_kGaveUp);
      if (gu != null) _gaveUp.addAll((jsonDecode(gu) as List).whereType<String>());
      final si = s.rawString(_kSentInfo);
      if (si != null) (jsonDecode(si) as Map).forEach((k, v) => _sentInfo[k as String] = v as String);
    } catch (_) {}
    // "Share how much I hold" was removed in build 85: what it kept goes.
    for (final k in const ['wallet_bal_share', 'wallet_peer_bal', 'wallet_bal_sent', 'wallet_bal_to']) {
      if (s.rawString(k) != null) unawaited(s.remove(k));
    }
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) => _tick());
    // Every half hour, look at which servers are working; broken ones get
    // skipped and come back on their own when they answer again.
    _health ??= Timer.periodic(const Duration(minutes: 30), (_) {
      if (!hasWallet) return;
      unawaited(ChainServers.instance.checkAll(Coin.btc, real));
      unawaited(ChainServers.instance.checkAll(Coin.eth, real));
    });
    BtcWallet.instance.state.addListener(_btcChanged);
    if (hasWallet) {
      unawaited(BtcWallet.instance.refresh());
      unawaited(EthWallet.instance.refresh());
    }
    unawaited(recheckStuckCards(force: true));
  }

  // ── Who accepts payments ──────────────────────────────────────────────────

  bool shares(Coin c) => SettingsService().rawString(c == Coin.btc ? _kShareBtc : _kShareEth) == 'on';

  Future<void> setShares(Coin c, bool on) async {
    await SettingsService().putString(c == Coin.btc ? _kShareBtc : _kShareEth, on ? 'on' : 'off');
    notifyListeners();
    _scheduleSend(clear: true);
  }

  WalletInfo get myInfo {
    final b = hasWallet && shares(Coin.btc);
    final e = hasWallet && shares(Coin.eth);
    return WalletInfo(
      on: b || e,
      real: real,
      btc: b ? BtcWallet.instance.receiveAddress : null,
      eth: e ? EthWallet.instance.address : null,
    );
  }

  void _btcChanged() {
    final a = BtcWallet.instance.state.value.receiveAddress;
    if (a.isNotEmpty && a != _lastReceive) {
      _lastReceive = a;
      if (shares(Coin.btc)) _scheduleSend(clear: true); // the old address was used: give out the new one
    }
  }

  void _scheduleSend({bool clear = false}) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () {
      if (clear) _sentInfo.clear();
      unawaited(sendInfoToAll());
    });
  }

  Future<void> sendInfoToAll() async {
    final contacts = await database.contactsDao.getHandshakeContacts();
    for (final c in contacts) {
      if (c.status == 'blocked' || c.status == 'removed' || c.publicKey == c.deviceId) continue;
      await _sendInfo(c.deviceId);
    }
  }

  Future<void> maybeSend(String peerId) async {
    final stamp = jsonEncode(myInfo.toJson());
    if (_sentInfo[peerId] == stamp) return;
    // Nothing to tell someone who never heard we were on.
    if (!myInfo.on && !_sentInfo.containsKey(peerId)) return;
    final c = await database.contactsDao.getContact(peerId);
    if (c == null || c.status == 'blocked' || c.status == 'removed' || c.publicKey == c.deviceId) return;
    await _sendInfo(peerId);
  }

  Future<void> _sendInfo(String peerId) async {
    final info = myInfo;
    final stamp = jsonEncode(info.toJson());
    if (_sentInfo[peerId] == stamp) return;
    if (!info.on && !_sentInfo.containsKey(peerId)) return;
    if (!await RelayService().sendProfileNote(peerId, walletSignal(info))) return;
    // A note left for someone offline can be replaced by a newer quiet note
    // before they see it, so only count it as delivered if they were online.
    // Otherwise it is sent again the moment they come online or write.
    if (!RelayService().isOnline(peerId)) return;
    _sentInfo[peerId] = stamp;
    await SettingsService().putString(_kSentInfo, jsonEncode(_sentInfo));
  }

  /// A contact told us whether they accept payments.
  Future<void> receiveInfo(String from, WalletInfo info) async {
    final c = await database.contactsDao.getContact(from);
    if (c == null || c.status == 'blocked' || c.status == 'removed') return;
    _peers[from] = info;
    await SettingsService().putString(_kPeers, jsonEncode({for (final e in _peers.entries) e.key: e.value.toJson()}));
    notifyListeners();
  }

  WalletInfo? infoOf(String peerId) => _peers[peerId];

  /// Coins I can pay [peerId] in: they accept it, we're on the same network.
  List<Coin> payableCoins(String peerId) {
    final i = _peers[peerId];
    if (!hasWallet || i == null || !i.on || i.real != real) return const [];
    return [for (final c in Coin.values) if (i.addressFor(c) != null) c];
  }

  /// Show Pay and Request in a chat only when they have the money feature on.
  bool chatShowsMoney(String peerId) => payableCoins(peerId).isNotEmpty;

  // ── Cards ─────────────────────────────────────────────────────────────────

  Future<String?> _postCard(String peerId, PayCard card) async {
    final text = payMessage(card);
    final id = await RelayService().sendEncryptedText(peerId, text);
    if (id == null) return null;
    await database.messagesDao.insertMessage(MessagesCompanion(
      conversationId: Value(peerId),
      fromId: Value(IdentityService().deviceId),
      ciphertext: const Value(''),
      plaintext: Value(text),
      sentAt: Value(DateTime.now().millisecondsSinceEpoch),
      delivered: const Value(false),
      read: const Value(true),
      messageId: Value(id),
      isQueued: const Value(false),
    ));
    return id;
  }

  /// Asks [peerId] for [amount] (sats or wei).
  Future<bool> sendRequest(String peerId, Coin coin, BigInt amount, String note) async {
    if (coin == Coin.btc && BtcWallet.instance.state.value.receiveAddress.isEmpty) {
      await BtcWallet.instance.refresh();
    }
    final address = coin == Coin.btc ? BtcWallet.instance.receiveAddress : EthWallet.instance.address;
    if (address.isEmpty) return false;
    final id = await _postCard(peerId, PayCard(kind: PayKind.request, coin: coin, amount: amount, address: address, real: real, note: note));
    return id != null;
  }

  /// After the money has been sent: tell the other person and keep an eye on
  /// the network until it is mined. [requestId] is set when paying a request.
  Future<void> afterPaid({
    required String peerId,
    required Coin coin,
    required BigInt amount,
    required String address,
    required String tx,
    String note = '',
    String? requestId,
  }) async {
    String? cardId = requestId;
    if (requestId != null) {
      final msg = await database.messagesDao.getByMessageId(requestId);
      final card = parsePay(msg?.plaintext);
      if (card != null) {
        await database.messagesDao.savePlaintext(requestId, payMessage(card.copyWith(status: PayStatus.sent, tx: tx)));
      }
      await RelayService().sendEncryptedText(peerId, payAnswerSignal(requestId, PayStatus.sent, tx: tx));
    } else {
      cardId = await _postCard(
        peerId,
        PayCard(kind: PayKind.payment, coin: coin, amount: amount, address: address, real: real, note: note, status: PayStatus.sent, tx: tx),
      );
    }
    if (cardId != null) _addWatch(cardId, coin, amount, address, tx);
  }

  Future<void> declineRequest(String peerId, String requestId) async {
    final msg = await database.messagesDao.getByMessageId(requestId);
    final card = parsePay(msg?.plaintext);
    if (msg == null || card == null || msg.fromId != peerId || card.kind != PayKind.request || card.status != PayStatus.open) return;
    await database.messagesDao.savePlaintext(requestId, payMessage(card.copyWith(status: PayStatus.declined)));
    await RelayService().sendEncryptedText(peerId, payAnswerSignal(requestId, PayStatus.declined));
  }

  /// The payer answered a request I sent.
  Future<void> receiveAnswer(String from, String requestId, PayStatus status, String? tx) async {
    final msg = await database.messagesDao.getByMessageId(requestId);
    final card = parsePay(msg?.plaintext);
    // Only a request I sent, to this person, that is still open.
    if (msg == null || card == null || msg.conversationId != from || msg.fromId != IdentityService().deviceId) return;
    if (card.kind != PayKind.request || card.status == PayStatus.done) return;
    if (status == PayStatus.declined) {
      if (card.status == PayStatus.open) {
        await database.messagesDao.savePlaintext(requestId, payMessage(card.copyWith(status: PayStatus.declined)));
      }
      return;
    }
    if (tx == null) return;
    await database.messagesDao.savePlaintext(requestId, payMessage(card.copyWith(status: PayStatus.sent, tx: tx)));
    _addWatch(requestId, card.coin, card.amount, card.address, tx);
  }

  /// A new message arrived: if it is a payment to me, start checking it.
  Future<void> onIncomingMessage(String from, String messageId, String? plaintext) async {
    final card = parsePay(plaintext);
    if (card == null || card.kind != PayKind.payment || card.tx == null) return;
    var mine = card.coin == Coin.btc ? BtcWallet.instance.owns(card.address) : EthWallet.instance.owns(card.address);
    if (!mine && card.coin == Coin.btc && hasWallet) {
      await BtcWallet.instance.refresh(); // the payment may have just created this address's history
      mine = BtcWallet.instance.owns(card.address);
    }
    if (!mine || card.real != real) return;
    _addWatch(messageId, card.coin, card.amount, card.address, card.tx!);
  }

  // ── Checking the network ──────────────────────────────────────────────────

  void _addWatch(String messageId, Coin coin, BigInt amount, String address, String tx) {
    // Keep the original start time, so looking again doesn't restart the day.
    final started = _watch.where((w) => w['m'] == messageId).map((w) => w['t'] as int).firstOrNull ?? DateTime.now().millisecondsSinceEpoch;
    _watch.removeWhere((w) => w['m'] == messageId);
    _watch.add({'m': messageId, 'c': coin.name, 'a': amount.toString(), 'ad': address, 'tx': tx, 't': started});
    unawaited(_saveWatch());
    unawaited(_tick());
  }

  Future<void> _saveWatch() => SettingsService().putString(_kWatch, jsonEncode(_watch));

  bool _ticking = false;

  /// A payment is looked for on the network for this long before giving up.
  static const _giveUpAfter = Duration(days: 1);
  static const _kGaveUp = 'wallet_gave_up';

  /// Cards given up on: the rescan leaves them alone (press and hold on the
  /// card still checks again).
  final _gaveUp = <String>{};

  Future<void> _saveGaveUp() async {
    final list = _gaveUp.toList();
    if (list.length > 500) list.removeRange(0, list.length - 500);
    await SettingsService().putString(_kGaveUp, jsonEncode(list));
  }

  Future<void> _tick() async {
    if (_ticking || _watch.isEmpty) return;
    _ticking = true;
    try {
      for (final w in List.of(_watch)) {
        final coin = Coin.values.firstWhere((c) => c.name == w['c']);
        final amount = BigInt.parse(w['a'] as String);
        final r = await _lookUp(coin, w['tx'] as String, w['ad'] as String, amount);
        if (r.found && r.confirmed) {
          await _finishCard(w['m'] as String, coin, amount, w['tx'] as String);
          _watch.remove(w);
        } else if (!r.found && DateTime.now().millisecondsSinceEpoch - (w['t'] as int) > _giveUpAfter.inMilliseconds) {
          _watch.remove(w); // never showed up in a day; leave the card as "sent"
          _gaveUp.add(w['m'] as String);
          await _saveGaveUp();
        }
      }
      await _saveWatch();
    } finally {
      _ticking = false;
    }
  }

  Future<({bool found, bool confirmed})> _lookUp(Coin coin, String tx, String address, BigInt amount) =>
      coin == Coin.btc
          ? BtcWallet.instance.txPays(tx, address, amount.toInt())
          : EthWallet.instance.txPays(tx, address, amount);

  /// The payment is mined: mark the card done and note it in the activity.
  Future<void> _finishCard(String messageId, Coin coin, BigInt amount, String tx) async {
    final msg = await database.messagesDao.getByMessageId(messageId);
    final card = parsePay(msg?.plaintext);
    if (card != null && msg != null) {
      await database.messagesDao.savePlaintext(messageId, payMessage(card.copyWith(status: PayStatus.done)));
      // The person who gets the money sees it in their activity at once.
      final iSent = msg.fromId == IdentityService().deviceId;
      final iAmPayee = card.kind == PayKind.request ? iSent : !iSent;
      if (iAmPayee) await ActivityLog.instance.add(coin, tx, amount, incoming: true);
    }
    if (hasWallet) {
      unawaited(coin == Coin.btc ? BtcWallet.instance.refresh() : EthWallet.instance.refresh());
    }
  }

  /// Press and hold on a card: look at the network right now. Returns a short
  /// message to show.
  Future<String> checkCard(String messageId) async {
    final msg = await database.messagesDao.getByMessageId(messageId);
    final card = parsePay(msg?.plaintext);
    if (msg == null || card == null) return 'Could not check';
    if (card.status == PayStatus.done) return 'Already confirmed';
    final tx = card.tx;
    if (tx == null || tx.isEmpty) return 'No payment yet';
    try {
      final r = await _lookUp(card.coin, tx, card.address, card.amount);
      if (r.found && r.confirmed) {
        await _finishCard(messageId, card.coin, card.amount, tx);
        _watch.removeWhere((w) => w['m'] == messageId);
        await _saveWatch();
        return 'Confirmed';
      }
      // Keep looking in the background (for another day).
      _gaveUp.remove(messageId);
      if (!_watch.any((w) => w['m'] == messageId)) _addWatch(messageId, card.coin, card.amount, card.address, tx);
      return r.found ? 'Found, waiting for it to confirm' : 'Not found on the network yet';
    } catch (_) {
      return 'Could not reach the network';
    }
  }

  DateTime _lastScan = DateTime.fromMillisecondsSinceEpoch(0);

  /// Finds cards still saying "confirming" that nothing is watching (the app
  /// was closed for a while, or an old version gave up on them) and starts
  /// checking them again.
  Future<void> recheckStuckCards({bool force = false}) async {
    if (!force && DateTime.now().difference(_lastScan) < const Duration(minutes: 5)) return;
    _lastScan = DateTime.now();
    try {
      final ids = <String>[
        for (final c in await database.contactsDao.getHandshakeContacts()) c.deviceId,
        for (final g in await database.groupsDao.activeGroups()) g.id,
      ];
      for (final id in ids) {
        for (final m in await database.messagesDao.recentForBrowsing(id, limit: 200)) {
          final card = parsePay(m.plaintext);
          if (card == null || card.status != PayStatus.sent || card.tx == null || card.real != real) continue;
          if (_watch.any((w) => w['m'] == m.messageId) || _gaveUp.contains(m.messageId)) continue;
          _addWatch(m.messageId, card.coin, card.amount, card.address, card.tx!);
        }
      }
    } catch (_) {}
  }

  /// Lets screens refresh after the wallet is created or restored.
  void notifyListeners2() => notifyListeners();

  /// Fresh look at the network (called when the Money page or a chat opens).
  Future<void> poke() async {
    await recheckStuckCards();
    await _tick();
  }

  /// Forgets what was shared and learned (used when this phone takes over a new ID).
  Future<void> removeWalletShares() async {
    _peers.clear();
    _sentInfo.clear();
    await SettingsService().putString(_kPeers, '{}');
    await SettingsService().putString(_kSentInfo, '{}');
    notifyListeners();
  }

  /// Removes the wallet from this phone and stops sharing.
  Future<void> removeWallet() async {
    await setShares(Coin.btc, false);
    await setShares(Coin.eth, false);
    await keys.wipe();
    BtcWallet.instance.state.value = const BtcState();
    EthWallet.instance.state.value = EthState(balance: BigInt.zero);
    notifyListeners();
  }
}
