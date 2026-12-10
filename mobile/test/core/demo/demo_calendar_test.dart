import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/features/calendar/data/event_dtos.dart';
import 'package:peary/features/calendar/data/events_repository.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';
import 'package:peary/features/calendar/data/shift_validation.dart';
import 'package:peary/features/calendar/data/shifts_repository.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';
import 'package:peary/features/tasks/data/tasks_repository.dart';
import 'package:peary/core/models/patch_field.dart';

void main() {
  late DemoStore store;
  late DemoShiftsRepository shifts;
  late DemoEventsRepository events;

  setUp(() {
    store = DemoStore(now: DateTime(2026, 11, 29, 12));
    shifts = DemoShiftsRepository(store);
    events = DemoEventsRepository(store);
  });

  group('shift types', () {
    test('come ordered by name', () async {
      final types = await shifts.listShiftTypes();
      expect(types.map((t) => t.name), ['Libre', 'Mañana', 'Noche', 'Tarde']);
    });

    test('a repeated name is a 400 on name', () async {
      await expectLater(
        shifts.createShiftType(
          const CreateShiftTypeRequest(name: 'noche', code: 'N2', color: '#264653'),
        ),
        throwsA(
          isA<ApiException>().having(
            (e) => e.validationErrors?.keys,
            'fields',
            ['name'],
          ),
        ),
      );
    });

    test('the 21st type is a 409 with a Spanish detail', () async {
      for (var i = 0; i < kMaxShiftTypes - 4; i++) {
        await shifts.createShiftType(
          CreateShiftTypeRequest(name: 'Tipo $i', code: '$i', color: '#F4A261'),
        );
      }
      await expectLater(
        shifts.createShiftType(
          const CreateShiftTypeRequest(name: 'Otro', code: 'O', color: '#F4A261'),
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.detail, 'detail', contains('máximo')),
        ),
      );
    });

    test('deleting a type deletes its shifts', () async {
      final before =
          await shifts.listMyShifts(from: '2026-11-01', to: '2026-12-31');
      final nightId = before
          .firstWhere((d) => d.shiftTypeId == '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a81')
          .shiftTypeId!;
      await shifts.deleteShiftType(nightId);
      final after =
          await shifts.listMyShifts(from: '2026-11-01', to: '2026-12-31');
      expect(after.any((d) => d.shiftTypeId == nightId), isFalse);
      expect(after.length, lessThan(before.length));
    });

    test('clearing the hours sends both times as null', () async {
      final noche = (await shifts.listShiftTypes())
          .firstWhere((t) => t.name == 'Noche');
      final updated = await shifts.updateShiftType(
        noche.shiftTypeId,
        const UpdateShiftTypeRequest(
          startTime: PatchField.value(null),
          endTime: PatchField.value(null),
        ),
      );
      expect(updated.hasHours, isFalse);
    });
  });

  group('my shifts', () {
    test('paint sets and an explicit null clears', () async {
      final libre = (await shifts.listShiftTypes())
          .firstWhere((t) => t.name == 'Libre');
      await shifts.paintShifts([
        ShiftDay(date: '2026-12-03', shiftTypeId: libre.shiftTypeId),
        const ShiftDay(date: '2026-12-04', shiftTypeId: null),
      ]);
      final days =
          await shifts.listMyShifts(from: '2026-12-03', to: '2026-12-04');
      expect(days, [
        ShiftDay(date: '2026-12-03', shiftTypeId: libre.shiftTypeId),
      ]);
    });

    test('a type that is not mine changes nothing', () async {
      final before =
          await shifts.listMyShifts(from: '2026-12-03', to: '2026-12-04');
      await expectLater(
        shifts.paintShifts(const [
          ShiftDay(date: '2026-12-03', shiftTypeId: null),
          ShiftDay(date: '2026-12-04', shiftTypeId: 'not-mine'),
        ]),
        throwsA(isA<ApiException>()),
      );
      expect(
        await shifts.listMyShifts(from: '2026-12-03', to: '2026-12-04'),
        before,
      );
    });
  });

  group("the group's shifts", () {
    test('only members who share them, with the types they use', () async {
      final result = await shifts.listGroupShifts(
        DemoStore.casaGroupId,
        from: '2026-11-30',
        to: '2027-01-10',
      );
      expect(result.members.map((m) => m.userId), [DemoStore.luciaUserId]);
      final lucia = result.members.single;
      for (final day in lucia.days) {
        expect(lucia.typeById(day.shiftTypeId), isNotNull);
      }
    });

    test('mine appear once I share them', () async {
      final groups = DemoGroupsRepository(store);
      final group = await groups.updateMembership(
        DemoStore.casaGroupId,
        const UpdateMembershipRequest(sharesShifts: true),
      );
      expect(
        group.members
            .firstWhere((m) => m.userId == DemoStore.currentUserId)
            .sharesShifts,
        isTrue,
      );
      final result = await shifts.listGroupShifts(
        DemoStore.casaGroupId,
        from: '2026-11-30',
        to: '2027-01-10',
      );
      expect(result.members.map((m) => m.userId),
          [DemoStore.currentUserId, DemoStore.luciaUserId]);
    });
  });

  group('events', () {
    test('lists the events that overlap the range, in order', () async {
      final items = await events.listEvents(
        DemoStore.casaGroupId,
        from: '2026-11-29',
        to: '2026-12-31',
      );
      expect(items.first.title, 'Revisión del coche');
      for (var i = 1; i < items.length; i++) {
        expect(
          items[i - 1].startDate.compareTo(items[i].startDate),
          lessThanOrEqualTo(0),
        );
      }
      final camp = items.firstWhere((e) => e.title == 'Campamento de Pablo');
      final inside = await events.listEvents(
        DemoStore.casaGroupId,
        from: camp.endDate,
        to: camp.endDate,
      );
      expect(inside.map((e) => e.eventId), contains(camp.eventId));
    });

    test('creates, changes and deletes', () async {
      final created = await events.createEvent(
        DemoStore.casaGroupId,
        const CreateEventRequest(
          title: 'Cena en casa de los abuelos',
          startDate: '2026-12-24',
          startTime: '21:00',
          endDate: '2026-12-24',
          endTime: '23:59',
          participantIds: [DemoStore.pabloUserId, DemoStore.luciaUserId],
        ),
      );
      expect(created.participants.map((p) => p.name), ['Lucía', 'Pablo']);

      final changed = await events.updateEvent(
        DemoStore.casaGroupId,
        created.eventId,
        const UpdateEventRequest(
          startTime: PatchField.value(null),
          endTime: PatchField.value(null),
          participantIds: [],
        ),
      );
      expect(changed.isAllDay, isTrue);
      expect(changed.participants, isEmpty);

      await events.deleteEvent(DemoStore.casaGroupId, created.eventId);
      await expectLater(
        events.getEvent(DemoStore.casaGroupId, created.eventId),
        throwsA(isA<ApiException>().having((e) => e.isNotFound, '404', true)),
      );
    });

    test('rejects what the contract rejects', () async {
      await expectLater(
        events.createEvent(
          DemoStore.casaGroupId,
          const CreateEventRequest(
            title: 'Cita',
            startDate: '2026-12-24',
            endDate: '2026-12-24',
            reminderMinutesBefore: 10,
          ),
        ),
        throwsA(
          isA<ApiException>().having(
            (e) => e.validationErrors?.keys,
            'fields',
            ['reminderMinutesBefore'],
          ),
        ),
      );
    });

    test('someone who leaves leaves the participants', () async {
      await DemoGroupsRepository(store)
          .removeMember(DemoStore.casaGroupId, DemoStore.luciaUserId);
      final tutoria = await events.getEvent(
        DemoStore.casaGroupId,
        '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a8b',
      );
      expect(tutoria.participants, isEmpty);
    });
  });

  group('tasks in a range', () {
    test('open and done dated tasks only, paged', () async {
      final tasks = DemoTasksRepository(store);
      final first = await tasks.listTasksInRange(
        DemoStore.casaGroupId,
        from: '2026-11-01',
        to: '2026-12-31',
        limit: 2,
      );
      expect(first.items, hasLength(2));
      expect(first.nextCursor, isNotNull);
      final all = [...first.items];
      String? cursor = first.nextCursor;
      while (cursor != null) {
        final page = await tasks.listTasksInRange(
          DemoStore.casaGroupId,
          from: '2026-11-01',
          to: '2026-12-31',
          cursor: cursor,
          limit: 2,
        );
        all.addAll(page.items);
        cursor = page.nextCursor;
      }
      expect(all.every((t) => t.dueDate != null), isTrue);
      expect(all.any((t) => t.status == TaskStatus.done), isTrue);
      expect(all.map((t) => t.taskId).toSet(), hasLength(all.length));
    });
  });
}
