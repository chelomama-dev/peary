import 'errand_dtos.dart';

/// "17:30–18:00", "17:30", or `null` for a whole-day errand.
String? formatErrandTimes(Errand errand) {
  final start = errand.startTime;
  if (start == null) return null;
  final end = errand.endTime;
  return end == null ? start : '$start–$end';
}
