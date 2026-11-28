import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/groups/data/group_dtos.dart';

void main() {
  group('Group DTOs', () {
    test('parses the group object example from docs/api.md', () {
      final json = <String, dynamic>{
        'groupId': '0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e',
        'name': 'Casa',
        'timeZone': 'Europe/Madrid',
        'myRole': 'admin',
        'unknownTopLevel': true,
        'members': [
          {
            'userId': '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c',
            'name': 'Roberto',
            'email': 'roberto@example.com',
            'role': 'admin',
            'joinedAt': '2026-11-25T17:46:00Z',
          },
          {
            'userId': '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d',
            'name': null,
            'email': 'lucia@example.com',
            'role': 'member',
            'joinedAt': '2026-11-26T09:12:00Z',
          },
        ],
        'createdAt': '2026-11-25T17:46:00Z',
      };

      final group = GroupDetail.fromJson(json);

      expect(group.groupId, '0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e');
      expect(group.name, 'Casa');
      expect(group.timeZone, 'Europe/Madrid');
      expect(group.myRole, GroupRole.admin);
      expect(group.createdAt, DateTime.utc(2026, 11, 25, 17, 46, 0));
      expect(group.members, hasLength(2));
      expect(group.members[0].displayName, 'Roberto');
      expect(group.members[0].role, GroupRole.admin);
      expect(group.members[1].name, isNull);
      expect(group.members[1].displayName, 'lucia@example.com');
      expect(group.members[1].role, GroupRole.member);
    });

    test('parses nullable email on GroupMember and falls back to Sin nombre', () {
      final namedWithoutEmail = GroupMember.fromJson({
        'userId': 'u-1',
        'name': 'Roberto',
        'email': null,
        'role': 'admin',
        'joinedAt': '2026-11-25T17:46:00Z',
      });
      final unnamedAndNoEmail = GroupMember.fromJson({
        'userId': 'u-2',
        'name': null,
        'email': null,
        'role': 'member',
        'joinedAt': '2026-11-26T09:12:00Z',
      });
      final blankBoth = GroupMember.fromJson({
        'userId': 'u-3',
        'name': '   ',
        'email': '   ',
        'role': 'member',
        'joinedAt': '2026-11-26T09:12:00Z',
      });

      expect(namedWithoutEmail.email, isNull);
      expect(namedWithoutEmail.displayName, 'Roberto');

      expect(unnamedAndNoEmail.name, isNull);
      expect(unnamedAndNoEmail.email, isNull);
      expect(unnamedAndNoEmail.displayName, 'Sin nombre');
      expect(unnamedAndNoEmail.toJson()['email'], isNull);

      expect(blankBoth.displayName, 'Sin nombre');
    });

    test('serializes CreateGroupRequest matching docs/api.md', () {
      const request = CreateGroupRequest(
        name: 'Casa',
        timeZone: 'Europe/Madrid',
      );

      expect(request.toJson(), {
        'name': 'Casa',
        'timeZone': 'Europe/Madrid',
      });
    });

    test('serializes UpdateGroupRequest with only changed fields', () {
      const renameOnly = UpdateGroupRequest(name: 'Mi casa');
      expect(renameOnly.isEmpty, isFalse);
      expect(renameOnly.toJson(), {'name': 'Mi casa'});

      const tzOnly = UpdateGroupRequest(timeZone: 'Atlantic/Canary');
      expect(tzOnly.toJson(), {'timeZone': 'Atlantic/Canary'});

      const empty = UpdateGroupRequest();
      expect(empty.isEmpty, isTrue);
      expect(empty.toJson(), isEmpty);
    });

    test('serializes UpdateMemberRoleRequest matching docs/api.md', () {
      const demote = UpdateMemberRoleRequest(role: GroupRole.member);
      expect(demote.toJson(), {'role': 'member'});

      const promote = UpdateMemberRoleRequest(role: GroupRole.admin);
      expect(promote.toJson(), {'role': 'admin'});
    });
  });
}
