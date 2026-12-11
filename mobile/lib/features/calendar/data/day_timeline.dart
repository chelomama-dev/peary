import '../../../core/formatting/date_formatting.dart';
import '../../errands/data/errand_dtos.dart';
import 'calendar_dates.dart';
import 'calendar_providers.dart';

/// Minutes in a day: the end of the timeline.
const int kMinutesPerDay = 24 * 60;

/// How long an errand with a start and no end takes on the timeline.
const int kErrandDefaultMinutes = 60;

/// `HH:mm` as minutes since midnight.
int parseMinutes(String time) {
  final parts = time.split(':');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}

/// Where a timed item sits across the width of the day: in [column] of
/// [columns] side by side.
class TimelineSlot {
  const TimelineSlot({required this.column, required this.columns});

  final int column;
  final int columns;

  @override
  bool operator ==(Object other) =>
      other is TimelineSlot &&
      other.column == column &&
      other.columns == columns;

  @override
  int get hashCode => Object.hash(column, columns);

  @override
  String toString() => 'TimelineSlot($column/$columns)';
}

/// Lays out [intervals] (start and end in minutes, end exclusive) like a
/// calendar's day view: items that overlap sit side by side.
///
/// Interval partitioning: in start order, each item takes the first column
/// whose last item has ended. A cluster (items linked by overlaps) shares one
/// column count, so its items have the same width; the next cluster starts
/// over. The result is in the order of [intervals].
List<TimelineSlot> layoutTimeline(List<(int, int)> intervals) {
  final order = [for (var i = 0; i < intervals.length; i++) i]
    ..sort((a, b) {
      final byStart = intervals[a].$1.compareTo(intervals[b].$1);
      if (byStart != 0) return byStart;
      final byEnd = intervals[b].$2.compareTo(intervals[a].$2);
      return byEnd != 0 ? byEnd : a.compareTo(b);
    });

  final columnOf = List<int>.filled(intervals.length, 0);
  final columnsOf = List<int>.filled(intervals.length, 1);
  var cluster = <int>[];
  var columnEnds = <int>[];
  var clusterEnd = -1;

  void closeCluster() {
    for (final i in cluster) {
      columnsOf[i] = columnEnds.length;
    }
    cluster = [];
    columnEnds = [];
  }

  for (final i in order) {
    final (start, end) = intervals[i];
    if (start >= clusterEnd) closeCluster();
    var column = columnEnds.indexWhere((columnEnd) => columnEnd <= start);
    if (column == -1) {
      column = columnEnds.length;
      columnEnds.add(end);
    } else {
      columnEnds[column] = end;
    }
    columnOf[i] = column;
    cluster.add(i);
    if (end > clusterEnd) clusterEnd = end;
  }
  closeCluster();

  return [
    for (var i = 0; i < intervals.length; i++)
      TimelineSlot(column: columnOf[i], columns: columnsOf[i]),
  ];
}

/// A shift or an errand placed on the timeline of one day, from [start] to
/// [end] in minutes since midnight.
class TimedEntry {
  const TimedEntry.shift(
    MemberShiftOnDay this.shift, {
    required this.start,
    required this.end,
    this.continuesFromPreviousDay = false,
    this.continuesNextDay = false,
  }) : errand = null;

  const TimedEntry.errand(
    Errand this.errand, {
    required this.start,
    required this.end,
  }) : shift = null,
       continuesFromPreviousDay = false,
       continuesNextDay = false;

  final MemberShiftOnDay? shift;
  final Errand? errand;
  final int start;
  final int end;

  /// The end of a shift that started the day before (overnight).
  final bool continuesFromPreviousDay;

  /// The start of a shift that ends the next day.
  final bool continuesNextDay;
}

/// What the day view shows for one date.
class DayTimeline {
  const DayTimeline({
    required this.allDayShifts,
    required this.allDayErrands,
    required this.timed,
  });

  /// Shifts whose type has no hours ("Libre", "Vacaciones").
  final List<MemberShiftOnDay> allDayShifts;

  /// Errands with no start time.
  final List<Errand> allDayErrands;

  /// Everything with hours, by start (longer first on a tie).
  final List<TimedEntry> timed;

  bool get isEmpty =>
      allDayShifts.isEmpty && allDayErrands.isEmpty && timed.isEmpty;
}

/// The month whose data holds the day before [date]: [date]'s own month,
/// unless its grid starts on [date] (a month that starts on Monday).
DateTime previousDayMonth(DateTime date) {
  final grid = MonthGrid(monthOf(date));
  final previous = addDays(date, -1);
  return daysBetween(grid.first, previous) >= 0
      ? grid.month
      : monthOf(previous);
}

/// Builds the day view of [date] from [day], the data of [date]'s month.
/// [previousDay] is the data that holds the day before (see
/// [previousDayMonth]); without it, [day] is used.
///
/// Overnight shifts (an end earlier than or equal to the start) show until
/// midnight on their day and from midnight to their end on the next.
DayTimeline buildDayTimeline(
  DateTime date, {
  required CalendarMonthData day,
  CalendarMonthData? previousDay,
}) {
  final key = formatApiDate(date);
  final previousKey = formatApiDate(addDays(date, -1));
  final allDayShifts = <MemberShiftOnDay>[];
  final allDayErrands = <Errand>[];
  final timed = <TimedEntry>[];

  for (final shift in (previousDay ?? day).shiftsOn(previousKey)) {
    final type = shift.type;
    if (!type.hasHours) continue;
    final start = parseMinutes(type.startTime!);
    final end = parseMinutes(type.endTime!);
    if (end <= start && end > 0) {
      timed.add(
        TimedEntry.shift(
          shift,
          start: 0,
          end: end,
          continuesFromPreviousDay: true,
        ),
      );
    }
  }

  for (final shift in day.shiftsOn(key)) {
    final type = shift.type;
    if (!type.hasHours) {
      allDayShifts.add(shift);
      continue;
    }
    final start = parseMinutes(type.startTime!);
    final end = parseMinutes(type.endTime!);
    final overnight = end <= start;
    timed.add(
      TimedEntry.shift(
        shift,
        start: start,
        end: overnight ? kMinutesPerDay : end,
        continuesNextDay: overnight && end > 0,
      ),
    );
  }

  for (final errand in day.errandsOn(key)) {
    final startTime = errand.startTime;
    if (startTime == null) {
      allDayErrands.add(errand);
      continue;
    }
    final start = parseMinutes(startTime);
    final endTime = errand.endTime;
    var end = endTime == null
        ? start + kErrandDefaultMinutes
        : parseMinutes(endTime);
    if (end > kMinutesPerDay) end = kMinutesPerDay;
    if (end <= start) end = (start + 1).clamp(0, kMinutesPerDay);
    timed.add(TimedEntry.errand(errand, start: start, end: end));
  }

  // Stable: shifts (added first) stay before errands on a full tie.
  final indexed = [for (var i = 0; i < timed.length; i++) (i, timed[i])]
    ..sort((a, b) {
      final byStart = a.$2.start.compareTo(b.$2.start);
      if (byStart != 0) return byStart;
      final byEnd = b.$2.end.compareTo(a.$2.end);
      return byEnd != 0 ? byEnd : a.$1.compareTo(b.$1);
    });

  return DayTimeline(
    allDayShifts: List.unmodifiable(allDayShifts),
    allDayErrands: List.unmodifiable(allDayErrands),
    timed: List.unmodifiable([for (final (_, entry) in indexed) entry]),
  );
}
