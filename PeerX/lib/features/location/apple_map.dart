import 'dart:async';
import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../core/relay/relay_service.dart';
import '../../design/tokens.dart';

/// A short-lived Apple Maps token, asked of the PeerX server and kept for a
/// while. The server only signs it and learns nothing about the map.
class MapTokens {
  MapTokens._();
  static String? _token;
  static int _at = 0;
  static Future<String?>? _asking;

  /// Replaced in tests.
  static Future<String?> Function() fetch = () => RelayService().mapToken();

  static Future<String?> get() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_token != null && now - _at < 40 * 60 * 1000) return Future.value(_token);
    return _asking ??= fetch().then((t) {
      if (t != null) {
        _token = t;
        _at = DateTime.now().millisecondsSinceEpoch;
      }
      return t;
    }).whenComplete(() => _asking = null);
  }
}

class MapPoint {
  final String id;
  final double lat;
  final double lon;
  final String title;
  final Color color;
  final String glyph; // a letter or emoji on the pin
  const MapPoint({required this.id, required this.lat, required this.lon, this.title = '', this.color = const Color(0xFFFF3B30), this.glyph = ''});

  Map<String, dynamic> toJson() => {
        'id': id,
        'lat': lat,
        'lon': lon,
        'title': title,
        'color': '#${(color.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
        'glyph': glyph,
      };
}

class MapPlace {
  final String name;
  final String address;
  final double lat;
  final double lon;
  const MapPlace(this.name, this.address, this.lat, this.lon);
}

/// Lets a page search the map and move it.
class AppleMapController {
  _AppleMapState? _s;
  Future<void> search(String q) async => _s?._js('pxSearch(${jsonEncode(q)})');
  Future<void> centerOn(double lat, double lon, {bool zoom = false}) async => _s?._js('pxCenter($lat,$lon,${zoom ? 1 : 0})');
  Future<void> fit() async => _s?._js('pxFit()');
}

/// Apple Maps, drawn by MapKit JS in a web view. Apple sees which area is
/// shown, as with any map app; PeerX's server sees nothing.
class AppleMap extends StatefulWidget {
  final List<MapPoint> points;
  final bool interactive;
  final double lat;
  final double lon;
  final double span; // degrees shown at first
  final AppleMapController? controller;
  final void Function(double lat, double lon)? onCenter;
  final void Function(List<MapPlace> places)? onResults;

  /// Off in tests, where there is no web view: a plain picture stands in.
  static bool enabled = true;

  const AppleMap({
    super.key,
    required this.lat,
    required this.lon,
    this.points = const [],
    this.interactive = false,
    this.span = 0.01,
    this.controller,
    this.onCenter,
    this.onResults,
  });

  @override
  State<AppleMap> createState() => _AppleMapState();
}

class _AppleMapState extends State<AppleMap> {
  WebViewController? _c;
  bool _ready = false;
  bool _failed = false;
  String _sent = '';

  @override
  void initState() {
    super.initState();
    widget.controller?._s = this;
    if (AppleMap.enabled) _start();
  }

  @override
  void didUpdateWidget(AppleMap old) {
    super.didUpdateWidget(old);
    widget.controller?._s = this;
    _push();
  }

  @override
  void dispose() {
    if (widget.controller?._s == this) widget.controller?._s = null;
    super.dispose();
  }

