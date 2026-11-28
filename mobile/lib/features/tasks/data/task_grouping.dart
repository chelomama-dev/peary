import '../../../core/formatting/date_formatting.dart';
import 'task_dtos.dart';

enum TaskSectionKind {
  overdue,
  today,
  upcoming,
  noDate;

  String get titleEs => switch (this) {
        TaskSectionKind.overdue => 'Atrasadas',
        TaskSectionKind.today => 'Hoy',
        TaskSectionKind.upcoming => 'Próximamente',
        TaskSectionKind.noDate => 'Sin fecha',
      };
}

class TaskSection {
  const TaskSection({
    required this.kind,
    required this.tasks,
  });

  final TaskSectionKind kind;
  final List<TaskItem> tasks;

  String get titleEs => kind.titleEs;
}

/// Orders open tasks per `docs/api.md`:
/// by `dueDate` and `dueTime` ascending (earliest first, overdue included;
/// whole-day tasks before timed tasks on the same date), ties by `createdAt`
/// ascending (and `taskId` ascending), then undated tasks by `createdAt`
/// ascending (and `taskId` ascending).
///
/// Note: for ties on the final key, this compares `taskId` lexicographically
/// for deterministic demo ordering; the API orders ties by SQL Server's
/// `uniqueidentifier` order.
int compareOpenTasks(TaskItem a, TaskItem b) {
  final aHasDate = a.dueDate != null && a.dueDate!.isNotEmpty;
  final bHasDate = b.dueDate != null && b.dueDate!.isNotEmpty;

  if (aHasDate && !bHasDate) return -1;
  if (!aHasDate && bHasDate) return 1;

  if (aHasDate && bHasDate) {
    final dateCmp = a.dueDate!.compareTo(b.dueDate!);
    if (dateCmp != 0) return dateCmp;

    final aTime = a.dueTime;
    final bTime = b.dueTime;
    if (aTime == null && bTime != null) return -1;
    if (aTime != null && bTime == null) return 1;
    if (aTime != null && bTime != null) {
      final timeCmp = aTime.compareTo(bTime);
      if (timeCmp != 0) return timeCmp;
    }
  }

  final createdCmp = a.createdAt.toUtc().compareTo(b.createdAt.toUtc());
  if (createdCmp != 0) return createdCmp;
  return a.taskId.compareTo(b.taskId);
}

/// Orders done tasks per `docs/api.md`: by `completedAt`, newest first
/// (breaking ties lexicographically by `taskId` descending in demo mode; the
/// API orders ties by SQL Server's `uniqueidentifier` order).
int compareDoneTasks(TaskItem a, TaskItem b) {
  final aTime = (a.completedAt ?? a.updatedAt).toUtc();
  final bTime = (b.completedAt ?? b.updatedAt).toUtc();
  final cmp = bTime.compareTo(aTime);
  if (cmp != 0) return cmp;
  return b.taskId.compareTo(a.taskId);
}

/// Groups open tasks into "Atrasadas", "Hoy", "Próximamente" and "Sin fecha",
/// preserving the order returned by the repository within each section and
/// omitting empty sections.
///
/// Pass [today] to provide the calendar date explicitly, or [timeZone] (the
/// group's IANA time zone) and optional [now] to derive today in that zone.
List<TaskSection> groupOpenTasks(
  List<TaskItem> tasks, {
  DateTime? today,
  DateTime? now,
  String? timeZone,
}) {
  final todayDate = today != null
      ? DateTime(today.year, today.month, today.day)
      : todayInTimeZone(timeZone, now: now);

  final overdue = <TaskItem>[];
  final todayItems = <TaskItem>[];
  final upcoming = <TaskItem>[];
  final noDate = <TaskItem>[];

  for (final task in tasks) {
    final parsedDate = parseApiDate(task.dueDate);
    if (parsedDate == null) {
      noDate.add(task);
    } else if (parsedDate.isBefore(todayDate)) {
      overdue.add(task);
    } else if (parsedDate == todayDate) {
      todayItems.add(task);
    } else {
      upcoming.add(task);
    }
  }

  return [
    if (overdue.isNotEmpty)
      TaskSection(kind: TaskSectionKind.overdue, tasks: overdue),
    if (todayItems.isNotEmpty)
      TaskSection(kind: TaskSectionKind.today, tasks: todayItems),
    if (upcoming.isNotEmpty)
      TaskSection(kind: TaskSectionKind.upcoming, tasks: upcoming),
    if (noDate.isNotEmpty)
      TaskSection(kind: TaskSectionKind.noDate, tasks: noDate),
  ];
}

int _monthNumber(DateTime date) => (date.year - 1) * 12 + date.month - 1;

DateTime _dateInMonth(int monthNumber, int dayOfMonth) {
  final year = monthNumber ~/ 12 + 1;
  final month = monthNumber % 12 + 1;
  final daysInMonth = DateTime.utc(year, month + 1, 0).day;
  final clampedDay = dayOfMonth > daysInMonth ? daysInMonth : dayOfMonth;
  return DateTime.utc(year, month, clampedDay);
}

/// Computes the next `dueDate` (`yyyy-MM-dd`) for a repeating task per
/// `docs/api.md`:
/// - Advances by a day, a week, or a month.
/// - For monthly recurrence, uses [dayOfMonth] (the anchor day the series
///   started on, defaulting to [dueDate]'s day) and clamps to the last day of
///   shorter months (e.g. Jan 31 -> Feb 28 -> Mar 31).
/// - When [today] is provided (in the group's time zone) and the next date
///   would already be past, skips periods until the date is [today] or later.
String? computeNextDueDate(
  String? dueDate,
  TaskRecurrence recurrence, {
  int? dayOfMonth,
  DateTime? today,
}) {
  if (dueDate == null || recurrence == TaskRecurrence.none) {
    return null;
  }
  final parsed = parseApiDate(dueDate);
  if (parsed == null) return null;

  final dueUtc = DateTime.utc(parsed.year, parsed.month, parsed.day);
  final todayUtc =
      today != null ? DateTime.utc(today.year, today.month, today.day) : null;
  final anchorDay = (dayOfMonth ?? parsed.day).clamp(1, 31);

  final DateTime next;
  switch (recurrence) {
    case TaskRecurrence.none:
      return null;
    case TaskRecurrence.daily:
      if (todayUtc == null) {
        next = dueUtc.add(const Duration(days: 1));
      } else {
        final diff = todayUtc.difference(dueUtc).inDays;
        final daysToAdd = diff < 1 ? 1 : diff;
        next = dueUtc.add(Duration(days: daysToAdd));
      }
    case TaskRecurrence.weekly:
      if (todayUtc == null) {
        next = dueUtc.add(const Duration(days: 7));
      } else {
        final diff = todayUtc.difference(dueUtc).inDays;
        final weeks = diff <= 0 ? 1 : ((diff + 6) ~/ 7);
        next = dueUtc.add(Duration(days: 7 * weeks));
      }
    case TaskRecurrence.monthly:
      var month = _monthNumber(dueUtc) + 1;
      var candidate = _dateInMonth(month, anchorDay);
      if (todayUtc != null && candidate.isBefore(todayUtc)) {
        month = _monthNumber(todayUtc);
        candidate = _dateInMonth(month, anchorDay);
        if (candidate.isBefore(todayUtc)) {
          month++;
          candidate = _dateInMonth(month, anchorDay);
        }
      }
      next = candidate;
  }

  return formatApiDate(next);
}
