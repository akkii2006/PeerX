import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/messages/group_protocol.dart';
import '../../core/people/people.dart';
import '../../core/relay/relay_service.dart';
import '../../data/db/database.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/nav.dart';
import '../chat/chat_page.dart';
import 'contact_picker.dart';

/// Pick people, name the group, create it.
class NewGroupPage extends StatefulWidget {
  const NewGroupPage({super.key});

  @override
  State<NewGroupPage> createState() => _NewGroupPageState();
}

class _NewGroupPageState extends State<NewGroupPage> {
  final _name = TextEditingController();
  List<Contact> _members = const [];
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _pick());
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final picked = await pickContacts(context, title: 'Add people', exclude: _members.map((m) => m.deviceId).toSet(), max: maxGroupMembers - 1 - _members.length, done: 'Next');
    if (picked == null) {
      if (_members.isEmpty && mounted) Navigator.pop(context);
      return;
    }
    setState(() => _members = [..._members, ...picked]);
  }

  Future<void> _create() async {
    if (_name.text.trim().isEmpty || _members.isEmpty || _creating) return;
    setState(() => _creating = true);
    Haptics.success();
    final id = await RelayService().createGroup(name: _name.text, members: _members);
    if (!mounted) return;
    Navigator.pushReplacement(context, CupertinoPageRoute(builder: (_) => ChatPage(conversationId: id, isGroup: true)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final ready = _name.text.trim().isNotEmpty && _members.isNotEmpty;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: PxTopBar(title: const Text('New group'), actions: [
        CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: Space.m),
          onPressed: ready && !_creating ? _create : null,
          child: _creating ? const CupertinoActivityIndicator() : const Text('Create', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      ]),
      body: ListView(
        padding: EdgeInsets.fromLTRB(Space.page, MediaQuery.of(context).padding.top + 52 + Space.xxl, Space.page, Space.xxxl),
        children: [
          Center(
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(color: c.accent.withOpacity(0.14), shape: BoxShape.circle),
              child: Icon(CupertinoIcons.person_3_fill, size: 46, color: c.accent),
            ),
          ),
          const SizedBox(height: Space.xl),
          TextField(
            controller: _name,
            autofocus: false,
            maxLength: 40,
            textAlign: TextAlign.center,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            style: PxType.title3.copyWith(color: c.label),
            decoration: InputDecoration(hintText: 'Group name', fillColor: c.cell, counterText: ''),
          ),
          const SizedBox(height: Space.section),
          Row(children: [
            Text('${_members.length} ${_members.length == 1 ? 'MEMBER' : 'MEMBERS'}', style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            const Spacer(),
            CupertinoButton(padding: EdgeInsets.zero, onPressed: _pick, child: const Text('Add more')),
          ]),
          const SizedBox(height: Space.s),
          Wrap(
            spacing: Space.l,
            runSpacing: Space.l,
            children: [
              for (final m in _members)
                SizedBox(
                  width: 64,
                  child: Column(children: [
                    Stack(clipBehavior: Clip.none, children: [
                      PxAvatar(id: m.deviceId, name: People.instance.nameOf(m.deviceId), size: 56),
                      Positioned(
                        right: -4,
                        top: -4,
                        child: GestureDetector(
                          onTap: () => setState(() => _members = _members.where((x) => x.deviceId != m.deviceId).toList()),
                          child: Icon(CupertinoIcons.xmark_circle_fill, size: 22, color: c.secondaryLabel),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Text(People.instance.nameOf(m.deviceId), maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.caption.copyWith(color: c.label)),
                  ]),
                ),
            ],
          ),
          const SizedBox(height: Space.xxl),
          PxButton('Create group', busy: _creating, onPressed: ready ? _create : null),
        ],
      ),
    );
  }
}
