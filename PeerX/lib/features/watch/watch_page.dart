import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';
import '../../core/settings/app_prefs.dart';
import '../../core/calls/call_service.dart';
import '../../core/messages/reply.dart';
import '../../core/people/people.dart';
import '../../core/share/send_shared.dart';
import '../../core/watch/watch.dart';
import '../../data/db/database.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/overlays.dart';

/// Asks for a YouTube link and puts a Watch Together card in the chat.
Future<bool> startWatchTogether(BuildContext context, String chat, {String initial = ''}) async {
  final link = await showTextInput(context, title: 'Watch together', placeholder: 'YouTube link', initial: initial, confirm: 'Start', maxLength: 300);
  if (link == null || link.trim().isEmpty || !context.mounted) return false;
  final err = await WatchHub.start(chat, link, sendTextTo);
  if (!context.mounted) return false;
  if (err != null) {
    showToast(context, err);
    return false;
  }
  return true;
}

/// The card in the chat.
class WatchCardView extends StatelessWidget {
  final Message message;
  final WatchCard card;
  final bool mine;
  final String? senderName;
  final VoidCallback? onLongPress;
  const WatchCardView({super.key, required this.message, required this.card, required this.mine, this.senderName, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final s = WatchHub.instance.existing(message.messageId);
    final watching = s?.watching.length ?? 0;
    return GestureDetector(
      onTap: () => openWatch(context, message),
      onLongPress: onLongPress,
      child: Container(
        width: 270,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.separator.withValues(alpha: 0.5), width: 0.5)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              Image.network('https://i.ytimg.com/vi/${card.video}/hqdefault.jpg', fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: Colors.black)),
              Container(color: Colors.black26),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(22)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(CupertinoIcons.play_fill, color: Colors.white, size: 16),
                    const SizedBox(width: 6),
                    Text(watching > 0 ? 'Join · $watching watching' : 'Watch together', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (senderName != null) Text(senderName!, style: PxType.caption.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
              Text(card.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600)),
            ]),
          ),
        ]),
      ),
    );
  }
}

Future<void> openWatch(BuildContext context, Message m) async {
  final card = WatchCard.parse(m.plaintext);
  if (card == null) return;
  final s = WatchHub.instance.session(m.conversationId, m.messageId, card, host: m.fromId);
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WatchPage(session: s), fullscreenDialog: true));
}

const _reactions = ['😂', '🔥', '😮', '❤️', '👏', '😭'];

