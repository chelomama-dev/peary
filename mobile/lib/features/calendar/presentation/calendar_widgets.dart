import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../data/calendar_dates.dart';
import '../data/calendar_formatting.dart';
import '../data/shift_dtos.dart';

/// A shift type's code on its colour: the calendar's signature chip (8dp
/// chip shape, label text). With [ownerColor], a leading dot says whose shift
/// it is.
class ShiftCodeChip extends StatelessWidget {
  const ShiftCodeChip({
    super.key,
    required this.code,
    required this.color,
    this.ownerColor,
    this.ownerOnColor,
    this.height = 16,
    this.expand = false,
  });

  ShiftCodeChip.forType(
    ShiftType type, {
    Key? key,
    Color? ownerColor,
    Color? ownerOnColor,
    double height = 16,
    bool expand = false,
  }) : this(
         key: key,
         code: type.code,
         color: type.color,
         ownerColor: ownerColor,
         ownerOnColor: ownerOnColor,
         height: height,
         expand: expand,
       );

  final String code;

  /// The type's `#RRGGBB`.
  final String color;
  final Color? ownerColor;
  final Color? ownerOnColor;
  final double height;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (fill, onFill) = PearyPalette.of(context).shiftColorsFor(color);
    final style =
        (height >= 24 ? theme.textTheme.labelLarge : theme.textTheme.labelSmall)
            ?.copyWith(color: onFill, height: 1);
    final label = Text(
      code,
      maxLines: 1,
      overflow: TextOverflow.clip,
      softWrap: false,
      style: style,
    );
    return Container(
      height: height,
      width: expand ? double.infinity : null,
      padding: EdgeInsets.symmetric(horizontal: height >= 24 ? 8 : 3),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: const BorderRadius.all(Radius.circular(8)),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (ownerColor != null) ...[
            // The owner's colour, ringed so it reads on any shift colour.
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: ownerColor,
                shape: BoxShape.circle,
                border: Border.all(color: onFill, width: 1),
              ),
            ),
            const SizedBox(width: 2),
          ],
          Flexible(child: label),
        ],
      ),
    );
  }
}

/// "Diciembre de 2026" between the previous and next month arrows.
class MonthHeader extends StatelessWidget {
  const MonthHeader({
    super.key,
    required this.month,
    required this.onPrevious,
    required this.onNext,
  });

  final DateTime month;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Mes anterior',
            icon: const Icon(Icons.chevron_left),
            onPressed: onPrevious,
          ),
          Expanded(
            child: Text(
              formatMonthTitle(month),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
          ),
          IconButton(
            tooltip: 'Mes siguiente',
            icon: const Icon(Icons.chevron_right),
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}

/// L M X J V S D, Monday first (es_ES).
class WeekdayHeader extends StatelessWidget {
  const WeekdayHeader({super.key});

  static const _names = [
    'lunes',
    'martes',
    'miércoles',
    'jueves',
    'viernes',
    'sábado',
    'domingo',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Semantics(
                label: _names[i],
                excludeSemantics: true,
                child: Text(
                  kWeekdayInitials[i],
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// [weeks] rows of seven cells for [grid]: six by default, so the grid never
/// changes height; the full-screen month passes [MonthGrid.weeksNeeded].
class MonthGridView extends StatelessWidget {
  const MonthGridView({
    super.key,
    required this.grid,
    required this.cellHeight,
    required this.cellBuilder,
    this.padding = const EdgeInsets.symmetric(horizontal: 8),
    this.weeks = MonthGrid.weeks,
  });

  final EdgeInsetsGeometry padding;
  final MonthGrid grid;
  final double cellHeight;
  final int weeks;
  final Widget Function(BuildContext context, DateTime day) cellBuilder;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Column(
        children: [
          for (var week = 0; week < weeks; week++)
            SizedBox(
              height: cellHeight,
              child: Row(
                children: [
                  for (var d = 0; d < 7; d++)
                    Expanded(
                      child: cellBuilder(context, grid.dayAt(week * 7 + d)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The day number of a cell: russet circle for today, dimmed outside the
/// month.
class DayNumber extends StatelessWidget {
  const DayNumber({
    super.key,
    required this.day,
    required this.isToday,
    required this.inMonth,
  });

  final DateTime day;
  final bool isToday;
  final bool inMonth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = PearyPalette.of(context);
    final color = isToday
        ? palette.onToday
        : (inMonth
              ? theme.colorScheme.onSurface
              : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6));
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: isToday
          ? BoxDecoration(color: palette.today, shape: BoxShape.circle)
          : null,
      child: Text(
        '${day.day}',
        style:
            (isToday ? theme.textTheme.labelMedium : theme.textTheme.bodySmall)
                ?.copyWith(color: color),
      ),
    );
  }
}

/// The member's colour avatar with their initial.
class MemberAvatar extends StatelessWidget {
  const MemberAvatar({
    super.key,
    required this.name,
    required this.slot,
    this.radius = 20,
  });

  final String name;
  final int slot;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final palette = PearyPalette.of(context);
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    return CircleAvatar(
      radius: radius,
      backgroundColor: palette.memberColorAt(slot),
      foregroundColor: palette.onMemberColorAt(slot),
      child: Text(initial),
    );
  }
}

/// Whether [day] is [today], by calendar date.
bool isTodayDate(DateTime day, DateTime today) => isSameDate(day, today);
