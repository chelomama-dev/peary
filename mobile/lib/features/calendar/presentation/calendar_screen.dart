import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../../core/widgets/empty_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/stale_notice.dart';
import '../../groups/data/group_dtos.dart';
import '../../groups/data/groups_repository.dart';
import '../../groups/presentation/group_switcher.dart';
import '../../me/data/me_repository.dart';
import '../data/calendar_dates.dart';
import '../data/calendar_formatting.dart';
import '../data/calendar_providers.dart';
import 'calendar_widgets.dart';
import 'day_agenda.dart';

enum _CalendarMenuAction { shiftTypes }

/// Calendario: the open group's month, with everyone's shared shifts, the
/// group's events and its dated tasks, and the agenda of the chosen day.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key, this.now, this.clock});

  /// Fixed "now" for tests.
  final DateTime? now;

  /// Live clock for tests; takes precedence over [now].
  final DateTime Function()? clock;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  static const double _cellHeight = 72;

  late PageController _pages;
  late final AppLifecycleListener _lifecycle;
  Timer? _midnightTimer;

  /// Today in the open group's time zone (the device's until it loads).
  late DateTime _today;
  late DateTime _month;
  late DateTime _selected;

  /// The day to select once the page turns (a tap on a leading or trailing
  /// day, or "Hoy"); otherwise turning selects today or the 1st.
  DateTime? _selectOnPageChange;

  @override
  void initState() {
    super.initState();
    final timeZone = _openTimeZone;
    _today = todayInTimeZone(timeZone, now: _currentNow());
    _month = monthOf(_today);
    _selected = _today;
    _pages = _pagesAt(_month);
    _lifecycle = AppLifecycleListener(onResume: _syncToday);
    _scheduleMidnight(timeZone);
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    _lifecycle.dispose();
    _pages.dispose();
    super.dispose();
  }

  DateTime _currentNow() =>
      widget.clock?.call() ?? widget.now ?? DateTime.now();

  PageController _pagesAt(DateTime month) =>
      PageController(initialPage: monthsBetween(kCalendarFirstMonth, month));

  /// The time zone of the open group, or `null` while it loads.
  String? get _openTimeZone {
    final group = ref.read(currentGroupProvider).value;
    return group?.groupId == ref.read(currentGroupIdProvider)
        ? group?.timeZone
        : null;
  }

  /// Recomputes today: the group loaded or changed, midnight passed or the
  /// app came back. The chosen day follows it if it was today.
  void _syncToday() {
    if (!mounted) return;
    final timeZone = _openTimeZone;
    _scheduleMidnight(timeZone);
    // Between groups, keep today as it was instead of the device's.
    if (timeZone == null) return;
    final today = todayInTimeZone(timeZone, now: _currentNow());
    if (isSameDate(today, _today)) return;
    final follow = isSameDate(_selected, _today);
    setState(() => _today = today);
    if (follow) _select(today);
  }

  void _scheduleMidnight(String? timeZone) {
    _midnightTimer?.cancel();
    if (widget.clock == null && widget.now != null) return;
    _midnightTimer = Timer(
      durationUntilNextMidnight(timeZone, now: _currentNow()),
      _syncToday,
    );
  }

  void _onPageChanged(int page) {
    final month = addMonths(kCalendarFirstMonth, page);
    final wanted = _selectOnPageChange;
    _selectOnPageChange = null;
    setState(() {
      _month = month;
      _selected = wanted != null && monthOf(wanted) == month
          ? wanted
          : (monthOf(_today) == month ? _today : month);
    });
  }

  void _goToMonth(DateTime month) {
    final page = monthsBetween(kCalendarFirstMonth, month);
    if (!_pages.hasClients) {
      // The month isn't on screen (yet): open on the right one.
      final old = _pages;
      setState(() {
        _pages = _pagesAt(month);
        _month = month;
        _selectOnPageChange = null;
      });
      old.dispose();
      return;
    }
    if ((page - _pages.page!.round()).abs() > 1) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _select(DateTime day) {
    setState(() => _selected = day);
    if (monthOf(day) != _month) {
      _selectOnPageChange = day;
      _goToMonth(monthOf(day));
    }
  }

  Future<void> _refresh(CalendarMonthKey key) async {
    try {
      ref.invalidate(calendarMonthProvider(key));
      await ref.read(calendarMonthProvider(key).future);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(userErrorMessage(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final groupAsync = ref.watch(currentGroupProvider);
    final group = groupAsync.value?.groupId == groupId
        ? groupAsync.value
        : null;
    final today = _today;
    ref.listen(currentGroupProvider, (_, _) => _syncToday());

    return Scaffold(
      appBar: AppBar(
        title: const GroupSwitcherTitle(),
        actions: [
          TextButton(
            onPressed: groupId == null ? null : () => _select(_today),
            child: const Text('Hoy'),
          ),
          IconButton(
            tooltip: 'Pintar mis turnos',
            icon: const Icon(Icons.brush_outlined),
            onPressed: () => context.push('/calendar/paint'),
          ),
          PopupMenuButton<_CalendarMenuAction>(
            tooltip: 'Más opciones',
            onSelected: (action) {
              switch (action) {
                case _CalendarMenuAction.shiftTypes:
                  context.push('/calendar/shift-types');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: _CalendarMenuAction.shiftTypes,
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.work_outline),
                  title: Text('Mis turnos'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: _buildBody(context, groupId, groupAsync, group, today),
      floatingActionButton: groupId == null
          ? null
          : FloatingActionButton.extended(
              // The tabs stay alive together: see the tasks screen.
              heroTag: 'calendar-fab',
              onPressed: () => context.push(
                '/groups/$groupId/events/new?date=${formatApiDate(_selected)}',
              ),
              icon: const Icon(Icons.add),
              label: const Text('Nueva cita'),
            ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    String? groupId,
    AsyncValue<GroupDetail?> groupAsync,
    GroupDetail? group,
    DateTime today,
  ) {
    if (groupId == null) {
      final meLoading = ref.watch(meProvider).isLoading;
      return meLoading
          ? const LoadingView(message: 'Cargando calendario…')
          : const EmptyView(
              icon: Icons.calendar_month_outlined,
              title: 'Aún no hay ningún grupo abierto',
              message: 'Crea un grupo o acepta una invitación para empezar.',
            );
    }
    if (group == null) {
      if (groupAsync.hasError) {
        return ErrorView(
          error: groupAsync.error!,
          onRetry: () => ref.read(currentGroupProvider.notifier).refresh(),
        );
      }
      return const LoadingView(message: 'Cargando calendario…');
    }

    final slots = PearyPalette.assignMemberSlots([
      for (final member in group.members) member.userId,
    ]);
    final key = (groupId: groupId, month: _month);
    final dataAsync = ref.watch(calendarMonthProvider(key));
    final meId = ref.watch(meProvider).value?.userId;

    return RefreshIndicator(
      onRefresh: () => _refresh(key),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                MonthHeader(
                  month: _month,
                  onPrevious: _month.isAfter(kCalendarFirstMonth)
                      ? () => _goToMonth(addMonths(_month, -1))
                      : null,
                  onNext: _month.isBefore(kCalendarLastMonth)
                      ? () => _goToMonth(addMonths(_month, 1))
                      : null,
                ),
                const WeekdayHeader(),
                SizedBox(
                  height: _cellHeight * MonthGrid.weeks,
                  child: PageView.builder(
                    controller: _pages,
                    itemCount: monthsBetween(kCalendarFirstMonth, kCalendarLastMonth) + 1,
                    onPageChanged: _onPageChanged,
                    itemBuilder: (context, page) => _MonthPage(
                      key: ValueKey('month-$page'),
                      groupId: groupId,
                      month: addMonths(kCalendarFirstMonth, page),
                      today: today,
                      selected: _selected,
                      slots: slots,
                      cellHeight: _cellHeight,
                      onSelect: _select,
                    ),
                  ),
                ),
                SizedBox(
                  height: 2,
                  child: dataAsync.isLoading && dataAsync.hasValue
                      ? const LinearProgressIndicator(minHeight: 2)
                      : null,
                ),
                const Divider(height: 1),
              ],
            ),
          ),
          if (dataAsync.hasError && dataAsync.hasValue)
            SliverToBoxAdapter(
              child: StaleNotice(onRetry: () => _refresh(key)),
            ),
          ...dataAsync.when(
            skipLoadingOnRefresh: true,
            // A refresh that fails keeps what is there.
            skipError: true,
            loading: () => [
              const SliverToBoxAdapter(
                child: LoadingView(message: 'Cargando calendario…'),
              ),
            ],
            error: (error, _) => [
              SliverPadding(
                // Clear of the FAB, so "Reintentar" can always be tapped.
                padding: const EdgeInsets.only(bottom: 96),
                sliver: SliverToBoxAdapter(
                  child: ErrorView(
                    title: 'No se ha podido cargar el calendario',
                    error: error,
                    onRetry: () => ref.invalidate(calendarMonthProvider(key)),
                  ),
                ),
              ),
            ],
            data: (data) => [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                sliver: SliverToBoxAdapter(
                  child: DayAgenda(
                    date: _selected,
                    today: today,
                    data: data,
                    group: group,
                    slots: slots,
                    meUserId: meId,
                    onOpenEvent: (event) => context.push(
                      '/groups/$groupId/events/${event.eventId}',
                    ),
                    onOpenTask: (task) => context.push('/tasks/${task.taskId}'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One month of the swipeable grid. Shows its marks once its data arrives.
class _MonthPage extends ConsumerWidget {
  const _MonthPage({
    super.key,
    required this.groupId,
    required this.month,
    required this.today,
    required this.selected,
    required this.slots,
    required this.cellHeight,
    required this.onSelect,
  });

  final String groupId;
  final DateTime month;
  final DateTime today;
  final DateTime selected;
  final Map<String, int> slots;
  final double cellHeight;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final grid = MonthGrid(month);
    final data = ref
        .watch(calendarMonthProvider((groupId: groupId, month: month)))
        .value;
    return MonthGridView(
      grid: grid,
      cellHeight: cellHeight,
      cellBuilder: (context, day) {
        final date = formatApiDate(day);
        return _CalendarDayCell(
          key: ValueKey('calendar-day-$date'),
          day: day,
          inMonth: grid.isInMonth(day),
          isToday: isSameDate(day, today),
          isSelected: isSameDate(day, selected),
          shifts: data?.shiftsOn(date) ?? const [],
          eventCount: data?.eventsOn(date).length ?? 0,
          taskCount: data?.tasksOn(date).length ?? 0,
          slots: slots,
          onTap: () => onSelect(day),
        );
      },
    );
  }
}

class _CalendarDayCell extends StatelessWidget {
  const _CalendarDayCell({
    super.key,
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.isSelected,
    required this.shifts,
    required this.eventCount,
    required this.taskCount,
    required this.slots,
    required this.onTap,
  });

  final DateTime day;
  final bool inMonth;
  final bool isToday;
  final bool isSelected;
  final List<MemberShiftOnDay> shifts;
  final int eventCount;
  final int taskCount;
  final Map<String, int> slots;
  final VoidCallback onTap;

  String _semanticLabel() {
    final parts = <String>[formatAgendaDate(day)];
    if (isToday) parts.add('hoy');
    if (shifts.isNotEmpty) {
      parts.add(shifts.length == 1 ? '1 turno' : '${shifts.length} turnos');
    }
    if (eventCount > 0) {
      parts.add(eventCount == 1 ? '1 cita' : '$eventCount citas');
    }
    if (taskCount > 0) {
      parts.add(taskCount == 1 ? '1 tarea' : '$taskCount tareas');
    }
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = PearyPalette.of(context);
    final scheme = theme.colorScheme;

    Widget chipFor(MemberShiftOnDay shift) {
      final slot = slots[shift.member.userId] ?? 0;
      return ShiftCodeChip.forType(
        shift.type,
        ownerColor: palette.memberColorAt(slot),
        expand: true,
      );
    }

    final chips = <Widget>[
      if (shifts.isNotEmpty) chipFor(shifts.first),
      if (shifts.length == 2) chipFor(shifts[1]),
      if (shifts.length > 2)
        Text(
          '+${shifts.length - 1}',
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
    ];

    return Semantics(
      label: _semanticLabel(),
      selected: isSelected,
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: Material(
          color: isSelected ? scheme.secondaryContainer : Colors.transparent,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          child: InkWell(
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            onTap: onTap,
            child: Opacity(
              opacity: inMonth ? 1 : 0.55,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(3, 3, 3, 4),
                child: Column(
                  children: [
                    DayNumber(day: day, isToday: isToday, inMonth: inMonth),
                    const SizedBox(height: 2),
                    for (final chip in chips) ...[
                      chip,
                      const SizedBox(height: 2),
                    ],
                    const Spacer(),
                    _Marks(eventCount: eventCount, taskCount: taskCount),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A filled dot for events and a ring for tasks.
class _Marks extends StatelessWidget {
  const _Marks({required this.eventCount, required this.taskCount});

  final int eventCount;
  final int taskCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 6,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (eventCount > 0)
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
              ),
            ),
          if (eventCount > 0 && taskCount > 0) const SizedBox(width: 3),
          if (taskCount > 0)
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: scheme.onSurfaceVariant, width: 1.5),
              ),
            ),
        ],
      ),
    );
  }
}
