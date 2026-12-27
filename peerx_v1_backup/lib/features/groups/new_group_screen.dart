import 'package:flutter/material.dart';
import '../../core/relay/relay_service.dart';
import '../../data/db/database.dart';
import '../../shared/theme/app_theme.dart';
import '../chat/chat_screen.dart';
import '../../core/messages/group_protocol.dart';

/// Pick some contacts, name the group, and create it.
class NewGroupScreen extends StatefulWidget {
  const NewGroupScreen({super.key});

  @override
  State<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends State<NewGroupScreen> {
  final _name = TextEditingController();
  final _picked = <String>{};
  bool _creating = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String _label(Contact c) =>
      (c.nickname?.isNotEmpty == true) ? c.nickname! : c.deviceId.substring(0, 8).toUpperCase();

  Future<void> _create(List<Contact> all) async {
    setState(() => _creating = true);
    final members = all.where((c) => _picked.contains(c.deviceId)).toList();
    final id = await RelayService().createGroup(name: _name.text, members: members);
    final group = await database.groupsDao.getGroup(id);
    if (!mounted) return;
    Navigator.pop(context);
    if (group != null) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen.forGroup(group)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffold,
      appBar: AppBar(backgroundColor: AppTheme.header, title: const Text('New group')),
      body: StreamBuilder<List<Contact>>(
        stream: database.contactsDao.watchContactList(),
        builder: (context, snap) {
          // Only people we have a real key for can be added.
          final contacts = (snap.data ?? <Contact>[])
              .where((c) => c.publicKey != c.deviceId)
              .toList()
            ..sort((a, b) => _label(a).toLowerCase().compareTo(_label(b).toLowerCase()));

          final ready = _name.text.trim().isNotEmpty && _picked.isNotEmpty && !_creating;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  controller: _name,
                  maxLength: 40,
                  onChanged: (_) => setState(() {}),
                  textCapitalization: TextCapitalization.words,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Group name',
                    counterText: '',
                    prefixIcon: Icon(Icons.group_outlined, color: AppTheme.textMuted),
                  ),
                ),
              ),
              Expanded(
                child: contacts.isEmpty
                    ? const Center(
                        child: Text('Add contacts first',
                            style: TextStyle(color: AppTheme.textSecondary)),
                      )
                    : ListView(
                        children: [
                          for (final c in contacts)
                            CheckboxListTile(
                              value: _picked.contains(c.deviceId),
                              onChanged: (v) => setState(() {
                                if (v == true) {
                                  if (_picked.length < maxGroupMembers - 1) _picked.add(c.deviceId);
                                } else {
                                  _picked.remove(c.deviceId);
                                }
                              }),
                              activeColor: AppTheme.button,
                              title: Text(_label(c), style: const TextStyle(color: Colors.white)),
                            ),
                        ],
                      ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: ready ? () => _create(contacts) : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.button,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: _creating
                          ? const SizedBox(
                              width: 20, height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : Text('Create group${_picked.isEmpty ? '' : ' (${_picked.length + 1})'}'),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
