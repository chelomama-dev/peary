import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
import '../data/task_dtos.dart';
import '../data/task_grouping.dart';
import '../data/tasks_repository.dart';

class TasksScreen extends ConsumerStatefulWidget {
  const TasksScreen({super.key, this.now, this.clock});

  /// Optional fixed reference time for deterministic date grouping in tests.
  final DateTime? now;

  /// Optional clock callback for testing midnight rollover and app resume.
  final DateTime Function()? clock;

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen> {
  final Set<String> _busyTaskIds = {};
  late final AppLifecycleListener _lifecycleListener;
  Timer? _midnightTimer;
  String? _scheduledTimeZone;
  bool _hasScheduledMidnight = false;
  DateTime? _lastToday;

  DateTime _currentNow() => widget.clock?.call() ?? widget.now ?? DateTime.now();

  bool get _hasLiveClock => widget.clock != null || widget.now == null;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onResume: _handleAppResumed,
    );
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    _lifecycleListener.dispose();
    super.dispose();
  }

  void _handleAppResumed() {
    if (!mounted || !_hasScheduledMidnight) return;
    _scheduleMidnightTimer(_scheduledTimeZone);
    final updatedToday =
        todayInTimeZone(_scheduledTimeZone, now: _currentNow());
    if (updatedToday != _lastToday) {
      setState(() {});
    }
  }

  void _syncMidnightTimer(String? timeZone, {required bool active}) {
    if (!active || !_hasLiveClock) {
      _midnightTimer?.cancel();
      _midnightTimer = null;
      _hasScheduledMidnight = false;
      _scheduledTimeZone = null;
      return;
    }
    if (_hasScheduledMidnight &&
        _scheduledTimeZone == timeZone &&
        _midnightTimer != null) {
      return;
    }
    _scheduleMidnightTimer(timeZone);
  }

  void _scheduleMidnightTimer(String? timeZone) {
    _midnightTimer?.cancel();
    _scheduledTimeZone = timeZone;
    _hasScheduledMidnight = true;
    if (!_hasLiveClock) {
      _midnightTimer = null;
      return;
    }
    final delay = durationUntilNextMidnight(timeZone, now: _currentNow());
    _midnightTimer = Timer(delay, () {
      _midnightTimer = null;
      if (!mounted) return;
      _scheduleMidnightTimer(_scheduledTimeZone);
      setState(() {});
    });
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refresh() async {
    final error = await ref.read(tasksListProvider.notifier).refresh();
    if (!mounted || error == null) return;
    _showSnackBar(userErrorMessage(error));
  }

  Future<void> _loadMore() async {
    final error = await ref.read(tasksListProvider.notifier).loadMore();
    if (!mounted || error == null) return;
    _showSnackBar(userErrorMessage(error));
  }

  Future<void> _toggleComplete(TaskItem task) async {
    if (_busyTaskIds.contains(task.taskId)) return;
    setState(() => _busyTaskIds.add(task.taskId));
    try {
      if (task.isDone) {
        await ref.read(tasksListProvider.notifier).reopenTask(task.taskId);
        if (!mounted) return;
        _showSnackBar('Tarea reabierta.');
      } else {
        final result = await ref
            .read(tasksListProvider.notifier)
            .completeTask(task.taskId);
        if (!mounted) return;
        final next = result.next;
        final String message;
        if (next != null && next.dueDate != null) {
          final currentGroupId = ref.read(currentGroupIdProvider);
          final loadedGroup = ref.read(currentGroupProvider).value;
          final groupTimeZone = loadedGroup?.groupId == currentGroupId
              ? loadedGroup?.timeZone
              : null;
          final currentToday =
              todayInTimeZone(groupTimeZone, now: _currentNow());
          final nextLabel = formatDueDateLabel(
            next.dueDate!,
            dueTime: next.dueTime,
            today: currentToday,
          );
          message = 'Tarea completada. Siguiente: $nextLabel';
        } else if (next != null) {
          message = 'Tarea completada. Siguiente programada.';
        } else {
          message = 'Tarea completada.';
        }
        _showSnackBar(message);
      }
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(userErrorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _busyTaskIds.remove(task.taskId));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentGroupId = ref.watch(currentGroupIdProvider);
    final statusFilter = ref.watch(tasksStatusFilterProvider);
    final assigneeFilter = ref.watch(tasksAssigneeFilterProvider);
    final tasksAsync = ref.watch(tasksListProvider);
    final me = ref.watch(meProvider).value;
    final groupAsync = ref.watch(currentGroupProvider);
    final group = groupAsync.value?.groupId == currentGroupId
        ? groupAsync.value
        : null;
    final waitingForGroup =
        currentGroupId != null && group == null && groupAsync.isLoading;
    final pendingInvitations = me?.invitations.length ?? 0;

    _syncMidnightTimer(group?.timeZone, active: !waitingForGroup);

    final otherMembers = [
      for (final member in group?.members ?? const <GroupMember>[])
        if (member.userId != me?.userId) member,
    ];

    return Scaffold(
      appBar: AppBar(
        title: const GroupSwitcherTitle(),
        actions: [
          if (pendingInvitations > 0)
            IconButton(
              tooltip: 'Invitaciones pendientes',
              icon: Badge.count(
                count: pendingInvitations,
                child: const Icon(Icons.mail_outlined),
              ),
              onPressed: () => context.push('/invitations'),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<TaskStatus>(
                segments: const [
                  ButtonSegment(
                    value: TaskStatus.open,
                    label: Text('Pendientes'),
                    icon: Icon(Icons.radio_button_unchecked),
                  ),
                  ButtonSegment(
                    value: TaskStatus.done,
                    label: Text('Hechas'),
                    icon: Icon(Icons.check_circle_outline),
                  ),
                ],
                selected: {statusFilter},
                onSelectionChanged: (selection) {
                  ref
                      .read(tasksStatusFilterProvider.notifier)
                      .setStatus(selection.first);
                },
              ),
            ),
          ),
          _AssigneeFilterBar(
            selectedAssignee: assigneeFilter,
            otherMembers: otherMembers,
            onSelected: (value) {
              ref
                  .read(tasksAssigneeFilterProvider.notifier)
                  .setAssignee(value);
            },
          ),
          if (tasksAsync.value?.isStale ?? false)
            StaleNotice(onRetry: _refresh),
          Expanded(
            child: tasksAsync.when(
              loading: () => const LoadingView(message: 'Cargando tareas…'),
              error: (error, _) => ErrorView(
                error: error,
                onRetry: () => ref.read(tasksListProvider.notifier).refresh(),
              ),
              data: (tasksState) {
                if (waitingForGroup) {
                  return const LoadingView(message: 'Cargando tareas…');
                }
                final today =
                    todayInTimeZone(group?.timeZone, now: _currentNow());
                _lastToday = today;

                final tasks = tasksState.items;
                if (tasks.isEmpty) {
                  final hasAssigneeFilter = assigneeFilter != null;
                  return RefreshIndicator(
                    onRefresh: _refresh,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: EmptyView(
                              icon: hasAssigneeFilter
                                  ? Icons.filter_list_off
                                  : (statusFilter == TaskStatus.open
                                      ? Icons.task_alt
                                      : Icons.history),
                              title: hasAssigneeFilter
                                  ? 'No hay tareas con este filtro'
                                  : (statusFilter == TaskStatus.open
                                      ? 'Nada pendiente. ¡Qué tranquilidad!'
                                      : 'Todavía no hay tareas hechas'),
                              message: hasAssigneeFilter
                                  ? 'Prueba con otro filtro o muestra todas las tareas.'
                                  : (statusFilter == TaskStatus.open
                                      ? 'Cuando haya algo que hacer, apúntalo con "Nueva tarea".'
                                      : 'Cuando completes una tarea aparecerá aquí.'),
                              action: hasAssigneeFilter
                                  ? OutlinedButton(
                                      onPressed: () => ref
                                          .read(
                                            tasksAssigneeFilterProvider
                                                .notifier,
                                          )
                                          .setAssignee(null),
                                      child: const Text('Ver todas'),
                                    )
                                  : null,
                            ),
                          ),
                        );
                      },
                    ),
                  );
                }

                if (statusFilter == TaskStatus.done) {
                  final itemCount =
                      tasks.length + (tasksState.hasMore ? 1 : 0);
                  return RefreshIndicator(
                    onRefresh: _refresh,
                    child: ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      itemCount: itemCount,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        if (index == tasks.length) {
                          return _LoadMoreFooter(
                            isLoadingMore: tasksState.isLoadingMore,
                            error: tasksState.loadMoreError,
                            onLoadMore: _loadMore,
                          );
                        }
                        final task = tasks[index];
                        return _TaskCard(
                          task: task,
                          isOverdue: false,
                          busy: _busyTaskIds.contains(task.taskId),
                          today: today,
                          onToggleComplete: () => _toggleComplete(task),
                          onTap: () => context.push('/tasks/${task.taskId}'),
                        );
                      },
                    ),
                  );
                }

                final sections = groupOpenTasks(tasks, today: today);
                return RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    children: [
                      for (final section in sections) ...[
                        _SectionHeader(section: section),
                        const SizedBox(height: 6),
                        for (final task in section.tasks) ...[
                          _TaskCard(
                            task: task,
                            isOverdue: section.kind == TaskSectionKind.overdue,
                            busy: _busyTaskIds.contains(task.taskId),
                            today: today,
                            onToggleComplete: () => _toggleComplete(task),
                            onTap: () => context.push('/tasks/${task.taskId}'),
                          ),
                          const SizedBox(height: 8),
                        ],
                        const SizedBox(height: 8),
                      ],
                      if (tasksState.hasMore)
                        _LoadMoreFooter(
                          isLoadingMore: tasksState.isLoadingMore,
                          error: tasksState.loadMoreError,
                          onLoadMore: _loadMore,
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        // The tabs stay alive together: each button needs its own tag.
        heroTag: 'tasks-fab',
        onPressed: () => context.push('/tasks/new'),
        icon: const Icon(Icons.add),
        label: const Text('Nueva tarea'),
      ),
    );
  }
}

