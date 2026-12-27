import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/mail/mail_box.dart';
import '../../core/mail/mail_service.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import 'mail_editor.dart';
import 'mail_widgets.dart';

/// Tests: stands in for sending.
@visibleForTesting
Future<String?> Function(MailDraft)? debugSend;

final _emailRe = RegExp(r'^[^\s@<>]+@[^\s@<>]+\.[A-Za-z]{2,}$');

/// Writing an email.
class MailComposePage extends StatefulWidget {
  final MailDraft? draft;
  const MailComposePage({super.key, this.draft});
  @override
  State<MailComposePage> createState() => _MailComposePageState();
}

class _MailComposePageState extends State<MailComposePage> {
  MailService get _s => MailService.instance;
  late final MailDraft _d = widget.draft ?? MailDraft();
  late String _from;
  late final List<String> _to = [..._d.to], _cc = [..._d.cc], _bcc = [..._d.bcc];
  late final List<String> _files = [..._d.files];
  late final _subject = TextEditingController(text: _d.subject);
  final _toCtl = TextEditingController(), _ccCtl = TextEditingController(), _bccCtl = TextEditingController();
  final _toF = FocusNode(), _ccF = FocusNode(), _bccF = FocusNode();
  final _editor = GlobalKey<MailEditorState>();
  late String _html, _text;
  late final String _startHtml;
  bool _showCc = false;
  bool _locked = false;
  bool _format = false;
  bool _editing = false;
  EditorState _state = const EditorState();
  Timer? _save;

  @override
  void initState() {
    super.initState();
    final def = _s.sendFrom.isEmpty ? '' : '${_s.sendFrom}@$mailDomain';
    _from = _d.from.isNotEmpty && _s.sendable.contains(_d.from) ? _d.from : (_s.sendable.contains(def) ? def : (_s.sendable.firstOrNull ?? ''));
    _showCc = _cc.isNotEmpty || _bcc.isNotEmpty;
    var html = _d.html.isNotEmpty ? _d.html : (_d.body.isEmpty ? '' : const HtmlEscape(HtmlEscapeMode.element).convert(_d.body).replaceAll('\n', '<br>'));
    // A new email (or reply) starts with the signature, in grey.
    if (_d.id.isEmpty && _d.body.isEmpty && _d.html.isEmpty) {
      final sig = _s.signature(_from.split('@').first).trim();
      html = '<div><br></div>${sig.isEmpty ? '' : '<div><br></div><div class="px-sig" style="color:#8e8e93">—<br>${const HtmlEscape(HtmlEscapeMode.element).convert(sig).replaceAll('\n', '<br>')}</div>'}';
    }
    _startHtml = _html = html;
    _text = _textOf(html);
    _subject.addListener(_changed);
    for (final f in [_toF, _ccF, _bccF]) {
      f.addListener(() => setState(() {}));
    }
    unawaited(_checkLock());
  }

  static String _textOf(String html) => htmlToText(html.replaceAll(RegExp(r'<div class="px-sig"[\s\S]*?</div>\s*$'), ''));

  @override
  void dispose() {
    _save?.cancel();
    for (final c in [_subject, _toCtl, _ccCtl, _bccCtl]) {
      c.dispose();
    }
    for (final f in [_toF, _ccF, _bccF]) {
      f.dispose();
    }
    super.dispose();
  }

  MailDraft get _current => MailDraft(
        id: _d.id, from: _from, to: _to, cc: _cc, bcc: _bcc, subject: _subject.text,
        body: htmlToText(_html), html: _html, quote: _d.quote, files: _files, inReplyTo: _d.inReplyTo, references: _d.references);

  bool get _empty => _to.isEmpty && _cc.isEmpty && _bcc.isEmpty && _subject.text.trim().isEmpty && _text.trim().isEmpty && _files.isEmpty;

  void _bodyChanged(String html, String text) {
    _html = html;
    _text = text;
    _changed();
  }

  /// Drafts keep themselves as you write.
  void _changed() {
    _save?.cancel();
    _save = Timer(const Duration(seconds: 2), () async {
      if (_empty) return;
      final d = _current;
      await _s.saveDraft(d);
      _d.id = d.id;
    });
  }

  Future<void> _checkLock() async {
    final all = [..._to, ..._cc, ..._bcc];
    final v = await _s.allPeerx(all);
    if (mounted && v != _locked) setState(() => _locked = v);
  }

