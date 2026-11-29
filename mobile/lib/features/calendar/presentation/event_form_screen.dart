import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../groups/data/group_dtos.dart';
import '../../groups/data/groups_repository.dart';
import '../../me/data/me_repository.dart';
import '../../tasks/data/task_dtos.dart' show PatchField;
import '../data/calendar_dates.dart';
import '../data/calendar_formatting.dart';
import '../data/calendar_providers.dart';
import '../data/event_dtos.dart';
import '../data/event_validation.dart';
import '../data/events_repository.dart';
import '../data/form_errors.dart';
import '../data/shift_validation.dart' show kCalendarMaxDate, kCalendarMinDate;
import 'calendar_widgets.dart';

/// Create, change or delete one of the group's appointments.
///
/// Opened from the calendar's FAB ("Nueva cita") or at
/// `/groups/{groupId}/events/{eventId}` (also the target of a reminder push).
class EventFormScreen extends ConsumerStatefulWidget {
  const EventFormScreen({
    super.key,
    required this.groupId,
    this.eventId,
    this.initialDate,
    this.now,
  });

  final String groupId;
  final String? eventId;

  /// `yyyy-MM-dd` to start a new event on (the day chosen in the calendar).
  final String? initialDate;

  final DateTime? now;

  bool get isEditing => eventId != null;

  @override
  ConsumerState<EventFormScreen> createState() => _EventFormScreenState();
}

