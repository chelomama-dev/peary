import 'package:material_ui/material_ui.dart';

import '../../../core/formatting/date_formatting.dart';
import 'task_dtos.dart';

/// Contract limits from `docs/api.md` (Tasks section).
const int kTaskTitleMaxLength = 200;
const int kTaskNotesMaxLength = 2000;
const int kTaskReminderMinMinutes = 0;
const int kTaskReminderMaxMinutes = 10080;

final DateTime kTaskMinDueDate = DateTime(2000, 1, 1);
final DateTime kTaskMaxDueDate = DateTime(2100, 12, 31);

/// Validates a task's title (1 to 200 characters after trimming).
String? validateTaskTitle(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) {
    return 'Escribe un título para la tarea.';
  }
  if (trimmed.length > kTaskTitleMaxLength) {
    return 'El título no puede superar los $kTaskTitleMaxLength caracteres.';
  }
  return null;
}

/// Validates a task's optional notes (up to 2000 characters after trimming).
String? validateTaskNotes(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.length > kTaskNotesMaxLength) {
    return 'Las notas no pueden superar los $kTaskNotesMaxLength caracteres.';
  }
  return null;
}

/// Validates a calendar [dueDate] is within `2000-01-01`..`2100-12-31`.
String? validateTaskDueDate(DateTime? dueDate) {
  if (dueDate == null) return null;
  final normalized = DateTime(dueDate.year, dueDate.month, dueDate.day);
  if (normalized.isBefore(kTaskMinDueDate) ||
      normalized.isAfter(kTaskMaxDueDate)) {
    return 'La fecha debe estar entre el 1 de enero de 2000 y el 31 de diciembre de 2100.';
  }
  return null;
}

/// Validates an API date string (`"yyyy-MM-dd"`) and its contract range.
String? validateTaskDueDateString(String? raw) {
  if (raw == null) return null;
  final parsed = parseApiDate(raw);
  if (parsed == null) {
    return 'La fecha no es válida.';
  }
  return validateTaskDueDate(parsed);
}

/// Validates that `dueTime` is only set when `dueDate` is present.
String? validateTaskDueTime({
  required DateTime? dueDate,
  required TimeOfDay? dueTime,
}) {
  if (dueTime != null && dueDate == null) {
    return 'Para indicar una hora hace falta elegir una fecha.';
  }
  return null;
}

/// Validates an API time string (`"HH:mm"`) and its dependency on `dueDate`.
String? validateTaskDueTimeString({
  required String? dueDate,
  required String? dueTime,
}) {
  if (dueTime == null) return null;
  if (parseApiTime(dueTime) == null) {
    return 'La hora no es válida.';
  }
  if (dueDate == null) {
    return 'Para indicar una hora hace falta elegir una fecha.';
  }
  return null;
}

/// Validates that any recurrence other than `none` has a `dueDate`.
String? validateTaskRecurrence({
  required Object? dueDate,
  required TaskRecurrence recurrence,
}) {
  if (recurrence != TaskRecurrence.none && dueDate == null) {
    return 'Las tareas repetitivas necesitan una fecha.';
  }
  return null;
}

/// Validates `reminderMinutesBefore`: needs `dueTime` and must be 0..10080.
String? validateTaskReminder({
  required Object? dueTime,
  required int? reminderMinutesBefore,
}) {
  if (reminderMinutesBefore == null) return null;
  if (dueTime == null) {
    return 'Para añadir un recordatorio hace falta elegir una hora.';
  }
  if (reminderMinutesBefore < kTaskReminderMinMinutes ||
      reminderMinutesBefore > kTaskReminderMaxMinutes) {
    return 'El recordatorio debe estar entre 0 y $kTaskReminderMaxMinutes minutos (1 semana).';
  }
  return null;
}