  void _add(List<String> list, TextEditingController ctl, [String? value]) {
    final v = (value ?? ctl.text).trim().replaceAll(RegExp(r'[,;]+$'), '').trim();
    if (v.isEmpty) return;
    if (!_emailRe.hasMatch(addrIn(v))) {
      showToast(context, "That email doesn't look right");
      return;
    }
    if (!list.map(addrIn).contains(addrIn(v))) setState(() => list.add(v));
    ctl.clear();
    setState(() {});
    _changed();
    unawaited(_checkLock());
  }

  /// People I email most and lately, narrowed as I type.
  List<String> _suggest(String q, List<String> list) => _s.suggestions(q, skip: {..._to, ..._cc, ..._bcc}.map(addrIn).toSet());

  Future<void> _pickFrom() async {
    await showActions(context, actions: [
      for (final a in _s.sendable) PxAction('${a == _from ? '✓ ' : ''}$a', () => setState(() => _from = a)),
      for (final a in _s.mailAddresses)
        PxAction('New random alias · ${a.name}', () async {
          final (err, name) = await _s.newAlias(a.name);
          if (!mounted) return;
          if (err != null) {
            showToast(context, err);
          } else {
            setState(() => _from = '$name@$mailDomain');
          }
        }),
    ]);
  }

  Future<void> _attach() async {
    await showActions(context, actions: [
      PxAction('Photos', () async {
        final picked = await ImagePicker().pickMultipleMedia(limit: 20);
        if (picked.isNotEmpty && mounted) setState(() => _files.addAll(picked.map((x) => x.path)));
        _changed();
      }),
      PxAction('Files', () async {
        final r = await FilePicker.pickFiles(allowMultiple: true, type: FileType.any);
        final paths = r?.files.map((f) => f.path).whereType<String>().toList() ?? const <String>[];
        if (paths.isNotEmpty && mounted) setState(() => _files.addAll(paths));
        _changed();
      }),
      if (CloudStore.instance.loggedIn) PxAction('PeerX Cloud', _fromCloud),
    ]);
  }

  Future<void> _fromCloud() async {
    final files = CloudStore.instance.items.where((i) => i.done && !i.isFolder && !i.meta.hidden).toList()..sort((a, b) => b.meta.added.compareTo(a.meta.added));
    if (files.isEmpty) {
      showToast(context, 'Nothing in PeerX Cloud');
      return;
    }
    await showActions(context, actions: [
      for (final f in files.take(40))
        PxAction(f.name, () async {
          try {
            final local = await CloudStore.instance.open(f);
            if (mounted) setState(() => _files.add(local.path));
            _changed();
          } catch (_) {
            if (mounted) showToast(context, "Couldn't download that");
          }
        }),
    ]);
  }