class _EventFormScreenState extends ConsumerState<EventFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _locationController = TextEditingController();
  final _notesController = TextEditingController();

  EventItem? _original;
  bool _initialized = false;
  bool _saving = false;

  late DateTime _startDate;
  late DateTime _endDate;
  bool _allDay = false;
  TimeOfDay _startTime = const TimeOfDay(hour: 10, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 11, minute: 0);
  Set<String> _participants = {};
  int? _reminder;

  /// Problems found on the client, by contract field name.
  Map<String, String> _errors = const {};

  @override
  void initState() {
    super.initState();
    final start =
        parseApiDate(widget.initialDate) ??
        todayInTimeZone(null, now: widget.now);
    _startDate = start;
    _endDate = start;
    WidgetsBinding.instance.addPostFrameCallback((_) => _openGroup());
  }

  /// A deep link to another of my groups opens that group.
  void _openGroup() {
    if (!mounted) return;
    final me = ref.read(meProvider).value;
    if (ref.read(currentGroupIdProvider) != widget.groupId &&
        (me?.groups.any((g) => g.groupId == widget.groupId) ?? false)) {
      ref.read(selectedGroupIdProvider.notifier).select(widget.groupId);
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _locationController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _populate(EventItem event) {
    if (_initialized) return;
    _initialized = true;
    _original = event;
    _titleController.text = event.title;
    _locationController.text = event.location ?? '';
    _notesController.text = event.notes ?? '';
    _startDate = parseApiDate(event.startDate) ?? _startDate;
    _endDate = parseApiDate(event.endDate) ?? _startDate;
    _allDay = event.isAllDay;
    _startTime = parseApiTime(event.startTime) ?? _startTime;
    _endTime = parseApiTime(event.endTime) ?? _endTime;
    _participants = {for (final p in event.participants) p.userId};
    _reminder = event.reminderMinutesBefore;
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String? _trimOrNull(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  EventDraft _draft() => EventDraft(
    title: _titleController.text,
    notes: _trimOrNull(_notesController),
    location: _trimOrNull(_locationController),
    startDate: formatApiDate(_startDate),
    startTime: _allDay ? null : formatApiTime(_startTime),
    endDate: formatApiDate(_endDate),
    endTime: _allDay ? null : formatApiTime(_endTime),
    participantIds: _participants.toList()..sort(),
    reminderMinutesBefore: _allDay ? null : _reminder,
  );

  Future<void> _pickDate({required bool start}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: start ? _startDate : _endDate,
      firstDate: start ? kCalendarMinDate : _startDate,
      lastDate: kCalendarMaxDate,
      locale: const Locale('es', 'ES'),
      helpText: start ? 'Día de la cita' : 'Hasta el día',
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        // Keep the length of the event when its start moves.
        final span = daysBetween(_startDate, _endDate);
        _startDate = dateOnly(picked);
        _endDate = addDays(_startDate, span < 0 ? 0 : span);
      } else {
        _endDate = dateOnly(picked);
      }
    });
  }

  Future<void> _pickTime({required bool start}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: start ? _startTime : _endTime,
      helpText: start ? 'Empieza a las' : 'Termina a las',
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        // Keep the duration when the start time moves, like most calendars.
        final minutes =
            (_endTime.hour * 60 + _endTime.minute) -
            (_startTime.hour * 60 + _startTime.minute);
        _startTime = picked;
        final end =
            picked.hour * 60 + picked.minute + (minutes > 0 ? minutes : 60);
        _endTime = TimeOfDay(hour: (end ~/ 60) % 24, minute: end % 60);
        if (end >= 24 * 60 && isSameDate(_startDate, _endDate)) {
          _endDate = addDays(_startDate, 1);
        }
      } else {
        _endTime = picked;
      }
    });
  }

  Future<void> _save(GroupDetail? group) async {
    final draft = _draft();
    final errors = validateEventDraft(
      draft,
      memberIds: group == null
          ? null
          : {for (final m in group.members) m.userId},
    );
    final fieldsOk = _formKey.currentState?.validate() ?? false;
    setState(() => _errors = errors);
    if (!fieldsOk || errors.isNotEmpty) return;

    final repo = ref.read(eventsRepositoryProvider);
    setState(() => _saving = true);
    try {
      final original = _original;
      if (original == null) {
        await repo.createEvent(
          widget.groupId,
          CreateEventRequest(
            title: draft.title.trim(),
            notes: draft.notes,
            location: draft.location,
            startDate: draft.startDate,
            startTime: draft.startTime,
            endDate: draft.endDate,
            endTime: draft.endTime,
            participantIds: draft.participantIds,
            reminderMinutesBefore: draft.reminderMinutesBefore,
          ),
        );
      } else {
        final request = _changes(original, draft);
        if (!request.isEmpty) {
          await repo.updateEvent(widget.groupId, original.eventId, request);
        }
      }
      ref.invalidate(calendarMonthProvider);
      if (widget.eventId != null) {
        ref.invalidate(
          eventDetailProvider((
            groupId: widget.groupId,
            eventId: widget.eventId!,
          )),
        );
      }
      if (!mounted) return;
      _showSnackBar(
        original == null ? 'Cita guardada en el calendario.' : 'Cita guardada.',
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.isNotFound) {
        await ref
            .read(meProvider.notifier)
            .refreshAfterGroupNotFound(widget.groupId);
        if (!mounted) return;
      }
      _showSnackBar(formErrorMessage(error, eventFieldErrorEs));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Only what changed; the rules of create apply to the result, so a switch
  /// to "Todo el día" clears both times and the reminder.
  UpdateEventRequest _changes(EventItem original, EventDraft draft) {
    PatchField<T> diff<T>(T before, T after) =>
        before == after ? const PatchField.absent() : PatchField.value(after);
    final originalIds = [for (final p in original.participants) p.userId]
      ..sort();
    final participantsChanged =
        originalIds.join(',') != draft.participantIds.join(',');
    return UpdateEventRequest(
      title: draft.title.trim() != original.title ? draft.title.trim() : null,
      notes: diff(original.notes, draft.notes),
      location: diff(original.location, draft.location),
      startDate: draft.startDate != original.startDate ? draft.startDate : null,
      startTime: diff(original.startTime, draft.startTime),
      endDate: draft.endDate != original.endDate ? draft.endDate : null,
      endTime: diff(original.endTime, draft.endTime),
      participantIds: participantsChanged ? draft.participantIds : null,
      reminderMinutesBefore: diff(
        original.reminderMinutesBefore,
        draft.reminderMinutesBefore,
      ),
    );
  }

  Future<void> _confirmDelete(EventItem event) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('¿Borrar la cita?'),
          content: Text(
            '«${event.title}» desaparecerá del calendario de todo el grupo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Mantener'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Borrar'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(eventsRepositoryProvider)
          .deleteEvent(widget.groupId, event.eventId);
      ref.invalidate(calendarMonthProvider);
      if (!mounted) return;
      _showSnackBar('Has borrado «${event.title}».');
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(userErrorMessage(error));
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groupAsync = ref.watch(currentGroupProvider);
    final group = groupAsync.value?.groupId == widget.groupId
        ? groupAsync.value
        : null;

    if (widget.isEditing) {
      final key = (groupId: widget.groupId, eventId: widget.eventId!);
      final eventAsync = ref.watch(eventDetailProvider(key));
      if (_original == null) {
        return eventAsync.when(
          loading: () => Scaffold(
            appBar: AppBar(title: const Text('Cita')),
            body: const LoadingView(message: 'Cargando cita…'),
          ),
          error: (error, _) => Scaffold(
            appBar: AppBar(title: const Text('Cita')),
            body: ErrorView(
              title: error is ApiException && error.isNotFound
                  ? 'Esta cita ya no está'
                  : 'Algo ha salido mal',
              error: error,
              onRetry: () => ref.invalidate(eventDetailProvider(key)),
            ),
          ),
          data: (event) {
            _populate(event);
            return _buildForm(context, group);
          },
        );
      }
    }
    return _buildForm(context, group);
  }

  Widget _buildForm(BuildContext context, GroupDetail? group) {
    final theme = Theme.of(context);
    final original = _original;
    final members = group?.members ?? const <GroupMember>[];
    final slots = PearyPalette.assignMemberSlots([
      for (final member in members) member.userId,
    ]);
    final meId = ref.watch(meProvider).value?.userId;
    final reminderChoices = <int?>[
      ...kEventReminderOptions,
      if (_reminder != null && !kEventReminderOptions.contains(_reminder))
        _reminder,
    ];

    Widget fieldError(String field) {
      final message = _errors[field];
      if (message == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(left: 56, bottom: 8),
        child: Text(
          message,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(original == null ? 'Nueva cita' : 'Cita'),
        actions: [
          if (original != null)
            IconButton(
              tooltip: 'Borrar cita',
              icon: const Icon(Icons.delete_outline),
              onPressed: _saving ? null : () => _confirmDelete(original),
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        // Not lazy: the Form validates only the fields that are built.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _titleController,
                enabled: !_saving,
                maxLength: kEventTitleMaxLength,
                maxLengthEnforcement: MaxLengthEnforcement.none,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Título',
                  hintText: 'Ej. Tutoría de Pablo',
                ),
                validator: (value) => validateEventDraft(
                  EventDraft(
                    title: value ?? '',
                    startDate: formatApiDate(_startDate),
                    endDate: formatApiDate(_startDate),
                  ),
                )['title'],
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.wb_sunny_outlined),
                title: const Text('Todo el día'),
                value: _allDay,
                onChanged: _saving
                    ? null
                    : (value) => setState(() {
                        _allDay = value;
                        if (value) _reminder = null;
                      }),
              ),
              ListTile(
                key: const ValueKey('event-start'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: Text(_allDay ? 'Desde' : 'Empieza'),
                subtitle: Text(formatFullDate(_startDate)),
                trailing: _allDay
                    ? const Icon(Icons.chevron_right)
                    : TextButton(
                        onPressed: _saving
                            ? null
                            : () => _pickTime(start: true),
                        child: Text(formatApiTime(_startTime)),
                      ),
                onTap: _saving ? null : () => _pickDate(start: true),
              ),
              fieldError('startDate'),
              fieldError('startTime'),
              ListTile(
                key: const ValueKey('event-end'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_available_outlined),
                title: Text(_allDay ? 'Hasta' : 'Termina'),
                subtitle: Text(formatFullDate(_endDate)),
                trailing: _allDay
                    ? const Icon(Icons.chevron_right)
                    : TextButton(
                        onPressed: _saving
                            ? null
                            : () => _pickTime(start: false),
                        child: Text(formatApiTime(_endTime)),
                      ),
                onTap: _saving ? null : () => _pickDate(start: false),
              ),
              fieldError('endDate'),
              fieldError('endTime'),
              if (group != null)
                Padding(
                  padding: const EdgeInsets.only(left: 56, bottom: 8),
                  child: Text(
                    'Hora de ${group.name}: ${group.timeZone}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _locationController,
                enabled: !_saving,
                maxLength: kEventLocationMaxLength,
                maxLengthEnforcement: MaxLengthEnforcement.none,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Lugar (opcional)',
                  hintText: 'Ej. Colegio',
                  prefixIcon: Icon(Icons.place_outlined),
                ),
                validator: (value) =>
                    (value?.trim().length ?? 0) > kEventLocationMaxLength
                    ? 'El lugar no puede pasar de $kEventLocationMaxLength caracteres.'
                    : null,
              ),
              const SizedBox(height: 12),
              Text('Quién va', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              if (group == null)
                Text(
                  'Cargando el grupo…',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    FilterChip(
                      label: const Text('Todo el grupo'),
                      selected: _participants.isEmpty,
                      onSelected: _saving
                          ? null
                          : (_) => setState(() => _participants = {}),
                    ),
                    for (final member in members)
                      FilterChip(
                        avatar: MemberAvatar(
                          name: member.displayName,
                          slot: slots[member.userId] ?? 0,
                          radius: 12,
                        ),
                        label: Text(
                          member.userId == meId
                              ? '${member.displayName} (tú)'
                              : member.displayName,
                        ),
                        selected: _participants.contains(member.userId),
                        onSelected: _saving
                            ? null
                            : (selected) => setState(() {
                                _participants = {..._participants};
                                selected
                                    ? _participants.add(member.userId)
                                    : _participants.remove(member.userId);
                              }),
                      ),
                  ],
                ),
              fieldError('participantIds'),
              const SizedBox(height: 16),
              InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Recordatorio',
                  prefixIcon: const Icon(Icons.notifications_outlined),
                  helperText: _allDay
                      ? 'Para un recordatorio, ponle hora a la cita.'
                      : 'Se guarda con la cita.',
                  errorText: _errors['reminderMinutesBefore'],
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int?>(
                    isExpanded: true,
                    isDense: true,
                    style: theme.textTheme.bodyLarge,
                    value: _allDay ? null : _reminder,
                    onChanged: (_saving || _allDay)
                        ? null
                        : (value) => setState(() => _reminder = value),
                    items: [
                      for (final minutes in reminderChoices)
                        DropdownMenuItem<int?>(
                          value: minutes,
                          child: Text(formatEventReminder(minutes)),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _notesController,
                enabled: !_saving,
                maxLength: kEventNotesMaxLength,
                maxLengthEnforcement: MaxLengthEnforcement.none,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Notas (opcional)',
                  hintText: 'Ej. Preguntar por la excursión',
                  alignLabelWithHint: true,
                ),
                validator: (value) =>
                    (value?.trim().length ?? 0) > kEventNotesMaxLength
                    ? 'Las notas no pueden pasar de $kEventNotesMaxLength caracteres.'
                    : null,
              ),
              if (original != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Creada por ${original.createdBy.displayName}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : () => _save(group),
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        original == null ? 'Guardar cita' : 'Guardar cambios',
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
