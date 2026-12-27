import 'dart:async';
import 'dart:io';
import '../../core/lock/app_lock.dart';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/wallet/btc_wallet.dart';
import '../../core/wallet/eth_wallet.dart';
import '../../core/wallet/wallet_keys.dart';
import '../../core/wallet/wallet_service.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';

const _screen = MethodChannel('peerx/call');

/// Blocks screenshots while the phrase is on screen (Android).
void _secure(bool on) {
  if (!Platform.isAndroid) return;
  AppLock.instance.secureScreen(on);
}

class _WordGrid extends StatelessWidget {
  final List<String> words;
  const _WordGrid(this.words);

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    Widget cell(int i) => Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
          decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(Radii.row)),
          child: Row(children: [
            SizedBox(width: 24, child: Text('${i + 1}', style: PxType.footnote.copyWith(color: c.tertiaryLabel))),
            Expanded(child: Text(words[i], style: PxType.body.copyWith(color: c.label, fontWeight: FontWeight.w600))),
          ]),
        );
    final half = (words.length / 2).ceil();
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Column(children: [for (var i = 0; i < half; i++) Padding(padding: const EdgeInsets.only(bottom: Space.xs), child: cell(i))])),
      const SizedBox(width: Space.xs),
      Expanded(child: Column(children: [for (var i = half; i < words.length; i++) Padding(padding: const EdgeInsets.only(bottom: Space.xs), child: cell(i))])),
    ]);
  }
}

class _Check extends StatelessWidget {
  final bool value;
  final String text;
  final ValueChanged<bool> onChanged;
  const _Check({required this.value, required this.text, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Pressable(
      onTap: () {
        Haptics.tick();
        onChanged(!value);
      },
      scale: 0.99,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.s),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(value ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle, color: value ? c.accent : c.tertiaryLabel, size: 26),
          const SizedBox(width: Space.m),
          Expanded(child: Text(text, style: PxType.subhead.copyWith(color: c.label))),
        ]),
      ),
    );
  }
}

Widget _page(BuildContext context, String title, List<Widget> children) {
  final c = context.px;
  return Scaffold(
    backgroundColor: c.groupedBackground,
    extendBodyBehindAppBar: true,
    appBar: PxTopBar(title: Text(title)),
    body: ListView(
      padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.xl, bottom: Space.xxxl),
      children: children,
    ),
  );
}

// ── Create ───────────────────────────────────────────────────────────────────

/// Step 1: the 24 words, with two boxes to tick. Step 2: type three of them back.
class CreateWalletPage extends StatefulWidget {
  const CreateWalletPage({super.key});

  @override
  State<CreateWalletPage> createState() => _CreateWalletPageState();
}

class _CreateWalletPageState extends State<CreateWalletPage> {
  late final String _phrase = WalletKeys.generatePhrase();
  bool _wrote = false;
  bool _mine = false;

  @override
  void initState() {
    super.initState();
    _secure(true);
  }

  @override
  void dispose() {
    _secure(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final words = _phrase.split(' ');
    return _page(context, 'Recovery phrase', [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Text('Write these 24 words on paper, in order. They are the only way to get your money back.', style: PxType.subhead.copyWith(color: c.secondaryLabel)),
      ),
      const SizedBox(height: Space.l),
      Padding(padding: const EdgeInsets.symmetric(horizontal: Space.page), child: _WordGrid(words)),
      const SizedBox(height: Space.l),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Column(children: [
          _Check(value: _wrote, text: 'I have written down all 24 words.', onChanged: (v) => setState(() => _wrote = v)),
          _Check(value: _mine, text: 'I understand this is fully my responsibility. If I lose these words, my money is gone for good.', onChanged: (v) => setState(() => _mine = v)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.l),
        child: PxButton('Continue', onPressed: _wrote && _mine ? () => pushPage(context, _VerifyPage(phrase: _phrase)) : null),
      ),
    ]);
  }
}

class _VerifyPage extends StatefulWidget {
  final String phrase;
  const _VerifyPage({required this.phrase});

