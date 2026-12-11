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
import '../../errands/data/errand_dtos.dart';
import '../../groups/data/groups_repository.dart';
import '../../groups/presentation/group_switcher.dart';
import '../../me/data/me_repository.dart';
import '../data/calendar_dates.dart';
import '../data/calendar_formatting.dart';
import '../data/calendar_providers.dart';
import 'calendar_widgets.dart';
import 'day_screen.dart';

enum _CalendarMenuAction { shiftTypes }

/// Calendario: the open group's month filling the screen, with everyone's
/// shared shifts and the group's errands in each day. A tap on a day opens
/// its day view, grown out of the cell.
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
  late PageController _pages;
  late final AppLifecycleListener _lifecycle;
  Timer? _midnightTimer;

  /// Today in the open group's time zone (the device's until it loads).
  late DateTime _today;
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final timeZone = _openTimeZone;
    _today = todayInTimeZone(timeZone, now: _currentNow());
    _month = monthOf(_today);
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
  /// app came back. The month follows it if it was today's.
  void _syncToday() {
    if (!mounted) return;
    final timeZone = _openTimeZone;
    _scheduleMidnight(timeZone);
    // Between groups, keep today as it was instead of the device's.
    if (timeZone == null) return;
    final today = todayInTimeZone(timeZone, now: _currentNow());
    if (isSameDate(today, _today)) return;
    final follow = monthOf(_today) == _month;
    setState(() => _today = today);
    if (follow && monthOf(today) != _month) _goToMonth(monthOf(today));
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
    setState(() => _month = addMonths(kCalendarFirstMonth, page));
  }

  void _goToMonth(DateTime month, {bool animate = true}) {
    final page = monthsBetween(kCalendarFirstMonth, month);
    if (!_pages.hasClients) {
      // The month isn't on screen (yet): open on the right one.
      final old = _pages;
      setState(() {
        _pages = _pagesAt(month);
        _month = month;
      });
      old.dispose();
      return;
    }
    if (!animate || (page - _pages.page!.round()).abs() > 1) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// The day a new errand starts on: today in today's month, else the 1st.
  DateTime get _newErrandDay => monthOf(_today) == _month ? _today : _month;

  /// The day last opened and the month that was on screen then: a leading
  /// or trailing day opens without turning the month behind it.
  DateTime? _openedDay;
  DateTime? _openedFromMonth;

  void _openDay(DateTime day, Rect? from) {
    _openedDay = day;
    _openedFromMonth = _month;
    ref.read(calendarFocusDayProvider.notifier).focus(day);
    context.push(
      calendarDayLocation(day),
      extra: from == null
          ? null
          : DayOpenOrigin(rect: from, screen: MediaQuery.sizeOf(context)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    ref.listen(currentGroupProvider, (_, _) => _syncToday());
    // The day view swiped into another month: show it on the way back.
    ref.listen(calendarFocusDayProvider, (_, day) {
      if (day == null) return;
      final opened = _openedDay;
      final target = opened != null && isSameDate(day, opened)
          ? (_openedFromMonth ?? monthOf(day))
          : monthOf(day);
      if (target != _month) _goToMonth(target, animate: false);
    });

    return Scaffold(
      appBar: AppBar(
        title: const GroupSwitcherTitle(),
        actions: [
          TextButton(
            onPressed: groupId == null
                ? null
                : () => _goToMonth(monthOf(_today)),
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
      body: _buildBody(context, groupId),
      floatingActionButton: groupId == null
          ? null
          : FloatingActionButton.extended(
              // The tabs stay alive together: see the errands screen.
              heroTag: 'calendar-fab',
              onPressed: () => context.push(
                '/errands/new?date=${formatApiDate(_newErrandDay)}',
              ),
              icon: const Icon(Icons.add),
              label: const Text('Nuevo recado'),
            ),
    );
  }

  Widget _buildBody(BuildContext context, String? groupId) {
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
    final groupAsync = ref.watch(currentGroupProvider);
    final group = groupAsync.value?.groupId == groupId
        ? groupAsync.value
        : null;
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

    return Column(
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
        Expanded(
          child: PageView.builder(
            controller: _pages,
            itemCount:
                monthsBetween(kCalendarFirstMonth, kCalendarLastMonth) + 1,
            onPageChanged: _onPageChanged,
            itemBuilder: (context, page) => _MonthPage(
              key: ValueKey('month-$page'),
              groupId: groupId,
              month: addMonths(kCalendarFirstMonth, page),
              today: _today,
              slots: slots,
              onOpenDay: _openDay,
            ),
          ),
        ),
      ],
    );
  }
}

/// One month of the swipeable grid, as tall as the space left: its rows
/// share the height. Shows its marks once its data arrives.
class _MonthPage extends ConsumerWidget {
  const _MonthPage({
    super.key,
    required this.groupId,
    required this.month,
    required this.today,
    required this.slots,
    required this.onOpenDay,
  });

  final String groupId;
  final DateTime month;
  final DateTime today;
  final Map<String, int> slots;
  final void Function(DateTime day, Rect? from) onOpenDay;

  Future<void> _refresh(
    BuildContext context,
    WidgetRef ref,
    CalendarMonthKey key,
  ) async {
    try {
      ref.invalidate(calendarMonthProvider(key));
      await ref.read(calendarMonthProvider(key).future);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(userErrorMessage(error))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final grid = MonthGrid(month);
    final key = (groupId: groupId, month: month);
    final dataAsync = ref.watch(calendarMonthProvider(key));
    final data = dataAsync.value;
    final weeks = grid.weeksNeeded;

    final failed = dataAsync.hasError && !dataAsync.hasValue;

    return Column(
      children: [
        SizedBox(
          height: 2,
          child: dataAsync.isLoading
              ? const LinearProgressIndicator(minHeight: 2)
              : null,
        ),
        if (dataAsync.hasError && dataAsync.hasValue)
          StaleNotice(onRetry: () => _refresh(context, ref, key)),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _refresh(context, ref, key),
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: failed
                    ? ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        // Clear of the FAB, so "Reintentar" can be tapped.
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 88),
                          child: Center(
                            child: ErrorView(
                              title: 'No se ha podido cargar el calendario',
                              error: dataAsync.error!,
                              onRetry: () =>
                                  ref.invalidate(calendarMonthProvider(key)),
                            ),
                          ),
                        ),
                      )
                    : _grid(
                        grid,
                        data,
                        // The rows share the height; on a tiny screen they
                        // keep a minimum and the month scrolls.
                        (constraints.maxHeight / weeks).floorToDouble().clamp(
                          _minCellHeight,
                          double.infinity,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  static const double _minCellHeight = 40;

  Widget _grid(MonthGrid grid, CalendarMonthData? data, double cellHeight) {
    return MonthGridView(
      grid: grid,
      weeks: grid.weeksNeeded,
      cellHeight: cellHeight,
      cellBuilder: (context, day) {
        final date = formatApiDate(day);
        return _CalendarDayCell(
          key: ValueKey('calendar-day-$date'),
          day: day,
          inMonth: grid.isInMonth(day),
          isToday: isSameDate(day, today),
          shifts: data?.shiftsOn(date) ?? const [],
          errands: data?.errandsOn(date) ?? const [],
          slots: slots,
          onOpen: (from) => onOpenDay(day, from),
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
    required this.shifts,
    required this.errands,
    required this.slots,
    required this.onOpen,
  });

  static const double _itemHeight = 16;
  static const double _gap = 2;

  final DateTime day;
  final bool inMonth;
  final bool isToday;
  final List<MemberShiftOnDay> shifts;
  final List<Errand> errands;
  final Map<String, int> slots;

  /// Opens the day, growing it from the cell's rect on screen.
  final ValueChanged<Rect?> onOpen;

  String _semanticLabel() {
    final parts = <String>[formatAgendaDate(day)];
    if (isToday) parts.add('hoy');
    if (shifts.isNotEmpty) {
      parts.add(shifts.length == 1 ? '1 turno' : '${shifts.length} turnos');
    }
    if (errands.isNotEmpty) {
      parts.add(errands.length == 1 ? '1 recado' : '${errands.length} recados');
    }
    return parts.join(', ');
  }

  void _open(BuildContext context) {
    final box = context.findRenderObject();
    Rect? rect;
    if (box is RenderBox && box.hasSize) {
      rect = box.localToGlobal(Offset.zero) & box.size;
    }
    onOpen(rect);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = PearyPalette.of(context);

    final items = <Widget>[
      for (final shift in shifts)
        ShiftCodeChip.forType(
          shift.type,
          ownerColor: palette.memberColorAt(slots[shift.member.userId] ?? 0),
          expand: true,
        ),
      for (final errand in errands) MonthErrandBar(errand: errand),
    ];

    return Semantics(
      label: _semanticLabel(),
      button: true,
      excludeSemantics: true,
      onTap: () => _open(context),
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: const BorderRadius.all(Radius.circular(8)),
            onTap: () => _open(context),
            child: Opacity(
              opacity: inMonth ? 1 : 0.55,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(2, 3, 2, 2),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // As many items as fit under the day number, then "+N".
                    final room = constraints.maxHeight - 24 - _gap;
                    final fit = room <= 0
                        ? 0
                        : ((room + _gap) / (_itemHeight + _gap)).floor();
                    final shown = items.length <= fit
                        ? items.length
                        : (fit - 1).clamp(0, items.length);
                    final more = items.length - shown;
                    return Column(
                      children: [
                        DayNumber(day: day, isToday: isToday, inMonth: inMonth),
                        for (final item in items.take(shown)) ...[
                          const SizedBox(height: _gap),
                          item,
                        ],
                        if (more > 0 && fit > 0) ...[
                          const SizedBox(height: _gap),
                          SizedBox(
                            height: _itemHeight,
                            child: Text(
                              '+$more',
                              maxLines: 1,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An errand in a month cell: one line with its emoji and title, dimmed and
/// struck through once done.
class MonthErrandBar extends StatelessWidget {
  const MonthErrandBar({super.key, required this.errand});

  final Errand errand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final done = errand.isDone;
    return Opacity(
      opacity: done ? 0.6 : 1,
      child: Container(
        height: _CalendarDayCell._itemHeight,
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 3),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: const BorderRadius.all(Radius.circular(4)),
        ),
        child: Text(
          '${errand.category.emoji} ${errand.title}',
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.clip,
          style: theme.textTheme.labelSmall?.copyWith(
            height: 1,
            color: done ? scheme.onSurfaceVariant : scheme.onSurface,
            decoration: done ? TextDecoration.lineThrough : null,
          ),
        ),
      ),
    );
  }
}
