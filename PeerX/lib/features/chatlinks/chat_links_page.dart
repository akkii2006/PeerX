import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/attachments/attachment.dart' show guessMime;
import '../../core/chatlinks/chat_link_service.dart';
import '../../core/settings/settings_service.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import '../../core/cloud/cloud_store.dart' show extOf;

String _left(ChatLink l) {
  if (l.forever) return 'Forever';
  final d = Duration(milliseconds: l.expires - DateTime.now().millisecondsSinceEpoch);
  if (d.isNegative) return 'Ended';
  if (d.inHours >= 1) return '${d.inHours}h ${d.inMinutes % 60}m left';
  if (d.inMinutes >= 1) return '${d.inMinutes} min left';
  return '${d.inSeconds}s left';
}

/// You > Chat links: my open links, and a new one.
class ChatLinksPage extends StatefulWidget {
  const ChatLinksPage({super.key});
  @override
  State<ChatLinksPage> createState() => _ChatLinksPageState();
}

class _ChatLinksPageState extends State<ChatLinksPage> {
  final s = ChatLinkService.instance;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    s.load();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _new() async {
    final l = await showModalBottomSheet<ChatLink>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.px.groupedBackground,
      builder: (ctx) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom), child: const _NewLinkSheet()),
    );
    if (l == null || !mounted) return;
    await Clipboard.setData(ClipboardData(text: l.url));
    if (mounted) showToast(context, 'Link copied', icon: CupertinoIcons.link);
    unawaited(SharePlus.instance.share(ShareParams(text: l.url)));
  }

  void _menu(ChatLink l) {
    showActions(context, title: l.name, actions: [
      PxAction('Copy link', () {
        Clipboard.setData(ClipboardData(text: l.url));
        showToast(context, 'Link copied');
      }, icon: CupertinoIcons.doc_on_doc),
      PxAction('Share', () => SharePlus.instance.share(ShareParams(text: l.url)), icon: CupertinoIcons.share),
      PxAction('End now', () async {
        final ok = await showConfirm(context, title: 'End this link?', message: 'The chats on it are deleted.', confirm: 'End', destructive: true);
        if (ok) await s.end(l);
      }, icon: CupertinoIcons.stop_circle, destructive: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final live = s.links.where((l) => l.live).toList();
        return PxListPage(
          title: 'Chat links',
          actions: [CupertinoButton(key: const ValueKey('chatlink-new'), padding: EdgeInsets.zero, onPressed: _new, child: const Icon(CupertinoIcons.add))],
          children: [
            if (live.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 80),
                child: PxEmptyState(icon: CupertinoIcons.link, title: 'No chat links', action: PxButton('New chat link', expand: false, onPressed: _new)),
              )
            else
              PxSection(children: [
                for (final l in live)
                  PxRow(
                    leading: PxRowIcon(l.temp ? CupertinoIcons.person_crop_circle_badge_exclam : CupertinoIcons.person_crop_circle, l.forever ? c.destructive : const Color(0xFFFF5C9A)),
                    title: l.name,
                    subtitle: '${_left(l)} · ${s.chats.where((x) => x.link == l.id).length} chats',
                    chevron: true,
                    onTap: () => _menu(l),
                  ),
              ]),
            if (s.chats.isNotEmpty)
              PxSection(children: [
                PxRow(leading: PxRowIcon(CupertinoIcons.globe, const Color(0xFF30B0C7)), title: 'Web chats', trailing: s.unread > 0 ? PxBadge(s.unread) : null, chevron: true, onTap: () => pushPage(context, const WebChatsPage())),
              ]),
          ],
        );
      },
    );
  }
}

class _NewLinkSheet extends StatefulWidget {
  const _NewLinkSheet();
  @override
  State<_NewLinkSheet> createState() => _NewLinkSheetState();
}

class _NewLinkSheetState extends State<_NewLinkSheet> {
  int _minutes = 5;
  bool _temp = false;
  final _name = TextEditingController(text: 'Anonymous');
  String? _pic;
  bool _busy = false;
  String _error = '';

