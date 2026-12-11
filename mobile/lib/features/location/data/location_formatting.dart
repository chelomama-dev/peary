import 'package:intl/intl.dart';

import '../../../core/formatting/date_formatting.dart';

/// A position older than this shows greyed out as "desactualizada" (ADR 0011).
const Duration staleLocationAfter = Duration(hours: 1);

bool isLocationStale(DateTime capturedAt, DateTime now) =>
    now.toUtc().difference(capturedAt.toUtc()) > staleLocationAfter;

/// How old a position is: "ahora mismo", "hace 12 min", "hace 2 h 5 min".
String formatLocationAge(DateTime capturedAt, DateTime now) {
  final age = now.toUtc().difference(capturedAt.toUtc());
  if (age < const Duration(minutes: 1)) return 'ahora mismo';
  if (age < const Duration(hours: 1)) return 'hace ${age.inMinutes} min';
  final hours = age.inHours;
  if (hours >= 24) return 'hace más de un día';
  final minutes = age.inMinutes % 60;
  return minutes == 0 ? 'hace $hours h' : 'hace $hours h $minutes min';
}

/// When it was captured, on the phone's clock: "a las 17:46".
String formatLocationTime(DateTime capturedAt) =>
    'a las ${DateFormat.Hm(kSpanishLocale).format(capturedAt.toLocal())}';

/// The accuracy radius, rounded: "± 65 m", "± 1,2 km".
String formatAccuracy(double metres) {
  if (metres < 1000) return '± ${metres.round()} m';
  final km = NumberFormat('0.#', kSpanishLocale).format(metres / 1000);
  return '± $km km';
}
