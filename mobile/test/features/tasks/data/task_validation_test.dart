import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';
import 'package:peary/features/tasks/data/task_validation.dart';

void main() {
  group('Task validation rules', () {
    test('validates title length (1..200 trimmed)', () {
      expect(validateTaskTitle(null), isNotNull);
      expect(validateTaskTitle(''), isNotNull);
      expect(validateTaskTitle('   '), isNotNull);
      expect(validateTaskTitle('A'), isNull);
      expect(validateTaskTitle('a' * 200), isNull);
      expect(validateTaskTitle('  ${'a' * 200}  '), isNull);
      expect(validateTaskTitle('a' * 201), isNotNull);
    });

    test('validates notes length (0..2000 trimmed)', () {
      expect(validateTaskNotes(null), isNull);
      expect(validateTaskNotes(''), isNull);
      expect(validateTaskNotes('a' * 2000), isNull);
      expect(validateTaskNotes('  ${'a' * 2000}  '), isNull);
      expect(validateTaskNotes('a' * 2001), isNotNull);
    });

    test('validates dueDate bounds (2000-01-01..2100-12-31) and format', () {
      expect(validateTaskDueDate(null), isNull);
      expect(validateTaskDueDate(DateTime(2000, 1, 1)), isNull);
      expect(validateTaskDueDate(DateTime(2100, 12, 31)), isNull);
      expect(validateTaskDueDate(DateTime(1999, 12, 31)), isNotNull);
      expect(validateTaskDueDate(DateTime(2101, 1, 1)), isNotNull);

      expect(validateTaskDueDateString(null), isNull);
      expect(validateTaskDueDateString('2000-01-01'), isNull);
      expect(validateTaskDueDateString('2100-12-31'), isNull);
      expect(validateTaskDueDateString('1999-12-31'), isNotNull);
      expect(validateTaskDueDateString('2101-01-01'), isNotNull);
      expect(validateTaskDueDateString('2026-02-30'), isNotNull);
      expect(validateTaskDueDateString('28-11-2026'), isNotNull);
    });

    test('validates dueTime requires dueDate and HH:mm format', () {
      expect(
        validateTaskDueTime(dueDate: null, dueTime: null),
        isNull,
      );
      expect(
        validateTaskDueTime(
          dueDate: DateTime(2026, 11, 28),
          dueTime: const TimeOfDay(hour: 17, minute: 30),
        ),
        isNull,
      );
      expect(
        validateTaskDueTime(
          dueDate: null,
          dueTime: const TimeOfDay(hour: 17, minute: 30),
        ),
        isNotNull,
      );

      expect(
        validateTaskDueTimeString(dueDate: '2026-11-28', dueTime: '17:30'),
        isNull,
      );
      expect(
        validateTaskDueTimeString(dueDate: null, dueTime: '17:30'),
        isNotNull,
      );
      expect(
        validateTaskDueTimeString(dueDate: '2026-11-28', dueTime: '25:00'),
        isNotNull,
      );
      expect(
        validateTaskDueTimeString(dueDate: '2026-11-28', dueTime: '9:30'),
        isNotNull,
      );
    });

    test('validates recurrence requires dueDate for anything other than none',
        () {
      expect(
        validateTaskRecurrence(dueDate: null, recurrence: TaskRecurrence.none),
        isNull,
      );
      expect(
        validateTaskRecurrence(
          dueDate: DateTime(2026, 11, 28),
          recurrence: TaskRecurrence.weekly,
        ),
        isNull,
      );
      for (final recurrence in const [
        TaskRecurrence.daily,
        TaskRecurrence.weekly,
        TaskRecurrence.monthly,
      ]) {
        expect(
          validateTaskRecurrence(dueDate: null, recurrence: recurrence),
          isNotNull,
        );
      }
    });

    test('validates reminderMinutesBefore requires dueTime and 0..10080 range',
        () {
      expect(
        validateTaskReminder(dueTime: null, reminderMinutesBefore: null),
        isNull,
      );
      expect(
        validateTaskReminder(
          dueTime: const TimeOfDay(hour: 9, minute: 0),
          reminderMinutesBefore: 0,
        ),
        isNull,
      );
      expect(
        validateTaskReminder(
          dueTime: const TimeOfDay(hour: 9, minute: 0),
          reminderMinutesBefore: 10080,
        ),
        isNull,
      );
      expect(
        validateTaskReminder(dueTime: null, reminderMinutesBefore: 15),
        isNotNull,
      );
      expect(
        validateTaskReminder(
          dueTime: const TimeOfDay(hour: 9, minute: 0),
          reminderMinutesBefore: -1,
        ),
        isNotNull,
      );
      expect(
        validateTaskReminder(
          dueTime: const TimeOfDay(hour: 9, minute: 0),
          reminderMinutesBefore: 10081,
        ),
        isNotNull,
      );
    });
  });
}