  Future<void> _pickPic() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 160, maxHeight: 160, imageQuality: 70);
      if (x == null) return;
      final b = await File(x.path).readAsBytes();
      if (b.length > 40 * 1024) {
        if (mounted) setState(() => _error = 'Pick a smaller picture');
        return;
      }
      if (mounted) setState(() => _pic = base64Encode(b));
    } catch (_) {}
  }

  Future<void> _make() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final me = SettingsService().displayName.trim();
      final l = await ChatLinkService.instance.create(minutes: _minutes, temp: _temp, name: _temp ? _name.text : (me.isEmpty ? 'PeerX' : me), pic: _temp ? _pic : null);
      if (mounted) Navigator.of(context).pop(l);
    } catch (e) {
      if (mounted) setState(() {
        _busy = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('New chat link', style: PxType.title3.copyWith(color: c.label)),
          const SizedBox(height: Space.l),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in chatLinkDurations.entries)
              ChoiceChip(
                key: ValueKey('chatlink-${e.key}'),
                label: Text(e.value, style: TextStyle(color: e.key == 0 ? c.destructive : null, fontWeight: e.key == 0 ? FontWeight.w600 : null)),
                selected: _minutes == e.key,
                onSelected: (_) => setState(() => _minutes = e.key),
              ),
          ]),
          const SizedBox(height: Space.l),
          CupertinoSlidingSegmentedControl<bool>(
            groupValue: _temp,
            children: const {false: Text('As me'), true: Text('Temp ID')},
            onValueChanged: (v) => setState(() => _temp = v ?? false),
          ),
          if (_temp) ...[
            const SizedBox(height: Space.m),
            Row(children: [
              if (_minutes == 0)
                GestureDetector(
                  onTap: _pickPic,
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: c.fill,
                    backgroundImage: _pic == null ? null : MemoryImage(base64Decode(_pic!)),
                    child: _pic == null ? Icon(CupertinoIcons.camera, color: c.secondaryLabel, size: 20) : null,
                  ),
                ),
              if (_minutes == 0) const SizedBox(width: Space.m),
              Expanded(child: CupertinoTextField(controller: _name, placeholder: 'Name', maxLength: 40, padding: const EdgeInsets.all(12))),
            ]),
          ],
          if (_error.isNotEmpty) ...[const SizedBox(height: Space.m), Text(_error, style: PxType.footnote.copyWith(color: c.destructive))],
          const SizedBox(height: Space.xl),
          PxButton(_busy ? 'Making…' : 'Make link', key: const ValueKey('chatlink-make'), onPressed: _busy ? null : _make),
        ]),
      ),
    );
  }
}

/// People chatting with me through my links.
class WebChatsPage extends StatelessWidget {
  const WebChatsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = ChatLinkService.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final list = [...s.chats]..sort((a, b) => b.last.compareTo(a.last));
        return PxListPage(
          title: 'Web chats',
          actions: [CupertinoButton(padding: EdgeInsets.zero, onPressed: () => pushPage(context, const ChatLinksPage()), child: const Icon(CupertinoIcons.link))],
          children: [
            if (list.isEmpty)
              const Padding(padding: EdgeInsets.only(top: 80), child: PxEmptyState(icon: CupertinoIcons.globe, title: 'No web chats yet'))
            else
              PxSection(children: [
                for (final chat in list)
                  PxRow(
                    leading: PxRowIcon(CupertinoIcons.globe, const Color(0xFF30B0C7)),
                    title: chat.name,
                    subtitle: [
                      s.linkOf(chat.link)?.name ?? '',
                      if (chat.messages.isNotEmpty) chat.messages.last.fileName ?? chat.messages.last.text,
                    ].where((x) => x.isNotEmpty).join(' · '),
                    trailing: chat.unread > 0 ? PxBadge(chat.unread) : null,
                    chevron: true,
                    onTap: () => pushPage(context, WebChatPage(chat: chat)),
                  ),
              ]),
          ],
        );
      },
    );
  }
}

/// One web chat.
class WebChatPage extends StatefulWidget {
  final WebChat chat;
  const WebChatPage({super.key, required this.chat});
  @override
  State<WebChatPage> createState() => _WebChatPageState();
}