class WatchPage extends StatefulWidget {
  final WatchSession session;
  const WatchPage({super.key, required this.session});
  @override
  State<WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends State<WatchPage> {
  WatchSession get _s => widget.session;
  WatchHub get _hub => WatchHub.instance;
  late final WebViewController _web;
  bool _ready = false;
  String _loaded = '';
  double _time = 0, _duration = 0;
  int _ytState = -1;
  String _error = '';
  Timer? _sync, _here;
  int _playAskedAt = 0;
  final _floating = <_Floater>[];
  StreamSubscription? _rx;
  final _text = TextEditingController();
  bool _seeking = false;
  double _seekTo = 0;
  /// When [_time] was read (ms), so where the video is now can be worked out.
  int _timeAt = 0;
  /// Full screen: controls show for a few seconds after a tap.
  bool _controls = true;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    unawaited(ServerClock.sync());
    _web = _makeWeb();
    _s.addListener(_changed);
    unawaited(_hub.join(_s));
    // Only to show or hide Sync; nothing jumps by itself.
    _sync = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    // Turning the phone sideways goes full screen while watching.
    unawaited(SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]));
    _here = Timer.periodic(const Duration(seconds: 20), (_) => _hub.here(_s));
    _rx = _s.reactions.stream.listen((r) {
      if (!mounted) return;
      Haptics.tick();
      setState(() => _floating.add(_Floater(r.$2, math.Random().nextDouble())));
      Future.delayed(const Duration(milliseconds: 2400), () {
        if (mounted) setState(() => _floating.removeAt(0));
      });
    });
  }

  @override
  void dispose() {
    _sync?.cancel();
    _hide?.cancel();
    _here?.cancel();
    AppPrefs.instance.applyOrientation();
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    _rx?.cancel();
    _s.removeListener(_changed);
    unawaited(_hub.leave(_s));
    _text.dispose();
    super.dispose();
  }

  WebViewController _makeWeb() {
    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(allowsInlineMediaPlayback: true, mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{});
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }
    final w = WebViewController.fromPlatformCreationParams(params)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel('PxW', onMessageReceived: (m) => _fromPlayer(m.message))
      ..setNavigationDelegate(NavigationDelegate(onNavigationRequest: (r) {
        final u = r.url;
        // The player stays inside; anything else (YouTube's own links) opens outside.
        if (u.startsWith('https://www.youtube-nocookie.com/embed') || u.startsWith('https://www.youtube.com/embed') || u.startsWith('about:') || u.startsWith('https://peerx.win')) return NavigationDecision.navigate;
        unawaited(launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication));
        return NavigationDecision.prevent;
      }));
    if (w.platform is AndroidWebViewController) {
      (w.platform as AndroidWebViewController).setMediaPlaybackRequiresUserGesture(false);
    }
    // From peerx.win, so YouTube knows where it's embedded (it refuses some
    // players with no address).
    w.loadHtmlString(_playerHtml, baseUrl: 'https://peerx.win/');
    return w;
  }

  void _fromPlayer(String msg) {
    Map<String, dynamic> j;
    try {
      j = jsonDecode(msg) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (j['e']) {
      case 'ready':
        _ready = true;
        _apply(force: true);
      case 'time':
        _time = (j['t'] as num?)?.toDouble() ?? _time;
        _timeAt = DateTime.now().millisecondsSinceEpoch;
        _duration = (j['d'] as num?)?.toDouble() ?? _duration;
        _ytState = (j['s'] as num?)?.toInt() ?? _ytState;
        _watchForAds();
        if (mounted) setState(() {});
      case 'state':
        _ytState = (j['s'] as num?)?.toInt() ?? _ytState;
        if (_ytState == 0) unawaited(_ended());
        _watchForAds();
      case 'error':
        final code = (j['c'] as num?)?.toInt() ?? 0;
        if (mounted) setState(() => _error = code == 101 || code == 150 || code == 153 ? "This video can't be played inside other apps" : "This video won't play");
    }
  }

  /// Shared state changed (by me or someone else): follow it.
  void _changed() {
    if (!mounted) return;
    setState(() {});
    _apply();
  }

  Future<void> _js(String code) async {
    try {
      await _web.runJavaScript(code);
    } catch (_) {}
  }

  /// Follows the shared state: a new video, play and pause. Where in the
  /// video never changes by itself: that's what Sync is for.
  void _apply({bool force = false}) {
    if (!_ready) return;
    final st = _s.state;
    final waitingForOthers = _s.waiting.any((w) => w != _hub.me);
    final want = st.posAt(ServerClock.now());
    if (_loaded != st.video || force) {
      _loaded = st.video;
      _error = '';
      _playAskedAt = DateTime.now().millisecondsSinceEpoch;
      unawaited(_js('pxLoad(${jsonEncode(st.video)}, ${want.toStringAsFixed(2)}, ${st.playing && !waitingForOthers})'));
      return;
    }
    final play = st.playing && !waitingForOthers;
    if (play) {
      if (_ytState != 1 && _ytState != 3) {
        _playAskedAt = DateTime.now().millisecondsSinceEpoch;
        unawaited(_js('pxPlay()'));
      }
    } else {
      unawaited(_js('pxPause()'));
    }
  }

  /// Where this phone's video is now (the player reports twice a second).
  double get _nowAt {
    if (!_ready) return _s.state.posAt(ServerClock.now());
    final moving = _ytState == 1 ? (DateTime.now().millisecondsSinceEpoch - _timeAt).clamp(0, 1500) / 1000.0 : 0.0;
    return _time + moving;
  }

  /// More than 2 seconds from everyone else: Sync shows.
  bool get _offSync {
    if (!_ready || _seeking || _loaded != _s.state.video || _s.waiting.isNotEmpty || _ytState == 3 || _ytState == -1) return false;
    if (_s.watching.where((w) => w != _hub.me).isEmpty) return false;
    final want = _s.state.posAt(ServerClock.now());
    if (_duration > 0 && want > _duration + 1) return false;
    return (_nowAt - want).abs() > 2;
  }

  void _syncNow() {
    Haptics.tick();
    final st = _s.state;
    final want = st.posAt(ServerClock.now());
    unawaited(_js('pxSeek(${want.toStringAsFixed(2)})'));
    if (st.playing && _s.waiting.isEmpty) unawaited(_js('pxPlay()'));
    setState(() {});
  }

  /// Asked to play but stuck at the very start for a while: an ad, most likely.
  void _watchForAds() {
    final st = _s.state;
    final stuck = st.playing && _ytState != 1 && _time < 1 && _playAskedAt > 0 && DateTime.now().millisecondsSinceEpoch - _playAskedAt > 2500;
    final playing = _ytState == 1 && _time >= 0.5;
    if (stuck) unawaited(_hub.wait(_s, true));
    if (playing && _s.waiting.contains(_hub.me)) {
      unawaited(_hub.wait(_s, false));
      // Everyone was waiting on me: carry on together from here.
      if (_s.waiting.isEmpty && (_s.state.host == _hub.me || !_s.watching.contains(_s.state.host))) {
        unawaited(_hub.change(_s, (x) => x.copy(playing: true, pos: _time, at: ServerClock.now())));
      }
    }
  }

  Future<void> _ended() async {
    final st = _s.state;
    if (st.queue.isEmpty) {
      if (st.playing) await _hub.change(_s, (x) => x.copy(playing: false, pos: _duration, at: ServerClock.now()));
      return;
    }
    // Only one phone moves on to the next video: the host, or (with the host gone) whoever ends first.
    if (st.host == _hub.me || !_s.watching.contains(st.host)) await _next();
  }

  Future<void> _toggle() async {
    final st = _s.state;
    // Play and pause go from where this phone is.
    final ok = await _hub.change(_s, (x) => x.copy(playing: !st.playing, pos: _ready ? _nowAt : st.posAt(ServerClock.now()), at: ServerClock.now()));
    if (!ok && mounted) showToast(context, 'Only the host can control this');
    Haptics.tick();
  }

  Future<void> _seekBy(double d) async {
    final st = _s.state;
    final p = (st.posAt(ServerClock.now()) + d).clamp(0, _duration > 0 ? _duration : 1e9).toDouble();
    if (await _hub.change(_s, (x) => x.copy(pos: p, at: ServerClock.now()))) {
      unawaited(_js('pxSeek(${p.toStringAsFixed(2)})'));
    } else if (mounted) {
      showToast(context, 'Only the host can control this');
    }
  }

  Future<void> _next() async {
    final st = _s.state;
    if (st.queue.isEmpty) return;
    final n = st.queue.first;
    await _hub.change(_s, (x) => x.copy(video: n.video, title: n.title, pos: 0, at: ServerClock.now(), playing: true, queue: x.queue.skip(1).toList()));
  }

  Future<void> _addToQueue() async {
    final link = await showTextInput(context, title: 'Up next', placeholder: 'YouTube link', confirm: 'Add', maxLength: 300);
    if (link == null) return;
    final id = youTubeId(link);
    if (id == null) {
      if (mounted) showToast(context, "That isn't a YouTube link");
      return;
    }
    final title = await WatchCard.titleOf(id);
    if (!await _hub.change(_s, (x) => x.copy(queue: [...x.queue, QueuedVideo(id, title, _hub.me)])) && mounted) showToast(context, 'Only the host can control this');
  }

  Future<void> _call() async {
    final err = await CallService().startCall(_s.chat, video: false);
    if (err != null && mounted) showToast(context, err);
  }

  Future<void> _sendText() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    final err = await sendTextTo(_s.chat, t);
    if (err != null && mounted) showToast(context, err);
  }

  String _clock(double s) {
    final t = s.isFinite ? s.round() : 0;
    final h = t ~/ 3600, m = (t % 3600) ~/ 60, sec = t % 60;
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}' : '$m:${sec.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final st = _s.state;
    final me = _hub.me;
    final waitingFor = _s.waiting.where((w) => w != me).toList();
    final shown = _seeking ? _seekTo : (_ready ? _time : st.posAt(ServerClock.now()));
    final canControl = _s.canControl(me);
    if (MediaQuery.orientationOf(context) == Orientation.landscape) return _fullScreen(c, st, waitingFor, shown, canControl);
    if (_immersive) {
      _immersive = false;
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          // The player, with reactions floating up over it.
          AspectRatio(aspectRatio: 16 / 9, child: _player(c, st, waitingFor, full: false)),
          // Controls.
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0),
            child: Column(children: [
              Row(children: [
                Text(_clock(shown), style: PxType.caption.copyWith(color: c.secondaryLabel, fontFeatures: const [FontFeature.tabularFigures()])),
                Expanded(
                  child: Slider(
                    key: const ValueKey('watch-seek'),
                    value: _duration > 0 ? shown.clamp(0, _duration).toDouble() : 0,
                    max: _duration > 0 ? _duration : 1,
                    onChanged: canControl && _duration > 0
                        ? (v) => setState(() {
                              _seeking = true;
                              _seekTo = v;
                            })
                        : null,
                    onChangeEnd: (v) async {
                      setState(() => _seeking = false);
                      if (await _hub.change(_s, (x) => x.copy(pos: v, at: ServerClock.now()))) unawaited(_js('pxSeek(${v.toStringAsFixed(2)})'));
                    },
                  ),
                ),
                Text(_clock(_duration), style: PxType.caption.copyWith(color: c.secondaryLabel, fontFeatures: const [FontFeature.tabularFigures()])),
              ]),
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                CupertinoButton(onPressed: () => _seekBy(-10), child: Icon(CupertinoIcons.gobackward_10, color: canControl ? c.label : c.tertiaryLabel)),
                CupertinoButton(key: const ValueKey('watch-play'), onPressed: _toggle, child: Icon(st.playing ? CupertinoIcons.pause_circle_fill : CupertinoIcons.play_circle_fill, size: 52, color: canControl ? c.accent : c.tertiaryLabel)),
                CupertinoButton(onPressed: () => _seekBy(10), child: Icon(CupertinoIcons.goforward_10, color: canControl ? c.label : c.tertiaryLabel)),
                CupertinoButton(onPressed: st.queue.isEmpty ? null : _next, child: Icon(CupertinoIcons.forward_end_fill, color: st.queue.isEmpty ? c.tertiaryLabel : c.label)),
              ]),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: Row(children: [
              Expanded(child: Text(st.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: PxType.headline.copyWith(color: c.label))),
              CupertinoButton(padding: const EdgeInsets.symmetric(horizontal: 6), onPressed: _call, child: Icon(CupertinoIcons.phone_fill, color: c.accent)),
              CupertinoButton(padding: const EdgeInsets.symmetric(horizontal: 6), onPressed: _menu, child: Icon(CupertinoIcons.ellipsis_circle, color: c.accent)),
            ]),
          ),
          // Who's here, and reactions.
          SizedBox(
            height: 44,
            child: Row(children: [
              const SizedBox(width: Space.l),
              Expanded(
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final w in _s.watching)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Tooltip(
                        message: w == me ? 'You' : People.instance.nameOf(w),
                        child: CircleAvatar(radius: 15, backgroundColor: c.accent.withValues(alpha: 0.2), child: Text((w == me ? 'You' : People.instance.nameOf(w)).characters.first.toUpperCase(), style: TextStyle(color: c.accent, fontWeight: FontWeight.w700, fontSize: 13))),
                      ),
                    ),
                ]),
              ),
              for (final e in _reactions)
                GestureDetector(
                  key: ValueKey('watch-react-$e'),
                  onTap: () => _hub.react(_s, e),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(e, style: const TextStyle(fontSize: 22))),
                ),
              const SizedBox(width: Space.m),
            ]),
          ),
          Divider(height: 1, color: c.separator.withValues(alpha: 0.5)),
          // Up next.
          if (st.queue.isNotEmpty)
            SizedBox(
              height: 62,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(Space.l, 8, Space.l, 8), children: [
                for (final q in st.queue)
                  Container(
                    width: 200,
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(10)),
                    child: Row(children: [
                      ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.network('https://i.ytimg.com/vi/${q.video}/default.jpg', width: 56, height: 40, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(width: 56))),
                      const SizedBox(width: 6),
                      Expanded(child: Text(q.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: PxType.caption.copyWith(color: c.label))),
                    ]),
                  ),
              ]),
            ),
          // The chat, below.
          Expanded(child: _ChatTail(chat: _s.chat)),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.m, 6, Space.m, 6),
              child: Row(children: [
                Expanded(
                  child: CupertinoTextField(
                    key: const ValueKey('watch-text'),
                    controller: _text,
                    placeholder: 'Message',
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(20)),
                    style: PxType.body.copyWith(color: c.label),
                    onSubmitted: (_) => _sendText(),
                  ),
                ),
                CupertinoButton(padding: const EdgeInsets.only(left: 8), onPressed: _sendText, child: Icon(CupertinoIcons.arrow_up_circle_fill, size: 32, color: c.accent)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  final _playerKey = GlobalKey();
  bool _immersive = false;

  Widget _pill(String text, {VoidCallback? onTap, Key? key, bool accent = false}) => GestureDetector(
        key: key,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(color: accent ? const Color(0xFF0A84FF) : Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(18)),
          child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
        ),
      );

  /// The video, with what floats over it: reactions, waiting, Sync.
  Widget _player(PxColors c, WatchState st, List<String> waitingFor, {required bool full}) {
    return Stack(children: [
      Positioned.fill(child: ColoredBox(color: Colors.black, child: KeyedSubtree(key: _playerKey, child: WebViewWidget(controller: _web)))),
      // Taps go to us, not YouTube (its own controls are off; ours keep everyone together).
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: full ? _showControls : null)),
      if (_error.isNotEmpty)
        Positioned.fill(
          child: Container(
            color: Colors.black,
            alignment: Alignment.center,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error, style: const TextStyle(color: Colors.white)),
              CupertinoButton(onPressed: () => launchUrl(Uri.parse('https://youtu.be/${st.video}'), mode: LaunchMode.externalApplication), child: const Text('Open in YouTube')),
            ]),
          ),
        ),
      if (waitingFor.isNotEmpty)
        Positioned(left: 0, right: 0, top: 10, child: Center(child: _pill('Waiting for ${People.instance.nameOf(waitingFor.first)}…'))),
      if (_offSync)
        Positioned(left: 0, right: 0, top: waitingFor.isNotEmpty ? 48 : 10, child: Center(child: _pill('Sync', onTap: _syncNow, key: const ValueKey('watch-sync'), accent: true))),
      for (final f in _floating) _FloatingReaction(key: ObjectKey(f), f: f),
      if (!full) ...[
        Positioned(
          left: 6,
          top: 6,
          child: CupertinoButton(padding: EdgeInsets.zero, minimumSize: const Size(34, 34), onPressed: () => Navigator.pop(context), child: const Icon(CupertinoIcons.chevron_down, color: Colors.white)),
        ),
        Positioned(
          right: 6,
          bottom: 6,
          child: CupertinoButton(
            key: const ValueKey('watch-full'),
            padding: EdgeInsets.zero,
            minimumSize: const Size(34, 34),
            onPressed: _goFull,
            child: const Icon(CupertinoIcons.arrow_up_left_arrow_down_right, color: Colors.white, size: 20),
          ),
        ),
      ],
    ]);
  }

  void _goFull() {
    Haptics.tick();
    unawaited(SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]));
    _showControls();
  }

  void _leaveFull() {
    Haptics.tick();
    unawaited(SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]).then((_) {
      // Sideways again turns it back on.
      return Future<void>.delayed(const Duration(milliseconds: 800), () {
        if (mounted) unawaited(SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]));
      });
    }));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }

  void _showControls() {
    setState(() => _controls = true);
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && !_seeking) setState(() => _controls = false);
    });
  }

  Widget _fullScreen(PxColors c, WatchState st, List<String> waitingFor, double shown, bool canControl) {
    if (!_immersive) {
      _immersive = true;
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    }
    const white = Colors.white;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(child: Center(child: AspectRatio(aspectRatio: 16 / 9, child: _player(c, st, waitingFor, full: true)))),
        IgnorePointer(
          ignoring: !_controls,
          child: AnimatedOpacity(
            opacity: _controls ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: SafeArea(
              child: Stack(children: [
                Positioned(
                  left: 4,
                  top: 4,
                  right: 4,
                  child: Row(children: [
                    CupertinoButton(key: const ValueKey('watch-exit-full'), onPressed: _leaveFull, child: const Icon(CupertinoIcons.arrow_down_right_arrow_up_left, color: white)),
                    Expanded(child: Text(st.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: white, fontWeight: FontWeight.w600))),
                    for (final e in _reactions)
                      GestureDetector(
                        onTap: () => _hub.react(_s, e),
                        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 5), child: Text(e, style: const TextStyle(fontSize: 22))),
                      ),
                  ]),
                ),
                Center(
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    CupertinoButton(onPressed: () => _seekBy(-10), child: Icon(CupertinoIcons.gobackward_10, size: 30, color: canControl ? white : white.withValues(alpha: 0.4))),
                    const SizedBox(width: 30),
                    CupertinoButton(onPressed: _toggle, child: Icon(st.playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill, size: 44, color: canControl ? white : white.withValues(alpha: 0.4))),
                    const SizedBox(width: 30),
                    CupertinoButton(onPressed: () => _seekBy(10), child: Icon(CupertinoIcons.goforward_10, size: 30, color: canControl ? white : white.withValues(alpha: 0.4))),
                  ]),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 4,
                  child: Row(children: [
                    Text(_clock(shown), style: const TextStyle(color: white, fontSize: 12, fontFeatures: [FontFeature.tabularFigures()])),
                    Expanded(
                      child: Slider(
                        value: _duration > 0 ? shown.clamp(0, _duration).toDouble() : 0,
                        max: _duration > 0 ? _duration : 1,
                        activeColor: white,
                        inactiveColor: white.withValues(alpha: 0.3),
                        onChanged: canControl && _duration > 0
                            ? (v) => setState(() {
                                  _seeking = true;
                                  _seekTo = v;
                                })
                            : null,
                        onChangeEnd: (v) async {
                          setState(() => _seeking = false);
                          _showControls();
                          if (await _hub.change(_s, (x) => x.copy(pos: v, at: ServerClock.now()))) unawaited(_js('pxSeek(${v.toStringAsFixed(2)})'));
                        },
                      ),
                    ),
                    Text(_clock(_duration), style: const TextStyle(color: white, fontSize: 12, fontFeatures: [FontFeature.tabularFigures()])),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Future<void> _menu() async {
    final me = _hub.me;
    final st = _s.state;
    await showActions(context, actions: [
      PxAction('Add to Up next', _addToQueue),
      if (st.host == me)
        PxAction(st.hostOnly ? 'Everyone can control' : 'Only I control', () => _hub.change(_s, (x) => x.copy(hostOnly: !st.hostOnly))),
      PxAction('Open in YouTube', () => launchUrl(Uri.parse('https://youtu.be/${st.video}'), mode: LaunchMode.externalApplication)),
    ]);
  }
}

class _Floater {
  final String emoji;
  final double x;
  _Floater(this.emoji, this.x);
}

class _FloatingReaction extends StatelessWidget {
  final _Floater f;
  const _FloatingReaction({super.key, required this.f});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 2300),
        builder: (context, t, child) => Positioned(
          right: 18 + f.x * 60,
          bottom: 10 + t * 150,
          child: Opacity(opacity: (1 - t).clamp(0, 1), child: Transform.scale(scale: 0.8 + t * 0.6, child: child)),
        ),
        child: Text(f.emoji, style: const TextStyle(fontSize: 30)),
      );
}

/// The last messages of the chat (newest at the bottom).
class _ChatTail extends StatelessWidget {
  final String chat;
  const _ChatTail({required this.chat});
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return StreamBuilder<List<Message>>(
      stream: database.messagesDao.watchRecent(chat, 40),
      builder: (context, snap) {
        // Shown the way the chat list shows them (calls, photos, stickers...);
        // hidden signals and Watch's own cards left out.
        final list = (snap.data ?? const <Message>[]).where((m) {
          final t = m.plaintext ?? '';
          return t.isNotEmpty && !t.startsWith('\u0001') && !t.startsWith('\u0017') && messagePreview(t).trim().isNotEmpty;
        }).toList();
        list.sort((a, b) => b.sentAt.compareTo(a.sentAt));
        return ListView.builder(
          reverse: true,
          padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
          itemCount: list.length,
          itemBuilder: (context, i) {
            final m = list[i];
            final mine = m.fromId == WatchHub.instance.me;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: mine ? 'You  ' : '${People.instance.nameOf(m.fromId)}  ', style: TextStyle(color: c.accent, fontWeight: FontWeight.w600)),
                TextSpan(text: messagePreview(m.plaintext), style: TextStyle(color: c.label)),
              ]), style: PxType.subhead),
            );
          },
        );
      },
    );
  }
}

