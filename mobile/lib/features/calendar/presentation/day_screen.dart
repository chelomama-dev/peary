import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/stale_notice.dart';
import '../../errands/data/errand_dtos.dart';
import '../../errands/data/errand_formatting.dart';
import '../../groups/data/group_dtos.dart';
import '../../groups/data/groups_repository.dart';
import '../../me/data/me_repository.dart';
import '../data/calendar_dates.dart';
import '../data/calendar_formatting.dart';
import '../data/calendar_providers.dart';
import '../data/day_timeline.dart';

/// The first and last days the day view can show (the contract's dates).
final DateTime kCalendarFirstDay = DateTime(2000);
final DateTime kCalendarLastDay = DateTime(2100, 12, 31);

/// `/calendar/day/2026-12-11`.
String calendarDayLocation(DateTime day) =>
    '/calendar/day/${formatApiDate(day)}';

/// The day of a `/calendar/day/:date` location, or `null` if it isn't a
/// date the calendar shows.
DateTime? calendarDayFromPath(String? raw) {
  final date = parseApiDate(raw);
  if (date == null ||
      date.isBefore(kCalendarFirstDay) ||
      date.isAfter(kCalendarLastDay)) {
    return null;
  }
  return date;
}

/// The page of `/calendar/day/:date`: the day view grows out of the rect of
/// the tapped cell (the route's `extra`) and shrinks back into it; opened
/// any other way (a link) it fades in.
Page<void> calendarDayPage(
  GoRouterState state, {
  DateTime? now,
  DateTime Function()? clock,
}) {
  final date = calendarDayFromPath(state.pathParameters['date']);
  final extra = state.extra;
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: const Duration(milliseconds: 350),
    reverseTransitionDuration: const Duration(milliseconds: 300),
    child: CalendarDayScreen(
      // The route redirects a bad date to the month.
      date: date ?? dateOnly(DateTime.now()),
      now: now,
      clock: clock,
    ),
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        GrowFromRect(
          animation: animation,
          from: extra is DayOpenOrigin ? extra : null,
          openedDay: date,
          child: child,
        ),
  );
}

/// Where the day view grows from: the tapped cell's rect on a screen of
/// [screen] size.
class DayOpenOrigin {
  const DayOpenOrigin({required this.rect, required this.screen});

  final Rect rect;
  final Size screen;
}

/// A container transform: the [from] rect (on screen) grows to fill the
/// route while the page fades in over it; reversed on the way back. Once the
/// rect no longer holds [openedDay] (the view swiped to another day, or the
/// screen changed size) it fades instead.
class GrowFromRect extends ConsumerWidget {
  const GrowFromRect({
    super.key,
    required this.animation,
    required this.from,
    required this.child,
    this.openedDay,
  });

