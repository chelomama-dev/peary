import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/core/models/patch_field.dart';

Map<String, dynamic> _roundTrip(Map<String, dynamic> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, dynamic>;

void main() {
  group('shift types', () {
    const example = {
      'shiftTypeId': '2b3c4d5e-6f7a-4b8c-9d0e-1f2a3b4c5d6e',
      'name': 'Mañana',
      'code': 'M',
      'color': '#F4A261',
      'startTime': '07:00',
      'endTime': '15:00',
    };

    test('round-trips the docs/api.md example', () {
      final type = ShiftType.fromJson(example);
      expect(type.name, 'Mañana');
      expect(type.hasHours, isTrue);
      expect(_roundTrip(type.toJson()), example);
    });

    test('a type with no hours keeps both times null', () {
      final type = ShiftType.fromJson({
        ...example,
        'name': 'Libre',
        'startTime': null,
        'endTime': null,
      });
      expect(type.hasHours, isFalse);
      expect(type.toJson()['startTime'], isNull);
    });

    test('create sends every field, times as null when there are none', () {
      const request = CreateShiftTypeRequest(
        name: 'Libre',
        code: 'L',
        color: '#CBCDD3',
      );
      expect(request.toJson(), {
        'name': 'Libre',
        'code': 'L',
        'color': '#CBCDD3',
        'startTime': null,
        'endTime': null,
      });
    });

    test('update sends only what changes, and clears hours explicitly', () {
      expect(const UpdateShiftTypeRequest(code: 'N').toJson(), {'code': 'N'});
      expect(
        const UpdateShiftTypeRequest(
          startTime: PatchField.value(null),
          endTime: PatchField.value(null),
        ).toJson(),
        {'startTime': null, 'endTime': null},
      );
      expect(const UpdateShiftTypeRequest().isEmpty, isTrue);
    });
  });

  group('shifts', () {
    test('my shifts parse the example', () {
      final shifts = MyShifts.fromJson({
        'items': [
          {
            'date': '2026-12-01',
            'shiftTypeId': '2b3c4d5e-6f7a-4b8c-9d0e-1f2a3b4c5d6e',
          },
        ],
      });
      expect(shifts.items.single.date, '2026-12-01');
    });

    test('painting sends an explicit null to clear a day', () {
      const request = PaintShiftsRequest(
        days: [
          ShiftDay(
            date: '2026-12-03',
            shiftTypeId: '2b3c4d5e-6f7a-4b8c-9d0e-1f2a3b4c5d6e',
          ),
          ShiftDay(date: '2026-12-04', shiftTypeId: null),
        ],
      );
      final json = _roundTrip(request.toJson());
      final days = json['days'] as List<dynamic>;
      expect(days[1], {'date': '2026-12-04', 'shiftTypeId': null});
      expect((days[1] as Map).containsKey('shiftTypeId'), isTrue);
    });

    test("the group's shifts parse the example and find types by id", () {
      final json = {
        'members': [
          {
            'userId': '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d',
            'name': 'Lucía',
            'shiftTypes': [
              {
                'shiftTypeId': '3c4d5e6f-7a8b-4c9d-0e1f-2a3b4c5d6e7f',
                'name': 'Noche',
                'code': 'N',
                'color': '#264653',
                'startTime': '23:00',
                'endTime': '07:00',
              },
            ],
            'days': [
              {
                'date': '2026-12-01',
                'shiftTypeId': '3c4d5e6f-7a8b-4c9d-0e1f-2a3b4c5d6e7f',
              },
            ],
          },
          {
            'userId': '8d3f4e0a-7b2c-4e3a-9c9d-4f5a6b7c8d9e',
            'name': null,
            'shiftTypes': <dynamic>[],
            'days': <dynamic>[],
          },
        ],
      };
      final shifts = GroupShifts.fromJson(json);
      final lucia = shifts.members.first;
      expect(lucia.typeById(lucia.days.single.shiftTypeId)?.code, 'N');
      expect(shifts.members.last.name, isNull);
      expect(_roundTrip(shifts.toJson()), json);
    });
  });

  group('group membership', () {
    test('members carry sharesShifts, false when missing', () {
      final member = GroupMember.fromJson({
        'userId': '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d',
        'name': 'Lucía',
        'email': 'lucia@example.com',
        'role': 'member',
        'sharesShifts': true,
        'joinedAt': '2026-11-26T09:12:00Z',
      });
      expect(member.sharesShifts, isTrue);
      final older = GroupMember.fromJson({
        'userId': '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c',
        'name': 'Roberto',
        'email': null,
        'role': 'admin',
        'joinedAt': '2026-11-25T17:46:00Z',
      });
      expect(older.sharesShifts, isFalse);
    });

    test('the membership patch sends sharesShifts', () {
      expect(
        const UpdateMembershipRequest(sharesShifts: true).toJson(),
        {'sharesShifts': true},
      );
    });
  });
}
