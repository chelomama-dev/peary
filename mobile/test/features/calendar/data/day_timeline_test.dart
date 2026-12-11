import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/models/user_ref.dart';
import 'package:peary/features/calendar/data/calendar_dates.dart';
import 'package:peary/features/calendar/data/calendar_providers.dart';
import 'package:peary/features/calendar/data/day_timeline.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';

const _morning = ShiftType(
  shiftTypeId: 'm',
  name: 'Mañana',
  code: 'M',
  color: '#F4A261',
  startTime: '07:00',
  endTime: '15:00',
);
const _night = ShiftType(
  shiftTypeId: 'n',
  name: 'Noche',
  code: 'N',
  color: '#264653',
  startTime: '22:00',
  endTime: '06:00',
);
const _untilMidnight = ShiftType(
  shiftTypeId: 'u',
  name: 'Cierre',
  code: 'C',
  color: '#264653',
  startTime: '16:00',
  endTime: '00:00',
);
const _fullDay = ShiftType(
  shiftTypeId: 'g',
  name: 'Guardia',
  code: 'G',
  color: '#E76F51',
  startTime: '08:00',
  endTime: '08:00',
);
const _off = ShiftType(
  shiftTypeId: 'l',
  name: 'Libre',
  code: 'L',
  color: '#CBCDD3',
  startTime: null,
  endTime: null,
);

