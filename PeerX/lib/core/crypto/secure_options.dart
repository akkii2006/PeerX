import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Every secure store in PeerX uses this on Android. Mixing it with the
/// plugin's default made the plugin move secrets from one store to the
/// other behind their owner's back (Cloud logged out, App Lock PIN gone).
const pxAndroidSecure = AndroidOptions(encryptedSharedPreferences: true);
