import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:peerx/core/server/server_health.dart';
import 'package:peerx/core/settings/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the notice and description saved on the phone show even when the server is unreachable', () async {
    SharedPreferences.setMockInitialValues({
      'server_info_cache': '{"n":"Upgrade tonight","d":"We are moving servers on Friday.","l":"Hyderabad, India"}',
    });
    await SettingsService().init();
    final info = ServerInfo();
    info.latest.value = null;
    info.start();
    // Straight away, before any network answer:
    expect(info.latest.value?.notice, 'Upgrade tonight');
    expect(info.latest.value?.desc, 'We are moving servers on Friday.');
    // The server can't be reached in a test, and the saved words are kept.
    final after = await info.refresh();
    expect(after.reachable, false);
    expect(after.notice, 'Upgrade tonight');
    expect(after.desc, 'We are moving servers on Friday.');
  });
}
