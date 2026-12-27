import '../settings/settings_service.dart';

/// How fast payments should confirm by default: 0 low, 1 medium, 2 high.
class FeePref {
  static const _key = 'wallet_fee_speed';
  static const names = ['Low', 'Medium', 'High'];

  static int get index => (int.tryParse(SettingsService().rawString(_key) ?? '') ?? 1).clamp(0, 2);
  static Future<void> set(int i) => SettingsService().putString(_key, '${i.clamp(0, 2)}');
  static String get name => names[index];
}
