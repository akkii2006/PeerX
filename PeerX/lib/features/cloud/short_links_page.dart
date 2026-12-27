import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/cloud/short_link.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import 'cloud_browser.dart' show cloudTry;

/// Makes a short link (any address) and shows it.
Future<void> showShortenSheet(BuildContext context) async {
  final made = await showModalBottomSheet<ShortLink>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.px.groupedBackground,
    builder: (ctx) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom), child: const _ShortenSheet()),
  );
  if (made == null || !context.mounted) return;
  await Clipboard.setData(ClipboardData(text: made.link));
  if (context.mounted) showToast(context, '${made.link.replaceFirst('https://', '')} copied', icon: CupertinoIcons.link);
}

class _ShortenSheet extends StatefulWidget {
  const _ShortenSheet();
  @override
  State<_ShortenSheet> createState() => _ShortenSheetState();
}

class _ShortenSheetState extends State<_ShortenSheet> {
  final _url = TextEditingController();
  final _pw = TextEditingController();
  int _days = 0;
  bool _busy = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    Clipboard.getData('text/plain').then((d) {
      final t = d?.text ?? '';
      if (mounted && _url.text.isEmpty && cleanUrl(t) != null && t.length < 3000) setState(() => _url.text = t.trim());
    });
  }

  Future<void> _make() async {
    final url = cleanUrl(_url.text);
    if (url == null) {
      setState(() => _error = "That isn't a web address");
      return;
    }
    if (carriesSecret(url) && _pw.text.isEmpty) {
      final ok = await showConfirm(context,
          title: 'Add a password?',
          message: 'This is a private PeerX link. Without a password, anyone who gets the short link can open it.',
          confirm: 'Shorten anyway');
      if (!ok || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    ShortLink? made;
    await cloudTry(context, () async {
      made = await ShortLinks.instance.make(url, password: _pw.text, expiresIn: _days == 0 ? null : Duration(days: _days));
    });
    if (!mounted) return;
    if (made != null) {
      Navigator.of(context).pop(made);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Shorten a link', style: PxType.title3.copyWith(color: c.label)),
          const SizedBox(height: Space.l),
          CupertinoTextField(key: const ValueKey('short-url'), controller: _url, placeholder: 'https://', keyboardType: TextInputType.url, autocorrect: false, padding: const EdgeInsets.all(12)),
          const SizedBox(height: Space.m),
          CupertinoTextField(controller: _pw, placeholder: 'Password (optional)', obscureText: true, autocorrect: false, padding: const EdgeInsets.all(12)),
          const SizedBox(height: Space.l),
          CupertinoSlidingSegmentedControl<int>(
            groupValue: _days,
            children: const {1: Text('1 day'), 7: Text('7 days'), 30: Text('30 days'), 0: Text('Always')},
            onValueChanged: (v) => setState(() => _days = v ?? 0),
          ),
          if (_error.isNotEmpty) ...[const SizedBox(height: Space.m), Text(_error, style: PxType.footnote.copyWith(color: c.destructive))],
          const SizedBox(height: Space.xl),
          PxButton(_busy ? 'Making…' : 'Shorten', key: const ValueKey('short-make'), onPressed: _busy ? null : _make),
        ]),
      ),
    );
  }
}

/// My short links (kept on this phone; the server can't read them).
class ShortLinksPage extends StatefulWidget {
  const ShortLinksPage({super.key});
  @override
  State<ShortLinksPage> createState() => _ShortLinksPageState();
}

class _ShortLinksPageState extends State<ShortLinksPage> {
  @override
  Widget build(BuildContext context) {
    final list = ShortLinks.instance.all();
    return PxListPage(
      title: 'Short links',
      actions: [
        CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () async {
            await showShortenSheet(context);
            if (mounted) setState(() {});
          },
          child: const Icon(CupertinoIcons.add),
        ),
      ],
      children: [
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 80),
            child: PxEmptyState(icon: CupertinoIcons.link, title: 'No short links', action: PxButton('Shorten a link', expand: false, onPressed: () async {
              await showShortenSheet(context);
              if (mounted) setState(() {});
            })),
          )
        else
          PxSection(children: [
            for (final s in list)
              PxRow(
                leading: PxRowIcon(s.pw ? CupertinoIcons.lock_fill : CupertinoIcons.link, const Color(0xFFFF5C9A)),
                title: s.link.replaceFirst('https://', ''),
                subtitle: s.url,
                onTap: () => showActions(context, title: s.link.replaceFirst('https://', ''), message: s.url, actions: [
                  PxAction('Copy', () {
                    Clipboard.setData(ClipboardData(text: s.link));
                    showToast(context, 'Copied');
                  }, icon: CupertinoIcons.doc_on_doc),
                  PxAction('Share', () => SharePlus.instance.share(ShareParams(text: s.link)), icon: CupertinoIcons.share),
                  PxAction('Delete', () async {
                    await cloudTry(context, () => ShortLinks.instance.remove(s));
                    if (mounted) setState(() {});
                  }, icon: CupertinoIcons.trash, destructive: true),
                ]),
              ),
          ]),
      ],
    );
  }
}
