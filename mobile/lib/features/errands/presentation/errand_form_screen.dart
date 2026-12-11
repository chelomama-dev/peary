import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/form_errors.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../../core/models/patch_field.dart';
import '../../../core/models/user_ref.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../attachments/data/attachment_dtos.dart';
import '../../attachments/data/attachment_picker.dart';
import '../../attachments/data/attachment_preparer.dart';
import '../../attachments/data/attachment_session.dart';
import '../../attachments/data/attachments_repository.dart';
import '../../attachments/data/photo_processor.dart';
import '../../attachments/presentation/errand_attachments_section.dart';
import '../../attachments/presentation/pending_attachments_section.dart';
import '../../groups/data/group_dtos.dart';
import '../../groups/data/groups_repository.dart';
import '../data/errand_dtos.dart';
import '../data/errand_validation.dart';
import '../data/errands_providers.dart';

/// The form's fields as the API writes them.
typedef _Draft = ({
  String title,
  ErrandCategory category,
  String? notes,
  String date,
  String? startTime,
  String? endTime,
  String? location,
  ErrandRecurrence recurrence,
  ErrandReminder reminder,
});

/// A new errand, or one of the group's: what it is, and what can be done with
/// it (complete, reopen, change, delete and attach files).
class ErrandFormScreen extends ConsumerStatefulWidget {
  const ErrandFormScreen({
    super.key,
    this.errandId,
    this.initialDate,
    this.now,
  });

  final String? errandId;

  /// `yyyy-MM-dd` to start a new errand on (the day chosen in the calendar).
  final String? initialDate;

  /// Fixed "now" for tests.
  final DateTime? now;

  bool get isEditing => errandId != null;

  @override
  ConsumerState<ErrandFormScreen> createState() => _ErrandFormScreenState();
}

