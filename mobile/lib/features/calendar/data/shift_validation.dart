import '../../../core/formatting/date_formatting.dart';
import 'calendar_dates.dart';
import 'shift_dtos.dart';

/// Contract limits from `docs/api.md` (Shift types, My shifts).
const int kShiftTypeNameMaxLength = 30;
const int kShiftTypeCodeMaxLength = 3;
const int kMaxShiftTypes = 20;
const int kMaxPaintDays = 366;
const int kMaxRangeDays = 366;

final DateTime kCalendarMinDate = DateTime(2000, 1, 1);
final DateTime kCalendarMaxDate = DateTime(2100, 12, 31);

final RegExp _colorPattern = RegExp(r'^#[0-9A-Fa-f]{6}$');

/// 1 to 30 characters, unique among [mine] ignoring case (except the type
/// being edited, [editingId]).
String? validateShiftTypeName(
  String? value, {
  Iterable<ShiftType> mine = const [],
  String? editingId,
}) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) return 'Ponle un nombre al turno.';
  if (trimmed.length > kShiftTypeNameMaxLength) {
    return 'El nombre no puede pasar de $kShiftTypeNameMaxLength caracteres.';
  }
  final lower = trimmed.toLowerCase();
  for (final type in mine) {
    if (type.shiftTypeId != editingId &&
        type.name.trim().toLowerCase() == lower) {
      return 'Ya tienes un turno que se llama así.';
    }
  }
  return null;
}

/// 1 to 3 characters.
String? validateShiftTypeCode(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) return 'Pon una abreviatura, como "M".';
  if (trimmed.length > kShiftTypeCodeMaxLength) {
    return 'La abreviatura tiene como mucho $kShiftTypeCodeMaxLength caracteres.';
  }
  return null;
}

/// `#RRGGBB`.
String? validateShiftTypeColor(String? value) {
  if (value == null || !_colorPattern.hasMatch(value)) {
    return 'Elige un color.';
  }
  return null;
}

/// Both times or neither, each `HH:mm`.
String? validateShiftTypeTimes(String? startTime, String? endTime) {
  if ((startTime == null) != (endTime == null)) {
    return 'Indica la hora de entrada y la de salida, o marca "Sin horario".';
  }
  if (startTime != null && parseApiTime(startTime) == null) {
    return 'La hora de entrada no es válida.';
  }
  if (endTime != null && parseApiTime(endTime) == null) {
    return 'La hora de salida no es válida.';
  }
  return null;
}

/// The rules of `PUT /api/me/shifts`: 1 to 366 days, each date once and valid,
/// between 2000-01-01 and 2100-12-31.
String? validatePaintDays(List<ShiftDay> days) {
  if (days.isEmpty || days.length > kMaxPaintDays) {
    return 'Se pueden pintar entre 1 y $kMaxPaintDays días de una vez.';
  }
  final seen = <String>{};
  for (final day in days) {
    final parsed = parseApiDate(day.date);
    if (parsed == null) return 'La fecha ${day.date} no es válida.';
    if (parsed.isBefore(kCalendarMinDate) || parsed.isAfter(kCalendarMaxDate)) {
      return 'Las fechas van del 1 de enero de 2000 al 31 de diciembre de 2100.';
    }
    if (!seen.add(day.date)) return 'El día ${day.date} está repetido.';
  }
  return null;
}

/// `from` and `to` of the calendar reads: valid dates, `from` not after `to`,
/// at most 366 days apart.
String? validateDateRange(String from, String to) {
  final start = parseApiDate(from);
  final end = parseApiDate(to);
  if (start == null || end == null) return 'Las fechas no son válidas.';
  final days = daysBetween(start, end);
  if (days < 0) return 'La fecha de fin es anterior a la de inicio.';
  if (days > kMaxRangeDays) {
    return 'Como mucho se pueden pedir $kMaxRangeDays días de una vez.';
  }
  return null;
}

/// The Spanish message for a shift-type field the API rejected with `400`
/// (its messages are in English).
String shiftTypeFieldErrorEs(String field) => switch (field) {
      'name' => 'Revisa el nombre: puede que ya tengas un turno que se llama así.',
      'code' => 'Revisa la abreviatura.',
      'color' => 'Revisa el color.',
      'startTime' || 'endTime' => 'Revisa el horario.',
      _ => 'Revisa los datos del turno.',
    };
