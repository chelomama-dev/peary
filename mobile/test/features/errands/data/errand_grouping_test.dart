import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';
import 'package:peary/features/errands/data/errand_grouping.dart';

Errand _errand(
  String id, {
  String date = '2026-11-28',
  String? startTime,
  String? endTime,
  int createdMinute = 0,
  DateTime? completedAt,
}) => Errand(
  errandId: id,
  title: id,
  category: ErrandCategory.other,
  notes: null,
  assignee: null,
  date: date,
  startTime: startTime,
  endTime: endTime,
  location: null,
  recurrence: ErrandRecurrence.none,
  reminder: ErrandReminder.none,
  status: completedAt == null ? ErrandStatus.open : ErrandStatus.done,
  completedAt: completedAt,
  completedBy: null,
  createdBy: null,
  createdAt: DateTime.utc(2026, 11, 1, 10, createdMinute),
  updatedAt: DateTime.utc(2026, 11, 1, 10, createdMinute),
);

void main() {
  group('order', () {
    test('open errands: by date, whole day first, start, then creation', () {
      final errands = [
        _errand('tarde', startTime: '17:00'),
        _errand('mañana-b', startTime: '09:00', createdMinute: 2),
        _errand('otro-día', date: '2026-11-29'),
        _errand('todo-el-día', createdMinute: 5),
        _errand('mañana-a', startTime: '09:00', createdMinute: 1),
        _errand('atrasado', date: '2026-11-01', startTime: '23:00'),
      ]..sort(compareOpenErrands);

      expect(
        [for (final e in errands) e.errandId],
        [
          'atrasado',
          'todo-el-día',
          'mañana-a',
          'mañana-b',
          'tarde',
          'otro-día',
        ],
      );
    });

    test('done errands: the last one completed first', () {
      final errands = [
        _errand('antes', completedAt: DateTime.utc(2026, 11, 2)),
        _errand('después', completedAt: DateTime.utc(2026, 11, 3)),
      ]..sort(compareDoneErrands);

      expect([for (final e in errands) e.errandId], ['después', 'antes']);
    });
  });

  group('sections', () {
    test('Atrasados, Hoy and Próximos, in the order received', () {
      final sections = groupOpenErrands([
        _errand('a', date: '2026-11-27'),
        _errand('b', date: '2026-11-28'),
        _errand('c', date: '2026-11-28', startTime: '09:00'),
        _errand('d', date: '2026-12-01'),
      ], today: DateTime(2026, 11, 28));

      expect(
        [
          for (final s in sections)
            '${s.kind.titleEs}: ${s.errands.map((e) => e.errandId).join(',')}',
        ],
        ['Atrasados: a', 'Hoy: b,c', 'Próximos: d'],
      );
    });

    test('omits the empty ones', () {
      final sections = groupOpenErrands([
        _errand('d', date: '2026-12-01'),
      ], today: DateTime(2026, 11, 28));

      expect(sections.single.kind, ErrandSectionKind.upcoming);
    });
  });

  group('next date of a repeating errand', () {
    String? next(
      String date,
      ErrandRecurrence recurrence, {
      int? dayOfMonth,
      DateTime? today,
    }) =>
        computeNextDate(date, recurrence, dayOfMonth: dayOfMonth, today: today);

    test('a day, a week, a month or a year later', () {
      expect(next('2026-11-28', ErrandRecurrence.none), isNull);
      expect(next('2026-11-28', ErrandRecurrence.daily), '2026-11-29');
      expect(next('2026-11-28', ErrandRecurrence.weekly), '2026-12-05');
      expect(next('2026-11-28', ErrandRecurrence.monthly), '2026-12-28');
      expect(next('2026-11-28', ErrandRecurrence.yearly), '2027-11-28');
    });

    test('monthly on the 31st falls on the last day and comes back', () {
      expect(next('2027-01-31', ErrandRecurrence.monthly), '2027-02-28');
      expect(
        next('2027-02-28', ErrandRecurrence.monthly, dayOfMonth: 31),
        '2027-03-31',
      );
    });

    test('yearly on 29 February falls on the 28th in other years', () {
      expect(next('2028-02-29', ErrandRecurrence.yearly), '2029-02-28');
      expect(
        next('2031-02-28', ErrandRecurrence.yearly, dayOfMonth: 29),
        '2032-02-29',
      );
    });

    test('completed late, it moves until today or later', () {
      final today = DateTime(2026, 12, 10);
      expect(
        next('2026-12-01', ErrandRecurrence.daily, today: today),
        '2026-12-10',
      );
      expect(
        next('2026-11-02', ErrandRecurrence.weekly, today: today),
        '2026-12-14',
      );
      expect(
        next('2026-09-10', ErrandRecurrence.monthly, today: today),
        '2026-12-10',
      );
      expect(
        next('2022-03-01', ErrandRecurrence.yearly, today: today),
        '2027-03-01',
      );
    });
  });
}
