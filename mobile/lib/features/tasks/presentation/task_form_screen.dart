import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../attachments/presentation/task_attachments_section.dart';
import '../../groups/data/group_dtos.dart';
import '../../groups/data/groups_repository.dart';
import '../data/task_dtos.dart';
import '../data/task_validation.dart';
import '../data/tasks_repository.dart';
import '../../../core/models/user_ref.dart';
import '../../../core/models/patch_field.dart';

const List<int?> _reminderOptions = [
  null,
  0,
  15,
  30,
  60,
  1440,
  10080,
];

class TaskFormScreen extends ConsumerStatefulWidget {
  const TaskFormScreen({
    super.key,
    this.taskId,
    this.now,
  });

  final String? taskId;

  /// Optional reference time for deterministic date picker defaults in tests.
  final DateTime? now;

  bool get isEditing => taskId != null;

  @override
  ConsumerState<TaskFormScreen> createState() => _TaskFormScreenState();
}

class _TaskFormScreenState extends ConsumerState<TaskFormScreen>
    with GuardedForm<TaskFormScreen, TaskItem> {
  final _titleController = TextEditingController();
  final _notesController = TextEditingController();

  String? _assigneeId;
  DateTime? _dueDate;
  TimeOfDay? _dueTime;
  TaskRecurrence _recurrence = TaskRecurrence.none;
  int? _reminderMinutesBefore;

  @override
  void dispose() {
    _titleController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  bool get hasEdits {
    final title = _titleController.text.trim();
    final rawNotes = _notesController.text.trim();
    final notes = rawNotes.isEmpty ? null : rawNotes;
    final dueDate = _dueDate != null ? formatApiDate(_dueDate!) : null;
    final dueTime = _dueTime != null ? formatApiTime(_dueTime!) : null;
    if (!widget.isEditing) {
      return title.isNotEmpty ||
          notes != null ||
          _assigneeId != null ||
          dueDate != null ||
          dueTime != null ||
          _recurrence != TaskRecurrence.none ||
          _reminderMinutesBefore != null;
    }
    final original = this.original;
    if (original == null) return false;
    return title != original.title ||
        notes != original.notes ||
        _assigneeId != original.assignee?.userId ||
        dueDate != original.dueDate ||
        dueTime != original.dueTime ||
        _recurrence != original.recurrence ||
        _reminderMinutesBefore != original.reminderMinutesBefore;
  }

  String get _draftText => [
    _titleController.text,
    if (_dueDate case final date?)
      [
        formatFullDate(date),
        if (_dueTime case final time?) formatApiTime(time),
      ].join(', '),
    _notesController.text,
  ].where((line) => line.trim().isNotEmpty).join('\n');

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void fillIn(TaskItem task) {
    setText(_titleController, task.title);
    setText(_notesController, task.notes ?? '');
    _assigneeId = task.assignee?.userId;
    _dueDate = parseApiDate(task.dueDate);
    _dueTime = parseApiTime(task.dueTime);
    _recurrence = task.recurrence;
    _reminderMinutesBefore = task.reminderMinutesBefore;
  }

  void _showError(Object error) => _showSnackBar(userErrorMessage(error));

  DateTime _clampDueDate(DateTime date) {
    if (date.isBefore(kTaskMinDueDate)) return kTaskMinDueDate;
    if (date.isAfter(kTaskMaxDueDate)) return kTaskMaxDueDate;
    return date;
  }

  Future<void> _pickDate(String? groupTimeZone) async {
    final fallbackToday = todayInTimeZone(groupTimeZone, now: widget.now);
    final initial = _clampDueDate(_dueDate ?? fallbackToday);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: kTaskMinDueDate,
      lastDate: kTaskMaxDueDate,
      locale: const Locale('es', 'ES'),
    );
    if (picked != null) {
      setState(() {
        _dueDate = DateTime(picked.year, picked.month, picked.day);
      });
    }
  }

  void _clearDate() {
    setState(() {
      _dueDate = null;
      _dueTime = null;
      _recurrence = TaskRecurrence.none;
      _reminderMinutesBefore = null;
    });
  }

  Future<void> _pickTime() async {
    if (_dueDate == null) return;
    final picked = await showTimePicker(
      context: context,
      initialTime: _dueTime ?? const TimeOfDay(hour: 10, minute: 0),
    );
    if (picked != null) {
      setState(() {
        _dueTime = picked;
      });
    }
  }

  void _clearTime() {
    setState(() {
      _dueTime = null;
      _reminderMinutesBefore = null;
    });
  }

  Future<void> _save({required String? effectiveAssigneeId}) async {
    if (!(formKey.currentState?.validate() ?? false)) return;

    final title = _titleController.text.trim();
    final rawNotes = _notesController.text.trim();
    final notes = rawNotes.isEmpty ? null : rawNotes;
    final dueDateStr = _dueDate != null ? formatApiDate(_dueDate!) : null;
    final dueTimeStr = _dueTime != null ? formatApiTime(_dueTime!) : null;
    final recurrence = _recurrence;
    final reminder = _reminderMinutesBefore;

    await save(() async {
      final original = this.original;
      if (original == null) {
        await ref.read(tasksListProvider.notifier).createTask(
              CreateTaskRequest(
                title: title,
                notes: notes,
                assigneeId: effectiveAssigneeId,
                dueDate: dueDateStr,
                dueTime: dueTimeStr,
                recurrence: recurrence,
                reminderMinutesBefore: reminder,
              ),
            );
        if (mounted) close();
        return;
      }

      final patch = UpdateTaskRequest(
        title: title != original.title
            ? PatchField.value(title)
            : const PatchField.absent(),
        notes: notes != original.notes
            ? PatchField.value(notes)
            : const PatchField.absent(),
        assigneeId: effectiveAssigneeId != original.assignee?.userId
            ? PatchField.value(effectiveAssigneeId)
            : const PatchField.absent(),
        dueDate: dueDateStr != original.dueDate
            ? PatchField.value(dueDateStr)
            : const PatchField.absent(),
        dueTime: dueTimeStr != original.dueTime
            ? PatchField.value(dueTimeStr)
            : const PatchField.absent(),
        recurrence: recurrence != original.recurrence
            ? PatchField.value(recurrence)
            : const PatchField.absent(),
        reminderMinutesBefore: reminder != original.reminderMinutesBefore
            ? PatchField.value(reminder)
            : const PatchField.absent(),
      );

      if (!patch.isEmpty) {
        await ref
            .read(tasksListProvider.notifier)
            .updateTask(original.taskId, patch);
        ref.invalidate(taskDetailProvider(original.taskId));
      }
      if (mounted) close();
    }, onError: _showError);
  }

  Future<void> _reopenTask(TaskItem task) => save(() async {
    final reopened =
        await ref.read(tasksListProvider.notifier).reopenTask(task.taskId);
    ref.invalidate(taskDetailProvider(task.taskId));
    if (!mounted) return;
    populate(reopened);
    _showSnackBar('Tarea reabierta. Ya puedes editarla.');
  }, onError: _showError);

  Future<void> _deleteTask(TaskItem task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar tarea'),
        content: Text('¿Seguro que quieres eliminar "${task.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    await save(() async {
      await ref.read(tasksListProvider.notifier).deleteTask(task.taskId);
      if (mounted) close();
    }, onError: _showError);
  }

  @override
  Widget build(BuildContext context) {
    final groupAsync = ref.watch(currentGroupProvider);

    if (widget.isEditing) {
      final provider = taskDetailProvider(widget.taskId!);
      ref.listen(provider, (_, next) => showRefreshed(next));
      final taskAsync = ref.watch(provider);
      if (gone != null) {
        return buildGone(
          title: 'Tarea',
          message: 'Esta tarea ya no está',
          draft: _draftText,
          onRetry: () => ref.invalidate(provider),
        );
      }
      // Once loaded, a refresh that fails must not take the form away.
      if (original == null) {
        return taskAsync.when(
          loading: () => Scaffold(
            appBar: AppBar(title: const Text('Tarea')),
            body: const LoadingView(message: 'Cargando tarea…'),
          ),
          error: (error, _) => Scaffold(
            appBar: AppBar(title: const Text('Tarea')),
            body: ErrorView(
              error: error,
              onRetry: () => ref.invalidate(provider),
            ),
          ),
          data: (task) {
            populate(task);
            return _buildFormScaffold(context, groupAsync: groupAsync);
          },
        );
      }
    }

    return _buildFormScaffold(context, groupAsync: groupAsync);
  }

  Widget _buildFormScaffold(
    BuildContext context, {
    required AsyncValue<GroupDetail?> groupAsync,
  }) {
    final existingTask = original;
    final theme = Theme.of(context);
    final group = groupAsync.value;
    final members = group?.members ?? const <GroupMember>[];
    final groupLoaded = groupAsync.hasValue && group != null;
    final groupLoading = groupAsync.isLoading && !groupAsync.hasValue;
    final groupTimeZone = group?.timeZone;

    final isDone = existingTask?.isDone ?? false;
    final readOnly = saving || isDone;

    final memberIds = members.map((m) => m.userId).toSet();
    final hasValidMemberAssignee =
        _assigneeId == null || memberIds.contains(_assigneeId);
    final showFallbackAssignee = existingTask?.assignee != null &&
        _assigneeId == existingTask!.assignee!.userId &&
        !memberIds.contains(_assigneeId) &&
        (isDone || !groupLoaded);

    // Keep the loaded task's assignee intact while group members are still
    // loading so saving does not accidentally unassign the task.
    final effectiveAssigneeId =
        groupLoaded && !isDone && !hasValidMemberAssignee ? null : _assigneeId;
    final dropdownAssigneeValue = showFallbackAssignee
        ? existingTask.assignee!.userId
        : (hasValidMemberAssignee ? _assigneeId : null);

    final reminderValues = <int?>[
      ..._reminderOptions,
      if (_reminderMinutesBefore != null &&
          !_reminderOptions.contains(_reminderMinutesBefore))
        _reminderMinutesBefore,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isEditing ? 'Detalle de tarea' : 'Nueva tarea'),
        actions: [
          if (existingTask != null)
            IconButton(
              tooltip: 'Eliminar tarea',
              icon: const Icon(Icons.delete_outline),
              onPressed: saving ? null : () => _deleteTask(existingTask),
            ),
        ],
      ),
      body: Form(
        key: formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            if (isDone && existingTask != null) ...[
              Card(
                color: theme.colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Esta tarea está marcada como hecha.',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Para editarla, ábrela de nuevo primero.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        onPressed:
                            saving ? null : () => _reopenTask(existingTask),
                        icon: const Icon(Icons.replay),
                        label: const Text('Reabrir tarea'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            TextFormField(
              controller: _titleController,
              enabled: !readOnly,
              maxLength: kTaskTitleMaxLength,
              maxLengthEnforcement: MaxLengthEnforcement.none,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Título',
                hintText: 'Ej. Dentista de Pablo',
              ),
              validator: validateTaskTitle,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notesController,
              enabled: !readOnly,
              maxLength: kTaskNotesMaxLength,
              maxLengthEnforcement: MaxLengthEnforcement.none,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Notas (opcional)',
                hintText: 'Ej. Llevar la tarjeta sanitaria',
                alignLabelWithHint: true,
              ),
              validator: validateTaskNotes,
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: InputDecoration(
                labelText: 'Asignado a',
                prefixIcon: const Icon(Icons.person_outline),
                helperText: groupLoading
                    ? 'Cargando miembros del grupo…'
                    : (groupAsync.hasError && !groupAsync.hasValue
                        ? 'No se pudieron cargar los miembros del grupo.'
                        : null),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  isExpanded: true,
                  style: Theme.of(context).textTheme.bodyLarge,
                  isDense: true,
                  value: dropdownAssigneeValue,
                  onChanged: (readOnly || groupLoading)
                      ? null
                      : (value) => setState(() => _assigneeId = value),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Cualquiera'),
                    ),
                    if (showFallbackAssignee)
                      DropdownMenuItem<String?>(
                        value: existingTask.assignee!.userId,
                        enabled: false,
                        child: Text(existingTask.assignee!.displayName),
                      ),
                    for (final member in members)
                      DropdownMenuItem<String?>(
                        value: member.userId,
                        child: Text(member.displayName),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            FormField<DateTime?>(
              validator: (_) => validateTaskDueDate(_dueDate),
              builder: (field) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_outlined),
                    title: const Text('Fecha'),
                    subtitle: Text(
                      _dueDate != null
                          ? formatFullDate(_dueDate!)
                          : 'Sin fecha',
                    ),
                    trailing: _dueDate != null && !readOnly
                        ? IconButton(
                            tooltip: 'Quitar fecha',
                            icon: const Icon(Icons.close),
                            onPressed: _clearDate,
                          )
                        : const Icon(Icons.chevron_right),
                    onTap: readOnly ? null : () => _pickDate(groupTimeZone),
                  ),
                  if (field.hasError)
                    Padding(
                      padding: const EdgeInsets.only(left: 40, bottom: 8),
                      child: Text(
                        field.errorText!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            FormField<TimeOfDay?>(
              validator: (_) => validateTaskDueTime(
                dueDate: _dueDate,
                dueTime: _dueTime,
              ),
              builder: (field) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    enabled: _dueDate != null && !readOnly,
                    leading: const Icon(Icons.schedule_outlined),
                    title: const Text('Hora'),
                    subtitle: Text(
                      _dueTime != null
                          ? formatApiTime(_dueTime!)
                          : (_dueDate == null
                              ? 'Elige una fecha primero'
                              : 'Todo el día'),
                    ),
                    trailing: _dueTime != null && !readOnly
                        ? IconButton(
                            tooltip: 'Quitar hora',
                            icon: const Icon(Icons.close),
                            onPressed: _clearTime,
                          )
                        : const Icon(Icons.chevron_right),
                    onTap: (_dueDate == null || readOnly) ? null : _pickTime,
                  ),
                  if (field.hasError)
                    Padding(
                      padding: const EdgeInsets.only(left: 40, bottom: 8),
                      child: Text(
                        field.errorText!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (groupTimeZone != null) ...[
              const SizedBox(height: 4),
              Text(
                'Zona horaria del grupo: $groupTimeZone',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 16),
            FormField<TaskRecurrence>(
              validator: (_) => validateTaskRecurrence(
                dueDate: _dueDate,
                recurrence: _recurrence,
              ),
              builder: (field) => InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Repetición',
                  prefixIcon: const Icon(Icons.repeat),
                  helperText: _dueDate == null
                      ? 'Elige una fecha para repetir la tarea.'
                      : null,
                  errorText: field.errorText,
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<TaskRecurrence>(
                    isExpanded: true,
                    style: Theme.of(context).textTheme.bodyLarge,
                    isDense: true,
                    value: _recurrence,
                    onChanged: (_dueDate == null || readOnly)
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _recurrence = value);
                            }
                          },
                    items: [
                      for (final item in TaskRecurrence.values)
                        DropdownMenuItem(
                          value: item,
                          child: Text(item.labelEs),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            FormField<int?>(
              validator: (_) => validateTaskReminder(
                dueTime: _dueTime,
                reminderMinutesBefore: _reminderMinutesBefore,
              ),
              builder: (field) => InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Recordatorio',
                  prefixIcon: const Icon(Icons.notifications_outlined),
                  helperText: _dueTime == null
                      ? 'Elige una hora para añadir un recordatorio.'
                      : null,
                  errorText: field.errorText,
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int?>(
                    isExpanded: true,
                    style: Theme.of(context).textTheme.bodyLarge,
                    isDense: true,
                    value: _reminderMinutesBefore,
                    onChanged: (_dueTime == null || readOnly)
                        ? null
                        : (value) =>
                            setState(() => _reminderMinutesBefore = value),
                    items: [
                      for (final minutes in reminderValues)
                        DropdownMenuItem<int?>(
                          value: minutes,
                          child: Text(
                            minutes == null
                                ? 'Sin recordatorio'
                                : formatReminderMinutes(minutes),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (existingTask != null) ...[
              if (ref.watch(currentGroupIdProvider) case final groupId?) ...[
                const SizedBox(height: 24),
                const Divider(),
                const SizedBox(height: 12),
                TaskAttachmentsSection(
                  groupId: groupId,
                  taskId: existingTask.taskId,
                ),
              ],
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 8),
              Text(
                'Creada por ${existingTask.createdBy.authorName} el ${formatUtcTimestampLocal(existingTask.createdAt)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (existingTask.completedAt != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Completada por ${existingTask.completedBy.authorName} el ${formatUtcTimestampLocal(existingTask.completedAt!)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
            const SizedBox(height: 24),
            if (!isDone)
              FilledButton(
                onPressed: saving
                    ? null
                    : () => _save(effectiveAssigneeId: effectiveAssigneeId),
                child: saving
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        widget.isEditing ? 'Guardar cambios' : 'Crear tarea',
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
