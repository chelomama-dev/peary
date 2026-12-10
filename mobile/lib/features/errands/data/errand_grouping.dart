import '../../../core/formatting/date_formatting.dart';
import 'errand_dtos.dart';

enum ErrandSectionKind {
  overdue('Atrasados'),
  today('Hoy'),
  upcoming('Próximos');

  const ErrandSectionKind(this.titleEs);

  final String titleEs;
}

class ErrandSection {
  const ErrandSection({required this.kind, required this.errands});

  final ErrandSectionKind kind;
  final List<Errand> errands;
}

/// The order of open errands (and of `status=all`) in `docs/api.md`: by date,
/// whole-day ones first, then by start and by creation.
///
/// Ties go by ID so the demo is deterministic.
int compareOpenErrands(Errand a, Errand b) {
  var order = a.date.compareTo(b.date);
  if (order != 0) return order;
  // No start time sorts before any.
  order = (a.startTime ?? '').compareTo(b.startTime ?? '');
  if (order != 0) return order;
  order = a.createdAt.compareTo(b.createdAt);
  return order != 0 ? order : a.errandId.compareTo(b.errandId);
}

/// Done errands: by `completedAt`, newest first.
int compareDoneErrands(Errand a, Errand b) {
  final order = (b.completedAt ?? b.updatedAt).compareTo(
    a.completedAt ?? a.updatedAt,
  );
  return order != 0 ? order : b.errandId.compareTo(a.errandId);
}

/// Splits open errands into "Atrasados", "Hoy" and "Próximos", keeping the
/// order received. [today] is the date in the group's time zone.
List<ErrandSection> groupOpenErrands(
  List<Errand> errands, {
  required DateTime today,
}) {
  final todayKey = formatApiDate(today);
  ErrandSectionKind kindOf(Errand errand) {
    final order = errand.date.compareTo(todayKey);
    if (order < 0) return ErrandSectionKind.overdue;
    return order == 0 ? ErrandSectionKind.today : ErrandSectionKind.upcoming;
  }

  return [
    for (final kind in ErrandSectionKind.values)
      if (errands.any((errand) => kindOf(errand) == kind))
        ErrandSection(
          kind: kind,
          errands: [
            for (final errand in errands)
              if (kindOf(errand) == kind) errand,
          ],
        ),
  ];
}

/// The date of the errand that follows a repeating one, as `docs/api.md`
/// computes it (used by the demo store).
///
/// [dayOfMonth] is the day the series started on, so one on the 31st (or on 29
/// February) comes back to it after a shorter month. With [today], dates
/// already past are skipped.
String? computeNextDate(
  String date,
  ErrandRecurrence recurrence, {
  int? dayOfMonth,
  DateTime? today,
}) {
  final from = parseApiDate(date);
  if (from == null || recurrence == ErrandRecurrence.none) return null;
  final anchor = dayOfMonth ?? from.day;
  final notBefore = today == null
      ? null
      : DateTime.utc(today.year, today.month, today.day);

  DateTime step(int periods) => switch (recurrence) {
    ErrandRecurrence.daily => DateTime.utc(
      from.year,
      from.month,
      from.day + periods,
    ),
    ErrandRecurrence.weekly => DateTime.utc(
      from.year,
      from.month,
      from.day + 7 * periods,
    ),
    _ => _dayOfMonthOrLast(
      from.year,
      from.month +
          (recurrence == ErrandRecurrence.yearly ? 12 : 1) * periods,
      anchor,
    ),
  };

  var periods = 1;
  var next = step(periods);
  while (notBefore != null && next.isBefore(notBefore)) {
    next = step(++periods);
  }
  return formatApiDate(next);
}

/// [day] of that month, or its last day if it is shorter. [month] may run
/// past December.
DateTime _dayOfMonthOrLast(int year, int month, int day) {
  final last = DateTime.utc(year, month + 1, 0).day;
  return DateTime.utc(year, month, day > last ? last : day);
}
