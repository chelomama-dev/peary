import '../../../core/formatting/date_formatting.dart';
import 'errand_dtos.dart';

/// Contract limits from `docs/api.md` (Errands).
const int kErrandTitleMaxLength = 200;
const int kErrandNotesMaxLength = 2000;
const int kErrandLocationMaxLength = 200;

final DateTime kErrandMinDate = DateTime(2000);
final DateTime kErrandMaxDate = DateTime(2100, 12, 31);

String? validateErrandTitle(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) return 'Escribe un título para el recado.';
  if (trimmed.length > kErrandTitleMaxLength) {
    return 'El título no puede pasar de $kErrandTitleMaxLength caracteres.';
  }
  return null;
}

String? validateErrandNotes(String? value) =>
    (value?.trim().length ?? 0) > kErrandNotesMaxLength
    ? 'Las notas no pueden pasar de $kErrandNotesMaxLength caracteres.'
    : null;

String? validateErrandLocation(String? value) =>
    (value?.trim().length ?? 0) > kErrandLocationMaxLength
    ? 'El lugar no puede pasar de $kErrandLocationMaxLength caracteres.'
    : null;

/// Checks an errand against the rules of the contract and returns the
/// problems by contract field name, in Spanish. Empty when it's fine.
///
/// [memberIds], when given, are the group's members.
Map<String, String> validateErrand({
  required String title,
  required String? date,
  String? notes,
  String? location,
  String? startTime,
  String? endTime,
  ErrandReminder reminder = ErrandReminder.none,
  String? assigneeId,
  Set<String>? memberIds,
}) {
  final errors = <String, String>{
    'title': ?validateErrandTitle(title),
    'notes': ?validateErrandNotes(notes),
    'location': ?validateErrandLocation(location),
  };

  final day = parseApiDate(date);
  if (day == null) {
    errors['date'] = 'Elige un día.';
  } else if (day.isBefore(kErrandMinDate) || day.isAfter(kErrandMaxDate)) {
    errors['date'] = 'La fecha tiene que estar entre el año 2000 y el 2100.';
  }

  if (startTime != null && parseApiTime(startTime) == null) {
    errors['startTime'] = 'La hora de inicio no es válida.';
  }
  if (endTime != null) {
    if (parseApiTime(endTime) == null) {
      errors['endTime'] = 'La hora de fin no es válida.';
    } else if (startTime == null) {
      errors['endTime'] =
          'Para indicar cuándo termina, elige antes cuándo empieza.';
    } else if (endTime.compareTo(startTime) <= 0) {
      errors['endTime'] = 'Tiene que terminar después de empezar.';
    }
  }

  if (!ErrandReminder.choices(wholeDay: startTime == null).contains(reminder)) {
    errors['reminder'] =
        'Para ese recordatorio hace falta una hora de inicio.';
  }

  if (assigneeId != null &&
      memberIds != null &&
      !memberIds.contains(assigneeId)) {
    errors['assigneeId'] = 'Esa persona ya no está en el grupo.';
  }
  return errors;
}

/// The Spanish message for a field the API rejected with `400` (its messages
/// are in English).
String errandFieldErrorEs(String field) => switch (field) {
  'title' => 'Revisa el título.',
  'category' => 'Revisa la categoría.',
  'notes' => 'Revisa las notas.',
  'assigneeId' => 'Revisa a quién se lo asignas.',
  'date' => 'Revisa la fecha.',
  'startTime' => 'Revisa la hora de inicio.',
  'endTime' => 'Revisa la hora de fin.',
  'location' => 'Revisa el lugar.',
  'recurrence' => 'Revisa cada cuánto se repite.',
  'reminder' => 'Revisa el recordatorio.',
  _ => 'Revisa los datos del recado.',
};
