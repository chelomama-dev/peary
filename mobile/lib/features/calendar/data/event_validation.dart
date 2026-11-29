import '../../../core/formatting/date_formatting.dart';
import 'calendar_dates.dart';
import 'shift_validation.dart' show kCalendarMaxDate, kCalendarMinDate;

/// Contract limits from `docs/api.md` (Events).
const int kEventTitleMaxLength = 200;
const int kEventNotesMaxLength = 2000;
const int kEventLocationMaxLength = 200;
const int kEventMaxParticipants = 20;
const int kEventMaxDays = 366;
const int kEventReminderMaxMinutes = 10080;

/// The reminder choices of the form: none, 10 minutes, an hour, a day.
const List<int?> kEventReminderOptions = [null, 10, 60, 1440];

/// An event as the form or the demo store is about to send it, with dates and
/// times as the API writes them.
class EventDraft {
  const EventDraft({
    required this.title,
    required this.startDate,
    required this.endDate,
    this.notes,
    this.location,
    this.startTime,
    this.endTime,
    this.participantIds = const [],
    this.reminderMinutesBefore,
  });

  final String title;
  final String? notes;
  final String? location;
  final String startDate;
  final String? startTime;
  final String endDate;
  final String? endTime;
  final List<String> participantIds;
  final int? reminderMinutesBefore;
}

/// Checks [draft] against every rule of the contract and returns the problems
/// by contract field name, in Spanish. Empty when it's fine.
///
/// [memberIds], when given, are the group's members (participants must be
/// among them).
Map<String, String> validateEventDraft(
  EventDraft draft, {
  Set<String>? memberIds,
}) {
  final errors = <String, String>{};

  final title = draft.title.trim();
  if (title.isEmpty) {
    errors['title'] = 'Escribe un título para la cita.';
  } else if (title.length > kEventTitleMaxLength) {
    errors['title'] =
        'El título no puede pasar de $kEventTitleMaxLength caracteres.';
  }

  if ((draft.notes?.trim().length ?? 0) > kEventNotesMaxLength) {
    errors['notes'] =
        'Las notas no pueden pasar de $kEventNotesMaxLength caracteres.';
  }
  if ((draft.location?.trim().length ?? 0) > kEventLocationMaxLength) {
    errors['location'] =
        'El lugar no puede pasar de $kEventLocationMaxLength caracteres.';
  }

  final start = parseApiDate(draft.startDate);
  final end = parseApiDate(draft.endDate);
  if (start == null) {
    errors['startDate'] = 'Elige un día.';
  } else if (start.isBefore(kCalendarMinDate) ||
      start.isAfter(kCalendarMaxDate)) {
    errors['startDate'] =
        'La fecha tiene que estar entre el año 2000 y el 2100.';
  }
  if (end == null) {
    errors['endDate'] = 'Elige el día en que termina.';
  } else if (start != null) {
    final span = daysBetween(start, end);
    if (span < 0) {
      errors['endDate'] = 'Termina antes de empezar: revisa las fechas.';
    } else if (span > kEventMaxDays) {
      errors['endDate'] = 'Una cita dura como mucho $kEventMaxDays días.';
    }
  }

  final startTime = parseApiTime(draft.startTime);
  final endTime = parseApiTime(draft.endTime);
  if (draft.startTime != null && startTime == null) {
    errors['startTime'] = 'La hora de inicio no es válida.';
  }
  if (draft.endTime != null && endTime == null) {
    errors['endTime'] = 'La hora de fin no es válida.';
  }
  if ((draft.startTime == null) != (draft.endTime == null)) {
    errors[draft.startTime == null ? 'startTime' : 'endTime'] =
        'Indica la hora de inicio y la de fin, o marca "Todo el día".';
  } else if (startTime != null &&
      endTime != null &&
      start != null &&
      end != null &&
      !errors.containsKey('endDate')) {
    final startAt = DateTime.utc(
      start.year,
      start.month,
      start.day,
      startTime.hour,
      startTime.minute,
    );
    final endAt = DateTime.utc(
      end.year,
      end.month,
      end.day,
      endTime.hour,
      endTime.minute,
    );
    if (!endAt.isAfter(startAt)) {
      errors['endTime'] = 'Tiene que terminar después de empezar.';
    }
  }

  final ids = draft.participantIds;
  if (ids.toSet().length != ids.length) {
    errors['participantIds'] = 'Hay una persona repetida.';
  } else if (ids.length > kEventMaxParticipants) {
    errors['participantIds'] =
        'Como mucho $kEventMaxParticipants personas por cita.';
  } else if (memberIds != null && !ids.every(memberIds.contains)) {
    errors['participantIds'] = 'Alguien ya no está en el grupo.';
  }

  final reminder = draft.reminderMinutesBefore;
  if (reminder != null) {
    if (draft.startTime == null) {
      errors['reminderMinutesBefore'] =
          'Para el recordatorio hace falta una hora de inicio.';
    } else if (reminder < 0 || reminder > kEventReminderMaxMinutes) {
      errors['reminderMinutesBefore'] =
          'El recordatorio va de 0 minutos a una semana antes.';
    }
  }

  return errors;
}

/// The Spanish message for a field the API rejected with `400`. The API's
/// validation messages are in English, so the app writes its own.
String eventFieldErrorEs(String field) => switch (field) {
      'title' => 'Revisa el título.',
      'notes' => 'Revisa las notas.',
      'location' => 'Revisa el lugar.',
      'startDate' => 'Revisa el día de inicio.',
      'endDate' => 'Revisa el día en que termina.',
      'startTime' => 'Revisa la hora de inicio.',
      'endTime' => 'Revisa la hora de fin.',
      'participantIds' => 'Revisa quién va.',
      'reminderMinutesBefore' => 'Revisa el recordatorio.',
      _ => 'Revisa los datos de la cita.',
    };
