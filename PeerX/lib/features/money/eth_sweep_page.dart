import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:web3dart/web3dart.dart' show EthPrivateKey;
import '../../core/wallet/eth_wallet.dart';
import '../../core/wallet/wallet_auth.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import 'qr_scan_page.dart';
import 'wallet_widgets.dart';

/// Moves all the Ether held by a paper wallet's private key into this wallet.
class EthSweepPage extends StatefulWidget {
  const EthSweepPage({super.key});

  @override
  State<EthSweepPage> createState() => _EthSweepPageState();
}

class _EthSweepPageState extends State<EthSweepPage> {
  final _key = TextEditingController();
  bool _busy = false;
  String? _error;
  EthPrivateKey? _priv;
  String? _addr;
  BigInt _balance = BigInt.zero;

  @override
  void dispose() {
    _key.clear();
    _key.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final raw = await Navigator.of(context).push<String>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const QrScanPage(hint: 'Scan the private key QR on the paper wallet')));
    if (raw != null && mounted) {
      _key.text = raw.trim();
      await _look();
    }
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null) {
      _key.text = d!.text!.trim();
      await _look();
    }
  }

  Future<void> _look() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _priv = null;
    });
    try {
      final r = await EthWallet.instance.findPaper(_key.text);
      if (!mounted) return;
      setState(() {
        _priv = r.key;
        _addr = r.address;
        _balance = r.balance;
        if (r.balance == BigInt.zero) _error = 'That key holds no Ether';
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _move() async {
    if (!await WalletAuth.confirm('Move the funds into your wallet')) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await EthWallet.instance.sweepPaper(_priv!, _balance);
      Haptics.success();
      _key.clear();
      if (!mounted) return;
      showToast(context, 'Moved into your wallet');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final found = _priv != null && _balance > BigInt.zero;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: const PxTopBar(title: Text('Paper wallet')),
      body: ListView(
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.xl, bottom: Space.xxxl),
        children: [
          PxSection(
            header: 'Private key',
            footer: 'Anyone who has seen this key can take the money, so move it now. Only Ether moves; tokens on it stay behind.',
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _key,
                      autocorrect: false,
                      enableSuggestions: false,
                      minLines: 1,
                      maxLines: 3,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _look(),
                      style: PxType.body.copyWith(color: c.label),
                      decoration: InputDecoration(border: InputBorder.none, hintText: '64 characters, 0-9 and a-f', hintStyle: PxType.body.copyWith(color: c.tertiaryLabel)),
                    ),
                  ),
                  PxIconButton(CupertinoIcons.doc_on_clipboard, onPressed: _paste),
                  PxIconButton(CupertinoIcons.qrcode_viewfinder, onPressed: _scan),
                ]),
              ),
            ],
          ),
          if (_priv == null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m),
              child: PxButton('Check balance', busy: _busy, onPressed: _busy || _key.text.trim().isEmpty ? null : _look),
            ),
          if (found) ...[
            PxSection(children: [
              PxRow(title: 'Address', value: shortAddress(_addr ?? '')),
              PxRow(title: 'On this key', value: '${EthWallet.toEth(_balance)} ETH'),
              const PxRow(title: 'Moves to', subtitle: 'Your Ethereum wallet'),
            ]),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m),
              child: PxButton('Move to my wallet', icon: CupertinoIcons.arrow_down_to_line, busy: _busy, onPressed: _busy ? null : _move),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.s),
              child: Text(_error!, style: PxType.subhead.copyWith(color: c.destructive)),
            ),
        ],
      ),
    );
  }
}