class _AssigneeFilterBar extends StatelessWidget {
  const _AssigneeFilterBar({
    required this.selectedAssignee,
    required this.otherMembers,
    required this.onSelected,
  });

  final String? selectedAssignee;
  final List<GroupMember> otherMembers;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        children: [
          ChoiceChip(
            label: const Text('Todas'),
            selected: selectedAssignee == null,
            onSelected: (_) => onSelected(null),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('Mías'),
            selected: selectedAssignee == 'me',
            onSelected: (_) => onSelected('me'),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('Sin asignar'),
            selected: selectedAssignee == 'unassigned',
            onSelected: (_) => onSelected('unassigned'),
          ),
          for (final member in otherMembers) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text(member.displayName),
              selected: selectedAssignee == member.userId,
              onSelected: (_) => onSelected(member.userId),
            ),
          ],
        ],
      ),
    );
  }
}

class _LoadMoreFooter extends StatelessWidget {
  const _LoadMoreFooter({
    required this.isLoadingMore,
    required this.error,
    required this.onLoadMore,
  });

  final bool isLoadingMore;
  final Object? error;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Text('Cargando más tareas…'),
            ],
          ),
        ),
      );
    }

    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            Text(
              userErrorMessage(error!),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onLoadMore,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: OutlinedButton(
          onPressed: onLoadMore,
          child: const Text('Cargar más'),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.section});

  final TaskSection section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = section.kind == TaskSectionKind.overdue
        ? theme.colorScheme.error
        : theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        children: [
          Text(
            section.titleEs,
            style: theme.textTheme.titleSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${section.tasks.length}',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({
    required this.task,
    required this.isOverdue,
    required this.busy,
    required this.today,
    required this.onToggleComplete,
    required this.onTap,
  });

  final TaskItem task;
  final bool isOverdue;
  final bool busy;
  final DateTime today;
  final VoidCallback onToggleComplete;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final metaWidgets = <Widget>[];
    if (task.isDone) {
      final completedAt = task.completedAt;
      final completedBy = task.completedBy?.displayName;
      final parts = <String>[
        if (completedBy != null) 'Hecha por $completedBy',
        if (completedAt != null) formatUtcTimestampLocal(completedAt),
      ];
      if (parts.isNotEmpty) {
        metaWidgets.add(
          _MetaBadge(
            icon: Icons.check_circle_outline,
            label: parts.join(' · '),
            color: theme.colorScheme.onSurfaceVariant,
          ),
        );
      }
    } else if (task.dueDate != null) {
      metaWidgets.add(
        _MetaBadge(
          icon: Icons.event_outlined,
          label: formatDueDateLabel(
            task.dueDate!,
            dueTime: task.dueTime,
            today: today,
          ),
          color: isOverdue
              ? theme.colorScheme.error
              : task.dueDate == formatApiDate(today)
                  ? theme.colorScheme.tertiary
                  : theme.colorScheme.onSurfaceVariant,
        ),
      );
    }

    if (task.recurrence != TaskRecurrence.none) {
      metaWidgets.add(
        _MetaBadge(
          icon: Icons.repeat,
          label: task.recurrence.labelEs,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }

    if (task.reminderMinutesBefore != null) {
      metaWidgets.add(
        _MetaBadge(
          icon: Icons.notifications_outlined,
          label: formatReminderMinutes(task.reminderMinutesBefore!),
          color: theme.colorScheme.tertiary,
        ),
      );
    }

    if (task.attachmentCount > 0) {
      metaWidgets.add(
        _MetaBadge(
          icon: Icons.attach_file,
          label: '${task.attachmentCount}',
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }

    metaWidgets.add(
      _MetaBadge(
        icon: Icons.person_outline,
        label: task.assignee?.displayName ?? 'Cualquiera',
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 44,
                height: 40,
                child: busy
                    ? const Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : Checkbox(
                        value: task.isDone,
                        onChanged: (_) => onToggleComplete(),
                      ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          decoration:
                              task.isDone ? TextDecoration.lineThrough : null,
                          color: task.isDone
                              ? theme.colorScheme.onSurfaceVariant
                              : null,
                        ),
                      ),
                      if (task.notes != null && task.notes!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          task.notes!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (metaWidgets.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: metaWidgets,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaBadge extends StatelessWidget {
  const _MetaBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
        ),
      ],
    );
  }
}