  Future<void> _cancel() async {
    _save?.cancel();
    if (_empty) {
      if (_d.id.isNotEmpty) await _s.dropDraft(_d.id);
      if (mounted) Navigator.pop(context);
      return;
    }
    bool? keep;
    await showActions(context, actions: [
      PxAction('Keep draft', () => keep = true),
      PxAction('Delete draft', () => keep = false, destructive: true),
    ]);
    if (keep == null) return;
    if (keep!) {
      await _s.saveDraft(_current);
    } else if (_d.id.isNotEmpty) {
      await _s.dropDraft(_d.id);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _send() async {
    _add(_to, _toCtl);
    _add(_cc, _ccCtl);
    _add(_bcc, _bccCtl);
    if (_to.isEmpty && _cc.isEmpty && _bcc.isEmpty) {
      showToast(context, 'Add someone to send to');
      return;
    }
    if (_from.isEmpty) {
      showToast(context, 'Add an address first');
      return;
    }
    _save?.cancel();
    final d = _current;
    if (d.id.isEmpty) d.id = '${DateTime.now().millisecondsSinceEpoch}';
    await _s.saveDraft(d);
    if (!mounted) return;
    final nav = Navigator.of(context, rootNavigator: true);
    Navigator.pop(context);
    Haptics.send();
    sendWithUndo(nav, d, send: debugSend);
  }

  Widget _field(String label, List<String> list, TextEditingController ctl, FocusNode focus, {Key? key, Widget? trailing}) {
    final c = context.px;
    final sug = focus.hasFocus ? _suggest(ctl.text, list) : const <String>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          SizedBox(width: 56, child: Text(label, style: PxType.subhead.copyWith(color: c.secondaryLabel))),
          Expanded(
            child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final v in list)
                GestureDetector(
                  onTap: () {
                    setState(() => list.remove(v));
                    _changed();
                    unawaited(_checkLock());
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(100)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(nameIn(v), style: PxType.subhead.copyWith(color: c.label)),
                      const SizedBox(width: 4),
                      Icon(CupertinoIcons.xmark, size: 11, color: c.secondaryLabel),
                    ]),
                  ),
                ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 120),
                child: IntrinsicWidth(
                  child: CupertinoTextField(
                    key: key,
                    controller: ctl,
                    focusNode: focus,
                    decoration: null,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    enableSuggestions: false,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    style: PxType.body.copyWith(color: c.label),
                    onChanged: (v) {
                      if (v.endsWith(',') || v.endsWith(' ') || v.endsWith(';')) {
                        _add(list, ctl);
                      } else {
                        setState(() {});
                      }
                    },
                    onSubmitted: (_) => _add(list, ctl),
                    onEditingComplete: () => _add(list, ctl),
                  ),
                ),
              ),
            ]),
          ),
          if (trailing != null) trailing,
        ]),
      ),
      for (final s in sug)
        InkWell(
          key: ValueKey('mail-suggest-${addrIn(s)}'),
          onTap: () {
            _add(list, ctl, s);
            focus.requestFocus();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 7, Space.l, 7),
            child: Row(children: [
              MailAvatar(name: nameIn(s), addr: addrIn(s), size: 30),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(nameIn(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600)),
                  if (nameIn(s) != addrIn(s)) Text(addrIn(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: c.secondaryLabel)),
                ]),
              ),
            ]),
          ),
        ),
      Divider(height: 1, color: c.separator.withOpacity(0.5)),
    ]);
  }

  Future<void> _link() async {
    final url = TextEditingController(text: 'https://');
    final ok = await showCupertinoDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Link'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(key: const ValueKey('mail-link-url'), controller: url, autofocus: true, keyboardType: TextInputType.url, autocorrect: false),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    var u = url.text.trim();
    url.dispose();
    if (ok != true || u.length < 4) return;
    if (!u.contains('://') && !u.startsWith('mailto:')) u = 'https://$u';
    await _editor.currentState?.run('link', {'u': u, 't': u.replaceFirst(RegExp(r'^https?://'), '')});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final kb = MediaQuery.of(context).viewInsets.bottom > 0;
    final suggesting = _toF.hasFocus || _ccF.hasFocus || _bccF.hasFocus;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_cancel());
      },
      child: Scaffold(
        backgroundColor: c.background,
        appBar: PxTopBar(
          back: false,
          leading: Padding(
            padding: const EdgeInsets.only(left: Space.m),
            child: CupertinoButton(key: const ValueKey('mail-compose-cancel'), padding: const EdgeInsets.symmetric(horizontal: 6), onPressed: _cancel, child: const Text('Cancel')),
          ),
          title: Text(_d.inReplyTo.isNotEmpty ? 'Reply' : (_d.quote.isNotEmpty ? 'Forward' : 'New email')),
          actions: [
            CupertinoButton(key: const ValueKey('mail-compose-send'), padding: const EdgeInsets.only(right: 6), onPressed: _send, child: Icon(CupertinoIcons.arrow_up_circle_fill, size: 32, color: c.accent)),
          ],
        ),
        body: SafeArea(
          bottom: !kb,
          child: Column(children: [
            // While picking people, the list gets the room.
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: max(140.0, suggesting ? MediaQuery.of(context).size.height - MediaQuery.of(context).viewInsets.bottom - 170 : MediaQuery.of(context).size.height * 0.38)),
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  InkWell(
                    key: const ValueKey('mail-compose-from'),
                    onTap: _pickFrom,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 12),
                      child: Row(children: [
                        SizedBox(width: 56, child: Text('From', style: PxType.subhead.copyWith(color: c.secondaryLabel))),
                        Expanded(child: Text(_from, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.body.copyWith(color: c.label))),
                        Icon(CupertinoIcons.chevron_down, size: 14, color: c.secondaryLabel),
                      ]),
                    ),
                  ),
                  Divider(height: 1, color: c.separator.withOpacity(0.5)),
                  _field('To', _to, _toCtl, _toF,
                      key: const ValueKey('mail-compose-to'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (_locked) Icon(CupertinoIcons.lock_fill, size: 14, color: c.success),
                        if (!_showCc) CupertinoButton(padding: const EdgeInsets.only(left: 8), minSize: 28, onPressed: () => setState(() => _showCc = true), child: Text('Cc/Bcc', style: PxType.footnote.copyWith(color: c.accent))),
                      ])),
                  if (_showCc) ...[_field('Cc', _cc, _ccCtl, _ccF, key: const ValueKey('mail-compose-cc')), _field('Bcc', _bcc, _bccCtl, _bccF, key: const ValueKey('mail-compose-bcc'))],
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.l),
                    child: CupertinoTextField(
                      key: const ValueKey('mail-compose-subject'),
                      controller: _subject,
                      placeholder: 'Subject',
                      decoration: null,
                      textCapitalization: TextCapitalization.sentences,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      style: PxType.body.copyWith(color: c.label, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Divider(height: 1, color: c.separator.withOpacity(0.5)),
                ]),
              ),
            ),
            Expanded(
              child: Offstage(
                offstage: suggesting && kb,
                child: MailEditor(
                  key: _editor,
                  html: _startHtml,
                  quote: _d.quote,
                  onChanged: _bodyChanged,
                  onFocus: (v) => setState(() => _editing = v),
                  onState: (st) => setState(() => _state = st),
                ),
              ),
            ),
            if (_files.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 4), children: [
                  for (final f in _files)
                    Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(10)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(CupertinoIcons.doc, size: 14, color: c.secondaryLabel),
                        const SizedBox(width: 4),
                        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160), child: Text(f.split('/').last, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: c.label))),
                        GestureDetector(onTap: () => setState(() => _files.remove(f)), child: Padding(padding: const EdgeInsets.only(left: 6), child: Icon(CupertinoIcons.xmark, size: 12, color: c.secondaryLabel))),
                      ]),
                    ),
                ]),
              ),
            Container(
              decoration: BoxDecoration(color: c.background, border: Border(top: BorderSide(color: c.separator.withOpacity(0.5), width: 0.5))),
              child: Row(children: [
                CupertinoButton(
                  key: const ValueKey('mail-compose-format'),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  onPressed: () {
                    setState(() => _format = !_format);
                    if (_format && !_editing) unawaited(_editor.currentState?.focus());
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: _format ? c.accent.withOpacity(0.16) : Colors.transparent, borderRadius: BorderRadius.circular(8)),
                    child: Text('Aa', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: _format ? c.accent : c.label)),
                  ),
                ),
                if (_format)
                  Expanded(child: MailFormatBar(state: _state, run: (cmd, [v]) => _editor.currentState?.run(cmd, v), onLink: _link))
                else ...[
                  CupertinoButton(key: const ValueKey('mail-compose-attach'), padding: const EdgeInsets.symmetric(horizontal: 10), onPressed: _attach, child: Icon(CupertinoIcons.paperclip, color: c.label)),
                  const Spacer(),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Sends after 5 seconds, with an Undo bar meanwhile. Undo brings the
/// email back to edit.
void sendWithUndo(NavigatorState nav, MailDraft d, {Future<String?> Function(MailDraft)? send}) {
  final go = send ?? MailService.instance.send;
  final overlay = nav.overlay;
  if (overlay == null) {
    unawaited(go(d));
    return;
  }
  var undone = false;
  OverlayEntry? entry;
  void hide() {
    final e = entry;
    entry = null;
    if (e != null && e.mounted) e.remove();
  }

  final timer = Timer(const Duration(seconds: 5), () async {
    hide();
    if (undone) return;
    final err = await go(d);
    if (err != null && nav.mounted) showToast(nav.context, err);
  });
  entry = OverlayEntry(builder: (ctx) {
    final c = ctx.px;
    return Positioned(
      left: Space.l,
      right: Space.l,
      bottom: MediaQuery.of(ctx).padding.bottom + 90,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.only(left: Space.l, right: 4),
          decoration: BoxDecoration(color: c.elevated, borderRadius: BorderRadius.circular(14), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12)]),
          child: Row(children: [
            const CupertinoActivityIndicator(radius: 8),
            const SizedBox(width: 10),
            Expanded(child: Text('Sending', style: PxType.subhead.copyWith(color: c.label))),
            CupertinoButton(
              key: const ValueKey('mail-undo-send'),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              onPressed: () {
                undone = true;
                timer.cancel();
                hide();
                if (nav.mounted) unawaited(pushPage(nav.context, MailComposePage(draft: d), fullscreen: true));
              },
              child: Text('Undo', style: PxType.subhead.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
      ),
    );
  });
  overlay.insert(entry!);
}
