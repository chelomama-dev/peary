import 'package:intl/intl.dart';

import '../../../core/formatting/date_formatting.dart';
import 'event_dtos.dart';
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

/// When an event happens, seen from [date] (`yyyy-MM-dd`, a day it covers):
/// "17:00–17:45", "Todo el día", "Desde las 21:00", "Hasta las 10:00" or
/// "Todo el día · 2 de 3" for a whole-day event of several days.
String formatEventTimeOn(EventItem event, String date) {
  final isFirst = event.startDate == date;
  final isLast = event.endDate == date;
  if (event.isAllDay) {
    if (event.startDate == event.endDate) return 'Todo el día';
    final start = parseApiDate(event.startDate);
    final end = parseApiDate(event.endDate);
    final current = parseApiDate(date);
    if (start == null || end == null || current == null) return 'Todo el día';
    final total = _days(start, end) + 1;
    final index = _days(start, current) + 1;
    return 'Todo el día · $index de $total';
  }
  final start = event.startTime!;
  final end = event.endTime ?? start;
  if (isFirst && isLast) return '$start–$end';
  if (isFirst) return 'Desde las $start';
  if (isLast) return 'Hasta las $end';
  return 'Todo el día';
}

int _days(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day)
    .difference(DateTime.utc(a.year, a.month, a.day))
    .inDays;

/// "Lucía, Pablo" or "Todo el grupo" when the event has no participants.
String formatParticipants(EventItem event) => event.participants.isEmpty
    ? 'Todo el grupo'
    : event.participants.map((p) => p.displayName).join(', ');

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

/// Reminder choices as the event form shows them.
String formatEventReminder(int? minutes) => switch (minutes) {
      null => 'Sin recordatorio',
      10 => '10 min antes',
      60 => '1 hora antes',
      1440 => '1 día antes',
      final m => formatReminderMinutes(m),
    };