  @override
  State<_VerifyPage> createState() => _VerifyPageState();
}

class _VerifyPageState extends State<_VerifyPage> {
  late final List<int> _ask = (() {
    final r = Random.secure();
    final s = <int>{};
    while (s.length < 3) {
      s.add(r.nextInt(24));
    }
    return s.toList()..sort();
  })();
  late final _fields = [for (final _ in _ask) TextEditingController()];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _finish() async {
    final words = widget.phrase.split(' ');
    for (var i = 0; i < _ask.length; i++) {
      if (_fields[i].text.trim().toLowerCase() != words[_ask[i]]) {
        Haptics.warning();
        setState(() => _error = 'Those do not match. Check your paper.');
        return;
      }
    }
    setState(() => _busy = true);
    await WalletKeys.instance.save(widget.phrase);
    unawaited(BtcWallet.instance.refresh());
    unawaited(EthWallet.instance.refresh());
    WalletService.instance.notifyListeners2();
    Haptics.success();
    if (!mounted) return;
    final nav = Navigator.of(context);
    nav.pop(); // this page
    nav.pop(); // the phrase page, back to Money
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return _page(context, 'Check your words', [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Text('Type the words you wrote down.', style: PxType.subhead.copyWith(color: c.secondaryLabel)),
      ),
      const SizedBox(height: Space.l),
      PxSection(children: [
        for (var i = 0; i < _ask.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs),
            child: Row(children: [
              SizedBox(width: 90, child: Text('Word ${_ask[i] + 1}', style: PxType.body.copyWith(color: c.secondaryLabel))),
              Expanded(
                child: TextField(
                  controller: _fields[i],
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.none,
                  style: PxType.body.copyWith(color: c.label),
                  onChanged: (_) => setState(() => _error = null),
                  decoration: const InputDecoration(border: InputBorder.none),
                ),
              ),
            ]),
          ),
      ]),
      if (_error != null)
        Padding(padding: const EdgeInsets.symmetric(horizontal: Space.page), child: Text(_error!, style: PxType.subhead.copyWith(color: c.destructive))),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.l),
        child: PxButton('Create wallet', busy: _busy, onPressed: _busy || _fields.any((f) => f.text.trim().isEmpty) ? null : _finish),
      ),
    ]);
  }
}

// ── Restore ──────────────────────────────────────────────────────────────────

class RestoreWalletPage extends StatefulWidget {
  const RestoreWalletPage({super.key});

  @override
  State<RestoreWalletPage> createState() => _RestoreWalletPageState();
}

class _RestoreWalletPageState extends State<RestoreWalletPage> {
  final _words = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _secure(true);
  }

  @override
  void dispose() {
    _words.clear();
    _words.dispose();
    _secure(false);
    super.dispose();
  }

  Future<void> _restore() async {
    final p = WalletKeys.clean(_words.text);
    if (p == null) {
      Haptics.warning();
      setState(() => _error = 'Those words are not a valid recovery phrase.');
      return;
    }
    setState(() => _busy = true);
    await WalletKeys.instance.save(p);
    unawaited(BtcWallet.instance.refresh());
    unawaited(EthWallet.instance.refresh());
    WalletService.instance.notifyListeners2();
    Haptics.success();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return _page(context, 'Restore', [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Text('Enter your 12 or 24 words, separated by spaces.', style: PxType.subhead.copyWith(color: c.secondaryLabel)),
      ),
      const SizedBox(height: Space.l),
      PxSection(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
          child: TextField(
            controller: _words,
            minLines: 4,
            maxLines: 6,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            onChanged: (_) => setState(() => _error = null),
            style: PxType.body.copyWith(color: c.label),
            decoration: const InputDecoration(border: InputBorder.none),
          ),
        ),
      ]),
      if (_error != null)
        Padding(padding: const EdgeInsets.symmetric(horizontal: Space.page), child: Text(_error!, style: PxType.subhead.copyWith(color: c.destructive))),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.l),
        child: PxButton('Restore wallet', busy: _busy, onPressed: _busy || _words.text.trim().isEmpty ? null : _restore),
      ),
    ]);
  }
}

// ── Show the phrase again ────────────────────────────────────────────────────

class ShowPhrasePage extends StatefulWidget {
  const ShowPhrasePage({super.key});

  @override
  State<ShowPhrasePage> createState() => _ShowPhrasePageState();
}

class _ShowPhrasePageState extends State<ShowPhrasePage> {
  @override
  void initState() {
    super.initState();
    _secure(true);
  }

  @override
  void dispose() {
    _secure(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = WalletKeys.instance.phrase;
    if (p == null) return _page(context, 'Recovery phrase', const []);
    return _page(context, 'Recovery phrase', [
      Padding(padding: const EdgeInsets.symmetric(horizontal: Space.page), child: _WordGrid(p.split(' '))),
      const SizedBox(height: Space.l),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Text('Never share these words or type them anywhere else.', style: PxType.footnote.copyWith(color: context.px.secondaryLabel)),
      ),
    ]);
  }
}
