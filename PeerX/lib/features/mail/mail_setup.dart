import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/mail/mail_service.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';

/// The first time: a name, then where mail is kept.
class MailSetupPage extends StatefulWidget {
  final bool inTab;
  const MailSetupPage({super.key, this.inTab = false});
  @override
  State<MailSetupPage> createState() => _MailSetupPageState();
}

class _MailSetupPageState extends State<MailSetupPage> {
  final _name = TextEditingController();
  Timer? _debounce;
  bool? _free;
  String _why = '';
  bool _busy = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _name.dispose();
    super.dispose();
  }

  void _changed(String v) {
    setState(() {
      _free = null;
      _why = '';
    });
    _debounce?.cancel();
    final name = v.trim().toLowerCase();
    if (name.length < 2) return;
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      final r = await MailService.instance.check(name);
      if (!mounted || _name.text.trim().toLowerCase() != name) return;
      setState(() {
        _free = r.free;
        _why = r.why;
      });
    });
  }

  Future<void> _create() async {
    FocusScope.of(context).unfocus();
    bool? cloud;
    await showActions(context, title: 'Keep mail', actions: [
      PxAction('On this device', () => cloud = false),
      PxAction('In PeerX Cloud', () => cloud = true),
    ]);
    if (cloud == null || !mounted) return;
    setState(() => _busy = true);
    final err = await MailService.instance.setup(_name.text, cloud: cloud!);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      showToast(context, err);
    } else {
      Haptics.success();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: PxTopBar(title: const Text('Mail'), back: !widget.inTab),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Space.xxl),
          child: Column(children: [
            const Spacer(),
            Icon(CupertinoIcons.envelope_fill, size: 72, color: c.accent),
            const SizedBox(height: Space.l),
            Text('PeerX Mail', style: PxType.title2.copyWith(color: c.label)),
            const SizedBox(height: Space.xl),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: Space.l),
              decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(Radii.card)),
              child: Row(children: [
                Expanded(
                  child: CupertinoTextField(
                    key: const ValueKey('mail-setup-name'),
                    controller: _name,
                    placeholder: 'name',
                    autocorrect: false,
                    enableSuggestions: false,
                    textCapitalization: TextCapitalization.none,
                    maxLength: 32,
                    decoration: null,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    style: PxType.body.copyWith(color: c.label),
                    onChanged: _changed,
                  ),
                ),
                Text('@$mailDomain', style: PxType.body.copyWith(color: c.secondaryLabel)),
                const SizedBox(width: Space.s),
                if (_free == true) Icon(CupertinoIcons.checkmark_circle_fill, color: c.success, size: 20),
                if (_free == false) Icon(CupertinoIcons.xmark_circle_fill, color: c.destructive, size: 20),
              ]),
            ),
            if (_why.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Space.s), child: Text(_why, style: PxType.footnote.copyWith(color: c.destructive), textAlign: TextAlign.center)),
            const Spacer(),
            PxButton('Create', key: const ValueKey('mail-setup-create'), busy: _busy, onPressed: _free == true && !_busy ? _create : null),
          ]),
        ),
      ),
    );
  }
}
