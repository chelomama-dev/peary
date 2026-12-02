import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/calendar/data/event_dtos.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';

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

  group('events', () {
    const example = {
      'eventId': '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a8b',
      'title': 'Tutoría de Pablo',
      'notes': 'Preguntar por la excursión',
      'location': 'Colegio',
      'startDate': '2026-12-03',
      'startTime': '17:00',
      'endDate': '2026-12-03',
      'endTime': '17:45',
      'participants': [
        {'userId': '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d', 'name': 'Lucía'},
      ],
      'reminderMinutesBefore': 60,
      'createdBy': {
        'userId': '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c',
        'name': 'Roberto',
      },
      'createdAt': '2026-11-29T18:10:00.000Z',
      'updatedAt': '2026-11-29T18:10:00.000Z',
    };

    test('round-trips the docs/api.md example', () {
      final event = EventItem.fromJson(example);
      expect(event.isAllDay, isFalse);
      expect(event.participants.single.displayName, 'Lucía');
      expect(event.coversDate('2026-12-03'), isTrue);
      expect(event.coversDate('2026-12-04'), isFalse);
      expect(_roundTrip(event.toJson()), example);
    });

    test('an event of a deleted account has no createdBy', () {
      final json = {...example, 'createdBy': null};

      final event = EventItem.fromJson(json);

      expect(event.createdBy, isNull);
      expect(_roundTrip(event.toJson()), json);
    });

    test('create sends the example body', () {
      const request = CreateEventRequest(
        title: 'Cena en casa de los abuelos',
        startDate: '2026-12-24',
        startTime: '21:00',
        endDate: '2026-12-24',
        endTime: '23:59',
      );
      expect(request.toJson(), {
        'title': 'Cena en casa de los abuelos',
        'notes': null,
        'location': null,
        'startDate': '2026-12-24',
        'startTime': '21:00',
        'endDate': '2026-12-24',
        'endTime': '23:59',
        'participantIds': <String>[],
        'reminderMinutesBefore': null,
      });
    });

    test('update sends only what changes; [] clears participants', () {
      const request = UpdateEventRequest(
        startTime: PatchField.value(null),
        endTime: PatchField.value(null),
        reminderMinutesBefore: PatchField.value(null),
        participantIds: [],
      );
      expect(request.toJson(), {
        'startTime': null,
        'endTime': null,
        'participantIds': <String>[],
        'reminderMinutesBefore': null,
      });
      expect(const UpdateEventRequest().isEmpty, isTrue);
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
