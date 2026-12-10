import 'package:material_ui/material_ui.dart';

import '../../../core/formatting/date_formatting.dart';
import '../../../core/widgets/empty_view.dart';
import '../../errands/data/errand_dtos.dart';
import '../../errands/data/errand_formatting.dart';
import '../../groups/data/group_dtos.dart';
import '../data/calendar_dates.dart';
import '../data/calendar_formatting.dart';
import '../data/calendar_providers.dart';
import 'calendar_widgets.dart';

/// The chosen day under the month: who works and the errands.
class DayAgenda extends StatelessWidget {
  const DayAgenda({
    super.key,
    required this.date,
    required this.today,
    required this.data,
    required this.group,
    required this.slots,
    required this.meUserId,
    required this.onOpenErrand,
  });

  final DateTime date;
  final DateTime today;
  final CalendarMonthData data;
  final GroupDetail group;
  final Map<String, int> slots;
  final String? meUserId;
  final ValueChanged<Errand> onOpenErrand;

  String _memberName(String userId, String? fallback) {
    for (final member in group.members) {
      if (member.userId == userId) {
        final name = member.displayName;
        return userId == meUserId ? '$name (tú)' : name;
      }
    }
    final trimmed = fallback?.trim();
    return (trimmed == null || trimmed.isEmpty) ? 'Sin nombre' : trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final key = formatApiDate(date);
    final shifts = data.shiftsOn(key);
    final errands = data.errandsOn(key);
    final isToday = isSameDate(date, today);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                formatAgendaDate(date),
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (isToday)
              Text(
                'Hoy',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.tertiary,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (shifts.isEmpty && errands.isEmpty)
          const EmptyView(
            icon: Icons.event_available_outlined,
            title: 'Día tranquilo',
            message: 'Nadie trabaja y no hay recados. ¡A disfrutar!',
          ),
        if (shifts.isNotEmpty) ...[
          _SectionTitle(title: 'Turnos', count: shifts.length),
          Card(
            child: Column(
              children: [
                for (var i = 0; i < shifts.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    leading: MemberAvatar(
                      name: _memberName(
                        shifts[i].member.userId,
                        shifts[i].member.name,
                      ),
                      slot: slots[shifts[i].member.userId] ?? 0,
                    ),
                    title: Text(
                      _memberName(
                        shifts[i].member.userId,
                        shifts[i].member.name,
                      ),
                      style: theme.textTheme.titleMedium,
                    ),
                    subtitle: Text(formatShiftTypeLine(shifts[i].type)),
                    trailing: ShiftCodeChip.forType(shifts[i].type, height: 28),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (errands.isNotEmpty) ...[
          _SectionTitle(title: 'Recados', count: errands.length),
          Card(
            child: Column(
              children: [
                for (var i = 0; i < errands.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _ErrandTile(
                    errand: errands[i],
                    onTap: () => onOpenErrand(errands[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
      child: Row(
        children: [
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$count',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrandTile extends StatelessWidget {
  const _ErrandTile({required this.errand, required this.onTap});

  final Errand errand;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final when = errand.isDone
        ? 'Hecho'
        : formatErrandTimes(errand) ?? 'Todo el día';
    final first = [when, ?errand.location].join(' · ');
    return ListTile(
      leading: Text(
        errand.category.emoji,
        semanticsLabel: errand.category.labelEs,
        style: theme.textTheme.titleLarge,
      ),
      title: Text(
        errand.title,
        style: theme.textTheme.titleMedium?.copyWith(
          decoration: errand.isDone ? TextDecoration.lineThrough : null,
          color: errand.isDone ? theme.colorScheme.onSurfaceVariant : null,
        ),
      ),
      subtitle: Text('$first\n${errand.assigneeName}'),
      isThreeLine: true,
      trailing: !errand.isDone && errand.reminder != ErrandReminder.none
          ? Tooltip(
              message: 'Con recordatorio',
              child: Icon(
                Icons.notifications_outlined,
                size: 20,
                color: theme.colorScheme.tertiary,
              ),
            )
          : null,
      onTap: onTap,
    );
  }
}
