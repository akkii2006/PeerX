import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/messages/group_protocol.dart';
import 'package:peerx/core/relay/control_messages.dart';

void main() {
  const idA = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const idB = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
  // A real-looking 32 byte key in base64.
  const key = 'zo060cy2M+x7cMF4FKXHbs0CloUFDTRHRboFhw5YfVk=';

  test('reactions round trip, and bad ones are refused', () {
    final s = reactSignal(messageId: 'm-1', emoji: '\u{1F44D}', groupId: 'group-0001');
    final r = parseReact(s)!;
    expect(r.messageId, 'm-1');
    expect(r.emoji, '\u{1F44D}');
    expect(r.groupId, 'group-0001');

    expect(parseReact(reactSignal(messageId: 'm-1', emoji: ''))!.emoji, ''); // remove
    expect(parseReact(reactSignal(messageId: 'm-1', emoji: 'x' * 40)), isNull); // too long
    expect(parseReact('${controlPrefix}react:not json'), isNull);
    expect(parseReact('hello'), isNull);
    expect(isControlMessage(s), isTrue); // never shown as chat
  });

  test('delete and seen notes round trip', () {
    final d = parseDelete(deleteSignal(messageId: 'm-2', groupId: null))!;
    expect(d.messageId, 'm-2');
    expect(d.groupId, isNull);
    expect(parseDelete(deleteSignal(messageId: 'm-2', groupId: 'g-0000001'))!.groupId, 'g-0000001');

    expect(parseSeen(seenSignal('m-3')), 'm-3');
    expect(parseSeen('${controlPrefix}seen:{}'), isNull);
    expect(isControlMessage(seenSignal('m-3')), isTrue);
    expect(isControlMessage(deleteSignal(messageId: 'm')), isTrue);
  });

  test('a group message keeps its group, shared id and text', () {
    final w = wrapGroupMessage(groupId: 'group-0001', messageId: 'logical-1', text: 'hi all');
    final g = parseGroupMessage(w)!;
    expect(g.groupId, 'group-0001');
    expect(g.messageId, 'logical-1');
    expect(g.text, 'hi all');

    expect(parseGroupMessage('plain text'), isNull);
    expect(parseGroupMessage('${groupMessagePrefix}{bad'), isNull);
    // A group id becomes part of lookups and paths: only safe characters.
    expect(parseGroupMessage(wrapGroupMessage(groupId: '../../etc', messageId: 'x', text: 't')), isNull);
  });

  test('a group definition round trips and rejects anything suspicious', () {
    final def = GroupDefinition(
      groupId: 'group-0001', name: 'Weekend plans', ownerId: idA, version: 3,
      members: [GroupMemberInfo(idA, key, 'Me'), GroupMemberInfo(idB, key, null)],
    );
    final back = parseGroupDefinition(groupDefinitionSignal(def))!;
    expect(back.name, 'Weekend plans');
    expect(back.version, 3);
    expect(back.ownerId, idA);
    expect(back.members.map((m) => m.deviceId), [idA, idB]);
    expect(back.members.first.name, 'Me');
    expect(isControlMessage(groupDefinitionSignal(def)), isTrue);

    GroupDefinition make({String? gid, String? owner, int version = 1, List<GroupMemberInfo>? members, String name = 'G'}) =>
        GroupDefinition(
          groupId: gid ?? 'group-0001', name: name, ownerId: owner ?? idA, version: version,
          members: members ?? [GroupMemberInfo(idA, key, null)],
        );

    expect(parseGroupDefinition(groupDefinitionSignal(make(gid: 'bad id!'))), isNull);
    expect(parseGroupDefinition(groupDefinitionSignal(make(owner: 'short'))), isNull);
    expect(parseGroupDefinition(groupDefinitionSignal(make(version: 0))), isNull);
    expect(parseGroupDefinition(groupDefinitionSignal(make(name: '   '))), isNull);
    expect(parseGroupDefinition(groupDefinitionSignal(make(members: []))), isNull);
    // The same member twice.
    expect(parseGroupDefinition(groupDefinitionSignal(make(members: [GroupMemberInfo(idA, key, null), GroupMemberInfo(idA, key, null)]))), isNull);
    // A member with a bad id or key.
    expect(parseGroupDefinition(groupDefinitionSignal(make(members: [GroupMemberInfo('nope', key, null)]))), isNull);
    expect(parseGroupDefinition(groupDefinitionSignal(make(members: [GroupMemberInfo(idA, 'k', null)]))), isNull);
    // Too many people.
    final many = List.generate(maxGroupMembers + 1, (i) => GroupMemberInfo(i.toRadixString(16).padLeft(32, '0'), key, null));
    expect(parseGroupDefinition(groupDefinitionSignal(make(members: many))), isNull);
  });

  test('leaving a group', () {
    expect(parseGroupLeave(groupLeaveSignal('group-0001')), 'group-0001');
    expect(parseGroupLeave(groupLeaveSignal('../x')), isNull);
    expect(parseGroupLeave('hello'), isNull);
  });

  test('any emoji works as a reaction, including ones made of several characters', () {
    for (final e in [
      '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\u200D\u{1F466}', // family
      '\u{1F44D}\u{1F3FD}', // thumbs up with a skin tone
      '\u{1F1EE}\u{1F1F3}', // flag
      '\u{1F9D1}\u{1F3FD}\u200D\u{1F680}', // astronaut with a skin tone
    ]) {
      expect(parseReact(reactSignal(messageId: 'm', emoji: e))!.emoji, e);
    }
    // Still not a way to send long text.
    expect(parseReact(reactSignal(messageId: 'm', emoji: 'hello there, this is not an emoji')), isNull);
  });
}
