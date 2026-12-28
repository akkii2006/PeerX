import '../../core/shield/shield.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:local_auth/local_auth.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../core/calls/phone_history.dart';
import '../../core/location/live_location.dart';
import '../../design/tokens.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/page.dart';

/// Where a permission stands, as the page shows it.
enum PermState { allowed, limited, notAllowed, off }

/// What a permission's status means here. "Denied" can still be asked (the
/// phone shows its pop-up); "permanently denied" or "restricted" can only be
/// changed in the phone's Settings.
PermState permStateOf(PermissionStatus s) => switch (s) {
      PermissionStatus.granted => PermState.allowed,
      PermissionStatus.limited || PermissionStatus.provisional => PermState.limited,
      PermissionStatus.denied => PermState.notAllowed,
      PermissionStatus.permanentlyDenied || PermissionStatus.restricted => PermState.off,
    };

/// One row: what it's for, how to read it, how to ask.
class PermItem {
  final String id;
  final String title;
  final String reason;
  final IconData icon;
  final Color color;
  final Future<PermState> Function() read;
  /// Shows the phone's own pop-up. Only used while the state is notAllowed.
  final Future<void> Function() ask;
  /// A word instead of the usual one ("Always", "While using").
  final Future<String?> Function()? label;
  /// Tapping when already allowed does something besides Settings (iPhone
  /// location: ask for Always).
  final Future<bool> Function()? upgrade;
  const PermItem({required this.id, required this.title, required this.reason, required this.icon, required this.color, required this.read, required this.ask, this.label, this.upgrade});
}

Future<PermState> _of(Permission p) async {
  try {
    return permStateOf(await p.status);
  } catch (_) {
    return PermState.notAllowed;
  }
}

Future<void> _req(Permission p) async {
  try {
    await p.request();
  } catch (_) {}
}

/// Everything PeerX asks for on this phone, in this order.
List<PermItem> permItems({bool? ios}) {
  final apple = ios ?? Platform.isIOS;
  final items = <PermItem>[
    PermItem(id: 'notifications', title: 'Notifications', reason: 'Messages and calls', icon: CupertinoIcons.bell_fill, color: const Color(0xFFFF3B30), read: () => _of(Permission.notification), ask: () => _req(Permission.notification)),
    PermItem(id: 'camera', title: 'Camera', reason: 'Photos, video calls and PeerZ', icon: CupertinoIcons.camera_fill, color: const Color(0xFF8E8E93), read: () => _of(Permission.camera), ask: () => _req(Permission.camera)),
    PermItem(id: 'microphone', title: 'Microphone', reason: 'Calls and voice notes', icon: CupertinoIcons.mic_fill, color: const Color(0xFFFF9500), read: () => _of(Permission.microphone), ask: () => _req(Permission.microphone)),
    // Android picks photos with its own picker, which needs no permission.
    if (apple)
      PermItem(id: 'photos', title: 'Photos', reason: 'Sending and saving photos', icon: CupertinoIcons.photo_fill, color: const Color(0xFF3D7BFF), read: () => _of(Permission.photos), ask: () => _req(Permission.photos)),
    PermItem(
      id: 'location',
      title: 'Location',
      reason: apple ? 'Sharing where you are. Always keeps live location going with PeerX closed' : 'Sharing where you are',
      icon: CupertinoIcons.location_fill,
      color: const Color(0xFF34C759),
      read: () => _of(Permission.locationWhenInUse),
      ask: () => _req(Permission.locationWhenInUse),
      label: apple
          ? () async {
              try {
                if (await Permission.locationAlways.isGranted) return 'Always';
                if (await Permission.locationWhenInUse.isGranted) return 'While using';
              } catch (_) {}
              return null;
            }
          : null,
      upgrade: apple
          ? () async {
              if (await Permission.locationAlways.isGranted) return false;
              // iOS asks to move to Always once; after that, only Settings.
              return await LiveLocation.askAlways() == 'always';
            }
          : null,
    ),
    PermItem(
      id: 'biometrics',
      title: apple ? 'Face ID' : 'Fingerprint',
      reason: 'App lock and confirming payments',
      icon: apple ? CupertinoIcons.person_crop_square_fill : Icons.fingerprint,
      color: const Color(0xFF30B0C7),
      read: () async {
        try {
          final auth = LocalAuthentication();
          if (!await auth.isDeviceSupported()) return PermState.off;
          return (await auth.getAvailableBiometrics()).isNotEmpty ? PermState.allowed : PermState.off;
        } catch (_) {
          return PermState.off;
        }
      },
      ask: () async {
        try {
          await LocalAuthentication().authenticate(localizedReason: 'Allow PeerX to use ${apple ? 'Face ID' : 'your fingerprint'}');
        } catch (_) {}
      },
    ),
    if (apple)
      PermItem(id: 'speech', title: 'Speech recognition', reason: 'Voice note transcripts, on this phone', icon: CupertinoIcons.waveform, color: const Color(0xFF5E5CE6), read: () => _of(Permission.speech), ask: () => _req(Permission.speech)),
    if (!apple) ...[
      PermItem(id: 'install', title: 'Install updates', reason: 'PeerX updating itself', icon: CupertinoIcons.arrow_down_circle_fill, color: const Color(0xFF0A84FF), read: () => _of(Permission.requestInstallPackages), ask: () => _req(Permission.requestInstallPackages)),
      PermItem(id: 'alarms', title: 'Alarms and reminders', reason: 'Reminders and Call me', icon: CupertinoIcons.alarm_fill, color: const Color(0xFFFF9F0A), read: () => _of(Permission.scheduleExactAlarm), ask: () => _req(Permission.scheduleExactAlarm)),
      PermItem(
        id: 'fullscreen',
        title: 'Full-screen calls',
        reason: 'Ringing over the lock screen',
        icon: CupertinoIcons.phone_fill,
        color: const Color(0xFF34C759),
        read: () async {
          try {
            return await FlutterCallkitIncoming.canUseFullScreenIntent() == true ? PermState.allowed : PermState.notAllowed;
          } catch (_) {
            return PermState.allowed;
          }
        },
        ask: () async {
          try {
            await FlutterCallkitIncoming.requestFullIntentPermission();
          } catch (_) {}
        },
      ),
      PermItem(id: 'battery', title: 'No battery limits', reason: 'Live location and uploads with the screen off', icon: CupertinoIcons.battery_full, color: const Color(0xFF30D158), read: () => _of(Permission.ignoreBatteryOptimizations), ask: () => _req(Permission.ignoreBatteryOptimizations)),
      if (PhoneHistory.on)
        PermItem(id: 'calllog', title: 'Phone call history', reason: 'PeerX calls in your phone\'s call history', icon: CupertinoIcons.list_bullet, color: const Color(0xFF8E8E93), read: () => _of(Permission.phone), ask: () => _req(Permission.phone)),
    ],
    if (Shield.instance.visible)
      PermItem(
        id: 'shield',
        title: 'Shield',
        reason: 'Blocking ads, trackers and scams',
        icon: CupertinoIcons.checkmark_shield_fill,
        color: const Color(0xFF30D158),
        read: () async => await Shield.instance.permitted() ? PermState.allowed : PermState.notAllowed,
        ask: Shield.instance.askPermission,
      ),
  ];
  return items;
}