  Future<void> _start() async {
    final token = await MapTokens.get();
    if (!mounted) return;
    if (token == null) {
      setState(() => _failed = true);
      return;
    }
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final lang = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(dark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7))
      ..addJavaScriptChannel('PX', onMessageReceived: (m) => _onJs(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        // Links inside the map (Apple's legal notes) don't take over the view.
        onNavigationRequest: (r) => r.url.startsWith('https://peerx.map/') || r.url == 'about:blank' ? NavigationDecision.navigate : NavigationDecision.prevent,
      ));
    await c.loadHtmlString(_html(token: token, dark: dark, lang: lang), baseUrl: 'https://peerx.map/');
    if (mounted) setState(() => _c = c);
  }

  Future<void> _js(String code) async {
    if (!_ready || _c == null) return;
    try {
      await _c!.runJavaScript(code);
    } catch (_) {}
  }

  void _push() {
    final j = jsonEncode([for (final p in widget.points) p.toJson()]);
    if (j == _sent) return;
    _sent = j;
    _js('pxPoints($j)');
  }

  void _onJs(String raw) {
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      switch (m['t']) {
        case 'ready':
          _ready = true;
          _sent = '';
          _push();
          if (mounted) setState(() {});
        case 'error':
          if (!_ready && mounted) setState(() => _failed = true);
        case 'center':
          widget.onCenter?.call((m['lat'] as num).toDouble(), (m['lon'] as num).toDouble());
        case 'results':
          widget.onResults?.call([
            for (final p in m['items'] as List)
              MapPlace(p['name'] as String? ?? '', p['address'] as String? ?? '', (p['lat'] as num).toDouble(), (p['lon'] as num).toDouble()),
          ]);
      }
    } catch (_) {}
  }

  String _html({required String token, required bool dark, required String lang}) => '''<!DOCTYPE html>
<html><head>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>html,body,#map{margin:0;padding:0;height:100%;width:100%;overflow:hidden;background:${dark ? '#1c1c1e' : '#f2f2f7'}}</style>
</head><body><div id="map"></div>
<script>
var map=null, anns={}, fitted=false;
function post(o){ try{ PX.postMessage(JSON.stringify(o)); }catch(e){} }
function boot(){
  try{
    mapkit.init({ authorizationCallback: function(done){ done(${jsonEncode(token)}); }, language: ${jsonEncode(lang)} });
    mapkit.addEventListener('error', function(e){ post({t:'error', s:String(e.status)}); });
    var on = ${widget.interactive};
    map = new mapkit.Map('map', {
      showsCompass: mapkit.FeatureVisibility.Hidden, showsScale: mapkit.FeatureVisibility.Hidden,
      showsMapTypeControl:false, showsZoomControl:false, showsUserLocationControl:false,
      isScrollEnabled:on, isZoomEnabled:on, isRotationEnabled:false,
      colorScheme: ${dark ? 'mapkit.Map.ColorSchemes.Dark' : 'mapkit.Map.ColorSchemes.Light'}
    });
    map.region = new mapkit.CoordinateRegion(new mapkit.Coordinate(${widget.lat}, ${widget.lon}), new mapkit.CoordinateSpan(${widget.span}, ${widget.span}));
    map.addEventListener('region-change-end', function(){ var c = map.center; post({t:'center', lat:c.latitude, lon:c.longitude}); });
    post({t:'ready'});
  }catch(e){ post({t:'error', s:String(e)}); }
}
function pxPoints(list){
  if(!map) return;
  var seen = {};
  list.forEach(function(p){
    seen[p.id] = 1;
    var c = new mapkit.Coordinate(p.lat, p.lon);
    var a = anns[p.id];
    if(a){ a.coordinate = c; a.title = p.title; a.color = p.color; a.glyphText = p.glyph; }
    else { a = new mapkit.MarkerAnnotation(c, {title:p.title, color:p.color, glyphText:p.glyph, animates:false}); anns[p.id] = a; map.addAnnotation(a); }
  });
  Object.keys(anns).forEach(function(k){ if(!seen[k]){ map.removeAnnotation(anns[k]); delete anns[k]; } });
  if(!fitted && list.length > 0){ fitted = true; pxFit(); }
}
function pxFit(){
  var all = Object.keys(anns).map(function(k){ return anns[k]; });
  if(!map || all.length == 0) return;
  if(all.length == 1){ map.region = new mapkit.CoordinateRegion(all[0].coordinate, new mapkit.CoordinateSpan(${widget.span}, ${widget.span})); return; }
  map.showItems(all, { animate:false, padding: new mapkit.Padding(70, 50, 70, 50) });
}
function pxCenter(lat, lon, zoom){
  if(!map) return;
  var c = new mapkit.Coordinate(lat, lon);
  if(zoom){ map.setRegionAnimated(new mapkit.CoordinateRegion(c, new mapkit.CoordinateSpan(0.006, 0.006)), true); }
  else { map.setCenterAnimated(c, true); }
}
function pxSearch(q){
  if(!map) return;
  try{
    var s = new mapkit.Search({ region: map.region, language: ${jsonEncode(lang)} });
    s.search(q, function(err, data){
      if(err || !data){ post({t:'results', items:[]}); return; }
      post({t:'results', items:(data.places || []).slice(0, 15).map(function(p){
        return { name:p.name || '', address:(p.formattedAddress || p.fullThoroughfare || ''), lat:p.coordinate.latitude, lon:p.coordinate.longitude };
      })});
    });
  }catch(e){ post({t:'results', items:[]}); }
}
</script>
<script src="https://cdn.apple-mapkit.com/mk/5.x.x/mapkit.js" crossorigin onload="boot()" onerror="post({t:'error', s:'load'})"></script>
</body></html>''';

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final placeholder = Container(
      color: c.isDark ? const Color(0xFF1C1C1E) : const Color(0xFFE9EEF2),
      alignment: Alignment.center,
      child: _failed
          ? Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(CupertinoIcons.map, size: 28, color: c.tertiaryLabel),
              const SizedBox(height: 4),
              Text('Map not available', style: PxType.caption.copyWith(color: c.tertiaryLabel)),
            ])
          : Icon(CupertinoIcons.location_solid, size: 28, color: c.tertiaryLabel),
    );
    if (_c == null || _failed) return placeholder;
    // A sheet or menu on top: an iPhone draws a web view above everything,
    // so it would show through the blur. Hidden until the page is on top.
    final onTop = ModalRoute.of(context)?.isCurrent ?? true;
    final view = WebViewWidget(
      controller: _c!,
      gestureRecognizers: widget.interactive ? {Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())} : const {},
    );
    return Stack(fit: StackFit.expand, children: [
      placeholder,
      Offstage(
        offstage: !onTop,
        child: AnimatedOpacity(opacity: _ready ? 1 : 0, duration: Motion.fast, child: widget.interactive ? view : IgnorePointer(child: view)),
      ),
    ]);
  }
}

