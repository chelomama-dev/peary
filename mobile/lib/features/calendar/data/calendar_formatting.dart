import 'package:intl/intl.dart';

import '../../../core/formatting/date_formatting.dart';
import 'shift_dtos.dart';

/// Whether a shift from [startTime] to [endTime] ends the next day: an end
/// earlier than or equal to the start does (`docs/api.md`, Shift types).
bool shiftEndsNextDay(String startTime, String endTime) =>
    endTime.compareTo(startTime) <= 0;

/// "07:00–15:00", "23:00–07:00 (+1)", or "Sin horario" for a type with no
/// hours. Shift times are shown as written: the worker's local wall time.
String formatShiftHours(String? startTime, String? endTime) {
  if (startTime == null || endTime == null) return 'Sin horario';
  final nextDay = shiftEndsNextDay(startTime, endTime) ? ' (+1)' : '';
  return '$startTime–$endTime$nextDay';
}

/// "Noche 23:00–07:00 (+1)", or just the name for a type with no hours.
String formatShiftTypeLine(ShiftType type) => type.hasHours
    ? '${type.name} ${formatShiftHours(type.startTime, type.endTime)}'
    : type.name;

/// "diciembre de 2026", capitalised for a header: "Diciembre de 2026".
String formatMonthTitle(DateTime month) {
  final text = DateFormat("MMMM 'de' y", kSpanishLocale).format(month);
  return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// "Jueves, 3 de diciembre" for the agenda header.
String formatAgendaDate(DateTime date) {
  final text = DateFormat("EEEE, d 'de' MMMM", kSpanishLocale).format(date);
  return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// Short weekday initials, Monday first: L M X J V S D.
const List<String> kWeekdayInitials = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

