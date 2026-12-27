import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/wallet/btc_wallet.dart';
import '../../core/wallet/eth_wallet.dart';
import '../../core/wallet/rates.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import 'receive_sheet.dart';
import 'wallet_widgets.dart';

/// More receiving addresses, all made from the same recovery phrase.
class AddressesPage extends StatefulWidget {
  final Coin coin;
  const AddressesPage({super.key, required this.coin});

  @override
  State<AddressesPage> createState() => _AddressesPageState();
}

class _AddressesPageState extends State<AddressesPage> {
  Coin get _coin => widget.coin;

  @override
  void initState() {
    super.initState();
    BtcWallet.instance.state.addListener(_changed);
    EthWallet.instance.state.addListener(_changed);
  }

  @override
  void dispose() {
    BtcWallet.instance.state.removeListener(_changed);
    EthWallet.instance.state.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  List<({int index, String address, bool used, bool current, String? note})> _rows() {
    if (_coin == Coin.btc) {
      final cur = BtcWallet.instance.receiveAddress;
      return [
        for (final a in BtcWallet.instance.receiveList())
          (index: a.index, address: a.address, used: a.used, current: a.address == cur, note: a.used ? 'Has received' : null),
      ];
    }
    final e = EthWallet.instance;
    final per = e.state.value.perAddress;
    return [
      for (final i in e.visibleIndexes)
        (index: i, address: e.addressAt(i), used: false, current: i == e.selected, note: i < per.length ? showAmount(Coin.eth, per[i], Rates.instance.showAs) : null),
    ];
  }

  Future<void> _new() async {
    Haptics.tick();
    if (_coin == Coin.btc) {
      await BtcWallet.instance.newAddress();
    } else {
      await EthWallet.instance.newAddress();
    }
    if (mounted) showToast(context, 'New address ready');
  }

  void _options(({int index, String address, bool used, bool current, String? note}) r) {
    showActions(context, title: 'Address ${r.index + 1}', message: shortAddress(r.address), actions: [
      PxAction('Show QR code', () => showReceive(context, _coin, address: r.address), icon: CupertinoIcons.qrcode),
      PxAction('Copy address', () {
        Clipboard.setData(ClipboardData(text: r.address));
        showToast(context, 'Address copied');
      }, icon: CupertinoIcons.doc_on_doc),
      PxAction('Delete address', () async {
        final yes = await showConfirm(context, title: 'Delete this address?', message: 'It is only removed from your list. The same address can come back from your recovery phrase.', confirm: 'Delete', destructive: true);
        if (!yes) return;
        final err = _coin == Coin.btc ? await BtcWallet.instance.deleteAddress(r.index) : await EthWallet.instance.deleteAddress(r.index);
        if (mounted) {
          if (err != null) {
            showToast(context, err);
          } else {
            setState(() {});
          }
        }
      }, icon: CupertinoIcons.trash, destructive: true),
      if (!r.current)
        PxAction('Use for receiving', () async {
          if (_coin == Coin.btc) {
            await BtcWallet.instance.select(r.index);
          } else {
            await EthWallet.instance.select(r.index);
          }
        }, icon: CupertinoIcons.checkmark_circle),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final rows = _rows();
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: PxTopBar(title: Text('${coinName(_coin)} addresses')),
      body: ListView(
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.xl, bottom: Space.xxxl),
        children: [
          PxSection(
            footer: _coin == Coin.btc ? 'All of them are in your balance.' : 'Each one has its own balance. All are in your total.',
            children: [
              for (final r in rows)
                PxRow(
                  leading: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: coinColor(_coin).withOpacity(0.15), shape: BoxShape.circle),
                    child: Text('${r.index + 1}', style: PxType.subhead.copyWith(color: coinColor(_coin), fontWeight: FontWeight.w700)),
                  ),
                  title: shortAddress(r.address),
                  subtitle: [if (r.current) 'In use', if (r.note != null) r.note!].join(' · ').isEmpty ? null : [if (r.current) 'In use', if (r.note != null) r.note!].join(' · '),
                  trailing: r.current ? Icon(CupertinoIcons.checkmark_alt, color: c.accent, size: 20) : null,
                  onTap: () => _options(r),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: PxButton('New address', icon: CupertinoIcons.add, onPressed: _new),
          ),
        ],
      ),
    );
  }
}
