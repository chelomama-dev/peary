import 'dart:async';

// Riverpod's AsyncError would hide dart:async's, which the wait throws.
import 'package:flutter_riverpod/flutter_riverpod.dart' hide AsyncError;

import '../../../core/api/api_exception.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../me/data/me_repository.dart';
import '../../tasks/data/task_dtos.dart';
import '../../tasks/data/tasks_repository.dart';
import 'calendar_dates.dart';
import 'event_dtos.dart';
import 'events_repository.dart';
import 'shift_dtos.dart';
import 'shifts_repository.dart';

/// One member's shift on one day, ready to show.
class MemberShiftOnDay {
  const MemberShiftOnDay({required this.member, required this.type});

  final MemberShifts member;
  final ShiftType type;
}

/// Everything the month view shows for one group and one month grid: the
/// shifts of the members who share them, the events and the dated tasks.
class CalendarMonthData {
  CalendarMonthData({
    required this.grid,
    required this.shifts,
    required this.events,
    required this.tasks,
  }) {
    for (final member in shifts.members) {
      for (final day in member.days) {
        final type = member.typeById(day.shiftTypeId);
        if (type == null) continue;
        (_shiftsByDate[day.date] ??= []).add(
          MemberShiftOnDay(member: member, type: type),
        );
      }
    }
    for (final task in tasks) {
      final date = task.dueDate;
      if (date != null) (_tasksByDate[date] ??= []).add(task);
    }
  }

  final MonthGrid grid;
  final GroupShifts shifts;
  final List<EventItem> events;
  final List<TaskItem> tasks;

  final Map<String, List<MemberShiftOnDay>> _shiftsByDate = {};
  final Map<String, List<TaskItem>> _tasksByDate = {};

  /// Shifts on [date] (`yyyy-MM-dd`), in the order of the group's members.
  List<MemberShiftOnDay> shiftsOn(String date) =>
      _shiftsByDate[date] ?? const [];

  /// Events that touch [date], in the API's order (whole-day first).
  List<EventItem> eventsOn(String date) => [
    for (final event in events)
      if (event.coversDate(date)) event,
  ];

  List<TaskItem> tasksOn(String date) => _tasksByDate[date] ?? const [];

  bool isEmptyOn(String date) =>
      shiftsOn(date).isEmpty && eventsOn(date).isEmpty && tasksOn(date).isEmpty;
}

/// The key of [calendarMonthProvider]: a group and the first day of a month.
typedef CalendarMonthKey = ({String groupId, DateTime month});

/// Loads the whole six-week grid of a month (leading and trailing days
/// included) with the three calls in parallel. Dated tasks follow
/// `nextCursor` until the last page.
final calendarMonthProvider = FutureProvider.autoDispose
    .family<CalendarMonthData, CalendarMonthKey>((ref, key) async {
      final grid = MonthGrid(key.month);
      final from = grid.fromApi;
      final to = grid.toApi;
      final shiftsRepo = ref.watch(shiftsRepositoryProvider);
      final eventsRepo = ref.watch(eventsRepositoryProvider);
      final tasksRepo = ref.watch(tasksRepositoryProvider);

      Future<List<TaskItem>> allTasks() async {
        final items = <TaskItem>[];
        final seen = <String>{};
        String? cursor;
        do {
          final page = await tasksRepo.listTasksInRange(
            key.groupId,
            from: from,
            to: to,
            cursor: cursor,
          );
          for (final task in page.items) {
            if (seen.add(task.taskId)) items.add(task);
          }
          cursor = page.nextCursor;
        } while (cursor != null && cursor.isNotEmpty);
        return items;
      }

      try {
        final (shifts, events, tasks) = await (
          shiftsRepo.listGroupShifts(key.groupId, from: from, to: to),
          eventsRepo.listEvents(key.groupId, from: from, to: to),
          allTasks(),
        ).wait;
        return CalendarMonthData(
          grid: grid,
          shifts: shifts,
          events: events,
          tasks: tasks,
        );
      } on ParallelWaitError<
        (GroupShifts?, List<EventItem>?, List<TaskItem>?),
        (AsyncError?, AsyncError?, AsyncError?)
      > catch (error) {
        final first =
            error.errors.$1?.error ??
            error.errors.$2?.error ??
            error.errors.$3?.error;
        if (first is ApiException && first.isNotFound) {
          await ref
              .read(meProvider.notifier)
              .refreshAfterGroupNotFound(key.groupId);
        }
        throw first ?? error;
      }
    });

/// One event of a group, for its detail screen.
final eventDetailProvider = FutureProvider.autoDispose
    .family<EventItem, ({String groupId, String eventId})>((ref, key) async {
      try {
        return await ref
            .watch(eventsRepositoryProvider)
            .getEvent(key.groupId, key.eventId);
      } on ApiException catch (error) {
        if (error.isNotFound) {
          // Either the event or the group is gone; /me tells which.
          unawaited(
            ref
                .read(meProvider.notifier)
                .refreshAfterGroupNotFound(key.groupId),
          );
        }
        rethrow;
      }
    });

/// My shift types (`/api/me/shift-types`), ordered by name.
class MyShiftTypesNotifier extends AsyncNotifier<List<ShiftType>> {
  @override
  Future<List<ShiftType>> build() =>
      ref.watch(shiftsRepositoryProvider).listShiftTypes();

  /// Reloads, keeping the list on error. Returns the error, if any.
  Future<Object?> refresh() async {
    if (state.hasError && !state.hasValue) state = const AsyncLoading();
    final next = await AsyncValue.guard(
      () => ref.read(shiftsRepositoryProvider).listShiftTypes(),
    );
    if (!ref.mounted) return null;
    if (next.hasError && state.hasValue) return next.error;
    state = next;
    return next.hasError ? next.error : null;
  }

  Future<ShiftType> create(CreateShiftTypeRequest request) async {
    final created = await ref
        .read(shiftsRepositoryProvider)
        .createShiftType(request);
    _replace([...?state.value, created]);
    return created;
  }

  Future<ShiftType> edit(
    String shiftTypeId,
    UpdateShiftTypeRequest request,
  ) async {
    final updated = await ref
        .read(shiftsRepositoryProvider)
        .updateShiftType(shiftTypeId, request);
    _replace([
      for (final type in state.value ?? const <ShiftType>[])
        type.shiftTypeId == shiftTypeId ? updated : type,
    ]);
    ref.invalidate(calendarMonthProvider);
    return updated;
  }

  Future<void> delete(String shiftTypeId) async {
    await ref.read(shiftsRepositoryProvider).deleteShiftType(shiftTypeId);
    _replace([
      for (final type in state.value ?? const <ShiftType>[])
        if (type.shiftTypeId != shiftTypeId) type,
    ]);
    ref.invalidate(calendarMonthProvider);
  }

  void _replace(List<ShiftType> types) {
    types.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    state = AsyncData(List.unmodifiable(types));
  }
}

final myShiftTypesProvider =
    AsyncNotifierProvider<MyShiftTypesNotifier, List<ShiftType>>(
      MyShiftTypesNotifier.new,
    );

/// "Today" for the calendar of a group: its time zone's date.
DateTime calendarToday(String? timeZone, {DateTime? now}) =>
    todayInTimeZone(timeZone, now: now);