/// A still picture of the map with a pin in the middle, for a card in the
/// chat. iPhone: Apple's own map snapshot, a plain image. Android: a small
/// map that can't be moved.
class MapPicture extends StatefulWidget {
  final double lat;
  final double lon;
  final double span;
  final Color pin;
  const MapPicture({super.key, required this.lat, required this.lon, this.span = 0.006, this.pin = const Color(0xFFFF3B30)});

  @override
  State<MapPicture> createState() => _MapPictureState();
}

class _MapPictureState extends State<MapPicture> {
  static final _cache = <String, Future<Uint8List?>>{};
  static const _ch = MethodChannel('peerx/place');

  static Future<Uint8List?> _snap(double lat, double lon, double span, Size size, double scale, bool dark) {
    // About 10 m apart counts as the same picture.
    final k = '${lat.toStringAsFixed(4)},${lon.toStringAsFixed(4)},$span,${size.width.round()}x${size.height.round()},$dark';
    if (_cache.length > 60) _cache.clear();
    return _cache.putIfAbsent(k, () async {
      try {
        return await _ch.invokeMethod<Uint8List>('snapshot', {
          'lat': lat, 'lon': lon, 'span': span, 'w': size.width, 'h': size.height, 'scale': scale, 'dark': dark,
        });
      } catch (_) {
        return null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final pin = Center(
      child: Transform.translate(
        offset: const Offset(0, -14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: widget.pin,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 6, offset: const Offset(0, 2))],
            ),
            child: const Icon(CupertinoIcons.location_solid, size: 14, color: Colors.white),
          ),
          Container(width: 3, height: 8, color: widget.pin),
        ]),
      ),
    );
    final blank = Container(color: c.isDark ? const Color(0xFF1C1C1E) : const Color(0xFFE9EEF2));
    if (!AppleMap.enabled) return Stack(fit: StackFit.expand, children: [blank, pin]);
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return Stack(fit: StackFit.expand, children: [
        AppleMap(lat: widget.lat, lon: widget.lon, span: widget.span),
        IgnorePointer(child: pin),
      ]);
    }
    return LayoutBuilder(builder: (context, box) {
      final size = Size(box.maxWidth.isFinite ? box.maxWidth : 250, box.maxHeight.isFinite ? box.maxHeight : 140);
      final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
      return FutureBuilder<Uint8List?>(
        future: _snap(widget.lat, widget.lon, widget.span, size, MediaQuery.devicePixelRatioOf(context), dark),
        builder: (context, snap) => Stack(fit: StackFit.expand, children: [
          blank,
          if (snap.data != null) Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true),
          pin,
        ]),
      );
    });
  }
}