class _ErrandFormScreenState extends ConsumerState<ErrandFormScreen>
    with GuardedForm<ErrandFormScreen, Errand> {
  final _titleController = TextEditingController();
  final _notesController = TextEditingController();
  final _locationController = TextEditingController();

  ErrandCategory _category = ErrandCategory.other;
  String? _assigneeId;
  late DateTime _date;

  /// The date a new form opened with.
  late DateTime _initialDate;

  /// [_date] is only a default: nobody asked for it or chose it.
  bool _defaultDate = false;
  bool _allDay = true;
  TimeOfDay? _start;
  TimeOfDay? _end;
  ErrandRecurrence _recurrence = ErrandRecurrence.none;

  /// What was chosen; [_reminderFor] says whether it applies.
  ErrandReminder _reminder = ErrandReminder.none;

  /// Problems found on the client, by contract field name.
  Map<String, String> _errors = const {};

  /// Files for a new errand, uploaded once it is created.
  List<AttachmentFile> _pending = const [];

  /// A file for [_pending] is being read or shrunk.
  bool _preparing = false;

  @override
  void initState() {
    super.initState();
    final asked = parseApiDate(widget.initialDate);
    _defaultDate = asked == null && !widget.isEditing;
    _date = _initialDate = asked ?? _groupToday();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _notesController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  /// Today in the group's time zone (the device's until the group loads).
  DateTime _groupToday() => todayInTimeZone(
    ref.read(currentGroupProvider).value?.timeZone,
    now: widget.now,
  );

  /// The group has loaded: a default date becomes the group's today.
  void _syncDefaultDate() {
    if (!mounted || !_defaultDate) return;
    final today = _groupToday();
    if (today == _date) return;
    setState(() => _date = _initialDate = today);
  }

  static String? _trimOrNull(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  /// The reminder that is sent: a whole day only takes some of them.
  ErrandReminder _reminderFor({required bool wholeDay}) =>
      ErrandReminder.choices(wholeDay: wholeDay).contains(_reminder)
      ? _reminder
      : ErrandReminder.none;

  _Draft _draft() {
    final start = _allDay ? null : _start;
    final end = _allDay ? null : _end;
    return (
      title: _titleController.text.trim(),
      category: _category,
      notes: _trimOrNull(_notesController),
      date: formatApiDate(_date),
      startTime: start == null ? null : formatApiTime(start),
      endTime: end == null ? null : formatApiTime(end),
      location: _trimOrNull(_locationController),
      recurrence: _recurrence,
      reminder: _reminderFor(wholeDay: start == null),
    );
  }

  /// Only what differs from [original].
  UpdateErrandRequest _changes(Errand original, String? assigneeId) {
    final draft = _draft();
    PatchField<String?> text(String? before, String? after) =>
        before == after ? const PatchField.absent() : PatchField.value(after);
    T? value<T>(T before, T after) => before == after ? null : after;
    return UpdateErrandRequest(
      title: value(original.title, draft.title),
      category: value(original.category, draft.category),
      notes: text(original.notes, draft.notes),
      assigneeId: text(original.assignee?.userId, assigneeId),
      date: value(original.date, draft.date),
      startTime: text(original.startTime, draft.startTime),
      endTime: text(original.endTime, draft.endTime),
      location: text(original.location, draft.location),
      recurrence: value(original.recurrence, draft.recurrence),
      reminder: value(original.reminder, draft.reminder),
    );
  }

  @override
  bool get hasEdits {
    if (original case final original?) {
      return !_changes(original, _assigneeId).isEmpty;
    }
    if (widget.isEditing) return false;
    final draft = _draft();
    return _pending.isNotEmpty ||
        draft.title.isNotEmpty ||
        draft.notes != null ||
        draft.location != null ||
        draft.category != ErrandCategory.other ||
        _assigneeId != null ||
        _date != _initialDate ||
        !_allDay ||
        draft.recurrence != ErrandRecurrence.none ||
        draft.reminder != ErrandReminder.none;
  }

  @override
  void fillIn(Errand errand) {
    setText(_titleController, errand.title);
    setText(_notesController, errand.notes ?? '');
    setText(_locationController, errand.location ?? '');
    _category = errand.category;
    _assigneeId = errand.assignee?.userId;
    _date = parseApiDate(errand.date) ?? _date;
    _allDay = errand.isAllDay;
    _start = parseApiTime(errand.startTime);
    _end = parseApiTime(errand.endTime);
    _recurrence = errand.recurrence;
    _reminder = errand.reminder;
  }

  /// What was typed, to copy if the errand is gone.
  String get _draftText {
    final draft = _draft();
    return [
      draft.title,
      [formatFullDate(_date), ?draft.startTime].join(', '),
      ?draft.location,
      ?draft.notes,
    ].where((line) => line.isNotEmpty).join('\n');
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _showError(Object error) =>
      _showSnackBar(formErrorMessage(error, errandFieldErrorEs));

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(kErrandMinDate)
          ? kErrandMinDate
          : (_date.isAfter(kErrandMaxDate) ? kErrandMaxDate : _date),
      firstDate: kErrandMinDate,
      lastDate: kErrandMaxDate,
      locale: const Locale('es', 'ES'),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _defaultDate = false;
      _date = DateTime(picked.year, picked.month, picked.day);
    });
  }

  Future<void> _pickTime({required bool start}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime:
          (start ? _start : _end ?? _start) ??
          const TimeOfDay(hour: 10, minute: 0),
      helpText: start ? 'Empieza a las' : 'Termina a las',
    );
    if (picked == null || !mounted) return;
    setState(() => start ? _moveStart(picked) : _end = picked);
  }

  /// Moves the start keeping how long it lasts, if that still fits the day.
  void _moveStart(TimeOfDay time) {
    int minutes(TimeOfDay time) => time.hour * 60 + time.minute;
    final start = _start;
    final end = _end;
    if (start != null && end != null && minutes(end) > minutes(start)) {
      final moved = minutes(time) + minutes(end) - minutes(start);
      _end = moved < 24 * 60
          ? TimeOfDay(hour: moved ~/ 60, minute: moved % 60)
          : null;
    }
    _start = time;
  }

  /// Checks the form and the rules of the contract.
  bool _validate(GroupDetail? group, String? assigneeId) {
    final draft = _draft();
    final errors = validateErrand(
      title: draft.title,
      notes: draft.notes,
      location: draft.location,
      date: draft.date,
      startTime: draft.startTime,
      endTime: draft.endTime,
      reminder: draft.reminder,
      assigneeId: assigneeId,
      memberIds: group == null
          ? null
          : {for (final m in group.members) m.userId},
    );
    final fieldsOk = formKey.currentState?.validate() ?? false;
    setState(() => _errors = errors);
    return fieldsOk && errors.isEmpty;
  }

  Future<void> _save(GroupDetail? group, String? assigneeId) async {
    // The file being prepared would be lost once the errand is created.
    if (_preparing || !_validate(group, assigneeId)) return;
    final notifier = ref.read(errandsListProvider.notifier);
    // Read now: if the user leaves while it saves, `ref` can't be used, and
    // the files must still reach the errand.
    final upload = _pendingUploader(notifier);
    await save(() async {
      final original = this.original;
      if (original == null) {
        final draft = _draft();
        final created = await notifier.createErrand(
          CreateErrandRequest(
            title: draft.title,
            category: draft.category,
            notes: draft.notes,
            assigneeId: assigneeId,
            date: draft.date,
            startTime: draft.startTime,
            endTime: draft.endTime,
            location: draft.location,
            recurrence: draft.recurrence,
            reminder: draft.reminder,
          ),
        );
        final failed = await upload(created.errandId);
        if (!mounted) return;
        if (failed > 0) {
          _showSnackBar(
            failed == 1
                ? 'Recado guardado, pero un adjunto no se ha podido subir. '
                      'Ábrelo para volver a añadirlo.'
                : 'Recado guardado, pero $failed adjuntos no se han podido '
                      'subir. Ábrelo para volver a añadirlos.',
          );
          close();
          return;
        }
      } else {
        final changes = _changes(original, assigneeId);
        if (!changes.isEmpty) {
          await notifier.updateErrand(original.errandId, changes);
          ref.invalidate(errandDetailProvider(original.errandId));
        }
      }
      if (!mounted) return;
      _showSnackBar('Recado guardado.');
      close();
    }, onError: _showError);
  }

  /// Uploads what is in [_pending] now to the errand about to be created,
  /// one by one, and returns how many failed: the errand is there already, so
  /// a failure doesn't undo it. It doesn't use `ref` once called, and stops
  /// when the session ends (sign out).
  Future<int> Function(String errandId) _pendingUploader(
    ErrandsListNotifier notifier,
  ) {
    final files = _pending;
    final groupId = ref.read(currentGroupIdProvider);
    final repository = ref.read(attachmentsRepositoryProvider);
    final session = ref.read(attachmentSessionProvider);
    return (errandId) async {
      if (files.isEmpty) return 0;
      if (groupId == null) return files.length;
      var failed = 0;
      for (final (index, file) in files.indexed) {
        final token = session.newToken();
        try {
          await repository.upload(groupId, errandId, file, cancelToken: token);
        } catch (_) {
          if (token.isCancelled) return files.length - index;
          failed++;
        } finally {
          session.release(token);
        }
      }
      try {
        // The list shows how many attachments each errand has.
        await notifier.refresh();
      } catch (_) {
        // A later refresh shows them.
      }
      return failed;
    };
  }

  /// Picks a file for the new errand and keeps it until it is saved.
  Future<void> _addPending() async {
    final source = await showAttachmentSourceSheet(context);
    if (source == null || !mounted) return;
    final PickedAttachment? picked;
    try {
      picked = await ref.read(attachmentPickerProvider).pick(source);
    } on AttachmentPickException catch (error) {
      if (mounted) _showSnackBar(error.message);
      return;
    }
    if (picked == null || !mounted) return;
    setState(() => _preparing = true);
    try {
      final file = await prepareAttachment(
        picked,
        source,
        processPhoto: ref.read(photoProcessorProvider),
        cancelled: () => !mounted,
      );
      if (file == null || !mounted) return;
      if (_pending.length >= kAttachmentMaxPerErrand) return;
      setState(() => _pending = [..._pending, file]);
    } on AttachmentPickException catch (error) {
      if (mounted) _showSnackBar(error.message);
    } on UnreadablePhotoException {
      if (mounted) _showSnackBar('No se ha podido leer la foto.');
    } catch (_) {
      if (mounted) _showSnackBar('No se ha podido preparar el archivo.');
    } finally {
      if (mounted) setState(() => _preparing = false);
      unawaited(picked.discard().catchError((Object _) {}));
    }
  }

  /// Marks it as done, saving first what was changed on screen.
  Future<void> _complete(GroupDetail? group, String? assigneeId) async {
    final current = original!;
    final changes = _changes(current, assigneeId);
    if (!changes.isEmpty && !_validate(group, assigneeId)) return;
    final notifier = ref.read(errandsListProvider.notifier);
    await save(() async {
      if (!changes.isEmpty) {
        // Saved even if completing fails afterwards.
        populate(await notifier.updateErrand(current.errandId, changes));
      }
      final next = (await notifier.completeErrand(current.errandId)).next;
      ref.invalidate(errandDetailProvider(current.errandId));
      if (!mounted) return;
      _showSnackBar(
        next == null
            ? 'Recado hecho.'
            : 'Recado hecho. Siguiente: '
                  '${formatDayLabel(next.date, time: next.startTime, today: _groupToday())}',
      );
      close();
    }, onError: _showError);
  }

  Future<void> _reopen(Errand errand) => save(() async {
    final reopened = await ref
        .read(errandsListProvider.notifier)
        .reopenErrand(errand.errandId);
    ref.invalidate(errandDetailProvider(errand.errandId));
    if (!mounted) return;
    populate(reopened);
    _showSnackBar('Recado reabierto. Ya puedes editarlo.');
  }, onError: _showError);

  Future<void> _delete(Errand errand) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('Eliminar recado'),
          content: Text(
            '«${errand.title}» y sus adjuntos desaparecerán para todo el '
            'grupo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    await save(() async {
      await ref
          .read(errandsListProvider.notifier)
          .deleteErrand(errand.errandId);
      if (!mounted) return;
      _showSnackBar('Has eliminado «${errand.title}».');
      close();
    }, onError: _showError);
  }

  @override
  Widget build(BuildContext context) {
    final groupAsync = ref.watch(currentGroupProvider);
    ref.listen(currentGroupProvider, (_, _) => _syncDefaultDate());

    if (widget.isEditing) {
      final provider = errandDetailProvider(widget.errandId!);
      ref.listen(provider, (_, next) => showRefreshed(next));
      final errandAsync = ref.watch(provider);
      if (gone != null) {
        return buildGone(
          title: 'Recado',
          message: 'Este recado ya no está',
          draft: _draftText,
          onRetry: () => ref.invalidate(provider),
        );
      }
      // Once loaded, a refresh that fails must not take the form away.
      if (original == null) {
        return errandAsync.when(
          loading: () => Scaffold(
            appBar: AppBar(title: const Text('Recado')),
            body: const LoadingView(message: 'Cargando recado…'),
          ),
          error: (error, _) => Scaffold(
            appBar: AppBar(title: const Text('Recado')),
            body: ErrorView(
              error: error,
              onRetry: () => ref.invalidate(provider),
            ),
          ),
          data: (errand) {
            populate(errand);
            return _buildForm(context, groupAsync);
          },
        );
      }
    }
    return _buildForm(context, groupAsync);
  }

  Widget _buildForm(BuildContext context, AsyncValue<GroupDetail?> groupAsync) {
    final theme = Theme.of(context);
    final original = this.original;
    final group = groupAsync.value;
    final members = group?.members ?? const <GroupMember>[];
    final isDone = original?.isDone ?? false;
    final readOnly = saving || isDone;

    final isMember = members.any((m) => m.userId == _assigneeId);
    // Somebody who left, or the members are not here yet.
    final formerAssignee =
        _assigneeId != null &&
            !isMember &&
            _assigneeId == original?.assignee?.userId &&
            (isDone || group == null)
        ? original!.assignee
        : null;
    // Kept while the members load, so saving does not unassign by accident.
    final assigneeId = group != null && !isDone && !isMember
        ? null
        : _assigneeId;

    final wholeDay = _allDay || _start == null;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    Widget fieldError(String field) {
      final message = _errors[field];
      if (message == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(left: 40, bottom: 8),
        child: Text(
          message,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      );
    }

    Widget timeRow({required bool start}) {
      final value = start ? _start : _end;
      return ListTile(
        key: ValueKey(start ? 'errand-start' : 'errand-end'),
        contentPadding: EdgeInsets.zero,
        enabled: !readOnly,
        leading: Icon(
          start ? Icons.schedule_outlined : Icons.timer_off_outlined,
        ),
        title: Text(start ? 'Empieza (opcional)' : 'Termina (opcional)'),
        subtitle: Text(value == null ? 'Sin hora' : formatApiTime(value)),
        trailing: value != null && !readOnly
            ? IconButton(
                tooltip: start
                    ? 'Quitar la hora de inicio'
                    : 'Quitar la hora de fin',
                icon: const Icon(Icons.close),
                onPressed: () =>
                    setState(() => start ? _start = null : _end = null),
              )
            : const Icon(Icons.chevron_right),
        onTap: readOnly ? null : () => _pickTime(start: start),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isEditing ? 'Recado' : 'Nuevo recado'),
        actions: [
          if (original != null)
            IconButton(
              tooltip: 'Eliminar recado',
              icon: const Icon(Icons.delete_outline),
              onPressed: saving ? null : () => _delete(original),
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
              if (isDone) ...[
                Card(
                  color: theme.colorScheme.surfaceContainerHighest,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Este recado está hecho.',
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Para cambiarlo, ábrelo de nuevo primero.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        FilledButton.tonalIcon(
                          onPressed: saving ? null : () => _reopen(original!),
                          icon: const Icon(Icons.replay),
                          label: const Text('Reabrir recado'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ] else if (original != null) ...[
                FilledButton.tonalIcon(
                  onPressed: saving ? null : () => _complete(group, assigneeId),
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Marcar como hecho'),
                ),
                const SizedBox(height: 16),
              ],
              TextFormField(
                controller: _titleController,
                enabled: !readOnly,
                maxLength: kErrandTitleMaxLength,
                maxLengthEnforcement: MaxLengthEnforcement.none,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Título',
                  hintText: 'Ej. Dentista de Pablo',
                ),
                validator: validateErrandTitle,
              ),
              const SizedBox(height: 4),
              Text('Categoría', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final category in ErrandCategory.values)
                    ChoiceChip(
                      label: Text('${category.emoji} ${category.labelEs}'),
                      selected: _category == category,
                      onSelected: readOnly
                          ? null
                          : (_) => setState(() => _category = category),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _notesController,
                enabled: !readOnly,
                maxLength: kErrandNotesMaxLength,
                maxLengthEnforcement: MaxLengthEnforcement.none,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Notas (opcional)',
                  hintText: 'Ej. Llevar la tarjeta sanitaria',
                  alignLabelWithHint: true,
                ),
                validator: validateErrandNotes,
              ),
              const SizedBox(height: 4),
              InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Asignado a',
                  prefixIcon: const Icon(Icons.person_outline),
                  helperText: groupAsync.isLoading && !groupAsync.hasValue
                      ? 'Cargando miembros del grupo…'
                      : (groupAsync.hasError && !groupAsync.hasValue
                            ? 'No se pudieron cargar los miembros del grupo.'
                            : null),
                  errorText: _errors['assigneeId'],
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String?>(
                    isExpanded: true,
                    isDense: true,
                    style: theme.textTheme.bodyLarge,
                    value: isMember || formerAssignee != null
                        ? _assigneeId
                        : null,
                    onChanged: readOnly || group == null
                        ? null
                        : (value) => setState(() => _assigneeId = value),
                    items: [
                      const DropdownMenuItem<String?>(child: Text('Todos')),
                      if (formerAssignee != null)
                        DropdownMenuItem<String?>(
                          value: formerAssignee.userId,
                          enabled: false,
                          child: Text(formerAssignee.displayName),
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
              const SizedBox(height: 8),
              ListTile(
                key: const ValueKey('errand-date'),
                contentPadding: EdgeInsets.zero,
                enabled: !readOnly,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Fecha'),
                subtitle: Text(formatFullDate(_date)),
                trailing: const Icon(Icons.chevron_right),
                onTap: readOnly ? null : _pickDate,
              ),
              fieldError('date'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.wb_sunny_outlined),
                title: const Text('Todo el día'),
                value: _allDay,
                onChanged: readOnly
                    ? null
                    : (value) => setState(() => _allDay = value),
              ),
              if (!_allDay) ...[
                timeRow(start: true),
                fieldError('startTime'),
                timeRow(start: false),
                fieldError('endTime'),
              ],
              const SizedBox(height: 8),
              TextFormField(
                controller: _locationController,
                enabled: !readOnly,
                maxLength: kErrandLocationMaxLength,
                maxLengthEnforcement: MaxLengthEnforcement.none,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Lugar (opcional)',
                  hintText: 'Ej. Clínica Dental Sonrisas',
                  prefixIcon: Icon(Icons.place_outlined),
                ),
                validator: validateErrandLocation,
              ),
              const SizedBox(height: 4),
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Repetir',
                  prefixIcon: Icon(Icons.repeat),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<ErrandRecurrence>(
                    isExpanded: true,
                    isDense: true,
                    style: theme.textTheme.bodyLarge,
                    value: _recurrence,
                    onChanged: readOnly
                        ? null
                        : (value) => setState(
                            () => _recurrence = value ?? _recurrence,
                          ),
                    items: [
                      for (final item in ErrandRecurrence.values)
                        DropdownMenuItem(
                          value: item,
                          child: Text(item.labelEs),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Recordatorio',
                  prefixIcon: const Icon(Icons.notifications_outlined),
                  helperText: wholeDay
                      ? 'Con una hora de inicio hay más opciones.'
                      : null,
                  errorText: _errors['reminder'],
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<ErrandReminder>(
                    isExpanded: true,
                    isDense: true,
                    style: theme.textTheme.bodyLarge,
                    value: _reminderFor(wholeDay: wholeDay),
                    onChanged: readOnly
                        ? null
                        : (value) =>
                              setState(() => _reminder = value ?? _reminder),
                    items: [
                      for (final item in ErrandReminder.choices(
                        wholeDay: wholeDay,
                      ))
                        DropdownMenuItem(
                          value: item,
                          child: Text(item.label(wholeDay: wholeDay)),
                        ),
                    ],
                  ),
                ),
              ),
              if (group != null) ...[
                const SizedBox(height: 8),
                Text('Zona horaria del grupo: ${group.timeZone}', style: muted),
              ],
              if (!widget.isEditing) ...[
                const SizedBox(height: 24),
                const Divider(),
                const SizedBox(height: 12),
                PendingAttachmentsSection(
                  files: _pending,
                  preparing: _preparing,
                  enabled: !saving,
                  onAdd: _addPending,
                  onRemove: (index) =>
                      setState(() => _pending = [..._pending]..removeAt(index)),
                ),
              ],
              if (original != null) ...[
                if (ref.watch(currentGroupIdProvider) case final groupId?) ...[
                  const SizedBox(height: 24),
                  const Divider(),
                  const SizedBox(height: 12),
                  ErrandAttachmentsSection(
                    groupId: groupId,
                    errandId: original.errandId,
                  ),
                ],
                const SizedBox(height: 24),
                const Divider(),
                const SizedBox(height: 8),
                Text(
                  'Creado por ${original.createdBy.authorName} el '
                  '${formatUtcTimestampLocal(original.createdAt)}',
                  style: muted,
                ),
                if (original.completedAt case final completedAt?) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Completado por ${original.completedBy.authorName} el '
                    '${formatUtcTimestampLocal(completedAt)}',
                    style: muted,
                  ),
                ],
              ],
              const SizedBox(height: 24),
              if (!isDone)
                FilledButton(
                  // Not while a file is prepared: it would be left out.
                  onPressed: saving || _preparing
                      ? null
                      : () => _save(group, assigneeId),
                  child: saving
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          widget.isEditing ? 'Guardar cambios' : 'Crear recado',
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
