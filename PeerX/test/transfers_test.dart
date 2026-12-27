import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/attachments/attachment.dart';
import 'package:peerx/core/settings/app_prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('photo compression levels get bigger from strong to light', () {
    final strong = photoPlan(0), balanced = photoPlan(1), light = photoPlan(2);
    expect(strong.target, lessThan(balanced.target));
    expect(balanced.target, lessThan(light.target));
    expect(strong.steps.first.side, lessThan(light.steps.first.side));
    // every plan ends with something small enough to try again
    for (final p in [strong, balanced, light]) {
      expect(p.steps.last.quality, lessThanOrEqualTo(50));
    }
  });

  test('batch sizes stay in range, HD at most 8', () {
    final p = AppPrefs.instance;
    expect(p.sendBatch, 10);
    expect(p.recvBatch, 10);
    p.set('sendBatch', 100);
    p.set('recvBatch', 1);
    expect(p.sendBatch, 50);
    expect(p.sendBatchHd, 8);
    expect(p.recvBatch, 3);
    p.set('sendBatch', 5);
    expect(p.sendBatchHd, 5);
    p.set('sendBatch', 10);
    p.set('recvBatch', 10);
  });
}
