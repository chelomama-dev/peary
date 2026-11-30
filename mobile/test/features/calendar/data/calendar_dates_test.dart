import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/calendar/data/calendar_dates.dart';
import 'package:peary/features/calendar/data/calendar_formatting.dart';

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  group('MonthGrid', () {
    test('starts on the Monday on or before the 1st', () {
      // December 2026 starts on a Tuesday.
      final grid = MonthGrid(DateTime(2026, 12, 17));
      expect(grid.month, DateTime(2026, 12));
      expect(grid.first, DateTime(2026, 11, 30));
      expect(grid.first.weekday, DateTime.monday);
      expect(grid.leadingDays, 1);
      expect(grid.fromApi, '2026-11-30');
    });

    test('has no leading days when the 1st is a Monday', () {
      // February 2027 starts on a Monday.
      final grid = MonthGrid(DateTime(2027, 2));
      expect(grid.first, DateTime(2027, 2, 1));
      expect(grid.leadingDays, 0);
    });

    test('a month starting on Sunday has six leading days', () {
      // November 2026 starts on a Sunday.
      final grid = MonthGrid(DateTime(2026, 11));
      expect(grid.leadingDays, 6);
      expect(grid.first, DateTime(2026, 10, 26));
    });

    test('always shows 42 consecutive days with trailing days', () {
      for (var m = 1; m <= 24; m++) {
        final grid = MonthGrid(DateTime(2026, m));
        expect(grid.days, hasLength(42));
        for (var i = 1; i < grid.days.length; i++) {
          expect(daysBetween(grid.days[i - 1], grid.days[i]), 1);
          expect(grid.days[i].hour, 0);
        }
        expect(grid.days.where(grid.isInMonth),
            hasLength(DateTime(2026, m + 1, 0).day));
        expect(grid.last.weekday, DateTime.sunday);
      }
      expect(MonthGrid(DateTime(2026, 12)).toApi, '2027-01-10');
    });

    test('keeps whole days across daylight saving changes', () {
      // Europe switches on the last Sunday of March and of October.
      for (final month in [DateTime(2026, 3), DateTime(2026, 10)]) {
        final grid = MonthGrid(month);
        final dates = grid.days.map(formatApiDate).toSet();
        expect(dates, hasLength(42));
      }
      expect(addDays(DateTime(2026, 3, 28), 1), DateTime(2026, 3, 29));
      expect(addDays(DateTime(2026, 3, 29), 1), DateTime(2026, 3, 30));
      expect(daysBetween(DateTime(2026, 3, 1), DateTime(2026, 4, 1)), 31);
      expect(daysBetween(DateTime(2026, 10, 31), DateTime(2026, 10, 1)), -30);
    });
  });

  group('months', () {
    test('add and count months across years', () {
      expect(addMonths(DateTime(2026, 12), 1), DateTime(2027, 1));
      expect(addMonths(DateTime(2026, 1), -1), DateTime(2025, 12));
      expect(monthsBetween(DateTime(2026, 11, 29), DateTime(2027, 2, 1)), 3);
      expect(monthOf(DateTime(2026, 11, 29, 23)), DateTime(2026, 11));
    });

    test('titles and agenda dates are Spanish and capitalised', () {
      expect(formatMonthTitle(DateTime(2026, 12)), 'Diciembre de 2026');
      expect(formatAgendaDate(DateTime(2026, 12, 3)), 'Jueves, 3 de diciembre');
    });
  });
}
