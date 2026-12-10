import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../groups/data/group_dtos.dart';
import '../../groups/data/groups_repository.dart';
import '../../me/data/me_repository.dart';
import '../data/calendar_dates.dart';
import '../data/calendar_formatting.dart';
import '../data/calendar_providers.dart';
import '../data/event_dtos.dart';
import '../data/event_validation.dart';
import '../data/events_repository.dart';
import '../../../core/api/form_errors.dart';
import '../data/shift_validation.dart' show kCalendarMaxDate, kCalendarMinDate;
import 'calendar_widgets.dart';
import '../../../core/models/user_ref.dart';
import '../../../core/models/patch_field.dart';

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

class _EventFormScreenState extends ConsumerState<EventFormScreen>
    with GuardedForm<EventFormScreen, EventItem> {
  final _titleController = TextEditingController();
  final _locationController = TextEditingController();
  final _notesController = TextEditingController();

  /// The start date is only a default: no date asked for or chosen yet.
  bool _defaultDate = false;

  late DateTime _initialStartDate;
  late DateTime _initialEndDate;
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
    final asked = parseApiDate(widget.initialDate);
    _defaultDate = asked == null && !widget.isEditing;
    _startDate = _endDate = asked ?? _groupToday();
    _initialStartDate = _startDate;
    _initialEndDate = _endDate;
    WidgetsBinding.instance.addPostFrameCallback((_) => _openGroup());
  }

  /// Today in the group's time zone (the device's until the group loads).
  DateTime _groupToday() {
    final group = ref.read(currentGroupProvider).value;
    return todayInTimeZone(
      group?.groupId == widget.groupId ? group?.timeZone : null,
      now: widget.now,
    );
  }

  /// The group has loaded: a default date becomes the group's today.
  void _syncDefaultDate() {
    if (!mounted || !_defaultDate) return;
    final today = _groupToday();
    if (isSameDate(today, _startDate)) return;
    setState(() {
      final days = daysBetween(_startDate, _endDate);
      _startDate = today;
      _endDate = addDays(today, days);
      _initialStartDate = _startDate;
      _initialEndDate = _endDate;
    });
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

  @override
  bool get hasEdits {
    final title = _titleController.text.trim();
    final location = _trimOrNull(_locationController);
    final notes = _trimOrNull(_notesController);
    if (!widget.isEditing) {
      return title.isNotEmpty ||
          location != null ||
          notes != null ||
          _allDay ||
          _participants.isNotEmpty ||
          _reminder != null ||
          !isSameDate(_startDate, _initialStartDate) ||
          !isSameDate(_endDate, _initialEndDate) ||
          _startTime != const TimeOfDay(hour: 10, minute: 0) ||
          _endTime != const TimeOfDay(hour: 11, minute: 0);
    }
    final original = this.original;
    if (original == null) return false;
    return title != original.title ||
        location != original.location ||
        notes != original.notes ||
        formatApiDate(_startDate) != original.startDate ||
        formatApiDate(_endDate) != original.endDate ||
        _allDay != original.isAllDay ||
        (!_allDay &&
            (formatApiTime(_startTime) != original.startTime ||
                formatApiTime(_endTime) != original.endTime)) ||
        (!_allDay && _reminder != original.reminderMinutesBefore) ||
        !setEquals(
          _participants,
          {for (final p in original.participants) p.userId},
        );
  }

  @override
  void fillIn(EventItem event) {
    setText(_titleController, event.title);
    setText(_locationController, event.location ?? '');
    setText(_notesController, event.notes ?? '');
    _startDate = parseApiDate(event.startDate) ?? _startDate;
    _endDate = parseApiDate(event.endDate) ?? _startDate;
    _allDay = event.isAllDay;
    _startTime = parseApiTime(event.startTime) ?? _startTime;
    _endTime = parseApiTime(event.endTime) ?? _endTime;
    _participants = {for (final p in event.participants) p.userId};
    _reminder = event.reminderMinutesBefore;
  }

  String get _draftText {
    String when(DateTime date, TimeOfDay time) => [
      formatFullDate(date),
      if (!_allDay) formatApiTime(time),
    ].join(', ');
    return [
      _titleController.text,
      '${when(_startDate, _startTime)} – ${when(_endDate, _endTime)}',
      _locationController.text,
      _notesController.text,
    ].where((line) => line.trim().isNotEmpty).join('\n');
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
    DateTime within(DateTime date, DateTime first) => date.isBefore(first)
        ? first
        : (date.isAfter(kCalendarMaxDate) ? kCalendarMaxDate : date);
    final first = start ? kCalendarMinDate : _startDate;
    final picked = await showDatePicker(
      context: context,
      // Moving the start can push the end past the last date.
      initialDate: within(start ? _startDate : _endDate, first),
      firstDate: first,
      lastDate: kCalendarMaxDate,
      locale: const Locale('es', 'ES'),
      helpText: start ? 'Día de la cita' : 'Hasta el día',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _defaultDate = false;
      if (start) {
        _moveStart(dateOnly(picked), _startTime);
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
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _moveStart(_startDate, picked);
      } else {
        _endTime = picked;
      }
    });
  }

  /// Moves the start, keeping the event's length like most calendars: days
  /// for a whole-day event; otherwise date and time, across midnights.
  void _moveStart(DateTime date, TimeOfDay time) {
    const dayMinutes = 24 * 60;
    int minutesOf(TimeOfDay time) => time.hour * 60 + time.minute;

    final days = daysBetween(_startDate, _endDate);
    if (_allDay) {
      _endDate = addDays(date, days < 0 ? 0 : days);
    } else {
      final length =
          days * dayMinutes + minutesOf(_endTime) - minutesOf(_startTime);
      // An end before the start is a mistake: back to the default hour.
      final end = minutesOf(time) + (length > 0 ? length : 60);
      _endDate = addDays(date, end ~/ dayMinutes);
      _endTime = TimeOfDay(hour: end % dayMinutes ~/ 60, minute: end % 60);
    }
    _startDate = date;
    _startTime = time;
  }

  Future<void> _save(GroupDetail? group) async {
    final draft = _draft();
    final errors = validateEventDraft(
      draft,
      memberIds: group == null
          ? null
          : {for (final m in group.members) m.userId},
    );
    final fieldsOk = formKey.currentState?.validate() ?? false;
    setState(() => _errors = errors);
    if (!fieldsOk || errors.isNotEmpty) return;

    final repo = ref.read(eventsRepositoryProvider);
    await save(() async {
      final original = this.original;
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
      close();
    }, onError: (error) async {
      if (error is ApiException && error.isNotFound) {
        await ref
            .read(meProvider.notifier)
            .refreshAfterGroupNotFound(widget.groupId);
        if (!mounted) return;
      }
      _showSnackBar(formErrorMessage(error, eventFieldErrorEs));
    });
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
    await save(() async {
      await ref
          .read(eventsRepositoryProvider)
          .deleteEvent(widget.groupId, event.eventId);
      ref.invalidate(calendarMonthProvider);
      if (!mounted) return;
      _showSnackBar('Has borrado «${event.title}».');
      close();
    }, onError: (error) => _showSnackBar(userErrorMessage(error)));
  }

  @override
  Widget build(BuildContext context) {
    final groupAsync = ref.watch(currentGroupProvider);
    ref.listen(currentGroupProvider, (_, _) => _syncDefaultDate());
    final group = groupAsync.value?.groupId == widget.groupId
        ? groupAsync.value
        : null;

    if (widget.isEditing) {
      final key = (groupId: widget.groupId, eventId: widget.eventId!);
      final eventAsync = ref.watch(eventDetailProvider(key));
      ref.listen(eventDetailProvider(key), (_, next) => showRefreshed(next));
      if (gone != null) {
        return buildGone(
          title: 'Cita',
          message: 'Esta cita ya no está',
          draft: _draftText,
          onRetry: () => ref.invalidate(eventDetailProvider(key)),
        );
      }
      if (original == null) {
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
            populate(event);
            return _buildForm(context, group);
          },
        );
      }
    }
    return _buildForm(context, group);
  }

  Widget _buildForm(BuildContext context, GroupDetail? group) {
    final theme = Theme.of(context);
    final original = this.original;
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
              onPressed: saving ? null : () => _confirmDelete(original),
            ),
        ],
      ),
      body: Form(
        key: formKey,
        // Not lazy: the Form validates only the fields that are built.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _titleController,
                enabled: !saving,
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
                onChanged: saving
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
                        onPressed: saving
                            ? null
                            : () => _pickTime(start: true),
                        child: Text(formatApiTime(_startTime)),
                      ),
                onTap: saving ? null : () => _pickDate(start: true),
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
                        onPressed: saving
                            ? null
                            : () => _pickTime(start: false),
                        child: Text(formatApiTime(_endTime)),
                      ),
                onTap: saving ? null : () => _pickDate(start: false),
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
                enabled: !saving,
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
                      onSelected: saving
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
                        onSelected: saving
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
                    onChanged: (saving || _allDay)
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
                enabled: !saving,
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
                  'Creada por ${original.createdBy.authorName}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: saving ? null : () => _save(group),
                child: saving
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