/// You > Privacy > Permissions: every permission PeerX uses, where it
/// stands, and a way to change it. Not asked yet: the phone's pop-up. Already
/// answered: the phone won't show its pop-up again, so PeerX's page in the
/// phone's Settings opens. Coming back reads everything again.
class PermissionsPage extends StatefulWidget {
  final List<PermItem>? items; // tests
  final Future<void> Function()? openSettings; // tests
  const PermissionsPage({super.key, this.items, this.openSettings});
  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

/// Quicker than any person can answer a pop-up: none was shown.
@visibleForTesting
Duration askedQuickly = const Duration(milliseconds: 500);

class _PermissionsPageState extends State<PermissionsPage> with WidgetsBindingObserver {
  late final List<PermItem> _items = widget.items ?? permItems();
  final _state = <String, PermState>{};
  final _labels = <String, String?>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_readAll());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Back from Settings (or the pop-up): read again.
    if (s == AppLifecycleState.resumed) unawaited(_readAll());
  }

  Future<void> _readAll() async {
    for (final i in _items) {
      _state[i.id] = await i.read();
      _labels[i.id] = await i.label?.call();
    }
    if (mounted) setState(() {});
  }

  Future<void> _settings() async {
    final open = widget.openSettings;
    if (open != null) return open();
    try {
      await openAppSettings();
    } catch (_) {}
  }

  /// A tap: ask when the phone still will, else Settings.
  Future<void> _tap(PermItem i) async {
    if (_busy) return;
    _busy = true;
    try {
      final s = _state[i.id] ?? await i.read();
      if (s == PermState.notAllowed) {
        // If the phone answers at once without showing its pop-up (it won't
        // ask again), Settings is the only way.
        final took = Stopwatch()..start();
        await i.ask();
        took.stop();
        if (await i.read() == PermState.notAllowed && took.elapsedMilliseconds < askedQuickly.inMilliseconds) await _settings();
      } else if (i.upgrade != null && s == PermState.allowed && await i.upgrade!()) {
        // Asked for more (location Always).
      } else {
        await _settings();
      }
    } finally {
      _busy = false;
      await _readAll();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    Color dot(PermState? s) => switch (s) {
          PermState.allowed => c.success,
          PermState.limited => c.warning,
          PermState.off => c.destructive,
          _ => c.tertiaryLabel,
        };
    String word(PermItem i, PermState? s) =>
        _labels[i.id] ??
        switch (s) {
          PermState.allowed => 'Allowed',
          PermState.limited => 'Limited',
          PermState.off => 'Off',
          PermState.notAllowed => 'Not allowed',
          null => '',
        };
    return PxListPage(title: 'Permissions', children: [
      PxSection(children: [
        for (final i in _items)
          PxRow(
            key: ValueKey('perm-${i.id}'),
            leading: PxRowIcon(i.icon, i.color),
            title: i.title,
            subtitle: i.reason,
            onTap: () => _tap(i),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: dot(_state[i.id]), shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(word(i, _state[i.id]), style: PxType.footnote.copyWith(color: c.secondaryLabel)),
              const SizedBox(width: 8),
              CupertinoSwitch(
                key: ValueKey('perm-switch-${i.id}'),
                value: _state[i.id] == PermState.allowed || _state[i.id] == PermState.limited,
                activeTrackColor: c.accent,
                onChanged: (_) => _tap(i),
              ),
            ]),
          ),
      ]),
    ]);
  }
}
