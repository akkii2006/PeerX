import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/wallet/btc_wallet.dart';
import '../../core/wallet/eth_wallet.dart';
import '../../core/wallet/pay_uri.dart';
import '../../core/wallet/rates.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/overlays.dart';
import 'wallet_widgets.dart';

/// "Receive": a QR code and the address.
Future<void> showReceive(BuildContext context, Coin coin, {String? address}) {
  return showPxSheet<void>(context, builder: (ctx) => _ReceiveBody(coin: coin, address: address));
}

/// A QR for any payment link (used for requests, so other wallets can pay).
Future<void> showPayQr(BuildContext context, {required String title, required String uri, required String address, String? subtitle}) {
  return showPxSheet<void>(context, builder: (ctx) => _QrBody(title: title, uri: uri, address: address, subtitle: subtitle));
}

class _ReceiveBody extends StatelessWidget {
  final Coin coin;
  final String? address;
  const _ReceiveBody({required this.coin, this.address});

  @override
  Widget build(BuildContext context) {
    final address = this.address ?? (coin == Coin.btc ? BtcWallet.instance.receiveAddress : EthWallet.instance.address);
    final uri = coin == Coin.btc ? bitcoinUri(address) : ethereumUri(address, chainId: EthWallet.instance.chainId);
    return _QrBody(
      title: 'Receive ${coinName(coin)}',
      uri: uri,
      address: address,
    );
  }
}

class _QrBody extends StatelessWidget {
  final String title;
  final String uri;
  final String address;
  final String? subtitle;
  final String? faucet;
  const _QrBody({required this.title, required this.uri, required this.address, this.subtitle, this.faucet});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xl, Space.m, Space.xl, Space.xxl),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(title, style: PxType.title2.copyWith(color: c.label)),
        if (subtitle != null) ...[
          const SizedBox(height: Space.xs),
          Text(subtitle!, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
        ],
        const SizedBox(height: Space.xl),
        Container(
          padding: const EdgeInsets.all(Space.l),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Radii.card)),
          child: QrImageView(data: uri, size: 230, backgroundColor: Colors.white, eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black), dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black)),
        ),
        const SizedBox(height: Space.l),
        GestureDetector(
          onTap: () {
            Clipboard.setData(ClipboardData(text: address));
            Haptics.success();
            showToast(context, 'Address copied');
          },
          child: Text(address, textAlign: TextAlign.center, style: PxType.footnote.copyWith(color: c.secondaryLabel, fontFamily: 'Courier')),
        ),
        const SizedBox(height: Space.l),
        PxButton('Copy address', icon: CupertinoIcons.doc_on_doc, style: PxButtonStyle.tinted, onPressed: () {
          Clipboard.setData(ClipboardData(text: address));
          Haptics.success();
          showToast(context, 'Address copied');
        }),
        if (faucet != null) ...[
          const SizedBox(height: Space.s),
          PxButton('Get free test coins', icon: CupertinoIcons.gift, style: PxButtonStyle.plain, onPressed: () => launchUrl(Uri.parse(faucet!), mode: LaunchMode.externalApplication)),
        ],
      ]),
    );
  }
}
