import 'dart:async';

// Riverpod's AsyncError would hide dart:async's, which the wait throws.
import 'package:flutter_riverpod/flutter_riverpod.dart' hide AsyncError;

import '../../../core/api/api_exception.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../me/data/me_repository.dart';
import '../../errands/data/errand_dtos.dart';
import '../../errands/data/errand_grouping.dart';
import '../../errands/data/errands_repository.dart';
import 'calendar_dates.dart';
import 'shift_dtos.dart';
import 'shifts_repository.dart';

/// One member's shift on one day, ready to show.
class MemberShiftOnDay {
  const MemberShiftOnDay({required this.member, required this.type});

  final MemberShifts member;
  final ShiftType type;
}

/// Everything the month view shows for one group and one month grid: the
/// shifts of the members who share them and the errands, done ones included.
class CalendarMonthData {
  CalendarMonthData({
    required this.grid,
    required this.shifts,
    required this.errands,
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
    for (final errand in [...errands]..sort(compareOpenErrands)) {
      (_errandsByDate[errand.date] ??= []).add(errand);
    }
  }

  final MonthGrid grid;
  final GroupShifts shifts;
  final List<Errand> errands;

  final Map<String, List<MemberShiftOnDay>> _shiftsByDate = {};
  final Map<String, List<Errand>> _errandsByDate = {};

  /// Shifts on [date] (`yyyy-MM-dd`), in the order of the group's members.
  List<MemberShiftOnDay> shiftsOn(String date) =>
      _shiftsByDate[date] ?? const [];

  /// Errands of [date]: whole-day first, then by start time.
  List<Errand> errandsOn(String date) => _errandsByDate[date] ?? const [];

  bool isEmptyOn(String date) =>
      shiftsOn(date).isEmpty && errandsOn(date).isEmpty;
}

/// The key of [calendarMonthProvider]: a group and the first day of a month.
typedef CalendarMonthKey = ({String groupId, DateTime month});

/// Loads the whole six-week grid of a month (leading and trailing days
/// included) with both calls in parallel. Errands follow `nextCursor` until
/// the last page.
final calendarMonthProvider = FutureProvider.autoDispose
    .family<CalendarMonthData, CalendarMonthKey>((ref, key) async {
      final grid = MonthGrid(key.month);
      final from = grid.fromApi;
      final to = grid.toApi;
      final shiftsRepo = ref.watch(shiftsRepositoryProvider);
      final errandsRepo = ref.watch(errandsRepositoryProvider);

      Future<List<Errand>> allErrands() async {
        final items = <Errand>[];
        final seen = <String>{};
        String? cursor;
        do {
          final page = await errandsRepo.listErrands(
            key.groupId,
            status: ErrandStatusFilter.all,
            from: from,
            to: to,
            cursor: cursor,
            limit: 100,
          );
          for (final errand in page.items) {
            if (seen.add(errand.errandId)) items.add(errand);
          }
          cursor = page.nextCursor;
        } while (cursor != null && cursor.isNotEmpty);
        return items;
      }

      try {
        final (shifts, errands) = await (
          shiftsRepo.listGroupShifts(key.groupId, from: from, to: to),
          allErrands(),
        ).wait;
        return CalendarMonthData(grid: grid, shifts: shifts, errands: errands);
      } on ParallelWaitError<
        (GroupShifts?, List<Errand>?),
        (AsyncError?, AsyncError?)
      > catch (error) {
        final first = error.errors.$1?.error ?? error.errors.$2?.error;
        if (first is ApiException && first.isNotFound) {
          await ref
              .read(meProvider.notifier)
              .refreshAfterGroupNotFound(key.groupId);
        }
        throw first ?? error;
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

/// The day the day view shows, so the month behind it can follow when it
/// swipes into another month. `null` until a day is opened.
class CalendarFocusNotifier extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  void focus(DateTime day) => state = day;
}

final calendarFocusDayProvider =
    NotifierProvider<CalendarFocusNotifier, DateTime?>(
      CalendarFocusNotifier.new,
    );

/// "Today" for the calendar of a group: its time zone's date.
DateTime calendarToday(String? timeZone, {DateTime? now}) =>
    todayInTimeZone(timeZone, now: now);
