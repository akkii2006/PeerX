import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart' as hash;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../cloud/cloud_api.dart';
import '../cloud/cloud_store.dart';
import '../crypto/secure_options.dart';
import '../settings/settings_service.dart';
import '../shield/shield.dart';

/// A PeerX VPN location (from the Pi's list).
class VpnServer {
  final String id, name, cc, host, key, fp;
  final int port, gate;
  const VpnServer({required this.id, required this.name, required this.cc, required this.host, required this.key, required this.fp, required this.port, required this.gate});
  factory VpnServer.from(Map j) => VpnServer(
        id: '${j['id']}',
        name: '${j['name']}',
        cc: '${j['cc']}',
        host: '${j['host']}',
        key: '${j['key']}',
        fp: '${j['fp']}',
        port: (j['port'] as num?)?.toInt() ?? 51820,
        gate: (j['gate'] as num?)?.toInt() ?? 443,
      );

  /// The country's flag, from its two letters.
  String get flag => cc.length == 2 ? String.fromCharCodes(cc.toUpperCase().codeUnits.map((c) => 0x1F1E6 + c - 65)) : '';
}

/// One of this account's VPN devices.
class VpnDevice {
  final String id, label;
  final bool me;
  const VpnDevice(this.id, this.label, this.me);
}

/// PeerX VPN on this phone. The Pi gives the list of locations and a ticket
/// for this phone's own WireGuard key; the VPN server lets the key in with it.
/// The tunnel renews the ticket by itself (see VpnTunnel.swift / VpnLink.kt).
/// While the VPN is on, Shield's blocking happens on the VPN server, chosen
/// lookup by lookup on this phone (see Shield).
class Vpn extends ChangeNotifier {
  Vpn._();
  static final instance = Vpn._();

  static const _ch = MethodChannel('peerx/shield');
  static const _store = FlutterSecureStorage(
    aOptions: pxAndroidSecure,
    iOptions: IOSOptions(groupId: 'F8WG3W8WKS.com.mistyozai.peerx.shared', accountName: 'peerx_shared', accessibility: KeychainAccessibility.first_unlock),
  );

  List<VpnServer> servers = const [];
  String serverId = '';
  /// The VPN should be on (the person turned it on).
  bool wanted = false;
  /// off, connecting, on
  String status = 'off';
  bool busy = false;
  String error = '';
  /// Turned off for this account (or for everyone) by the admin.
  bool offForMe = false;
  String offReason = '';
  int gb = 0, mbps = 0, maxDevices = 3;
  int used = 0, resets = 0;
  bool slowed = false;
  bool shieldAllowed = true;
  List<String> adminAllow = const [];
  bool loaded = false;

  VpnServer? get server => servers.where((s) => s.id == serverId).firstOrNull ?? servers.firstOrNull;
  bool get active => wanted;
  bool get available => Shield.instance.visible;

  Timer? _poll;

  Future<void> start() async {
    wanted = SettingsService().rawString('vpn_on') == '1';
    serverId = SettingsService().rawString('vpn_server') ?? '';
    Shield.vpnActive = () => wanted;
    Shield.pushToVpn = pushShield;
    notifyListeners();
    if (wanted) {
      await _info();
      unawaited(refresh());
    }
  }

  Future<void> _save() async {
    await SettingsService().putString('vpn_on', wanted ? '1' : '0');
    await SettingsService().putString('vpn_server', serverId);
  }

  /// The list of locations, and this account's limits.
  Future<void> refresh() async {
    if (!CloudStore.instance.loggedIn) return;
    try {
      final j = await CloudStore.instance.api.mailJson('GET', '/vpn/list');
      servers = [for (final s in j['servers'] as List? ?? const []) VpnServer.from(s as Map)];
      offForMe = j['off'] == true;
      gb = (j['gb'] as num?)?.toInt() ?? 0;
      mbps = (j['mbps'] as num?)?.toInt() ?? 0;
      maxDevices = (j['devices'] as num?)?.toInt() ?? 3;
      shieldAllowed = j['shield'] == true;
      adminAllow = [for (final a in j['allow'] as List? ?? const []) '$a'];
      if (offForMe) offReason = 'VPN is off for your account';
      loaded = true;
      notifyListeners();
      if (wanted) unawaited(pushShield());
    } catch (_) {}
  }

  /// Reads how the tunnel is doing (and what the VPN server last said).
  Future<void> _info() async {
    try {
      final r = await _ch.invokeMethod<Object?>('vpnInfo');
      if (r is! Map) return;
      final off = r['off'];
      if (off is String && off.isNotEmpty && wanted) {
        // Refused while renewing: off for this account.
        wanted = false;
        offForMe = true;
        offReason = off;
        await _save();
        unawaited(Shield.instance.reapply());
      }
      status = wanted ? (r['mode'] == 'vpn' ? '${r['status']}' : 'connecting') : 'off';
      final info = r['info'];
      if (info is Map) {
        // (Usage is added up across every location in loadUsage.)
        slowed = slowed || info['slowed'] == true;
        resets = (info['resets'] as num?)?.toInt() ?? resets;
        if (info['mbps'] is num) mbps = (info['mbps'] as num).toInt();
        if (info['gb'] is num) gb = (info['gb'] as num).toInt();
      }
      notifyListeners();
    } catch (_) {}
  }

