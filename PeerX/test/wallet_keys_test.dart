import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/core/wallet/wallet_keys.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const abandon = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

  test('phrases: 24 words, validated, tidied', () {
    final p = WalletKeys.generatePhrase();
    expect(p.split(' ').length, 24);
    expect(WalletKeys.clean(p), p);
    expect(WalletKeys.clean('  ${p.toUpperCase()}  '), p);
    expect(WalletKeys.clean('abandon abandon'), isNull);
    expect(WalletKeys.clean('${abandon.replaceFirst('about', 'zoo')}'), isNull); // bad checksum
  });

  test('BIP84 and BIP44 standard test vectors', () async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    final k = WalletKeys.instance..debugSetPhrase(abandon);
    // Published addresses for the well known "abandon ... about" phrase.
    expect(k.btcKey(0, 0).getPublic().toSegwitAddress().toAddress(BitcoinNetwork.mainnet),
        'bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu');
    expect(k.btcKey(0, 1).getPublic().toSegwitAddress().toAddress(BitcoinNetwork.mainnet),
        'bc1qnjg0jd8228aq7egyzacy8cys3knf9xvrerkf9g');
    expect(k.ethKey().address.eip55Without0x.toLowerCase(),
        '9858effd232b4033e47d90003d41ec34ecaeda94');
  });
}
