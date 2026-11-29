import 'package:flutter/material.dart';

import '../../../core/formatting/date_formatting.dart';
import '../../../core/widgets/empty_view.dart';
import '../../groups/data/group_dtos.dart';
import '../../tasks/data/task_dtos.dart';
import '../data/calendar_dates.dart';
import '../data/calendar_formatting.dart';
import '../data/calendar_providers.dart';
import '../data/event_dtos.dart';
import 'calendar_widgets.dart';

/// The chosen day under the month: who works, the events and the tasks due.
class DayAgenda extends StatelessWidget {
  const DayAgenda({
    super.key,
    required this.date,
    required this.today,
    required this.data,
    required this.group,
    required this.slots,
    required this.meUserId,
    required this.onOpenEvent,
    required this.onOpenTask,
  });

  final DateTime date;
  final DateTime today;
  final CalendarMonthData data;
  final GroupDetail group;
  final Map<String, int> slots;
  final String? meUserId;
  final ValueChanged<EventItem> onOpenEvent;
  final ValueChanged<TaskItem> onOpenTask;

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
    final events = data.eventsOn(key);
    final tasks = data.tasksOn(key);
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
        if (shifts.isEmpty && events.isEmpty && tasks.isEmpty)
          const EmptyView(
            icon: Icons.event_available_outlined,
            title: 'Día tranquilo',
            message: 'Nadie trabaja y no hay citas ni tareas. ¡A disfrutar!',
          ),
        if (shifts.isNotEmpty) ...[
          _SectionTitle(title: 'Quién trabaja', count: shifts.length),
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
        if (events.isNotEmpty) ...[
          _SectionTitle(title: 'Citas', count: events.length),
          Card(
            child: Column(
              children: [
                for (var i = 0; i < events.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _EventTile(
                    event: events[i],
                    date: key,
                    onTap: () => onOpenEvent(events[i]),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (tasks.isNotEmpty) ...[
          _SectionTitle(title: 'Tareas', count: tasks.length),
          Card(
            child: Column(
              children: [
                for (var i = 0; i < tasks.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _TaskTile(task: tasks[i], onTap: () => onOpenTask(tasks[i])),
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

class _EventTile extends StatelessWidget {
  const _EventTile({
    required this.event,
    required this.date,
    required this.onTap,
  });

  final EventItem event;
  final String date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final when = formatEventTimeOn(event, date);
    final where = event.location;
    final first = where == null ? when : '$when · $where';
    return ListTile(
      leading: const Icon(Icons.event_outlined),
      title: Text(event.title, style: Theme.of(context).textTheme.titleMedium),
      subtitle: Text('$first\n${formatParticipants(event)}'),
      isThreeLine: true,
      trailing: event.reminderMinutesBefore != null
          ? Tooltip(
              message: 'Con recordatorio',
              child: Icon(
                Icons.notifications_outlined,
                size: 20,
                color: Theme.of(context).colorScheme.tertiary,
              ),
            )
          : null,
      onTap: onTap,
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({required this.task, required this.onTap});

  final TaskItem task;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final when = task.dueTime ?? 'Todo el día';
    final who = task.assignee?.displayName ?? 'Cualquiera';
    return ListTile(
      leading: Icon(
        task.isDone ? Icons.check_circle_outline : Icons.radio_button_unchecked,
      ),
      title: Text(
        task.title,
        style: theme.textTheme.titleMedium?.copyWith(
          decoration: task.isDone ? TextDecoration.lineThrough : null,
          color: task.isDone ? theme.colorScheme.onSurfaceVariant : null,
        ),
      ),
      subtitle: Text(task.isDone ? 'Hecha · $who' : '$when · $who'),
      onTap: onTap,
    );
  }
}