  /// Whether the tunnel is still on, and if the admin turned it off.
  Future<void> check() async {
    if (wanted) await _info();
  }

  /// Checks in every few seconds while a VPN screen is open.
  void watch(bool on) {
    _poll?.cancel();
    _poll = null;
    if (on) {
      unawaited(_info());
      var n = 0;
      _poll = Timer.periodic(const Duration(seconds: 3), (_) {
        unawaited(_info());
        if (++n % 20 == 0) unawaited(loadUsage()); // every minute
      });
    }
  }

  Future<({String priv, String pub})> _keys() async {
    var priv = await _store.read(key: 'vpn_priv');
    var pub = await _store.read(key: 'vpn_pub');
    if (priv == null || pub == null) {
      final r = await _ch.invokeMethod<Map>('vpnKeygen');
      priv = r!['priv'] as String;
      pub = r['pub'] as String;
      await _store.write(key: 'vpn_priv', value: priv);
      await _store.write(key: 'vpn_pub', value: pub);
    }
    return (priv: priv, pub: pub);
  }

  static String get deviceLabel => Platform.isIOS ? 'iPhone' : 'Android';

  /// This month's usage, asked of every location (each counts its own), even
  /// with the VPN off.
  Future<void> loadUsage() async {
    if (!CloudStore.instance.loggedIn || offForMe || servers.isEmpty) return;
    try {
      final k = await _keys();
      final t = await CloudStore.instance.api.mailJson('POST', '/vpn/peek', {'pub': k.pub});
      var sum = 0;
      var anySlowed = false;
      var got = false;
      for (final s in servers) {
        try {
          final j = await join(s, t['ticket'] as String, t['sig'] as String, path: '/usage');
          sum += (j['used'] as num?)?.toInt() ?? 0;
          anySlowed = anySlowed || j['slowed'] == true;
          resets = (j['resets'] as num?)?.toInt() ?? resets;
          got = true;
        } catch (_) {}
      }
      if (got) {
        used = sum;
        slowed = anySlowed;
        loaded = true;
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Asks the VPN server to let this key in, trusting only its own certificate.
  static Future<Map<String, dynamic>> join(VpnServer s, String ticket, String sig, {String path = '/join'}) async {
    final client = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..connectionTimeout = const Duration(seconds: 10)
      ..badCertificateCallback = (cert, host, port) => hash.sha256.convert(cert.der).toString() == s.fp.toLowerCase();
    try {
      final req = await client.postUrl(Uri.parse('https://${s.host}:${s.gate}$path'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({'ticket': ticket, 'sig': sig}));
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      final j = jsonDecode(body) as Map<String, dynamic>;
      if (res.statusCode != 200) throw CloudError(j['error'] as String? ?? "Can't reach the VPN", res.statusCode);
      return j;
    } finally {
      client.close(force: true);
    }
  }

  /// Picks a location without turning the VPN on.
  Future<void> chooseServer(String id) async {
    serverId = id;
    notifyListeners();
    await _save();
  }

  /// Turns the VPN on (or moves it to another location).
  Future<void> connect([String? id]) async {
    if (busy) return;
    if (id != null) serverId = id;
    busy = true;
    error = '';
    status = 'connecting';
    notifyListeners();
    try {
      await refresh();
      if (offForMe) throw CloudError(offReason.isEmpty ? 'VPN is off for your account' : offReason, 403);
      final s = server;
      if (s == null) throw const CloudError('No VPN locations yet');
      serverId = s.id;
      final k = await _keys();
      final t = await CloudStore.instance.api.mailJson('POST', '/vpn/ticket', {'pub': k.pub, 'label': deviceLabel});
      await _store.write(key: 'vpn_pass', value: t['pass'] as String);
      final info = await join(s, t['ticket'] as String, t['sig'] as String);
      used = (info['used'] as num?)?.toInt() ?? 0;
      slowed = info['slowed'] == true;
      resets = (info['resets'] as num?)?.toInt() ?? 0;
      mbps = (info['mbps'] as num?)?.toInt() ?? mbps;
      gb = (info['gb'] as num?)?.toInt() ?? gb;
      await _ch.invokeMethod('vpnStart', {
        'host': s.host,
        'port': s.port,
        'skey': s.key,
        'gate': s.gate,
        'fp': s.fp,
        'name': s.name,
        'pi': CloudStore.instance.api.base,
        'pass': t['pass'],
        'priv': k.priv,
        'ip4': info['ip4'],
        'ip6': info['ip6'] ?? '',
        ..._shieldSettings(),
      });
      wanted = true;
      offReason = '';
      await _save();
      status = 'connecting';
    } on CloudError catch (e) {
      error = e.message;
      status = wanted ? status : 'off';
    } on PlatformException catch (e) {
      error = e.message ?? "Couldn't turn the VPN on";
      status = 'off';
    } catch (_) {
      error = "Can't reach the VPN";
      status = wanted ? status : 'off';
    } finally {
      busy = false;
      notifyListeners();
    }
    unawaited(_info());
  }

  /// Turns the VPN off. Shield (if on) goes back to working by itself.
  Future<void> disconnect() async {
    wanted = false;
    status = 'off';
    error = '';
    await _save();
    notifyListeners();
    try {
      await _ch.invokeMethod('vpnStop');
    } catch (_) {}
    await Shield.instance.reapply();
  }

  Map<String, dynamic> _shieldSettings() {
    final sh = Shield.instance;
    return {
      'shieldOn': sh.on,
      'level': sh.level,
      'pause': sh.pausedUntil,
      'sh': shieldAllowed,
      'allow': [...sh.allow, ...adminAllow],
    };
  }

  /// Shield's settings to the running VPN (on/off, level, pause, allowed sites).
  Future<void> pushShield() async {
    if (!wanted) return;
    try {
      await _ch.invokeMethod('vpnSet', _shieldSettings());
    } catch (_) {}
  }

  Future<List<VpnDevice>> devices() async {
    final k = await _store.read(key: 'vpn_pub') ?? '';
    final j = await CloudStore.instance.api.mailJsonHeaders('GET', '/vpn/devices', {'x-vpn-pub': k});
    return [for (final d in j['devices'] as List? ?? const []) VpnDevice('${(d as Map)['id']}', '${d['label']}', d['me'] == true)];
  }

  Future<void> removeDevice(VpnDevice d) async {
    await CloudStore.instance.api.mailJson('POST', '/vpn/devices/remove', {'id': d.id});
    if (d.me && wanted) await disconnect();
  }
}

/// How fast the internet is from here (with the VPN, through it).
class SpeedTest {
  static const _host = 'https://speed.cloudflare.com';

  /// Round trip, in milliseconds (the best of a few).
  static Future<int> ping() async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    var best = 1 << 30;
    try {
      for (var i = 0; i < 6; i++) {
        final sw = Stopwatch()..start();
        final r = await (await c.getUrl(Uri.parse('$_host/__down?bytes=0'))).close();
        await r.drain<void>();
        sw.stop();
        if (i > 0 && sw.elapsedMilliseconds < best) best = sw.elapsedMilliseconds;
      }
    } finally {
      c.close(force: true);
    }
    return best == 1 << 30 ? 0 : best;
  }

  /// Download, in Mbit/s: a few streams for about [seconds], [onProgress] as it goes.
  static Future<double> download({int seconds = 8, void Function(double mbps)? onProgress}) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    var bytes = 0;
    final sw = Stopwatch()..start();
    final end = Duration(seconds: seconds);
    Future<void> stream() async {
      while (sw.elapsed < end) {
        final r = await (await c.getUrl(Uri.parse('$_host/__down?bytes=25000000'))).close();
        await for (final chunk in r) {
          bytes += chunk.length;
          if (sw.elapsed >= end) break;
        }
      }
    }

    final t = Timer.periodic(const Duration(milliseconds: 250), (_) => onProgress?.call(bytes * 8 / 1e6 / (sw.elapsedMilliseconds / 1000)));
    try {
      await Future.wait([stream(), stream(), stream(), stream()]).timeout(end + const Duration(seconds: 4), onTimeout: () => []);
    } catch (_) {}
    t.cancel();
    c.close(force: true);
    final secs = sw.elapsedMilliseconds / 1000;
    return secs == 0 ? 0 : bytes * 8 / 1e6 / secs;
  }

  /// Upload, in Mbit/s.
  static Future<double> upload({int seconds = 8, void Function(double mbps)? onProgress}) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    var bytes = 0;
    final sw = Stopwatch()..start();
    final end = Duration(seconds: seconds);
    final block = Uint8List(1 << 16);
    Future<void> stream() async {
      while (sw.elapsed < end) {
        final req = await c.postUrl(Uri.parse('$_host/__up'));
        const size = 4 << 20;
        req.contentLength = size;
        var sent = 0;
        while (sent < size) {
          req.add(block);
          await req.flush();
          sent += block.length;
          bytes += block.length;
          if (sw.elapsed >= end) break;
        }
        if (sent < size) {
          req.abort();
          break;
        }
        await (await req.close()).drain<void>();
      }
    }

    final t = Timer.periodic(const Duration(milliseconds: 250), (_) => onProgress?.call(bytes * 8 / 1e6 / (sw.elapsedMilliseconds / 1000)));
    try {
      await Future.wait([stream(), stream(), stream()]).timeout(end + const Duration(seconds: 4), onTimeout: () => []);
    } catch (_) {}
    t.cancel();
    c.close(force: true);
    final secs = sw.elapsedMilliseconds / 1000;
    return secs == 0 ? 0 : bytes * 8 / 1e6 / secs;
  }
}
