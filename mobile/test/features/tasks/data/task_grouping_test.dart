import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';
import 'package:peary/features/tasks/data/task_grouping.dart';
import 'package:peary/core/models/user_ref.dart';

TaskItem _task({
  required String id,
  required String title,
  String? dueDate,
  String? dueTime,
  DateTime? createdAt,
  TaskStatus status = TaskStatus.open,
  DateTime? completedAt,
}) {
  final created = createdAt ?? DateTime.utc(2026, 11, 20, 10, 0);
  return TaskItem(
    taskId: id,
    title: title,
    notes: null,
    assignee: null,
    dueDate: dueDate,
    dueTime: dueTime,
    recurrence: TaskRecurrence.none,
    reminderMinutesBefore: null,
    status: status,
    completedAt: completedAt,
    completedBy: null,
    createdBy: const UserRef(userId: 'u1', name: 'Roberto'),
    createdAt: created,
    updatedAt: created,
  );
}

void main() {
  final referenceNow = DateTime(2026, 11, 25, 14, 0);

  group('compareOpenTasks & compareDoneTasks', () {
    test('orders open tasks by dueDate, whole-day before timed, createdAt, then undated',
        () {
      final tasks = [
        _task(
          id: 'nodate-late',
          title: 'Sin fecha 2',
          createdAt: DateTime.utc(2026, 11, 22, 12, 0),
        ),
        _task(
          id: 'upcoming-2',
          title: 'Próxima tarde',
          dueDate: '2026-11-28',
          dueTime: '17:30',
        ),
        _task(
          id: 'today-timed-late',
          title: 'Hoy 19:00',
          dueDate: '2026-11-25',
          dueTime: '19:00',
        ),
        _task(
          id: 'overdue-1',
          title: 'Atrasada',
          dueDate: '2026-11-24',
        ),
        _task(
          id: 'today-all-day',
          title: 'Hoy todo el día',
          dueDate: '2026-11-25',
        ),
        _task(
          id: 'today-timed-early',
          title: 'Hoy 09:00',
          dueDate: '2026-11-25',
          dueTime: '09:00',
        ),
        _task(
          id: 'nodate-early',
          title: 'Sin fecha 1',
          createdAt: DateTime.utc(2026, 11, 21, 9, 0),
        ),
        _task(
          id: 'upcoming-1',
          title: 'Mañana',
          dueDate: '2026-11-26',
        ),
      ]..sort(compareOpenTasks);

      expect(
        tasks.map((t) => t.taskId).toList(),
        [
          'overdue-1',
          'today-all-day',
          'today-timed-early',
          'today-timed-late',
          'upcoming-1',
          'upcoming-2',
          'nodate-early',
          'nodate-late',
        ],
      );
    });

    test('orders done tasks by completedAt newest first', () {
      final older = _task(
        id: '1',
        title: 'Antigua',
        status: TaskStatus.done,
        completedAt: DateTime.utc(2026, 11, 24, 10, 0),
      );
      final newer = _task(
        id: '2',
        title: 'Reciente',
        status: TaskStatus.done,
        completedAt: DateTime.utc(2026, 11, 25, 18, 0),
      );

      final list = [older, newer]..sort(compareDoneTasks);
      expect(list.map((t) => t.taskId), ['2', '1']);
    });
  });

  group('groupOpenTasks', () {
    test('groups into Atrasadas, Hoy, Próximamente, Sin fecha preserving returned order',
        () {
      // Returned in a custom server order within the Hoy section to verify
      // groupOpenTasks does not re-sort items returned by the API.
      final tasks = [
        _task(id: 'overdue-1', title: 'Atrasada', dueDate: '2026-11-24'),
        _task(
          id: 'today-second',
          title: 'Hoy 19:00',
          dueDate: '2026-11-25',
          dueTime: '19:00',
        ),
        _task(
          id: 'today-first',
          title: 'Hoy todo el día',
          dueDate: '2026-11-25',
        ),
        _task(id: 'upcoming-1', title: 'Mañana', dueDate: '2026-11-26'),
        _task(id: 'nodate-1', title: 'Sin fecha 1'),
      ];

      final sections = groupOpenTasks(tasks, now: referenceNow);

      expect(
        sections.map((s) => s.titleEs).toList(),
        ['Atrasadas', 'Hoy', 'Próximamente', 'Sin fecha'],
      );
      expect(sections[0].tasks.map((t) => t.taskId), ['overdue-1']);
      expect(
        sections[1].tasks.map((t) => t.taskId),
        ['today-second', 'today-first'],
      );
      expect(sections[2].tasks.map((t) => t.taskId), ['upcoming-1']);
      expect(sections[3].tasks.map((t) => t.taskId), ['nodate-1']);
    });

    test('omits empty sections', () {
      final tasks = [
        _task(id: 'today', title: 'Hoy', dueDate: '2026-11-25'),
        _task(id: 'nodate', title: 'Sin fecha'),
      ];

      final sections = groupOpenTasks(tasks, now: referenceNow);

      expect(sections.map((s) => s.kind), [
        TaskSectionKind.today,
        TaskSectionKind.noDate,
      ]);
    });

    test('derives today from the group IANA timeZone', () {
      // 2026-11-29T02:00:00Z is Nov 29 in Europe/Madrid (UTC+1)
      // and Nov 28 in America/Los_Angeles (UTC-8).
      final utcInstant = DateTime.utc(2026, 11, 29, 2, 0);
      final tasks = [
        _task(id: 'd28', title: 'Día 28', dueDate: '2026-11-28'),
        _task(id: 'd29', title: 'Día 29', dueDate: '2026-11-29'),
      ];

      final madridSections = groupOpenTasks(
        tasks,
        now: utcInstant,
        timeZone: 'Europe/Madrid',
      );
      expect(madridSections.map((s) => s.kind), [
        TaskSectionKind.overdue,
        TaskSectionKind.today,
      ]);
      expect(madridSections[0].tasks.map((t) => t.taskId), ['d28']);
      expect(madridSections[1].tasks.map((t) => t.taskId), ['d29']);

      final laSections = groupOpenTasks(
        tasks,
        now: utcInstant,
        timeZone: 'America/Los_Angeles',
      );
      expect(laSections.map((s) => s.kind), [
        TaskSectionKind.today,
        TaskSectionKind.upcoming,
      ]);
      expect(laSections[0].tasks.map((t) => t.taskId), ['d28']);
      expect(laSections[1].tasks.map((t) => t.taskId), ['d29']);

      expect(
        formatDueDateLabel(
          '2026-11-28',
          now: utcInstant,
          timeZone: 'America/Los_Angeles',
        ),
        'Hoy',
      );
      expect(
        formatDueDateLabel(
          '2026-11-28',
          now: utcInstant,
          timeZone: 'Europe/Madrid',
        ),
        'Ayer',
      );
    });

    test('uses fixed now and explicit today to assign sections deterministically',
        () {
      final tasks = [
        _task(id: 'd24', title: 'Día 24', dueDate: '2026-11-24'),
        _task(id: 'd25', title: 'Día 25', dueDate: '2026-11-25'),
        _task(id: 'd26', title: 'Día 26', dueDate: '2026-11-26'),
      ];

      final on24 = groupOpenTasks(tasks, now: DateTime(2026, 11, 24, 23, 59));
      expect(on24.map((s) => s.kind), [
        TaskSectionKind.today,
        TaskSectionKind.upcoming,
      ]);
      expect(on24[0].tasks.map((t) => t.taskId), ['d24']);
      expect(on24[1].tasks.map((t) => t.taskId), ['d25', 'd26']);

      final on26 = groupOpenTasks(
        tasks,
        today: DateTime(2026, 11, 26),
        now: DateTime(2026, 11, 24, 9, 0),
      );
      expect(on26.map((s) => s.kind), [
        TaskSectionKind.overdue,
        TaskSectionKind.today,
      ]);
      expect(on26[0].tasks.map((t) => t.taskId), ['d24', 'd25']);
      expect(on26[1].tasks.map((t) => t.taskId), ['d26']);
    });
  });

  group('computeNextDueDate', () {
    test('handles daily, weekly and monthly recurrence including month-end clamping and anchor day',
        () {
      expect(
        computeNextDueDate('2026-11-25', TaskRecurrence.none),
        isNull,
      );
      expect(
        computeNextDueDate('2026-11-30', TaskRecurrence.daily),
        '2026-12-01',
      );
      expect(
        computeNextDueDate('2026-11-25', TaskRecurrence.weekly),
        '2026-12-02',
      );
      expect(
        computeNextDueDate('2026-01-31', TaskRecurrence.monthly),
        '2026-02-28',
      );
      // Anchor day 31 returns to Mar 31 after shorter Feb 28.
      expect(
        computeNextDueDate(
          '2026-02-28',
          TaskRecurrence.monthly,
          dayOfMonth: 31,
        ),
        '2026-03-31',
      );
      expect(
        computeNextDueDate('2028-01-31', TaskRecurrence.monthly),
        '2028-02-29',
      );
      expect(
        computeNextDueDate('2026-03-31', TaskRecurrence.monthly),
        '2026-04-30',
      );
      expect(
        computeNextDueDate('2026-12-15', TaskRecurrence.monthly),
        '2027-01-15',
      );
    });

    test('skips past dates when completed late so next task is never overdue',
        () {
      final today = DateTime(2026, 11, 25);

      // Daily overdue by 5 days -> jumps to today.
      expect(
        computeNextDueDate(
          '2026-11-20',
          TaskRecurrence.daily,
          today: today,
        ),
        '2026-11-25',
      );
      // Daily due today -> tomorrow.
      expect(
        computeNextDueDate(
          '2026-11-25',
          TaskRecurrence.daily,
          today: today,
        ),
        '2026-11-26',
      );
      // Daily completed early -> next day after dueDate.
      expect(
        computeNextDueDate(
          '2026-11-30',
          TaskRecurrence.daily,
          today: today,
        ),
        '2026-12-01',
      );

      // Weekly due Nov 1 (Sun), completed Nov 25 (Wed) -> Nov 29 (Sun).
      expect(
        computeNextDueDate(
          '2026-11-01',
          TaskRecurrence.weekly,
          today: today,
        ),
        '2026-11-29',
      );
      // Weekly due Nov 11 (Wed), completed Nov 25 (Wed) -> Nov 25 (today).
      expect(
        computeNextDueDate(
          '2026-11-11',
          TaskRecurrence.weekly,
          today: today,
        ),
        '2026-11-25',
      );

      // Monthly on the 31st due Jan 31, completed Mar 15 -> Mar 31.
      expect(
        computeNextDueDate(
          '2026-01-31',
          TaskRecurrence.monthly,
          dayOfMonth: 31,
          today: DateTime(2026, 3, 15),
        ),
        '2026-03-31',
      );
      // Monthly on the 31st due Jan 31, completed Apr 30 -> Apr 30 (today).
      expect(
        computeNextDueDate(
          '2026-01-31',
          TaskRecurrence.monthly,
          dayOfMonth: 31,
          today: DateTime(2026, 4, 30),
        ),
        '2026-04-30',
      );
      // Monthly on the 31st due Jan 31, completed May 1 -> May 31.
      expect(
        computeNextDueDate(
          '2026-01-31',
          TaskRecurrence.monthly,
          dayOfMonth: 31,
          today: DateTime(2026, 5, 1),
        ),
        '2026-05-31',
      );
    });
  });
}