  final Animation<double> animation;
  final DayOpenOrigin? from;
  final DateTime? openedDay;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focus = ref.watch(calendarFocusDayProvider);
    final opened = openedDay;
    final sameDay =
        focus == null || opened == null || isSameDate(focus, opened);
    final sameScreen = this.from?.screen == MediaQuery.sizeOf(context);
    final from = sameDay && sameScreen ? this.from?.rect : null;
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.fastOutSlowIn,
      reverseCurve: Curves.fastOutSlowIn.flipped,
    );
    if (from == null) return FadeTransition(opacity: curved, child: child);
    final surface = Theme.of(context).colorScheme.surface;
    return LayoutBuilder(
      builder: (context, constraints) {
        final full = Offset.zero & constraints.biggest;
        return AnimatedBuilder(
          animation: curved,
          child: child,
          builder: (context, child) {
            final t = curved.value;
            if (t >= 1) return child!;
            final rect = Rect.lerp(from, full, t)!;
            final radius = lerpDouble(12, 0, t)!;
            // The content shows once the cell has grown a bit.
            final opacity = ((t - 0.2) / 0.6).clamp(0.0, 1.0);
            return Stack(
              children: [
                Positioned.fromRect(
                  rect: rect,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: ColoredBox(
                      color: surface,
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        minWidth: full.width,
                        maxWidth: full.width,
                        minHeight: full.height,
                        maxHeight: full.height,
                        child: Opacity(opacity: opacity, child: child),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// The day view: the date, what takes the whole day, and a 24-hour timeline
/// with everyone's shifts and the group's errands. Swipe for the next or the
/// previous day.
class CalendarDayScreen extends ConsumerStatefulWidget {
  const CalendarDayScreen({
    super.key,
    required this.date,
    this.now,
    this.clock,
  });

  final DateTime date;

  /// Fixed "now" for tests.
  final DateTime? now;

  /// Live clock for tests; takes precedence over [now].
  final DateTime Function()? clock;

  @override
  ConsumerState<CalendarDayScreen> createState() => _CalendarDayScreenState();
}

class _CalendarDayScreenState extends ConsumerState<CalendarDayScreen> {
  late final PageController _pages;
  late DateTime _shown;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _shown = dateOnly(widget.date);
    _pages = PageController(
      initialPage: daysBetween(kCalendarFirstDay, _shown),
    );
    // The current-time line moves with the clock.
    if (widget.now == null || widget.clock != null) {
      _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _pages.dispose();
    super.dispose();
  }

  DateTime _currentNow() =>
      widget.clock?.call() ?? widget.now ?? DateTime.now();

  void _onPageChanged(int page) {
    final day = addDays(kCalendarFirstDay, page);
    setState(() => _shown = day);
    ref.read(calendarFocusDayProvider.notifier).focus(day);
  }

  void _goTo(DateTime day) {
    if (!_pages.hasClients) return;
    final page = daysBetween(kCalendarFirstDay, day);
    if ((page - (_pages.page ?? page).round()).abs() > 1) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = PearyPalette.of(context);
    final groupId = ref.watch(currentGroupIdProvider);
    final groupAsync = ref.watch(currentGroupProvider);
    final group = groupAsync.value?.groupId == groupId
        ? groupAsync.value
        : null;
    final now = nowInTimeZone(group?.timeZone, now: _currentNow());
    final today = dateOnly(now);
    final isToday = isSameDate(_shown, today);

    final Widget body;
    if (groupId == null || group == null) {
      body = groupAsync.hasError
          ? ErrorView(
              error: groupAsync.error!,
              onRetry: () => ref.read(currentGroupProvider.notifier).refresh(),
            )
          : const LoadingView(message: 'Cargando el día…');
    } else {
      final slots = PearyPalette.assignMemberSlots([
        for (final member in group.members) member.userId,
      ]);
      final meId = ref.watch(meProvider).value?.userId;
      body = PageView.builder(
        controller: _pages,
        itemCount: daysBetween(kCalendarFirstDay, kCalendarLastDay) + 1,
        onPageChanged: _onPageChanged,
        itemBuilder: (context, page) {
          final day = addDays(kCalendarFirstDay, page);
          return _DayPage(
            key: ValueKey('calendar-day-page-${formatApiDate(day)}'),
            groupId: groupId,
            group: group,
            date: day,
            now: isSameDate(day, today) ? now : null,
            slots: slots,
            meUserId: meId,
          );
        },
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                formatAgendaDate(_shown),
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (isToday) ...[
              const SizedBox(width: 8),
              Container(
                key: const ValueKey('calendar-day-today-mark'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: palette.today,
                  borderRadius: const BorderRadius.all(Radius.circular(8)),
                ),
                child: Text(
                  'Hoy',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: palette.onToday,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Ir a hoy',
            icon: const Icon(Icons.today_outlined),
            onPressed: isToday || group == null ? null : () => _goTo(today),
          ),
        ],
      ),
      body: body,
      floatingActionButton: groupId == null
          ? null
          : FloatingActionButton.extended(
              heroTag: 'calendar-day-fab',
              onPressed: () =>
                  context.push('/errands/new?date=${formatApiDate(_shown)}'),
              icon: const Icon(Icons.add),
              label: const Text('Nuevo recado'),
            ),
    );
  }
}

/// One day of the swipeable day view, with its own data: its month's and,
/// for overnight shifts, the one holding the day before.
class _DayPage extends ConsumerWidget {
  const _DayPage({
    super.key,
    required this.groupId,
    required this.group,
    required this.date,
    required this.now,
    required this.slots,
    required this.meUserId,
  });

  final String groupId;
  final GroupDetail group;
  final DateTime date;

  /// The group's wall time when [date] is today, else `null`.
  final DateTime? now;
  final Map<String, int> slots;
  final String? meUserId;

  Future<void> _refresh(
    BuildContext context,
    WidgetRef ref,
    List<CalendarMonthKey> keys,
  ) async {
    try {
      for (final key in keys) {
        ref.invalidate(calendarMonthProvider(key));
      }
      await Future.wait([
        for (final key in keys) ref.read(calendarMonthProvider(key).future),
      ]);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(userErrorMessage(error))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (groupId: groupId, month: monthOf(date));
    final previousMonth = previousDayMonth(date);
    final previousKey = previousMonth == key.month
        ? null
        : (groupId: groupId, month: previousMonth);
    final keys = [key, ?previousKey];
    final dataAsync = ref.watch(calendarMonthProvider(key));
    final previousAsync = previousKey == null
        ? null
        : ref.watch(calendarMonthProvider(previousKey));

    final data = dataAsync.value;
    if (data == null) {
      final Widget state = dataAsync.hasError
          ? ErrorView(
              title: 'No se ha podido cargar el día',
              error: dataAsync.error!,
              onRetry: () {
                for (final key in keys) {
                  ref.invalidate(calendarMonthProvider(key));
                }
              },
            )
          : const LoadingView(message: 'Cargando el día…');
      return LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            // Clear of the FAB, so "Reintentar" can be tapped.
            child: Padding(
              padding: const EdgeInsets.only(bottom: 88),
              child: Center(child: state),
            ),
          ),
        ),
      );
    }

    final timeline = buildDayTimeline(
      date,
      day: data,
      previousDay: previousAsync?.value,
    );
    final loading = dataAsync.isLoading || (previousAsync?.isLoading ?? false);
    final stale = dataAsync.hasError || (previousAsync?.hasError ?? false);

    String nameOf(String userId, String? fallback) =>
        _memberName(group, userId, fallback, meUserId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 2,
          child: loading ? const LinearProgressIndicator(minHeight: 2) : null,
        ),
        if (stale) StaleNotice(onRetry: () => _refresh(context, ref, keys)),
        if (timeline.allDayShifts.isNotEmpty ||
            timeline.allDayErrands.isNotEmpty) ...[
          _AllDayBand(timeline: timeline, slots: slots, nameOf: nameOf),
          const Divider(height: 1),
        ],
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _refresh(context, ref, keys),
            child: _Timeline(
              date: date,
              timeline: timeline,
              now: now,
              slots: slots,
              nameOf: nameOf,
            ),
          ),
        ),
      ],
    );
  }
}

String _memberName(
  GroupDetail group,
  String userId,
  String? fallback,
  String? meUserId,
) {
  for (final member in group.members) {
    if (member.userId == userId) {
      final name = member.displayName;
      return userId == meUserId ? '$name (tú)' : name;
    }
  }
  final trimmed = fallback?.trim();
  return (trimmed == null || trimmed.isEmpty) ? 'Sin nombre' : trimmed;
}

void _openErrand(BuildContext context, Errand errand) =>
    context.push('/errands/${errand.errandId}');

/// "Todo el día": shifts with no hours and errands with no start time.
class _AllDayBand extends StatelessWidget {
  const _AllDayBand({
    required this.timeline,
    required this.slots,
    required this.nameOf,
  });

  final DayTimeline timeline;
  final Map<String, int> slots;
  final String Function(String userId, String? fallback) nameOf;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = PearyPalette.of(context);
    final scheme = theme.colorScheme;

    return ConstrainedBox(
      key: const ValueKey('calendar-day-all-day'),
      constraints: const BoxConstraints(maxHeight: 120),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(0, 8, 12, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: _Timeline.gutter,
              child: Padding(
                padding: const EdgeInsets.only(left: 8, right: 4, top: 4),
                child: Text(
                  'Todo el día',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final shift in timeline.allDayShifts)
                    _AllDayShiftChip(
                      shift: shift,
                      name: nameOf(shift.member.userId, shift.member.name),
                      ownerColor: palette.memberColorAt(
                        slots[shift.member.userId] ?? 0,
                      ),
                    ),
                  for (final errand in timeline.allDayErrands)
                    _AllDayErrandChip(
                      errand: errand,
                      ownerColor: errand.assignee == null
                          ? null
                          : palette.memberColorAt(
                              slots[errand.assignee!.userId] ?? 0,
                            ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OwnerDot extends StatelessWidget {
  const _OwnerDot({required this.color, required this.ring});

  final Color color;
  final Color ring;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: ring, width: 1),
    ),
  );
}

class _AllDayShiftChip extends StatelessWidget {
  const _AllDayShiftChip({
    required this.shift,
    required this.name,
    required this.ownerColor,
  });

  final MemberShiftOnDay shift;
  final String name;
  final Color ownerColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (fill, onFill) = PearyPalette.of(context)
        .shiftColorsFor(shift.type.color);
    return Semantics(
      label: '$name, ${shift.type.name}, todo el día',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: const BorderRadius.all(Radius.circular(8)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _OwnerDot(color: ownerColor, ring: onFill),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                '${shift.type.name} · $name',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(color: onFill),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AllDayErrandChip extends StatelessWidget {
  const _AllDayErrandChip({required this.errand, required this.ownerColor});

  final Errand errand;
  final Color? ownerColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final done = errand.isDone;
    return Opacity(
      opacity: done ? 0.6 : 1,
      child: Material(
        color: scheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        child: InkWell(
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          onTap: () => _openErrand(context, errand),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (ownerColor != null) ...[
                  _OwnerDot(color: ownerColor!, ring: scheme.surface),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    '${errand.category.emoji} ${errand.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: done ? scheme.onSurfaceVariant : scheme.onSurface,
                      decoration: done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 00:00 to 24:00, an hour every [hourHeight], with the day's timed shifts
/// and errands side by side where they overlap.
class _Timeline extends StatefulWidget {
  const _Timeline({
    required this.date,
    required this.timeline,
    required this.now,
    required this.slots,
    required this.nameOf,
  });

  static const double hourHeight = 56;
  static const double gutter = 56;
  static const double _padding = 12;

  /// Room under 24:00 so the FAB never covers the last hour.
  static const double _bottomRoom = 80;
  static const double height = hourHeight * 24 + _padding * 2 + _bottomRoom;

  final DateTime date;
  final DayTimeline timeline;
  final DateTime? now;
  final Map<String, int> slots;
  final String Function(String userId, String? fallback) nameOf;

  static double topOf(int minute) => _padding + minute / 60 * hourHeight;

  @override
  State<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<_Timeline> {
  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  /// Opens on the current time today, else on the first item or 07:00.
  double _initialOffset(double viewport) {
    final now = widget.now;
    final int minute;
    if (now != null) {
      minute = now.hour * 60 + now.minute - 90;
    } else if (widget.timeline.timed.isNotEmpty) {
      minute = widget.timeline.timed.first.start - 30;
    } else {
      minute = 7 * 60;
    }
    final max = (_Timeline.height - viewport).clamp(0.0, double.infinity);
    return (_Timeline.topOf(minute) - _Timeline._padding).clamp(0.0, max);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = PearyPalette.of(context);
    final timed = widget.timeline.timed;
    final slots = layoutTimeline([
      // A short item still takes the room its label needs.
      for (final entry in timed)
        (
          entry.start,
          entry.end < entry.start + 30 ? entry.start + 30 : entry.end,
        ),
    ]);
    final now = widget.now;

    return LayoutBuilder(
      builder: (context, constraints) {
        _scroll ??= ScrollController(
          initialScrollOffset: _initialOffset(constraints.maxHeight),
        );
        final width = constraints.maxWidth - _Timeline.gutter - 8;

        return Stack(
          children: [
            SingleChildScrollView(
              key: const ValueKey('calendar-day-timeline'),
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              child: SizedBox(
                height: _Timeline.height,
                child: Stack(
                  children: [
                    for (var hour = 0; hour <= 24; hour++) ...[
                      if (hour < 24)
                        Positioned(
                          top: _Timeline.topOf(hour * 60) - 8,
                          left: 0,
                          width: _Timeline.gutter - 8,
                          height: 16,
                          // Past 1.3x the label no longer fits its 16 dp.
                          child: MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.3,
                            child: Text(
                              '${hour.toString().padLeft(2, '0')}:00',
                              textAlign: TextAlign.right,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        top: _Timeline.topOf(hour * 60),
                        left: _Timeline.gutter,
                        right: 0,
                        height: 1,
                        child: ColoredBox(color: scheme.outlineVariant),
                      ),
                    ],
                    for (var i = 0; i < timed.length; i++)
                      _positioned(timed[i], slots[i], width, palette),
                    if (now != null)
                      Positioned(
                        key: const ValueKey('calendar-day-now'),
                        top: _Timeline.topOf(now.hour * 60 + now.minute) - 5,
                        left: _Timeline.gutter - 5,
                        right: 0,
                        height: 10,
                        child: IgnorePointer(
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: palette.today,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              Expanded(
                                child: Container(
                                  height: 2,
                                  color: palette.today,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (widget.timeline.isEmpty)
              const Positioned(
                top: 24,
                left: _Timeline.gutter,
                right: 8,
                child: IgnorePointer(child: _QuietDay()),
              ),
          ],
        );
      },
    );
  }

  Widget _positioned(
    TimedEntry entry,
    TimelineSlot slot,
    double width,
    PearyPalette palette,
  ) {
    final columnWidth = width / slot.columns;
    final top = _Timeline.topOf(entry.start);
    final height = ((entry.end - entry.start) / 60 * _Timeline.hourHeight)
        .clamp(22.0, double.infinity);
    final shift = entry.shift;
    final errand = entry.errand;
    return Positioned(
      key: ValueKey(
        shift != null
            ? 'calendar-day-shift-${shift.member.userId}-${entry.start}'
                  '${entry.continuesFromPreviousDay ? '-continued' : ''}'
            : 'calendar-day-errand-${errand!.errandId}',
      ),
      top: top + 1,
      left: _Timeline.gutter + slot.column * columnWidth,
      width: columnWidth - 2,
      height: height - 2,
      child: shift != null
          ? _ShiftBlock(
              compact: height < 44,
              entry: entry,
              name: widget.nameOf(shift.member.userId, shift.member.name),
              ownerColor: palette.memberColorAt(
                widget.slots[shift.member.userId] ?? 0,
              ),
            )
          : _ErrandBlock(
              compact: height < 44,
              errand: errand!,
              ownerColor: errand.assignee == null
                  ? null
                  : palette.memberColorAt(
                      widget.slots[errand.assignee!.userId] ?? 0,
                    ),
            ),
    );
  }
}

/// "Día tranquilo", over the hours without hiding them.
class _QuietDay extends StatelessWidget {
  const _QuietDay();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Icon(
                  Icons.event_available_outlined,
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Día tranquilo', style: theme.textTheme.titleMedium),
                  Text(
                    'Nadie trabaja y no hay recados. ¡A disfrutar!',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A block's text: as many lines as its height takes, clipped, never an
/// overflow.
class _BlockText extends StatelessWidget {
  const _BlockText({required this.lines, required this.compact});

  final List<Widget> lines;

  /// A short block: only its first line, centred in it.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return ClipRect(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 4, 0),
          child: Align(alignment: Alignment.centerLeft, child: lines.first),
        ),
      );
    }
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.topLeft,
        maxHeight: double.infinity,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 3, 4, 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: lines,
          ),
        ),
      ),
    );
  }
}

class _ShiftBlock extends StatelessWidget {
  const _ShiftBlock({
    required this.compact,
    required this.entry,
    required this.name,
    required this.ownerColor,
  });

  final bool compact;
  final TimedEntry entry;
  final String name;
  final Color ownerColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final type = entry.shift!.type;
    final (fill, onFill) = PearyPalette.of(context).shiftColorsFor(type.color);
    final hours = formatShiftHours(type.startTime, type.endTime);
    TextStyle? style(TextStyle? base) =>
        base?.copyWith(color: onFill, height: 1.25);
    return Semantics(
      label: '$name, ${type.name}, $hours',
      excludeSemantics: true,
      child: Container(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: const BorderRadius.all(Radius.circular(6)),
          border: Border(left: BorderSide(color: ownerColor, width: 4)),
        ),
        child: _BlockText(
          compact: compact,
          lines: [
            Text(
              compact
                  ? '${type.code} · ${type.name} · $name'
                  : '${type.code} · ${type.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style(theme.textTheme.labelLarge),
            ),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style(theme.textTheme.labelMedium),
            ),
            Text(
              hours,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style(theme.textTheme.labelSmall),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrandBlock extends StatelessWidget {
  const _ErrandBlock({
    required this.compact,
    required this.errand,
    required this.ownerColor,
  });

  final bool compact;
  final Errand errand;
  final Color? ownerColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final done = errand.isDone;
    final color = done ? scheme.onSurfaceVariant : scheme.onSurface;
    TextStyle? style(TextStyle? base) => base?.copyWith(
      color: color,
      height: 1.25,
      decoration: done ? TextDecoration.lineThrough : null,
    );
    final when = [?formatErrandTimes(errand), ?errand.location].join(' · ');
    return Opacity(
      opacity: done ? 0.6 : 1,
      child: Material(
        color: scheme.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(6)),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openErrand(context, errand),
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: ownerColor ?? scheme.outline, width: 4),
              ),
            ),
            child: _BlockText(
              compact: compact,
              lines: [
                Text(
                  compact
                      ? '${errand.category.emoji} ${errand.title}, '
                            '${formatErrandTimes(errand)}'
                      : '${errand.category.emoji} ${errand.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style(theme.textTheme.labelLarge),
                ),
                Text(
                  when,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style(theme.textTheme.labelSmall),
                ),
                Text(
                  errand.assigneeName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style(theme.textTheme.labelSmall),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