Errand _errand(String id, String date, {String? start, String? end}) => Errand(
  errandId: id,
  title: id,
  category: ErrandCategory.other,
  notes: null,
  assignee: const UserRef(userId: 'u1', name: 'Lucía'),
  date: date,
  startTime: start,
  endTime: end,
  location: null,
  recurrence: ErrandRecurrence.none,
  reminder: ErrandReminder.none,
  status: ErrandStatus.open,
  completedAt: null,
  completedBy: null,
  createdBy: null,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

CalendarMonthData _data(
  DateTime month, {
  Map<String, String> lucia = const {},
  List<Errand> errands = const [],
}) => CalendarMonthData(
  grid: MonthGrid(month),
  shifts: GroupShifts(
    members: [
      MemberShifts(
        userId: 'u1',
        name: 'Lucía',
        shiftTypes: const [_morning, _night, _untilMidnight, _fullDay, _off],
        days: [
          for (final entry in lucia.entries)
            ShiftDay(date: entry.key, shiftTypeId: entry.value),
        ],
      ),
    ],
  ),
  errands: errands,
);

void main() {
  group('parseMinutes', () {
    test('reads HH:mm as minutes since midnight', () {
      expect(parseMinutes('00:00'), 0);
      expect(parseMinutes('07:30'), 450);
      expect(parseMinutes('23:59'), 1439);
    });
  });

  group('layoutTimeline', () {
    test('items that do not overlap get one column each', () {
      final slots = layoutTimeline([(0, 60), (60, 120), (200, 300)]);
      expect(slots, everyElement(const TimelineSlot(column: 0, columns: 1)));
    });

    test('two overlapping items sit side by side', () {
      final slots = layoutTimeline([(60, 180), (120, 240)]);
      expect(slots, const [
        TimelineSlot(column: 0, columns: 2),
        TimelineSlot(column: 1, columns: 2),
      ]);
    });

    test('a free column is reused inside the same cluster', () {
      // A spans everything; B and C follow each other next to it.
      final slots = layoutTimeline([(0, 300), (0, 100), (100, 200)]);
      expect(slots, const [
        TimelineSlot(column: 0, columns: 2),
        TimelineSlot(column: 1, columns: 2),
        TimelineSlot(column: 1, columns: 2),
      ]);
    });

    test('the columns of one cluster do not narrow the next one', () {
      final slots = layoutTimeline([
        (0, 100),
        (10, 100),
        (20, 100),
        (500, 600),
      ]);
      expect(slots.map((s) => s.columns), [3, 3, 3, 1]);
      expect(slots.map((s) => s.column), [0, 1, 2, 0]);
    });

    test('keeps the order of the input, whatever it is', () {
      final slots = layoutTimeline([(120, 240), (60, 180)]);
      expect(slots, const [
        TimelineSlot(column: 1, columns: 2),
        TimelineSlot(column: 0, columns: 2),
      ]);
    });

    test('a chain of overlaps is one cluster', () {
      // A overlaps B, B overlaps C, A and C don't: two columns for all.
      final slots = layoutTimeline([(0, 100), (50, 150), (100, 200)]);
      expect(slots.map((s) => s.columns), [2, 2, 2]);
      expect(slots.map((s) => s.column), [0, 1, 0]);
    });

    test('an empty day has no slots', () {
      expect(layoutTimeline(const []), isEmpty);
    });
  });

  group('buildDayTimeline', () {
    final dec = DateTime(2026, 12);

    test('splits shifts and errands into the all-day band and timed ones', () {
      final data = _data(
        dec,
        lucia: {'2026-12-10': 'm', '2026-12-11': 'l'},
        errands: [
          _errand('whole', '2026-12-10'),
          _errand('timed', '2026-12-10', start: '10:00', end: '11:30'),
        ],
      );
      final day = buildDayTimeline(DateTime(2026, 12, 10), day: data);

      expect(day.allDayShifts, isEmpty);
      expect(day.allDayErrands.map((e) => e.errandId), ['whole']);
      expect(day.timed, hasLength(2));
      final shift = day.timed.firstWhere((e) => e.shift != null);
      expect((shift.start, shift.end), (420, 900));
      expect(shift.continuesFromPreviousDay, isFalse);
      expect(shift.continuesNextDay, isFalse);
      final errand = day.timed.firstWhere((e) => e.errand != null);
      expect((errand.start, errand.end), (600, 690));

      final off = buildDayTimeline(DateTime(2026, 12, 11), day: data);
      expect(off.allDayShifts.single.type.code, 'L');
      expect(off.timed, isEmpty);
    });

    test('an errand with no end lasts an hour, cut at midnight', () {
      final data = _data(
        dec,
        errands: [
          _errand('evening', '2026-12-10', start: '19:00'),
          _errand('late', '2026-12-10', start: '23:30'),
        ],
      );
      final day = buildDayTimeline(DateTime(2026, 12, 10), day: data);
      expect(day.timed.map((e) => (e.errand!.errandId, e.start, e.end)), [
        ('evening', 1140, 1200),
        ('late', 1410, 1440),
      ]);
    });

    test('an overnight shift runs until midnight and on the next day', () {
      final data = _data(dec, lucia: {'2026-12-10': 'n'});

      final first = buildDayTimeline(DateTime(2026, 12, 10), day: data);
      final evening = first.timed.single;
      expect((evening.start, evening.end), (1320, 1440));
      expect(evening.continuesNextDay, isTrue);
      expect(evening.continuesFromPreviousDay, isFalse);

      final next = buildDayTimeline(DateTime(2026, 12, 11), day: data);
      final morning = next.timed.single;
      expect((morning.start, morning.end), (0, 360));
      expect(morning.continuesFromPreviousDay, isTrue);
      expect(morning.continuesNextDay, isFalse);
      expect(morning.shift!.type.code, 'N');
    });

    test("reads the previous day from the previous month's data", () {
      // February 2027 starts on a Monday: its grid has no January days.
      final jan = _data(DateTime(2027), lucia: {'2027-01-31': 'n'});
      final feb = _data(DateTime(2027, 2));
      final day = buildDayTimeline(
        DateTime(2027, 2, 1),
        day: feb,
        previousDay: jan,
      );
      expect((day.timed.single.start, day.timed.single.end), (0, 360));
    });

    test('a 24-hour shift from 08:00 to 08:00 runs into the next morning', () {
      final data = _data(dec, lucia: {'2026-12-10': 'g'});
      final first = buildDayTimeline(DateTime(2026, 12, 10), day: data);
      expect((first.timed.single.start, first.timed.single.end), (480, 1440));
      expect(first.timed.single.continuesNextDay, isTrue);
      final next = buildDayTimeline(DateTime(2026, 12, 11), day: data);
      expect((next.timed.single.start, next.timed.single.end), (0, 480));
      expect(next.timed.single.continuesFromPreviousDay, isTrue);
    });

    test('a shift that ends at midnight does not spill into the next day', () {
      final data = _data(dec, lucia: {'2026-12-10': 'u'});
      final first = buildDayTimeline(DateTime(2026, 12, 10), day: data);
      expect((first.timed.single.start, first.timed.single.end), (960, 1440));
      final next = buildDayTimeline(DateTime(2026, 12, 11), day: data);
      expect(next.timed, isEmpty);
    });

    test('sorts timed items by start, longer first on a tie', () {
      final data = _data(
        dec,
        lucia: {'2026-12-10': 'm'},
        errands: [
          _errand('b', '2026-12-10', start: '07:00', end: '08:00'),
          _errand('a', '2026-12-10', start: '06:00', end: '06:30'),
        ],
      );
      final day = buildDayTimeline(DateTime(2026, 12, 10), day: data);
      expect(day.timed.map((e) => e.start), [360, 420, 420]);
      expect(day.timed[1].shift, isNotNull);
      expect(day.isEmpty, isFalse);
    });

    test('a day with nothing is empty', () {
      final day = buildDayTimeline(DateTime(2026, 12, 10), day: _data(dec));
      expect(day.isEmpty, isTrue);
    });
  });

  group('MonthGrid.weeksNeeded', () {
    test('counts the rows the month really uses', () {
      // November 2026 starts on Sunday: 6 + 30 days = 6 weeks.
      expect(MonthGrid(DateTime(2026, 11)).weeksNeeded, 6);
      // December 2026 starts on Tuesday: 1 + 31 = 5 weeks.
      expect(MonthGrid(DateTime(2026, 12)).weeksNeeded, 5);
      // February 2027 starts on Monday and has 28 days: 4 weeks.
      expect(MonthGrid(DateTime(2027, 2)).weeksNeeded, 4);
    });
  });

  group('previousDayMonth', () {
    test('is the same month while the grid holds the day before', () {
      expect(previousDayMonth(DateTime(2026, 12, 1)), DateTime(2026, 12));
      expect(previousDayMonth(DateTime(2026, 12, 15)), DateTime(2026, 12));
    });

    test('is the previous month when the grid starts on the 1st', () {
      expect(previousDayMonth(DateTime(2027, 2, 1)), DateTime(2027));
    });
  });
}
