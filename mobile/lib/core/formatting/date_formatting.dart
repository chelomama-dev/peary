import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest_10y.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

const String kSpanishLocale = 'es_ES';

final RegExp _apiDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final RegExp _apiTimePattern = RegExp(r'^\d{2}:\d{2}$');

bool _timeZonesInitialized = false;

/// Initializes the embedded IANA time-zone database (idempotent).
///
/// Called once in `main()` before `runApp` so the first frame does not pay the
/// initialization cost on the UI thread; also called lazily as a fallback in
/// unit tests that invoke [todayInTimeZone] directly.
void initializeAppTimeZones() {
  if (!_timeZonesInitialized) {
    tz_data.initializeTimeZones();
    _timeZonesInitialized = true;
  }
}

/// Returns the calendar date (`DateTime(year, month, day)`) for [now]
/// (defaults to `DateTime.now()`) in the given IANA [timeZone].
///
/// Falls back to the device's local calendar date if [timeZone] is null, empty,
/// or unrecognized.
DateTime todayInTimeZone(String? timeZone, {DateTime? now}) {
  final instant = now ?? DateTime.now();
  if (timeZone != null && timeZone.isNotEmpty) {
    initializeAppTimeZones();
    try {
      final location = tz.getLocation(timeZone);
      final zoned = tz.TZDateTime.from(instant.toUtc(), location);
      return DateTime(zoned.year, zoned.month, zoned.day);
    } on tz.LocationNotFoundException {
      // Fall back to the device's local date below.
    }
  }
  final local = instant.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// The wall time of [now] (defaults to `DateTime.now()`) in [timeZone], as a
/// plain local `DateTime`: what a clock on the wall there shows.
///
/// Falls back to the device's local time if [timeZone] is null, empty, or
/// unrecognized.
DateTime nowInTimeZone(String? timeZone, {DateTime? now}) {
  final instant = now ?? DateTime.now();
  if (timeZone != null && timeZone.isNotEmpty) {
    initializeAppTimeZones();
    try {
      final zoned = tz.TZDateTime.from(
        instant.toUtc(),
        tz.getLocation(timeZone),
      );
      return DateTime(
        zoned.year,
        zoned.month,
        zoned.day,
        zoned.hour,
        zoned.minute,
        zoned.second,
      );
    } on tz.LocationNotFoundException {
      // Fall back to the device's local time below.
    }
  }
  return instant.toLocal();
}

/// Returns the duration from [now] (defaults to `DateTime.now()`) until the
/// start of the next calendar day (`00:00`) in the given IANA [timeZone].
///
/// Falls back to the device's local time zone if [timeZone] is null, empty, or
/// unrecognized.
Duration durationUntilNextMidnight(String? timeZone, {DateTime? now}) {
  final instant = now ?? DateTime.now();
  if (timeZone != null && timeZone.isNotEmpty) {
    initializeAppTimeZones();
    try {
      final location = tz.getLocation(timeZone);
      final zonedNow = tz.TZDateTime.from(instant.toUtc(), location);
      final nextMidnight = tz.TZDateTime(
        location,
        zonedNow.year,
        zonedNow.month,
        zonedNow.day + 1,
      );
      final diff = nextMidnight.difference(zonedNow);
      return diff > Duration.zero ? diff : const Duration(seconds: 1);
    } on tz.LocationNotFoundException {
      // Fall back to the device's local time zone below.
    }
  }
  final localNow = instant.toLocal();
  final nextLocalMidnight = DateTime(
    localNow.year,
    localNow.month,
    localNow.day + 1,
  );
  final diff = nextLocalMidnight.difference(localNow);
  return diff > Duration.zero ? diff : const Duration(seconds: 1);
}

/// Parses an API date (`"yyyy-MM-dd"`, in the group's time zone) into a
/// date-only [DateTime] without any UTC conversion.
///
/// Returns `null` if [raw] does not match `"yyyy-MM-dd"` or represents an
/// invalid calendar date (such as `"2026-02-30"`).
DateTime? parseApiDate(String? raw) {
  if (raw == null || !_apiDatePattern.hasMatch(raw)) return null;
  final parts = raw.split('-');
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  final day = int.tryParse(parts[2]);
  if (year == null || month == null || day == null) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final parsed = DateTime(year, month, day);
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    return null;
  }
  return parsed;
}

/// Formats a calendar date as `"yyyy-MM-dd"` for the API.
String formatApiDate(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Parses an API time of day (`"HH:mm"`, in the group's time zone).
TimeOfDay? parseApiTime(String? raw) {
  if (raw == null || !_apiTimePattern.hasMatch(raw)) return null;
  final parts = raw.split(':');
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null) return null;
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
  return TimeOfDay(hour: hour, minute: minute);
}

/// Formats a [TimeOfDay] as `"HH:mm"` for the API.
String formatApiTime(TimeOfDay time) {
  final h = time.hour.toString().padLeft(2, '0');
  final m = time.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

/// A day of the group's time zone as the lists show it: "Hoy", "Mañana",
/// "Ayer" or "sáb, 28 nov", followed by " · [time]" when there is one.
String formatDayLabel(
  String date, {
  String? time,
  DateTime? today,
  DateTime? now,
  String? timeZone,
}) {
  final parsed = parseApiDate(date);
  if (parsed == null) return date;

  final todayDate = today != null
      ? DateTime(today.year, today.month, today.day)
      : todayInTimeZone(timeZone, now: now);

  // Use UTC midnight values for exact calendar day differences across DST.
  final difference = DateTime.utc(parsed.year, parsed.month, parsed.day)
      .difference(DateTime.utc(todayDate.year, todayDate.month, todayDate.day))
      .inDays;

  final String datePart;
  if (difference == 0) {
    datePart = 'Hoy';
  } else if (difference == 1) {
    datePart = 'Mañana';
  } else if (difference == -1) {
    datePart = 'Ayer';
  } else if (parsed.year == todayDate.year) {
    datePart = DateFormat('EEE, d MMM', kSpanishLocale).format(parsed);
  } else {
    datePart = DateFormat('d MMM yyyy', kSpanishLocale).format(parsed);
  }

  return time == null ? datePart : '$datePart · $time';
}

/// Formats a date picker value in Spanish (e.g. `"sáb, 28 nov 2026"`).
String formatFullDate(DateTime date) {
  return DateFormat('EEE, d MMM yyyy', kSpanishLocale).format(date);
}

/// Formats a UTC timestamp from the API in the device's local time zone.
String formatUtcTimestampLocal(DateTime utcTimestamp) {
  final local = utcTimestamp.toLocal();
  return DateFormat('d MMM yyyy, HH:mm', kSpanishLocale).format(local);
}

/// Formats a UTC timestamp's date portion in the device's local time zone.
String formatUtcDateLocal(DateTime utcTimestamp) {
  final local = utcTimestamp.toLocal();
  return DateFormat('d MMM yyyy', kSpanishLocale).format(local);
}
