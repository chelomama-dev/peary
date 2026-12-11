import '../../../core/formatting/date_formatting.dart';

/// Calendar date math, DST-safe: every date is a plain `DateTime(y, m, d)`
/// built from its parts, never by adding a `Duration`, so a 23 or 25 hour day
/// can't push a date onto the wrong day.

/// [date] without its time of day.
DateTime dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

/// The date [days] days after [date] (before, if negative).
DateTime addDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

/// Whole calendar days from [from] to [to] (negative if [to] is earlier).
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

bool isSameDate(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// The first and last months the calendar shows (the dates of the contract,
/// 2000-01-01 to 2100-12-31).
final DateTime kCalendarFirstMonth = DateTime(2000);
final DateTime kCalendarLastMonth = DateTime(2100, 12);

/// The first day of [date]'s month.
DateTime monthOf(DateTime date) => DateTime(date.year, date.month);

/// The first day of the month [months] after [month] (before, if negative).
DateTime addMonths(DateTime month, int months) =>
    DateTime(month.year, month.month + months);

/// Months from [from] to [to], ignoring the day.
int monthsBetween(DateTime from, DateTime to) =>
    (to.year - from.year) * 12 + (to.month - from.month);

/// The six weeks shown for [month], Monday first (es_ES): the days before the
/// 1st that complete its first week, the month, and the days after it that
/// fill six rows. Always 42 days, so the grid never changes height.
class MonthGrid {
  MonthGrid(DateTime month) : month = monthOf(month) {
    // DateTime.weekday is 1 (Monday) to 7 (Sunday).
    final leading = this.month.weekday - DateTime.monday;
    first = addDays(this.month, -leading);
    days = List.unmodifiable([for (var i = 0; i < 42; i++) addDays(first, i)]);
  }

  static const int weeks = 6;

  final DateTime month;
  late final DateTime first;
  late final List<DateTime> days;

  DateTime get last => days.last;

  /// The range to ask the API for: the whole grid, leading and trailing days
  /// included.
  String get fromApi => formatApiDate(first);
  String get toApi => formatApiDate(last);

  /// Number of days before the 1st (0 when the month starts on Monday).
  int get leadingDays => daysBetween(first, month);

  /// The rows the month really uses: 4 (a February that starts on Monday),
  /// 5 or 6. The full-screen month shows only these.
  int get weeksNeeded {
    final days = daysBetween(month, addMonths(month, 1));
    return ((leadingDays + days) / 7).ceil();
  }

  bool isInMonth(DateTime date) =>
      date.year == month.year && date.month == month.month;

  /// The day at [index] (0 to 41), row by row.
  DateTime dayAt(int index) => days[index];
}