/// The YouTube player page (YouTube's own player, its no-cookie address,
/// without its controls: ours keep everyone together).
const _playerHtml = r'''<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1"><style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#p{position:absolute;inset:0;width:100%;height:100%}</style></head><body><div id="p"></div>
<script>
var player=null,pending=null,tick=null;
function post(o){try{PxW.postMessage(JSON.stringify(o))}catch(e){}}
var tag=document.createElement('script');tag.src='https://www.youtube.com/iframe_api';document.head.appendChild(tag);
function onYouTubeIframeAPIReady(){
  player=new YT.Player('p',{host:'https://www.youtube-nocookie.com',width:'100%',height:'100%',
    playerVars:{controls:0,disablekb:1,modestbranding:1,rel:0,playsinline:1,fs:0,iv_load_policy:3,origin:'https://peerx.win'},
    events:{onReady:function(){post({e:'ready'});if(tick)clearInterval(tick);tick=setInterval(function(){try{post({e:'time',t:player.getCurrentTime()||0,d:player.getDuration()||0,s:player.getPlayerState()})}catch(e){}},500)},
      onStateChange:function(ev){post({e:'state',s:ev.data})},
      onError:function(ev){post({e:'error',c:ev.data})}}});
}
function pxLoad(id,start,play){if(!player)return;if(play)player.loadVideoById({videoId:id,startSeconds:start});else player.cueVideoById({videoId:id,startSeconds:start})}
function pxPlay(){if(player)player.playVideo()}
function pxPause(){if(player)player.pauseVideo()}
function pxSeek(t){if(player)player.seekTo(t,true)}
</script></body></html>''';

@visibleForTesting
String get watchPlayerHtml => _playerHtml;