class _WebChatPageState extends State<WebChatPage> {
  final s = ChatLinkService.instance;
  final _text = TextEditingController();
  final _scroll = ScrollController();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    s.openChat = widget.chat.key;
    s.markRead(widget.chat);
    s.addListener(_changed);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    if (s.openChat == widget.chat.key) s.openChat = null;
    s.removeListener(_changed);
    _tick?.cancel();
    super.dispose();
  }

  void _changed() {
    s.markRead(widget.chat);
    if (mounted) setState(() {});
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    try {
      await s.sendText(widget.chat, t);
      _text.clear();
    } catch (e) {
      if (mounted) showToast(context, e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _attach() async {
    await showActions(context, actions: [
      PxAction('Photos', () async {
        try {
          final list = await ImagePicker().pickMultipleMedia(requestFullMetadata: false);
          var n = 0;
          for (final x in list) {
            n++;
            final video = guessMime(x.name).startsWith('video/');
            final name = '${video ? 'Video' : 'Photo'}_$n.${extOf(x.name, fallback: video ? 'mov' : 'jpg')}';
            await s.sendFile(widget.chat, x.path, name, guessMime(name));
          }
        } catch (e) {
          if (mounted) showToast(context, e.toString().replaceFirst('Exception: ', ''));
        }
      }, icon: CupertinoIcons.photo_on_rectangle),
      PxAction('Files', () async {
        try {
          final r = await FilePicker.pickFiles(type: FileType.any);
          final f = r?.files.firstOrNull;
          if (f?.path == null) return;
          await s.sendFile(widget.chat, f!.path!, f.name, guessMime(f.name));
        } catch (e) {
          if (mounted) showToast(context, e.toString().replaceFirst('Exception: ', ''));
        }
      }, icon: CupertinoIcons.doc),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final link = s.linkOf(widget.chat.link);
    final msgs = widget.chat.messages.reversed.toList();
    return Scaffold(
      backgroundColor: c.background,
      appBar: PxTopBar(
        title: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(widget.chat.name),
          if (link != null) Text(link.forever ? 'Web' : 'Web · ${_left(link)}', style: PxType.caption.copyWith(color: c.secondaryLabel)),
        ]),
        actions: [
          CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () async {
              final ok = await showConfirm(context, title: 'Delete this chat?', confirm: 'Delete', destructive: true);
              if (!ok || !context.mounted) return;
              await s.deleteChat(widget.chat);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Icon(CupertinoIcons.trash),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            reverse: true,
            padding: const EdgeInsets.all(Space.m),
            itemCount: msgs.length,
            itemBuilder: (context, i) {
              final m = msgs[i];
              final bg = m.mine ? c.sent : c.received;
              final fg = m.mine ? c.onSent : c.onReceived;
              Widget body;
              if (m.file != null) {
                final img = (m.mime ?? '').startsWith('image/');
                body = GestureDetector(
                  onTap: () => OpenFilex.open(m.file!),
                  child: img
                      ? ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(File(m.file!), width: 220, fit: BoxFit.cover, cacheWidth: 600, errorBuilder: (_, __, ___) => Text(m.fileName ?? 'File', style: TextStyle(color: fg))))
                      : Row(mainAxisSize: MainAxisSize.min, children: [Icon(CupertinoIcons.doc, color: fg), const SizedBox(width: 6), Flexible(child: Text(m.fileName ?? 'File', style: PxType.body.copyWith(color: fg)))]),
                );
              } else {
                body = Text(m.text, style: PxType.body.copyWith(color: fg));
              }
              return Align(
                alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
                  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(Radii.bubble)),
                  child: body,
                ),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
            child: link == null || !link.live
                ? Text('This chat link has ended', style: PxType.footnote.copyWith(color: c.secondaryLabel))
                : Row(children: [
                    CupertinoButton(padding: EdgeInsets.zero, onPressed: _attach, child: const Icon(CupertinoIcons.add_circled)),
                    Expanded(child: CupertinoTextField(controller: _text, placeholder: 'Message', padding: const EdgeInsets.all(10), onSubmitted: (_) => _send())),
                    CupertinoButton(padding: const EdgeInsets.only(left: 8), onPressed: _send, child: const Icon(CupertinoIcons.arrow_up_circle_fill, size: 30)),
                  ]),
          ),
        ),
      ]),
    );
  }
}
