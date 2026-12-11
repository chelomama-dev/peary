import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/formatting/date_formatting.dart';

void main() {
  setUpAll(initializeAppTimeZones);

  group('todayInTimeZone', () {
    test('handles spring-forward DST transition in Europe/Madrid', () {
      // Europe/Madrid springs forward on Sunday 2026-03-29 at 01:00 UTC
      // (02:00 CET UTC+1 -> 03:00 CEST UTC+2).
      // Before transition: 2026-03-28T23:30Z is 2026-03-29 00:30 CET.
      expect(
        todayInTimeZone(
          'Europe/Madrid',
          now: DateTime.utc(2026, 3, 28, 23, 30),
        ),
        DateTime(2026, 3, 29),
      );

      // After transition (UTC+2): 2026-03-29T22:30Z is already 2026-03-30 00:30
      // CEST (it would still be 2026-03-29 23:30 under UTC+1).
      expect(
        todayInTimeZone(
          'Europe/Madrid',
          now: DateTime.utc(2026, 3, 29, 22, 30),
        ),
        DateTime(2026, 3, 30),
      );
    });

    test('handles fall-back DST transition in Europe/Madrid', () {
      // Europe/Madrid falls back on Sunday 2026-10-25 at 01:00 UTC
      // (03:00 CEST UTC+2 -> 02:00 CET UTC+1).
      // Before transition (UTC+2): 2026-10-24T22:30Z is 2026-10-25 00:30 CEST.
      expect(
        todayInTimeZone(
          'Europe/Madrid',
          now: DateTime.utc(2026, 10, 24, 22, 30),
        ),
        DateTime(2026, 10, 25),
      );

      // After transition (UTC+1): 2026-10-25T22:30Z is still 2026-10-25 23:30
      // CET (it would already be 2026-10-26 00:30 under UTC+2).
      expect(
        todayInTimeZone(
          'Europe/Madrid',
          now: DateTime.utc(2026, 10, 25, 22, 30),
        ),
        DateTime(2026, 10, 25),
      );

      // One hour later: 2026-10-25T23:30Z is 2026-10-26 00:30 CET.
      expect(
        todayInTimeZone(
          'Europe/Madrid',
          now: DateTime.utc(2026, 10, 25, 23, 30),
        ),
        DateTime(2026, 10, 26),
      );
    });

    test('falls back to device local date for an unknown zone name', () {
      final instant = DateTime.utc(2026, 6, 15, 12, 0);
      final expectedLocal = instant.toLocal();

      expect(
        todayInTimeZone('Invalid/Unknown_Zone', now: instant),
        DateTime(expectedLocal.year, expectedLocal.month, expectedLocal.day),
      );
    });
  });

  group('durationUntilNextMidnight', () {
    test('accounts for 23-hour spring-forward and 25-hour fall-back days', () {
      // 2026-03-29 00:00 CET (2026-03-28T23:00Z) -> 2026-03-30 00:00 CEST is 23h.
      expect(
        durationUntilNextMidnight(
          'Europe/Madrid',
          now: DateTime.utc(2026, 3, 28, 23, 0),
        ),
        const Duration(hours: 23),
      );

      // 2026-10-25 00:00 CEST (2026-10-24T22:00Z) -> 2026-10-26 00:00 CET is 25h.
      expect(
        durationUntilNextMidnight(
          'Europe/Madrid',
          now: DateTime.utc(2026, 10, 24, 22, 0),
        ),
        const Duration(hours: 25),
      );
    });

    test('falls back to local midnight for unknown zone name', () {
      final instant = DateTime(2026, 6, 15, 23, 15);
      expect(
        durationUntilNextMidnight('Invalid/Unknown_Zone', now: instant),
        const Duration(minutes: 45),
      );
    });
  });

  group('nowInTimeZone', () {
    test('reads the wall clock on both sides of a DST change', () {
      // Madrid leaves summer time on 25 October 2026 at 01:00 UTC, so 02:30
      // happens twice.
      final summer = nowInTimeZone(
        'Europe/Madrid',
        now: DateTime.utc(2026, 10, 25, 0, 30),
      );
      final winter = nowInTimeZone(
        'Europe/Madrid',
        now: DateTime.utc(2026, 10, 25, 1, 30),
      );
      expect(summer, DateTime(2026, 10, 25, 2, 30));
      expect(winter, DateTime(2026, 10, 25, 2, 30));
    });

    test('is the wall time of the zone', () {
      final now = nowInTimeZone(
        'Europe/Madrid',
        now: DateTime.utc(2026, 12, 11, 9, 41),
      );
      expect(now, DateTime(2026, 12, 11, 10, 41));
    });

    test('falls back to the device time for an unknown zone', () {
      final instant = DateTime.utc(2026, 12, 11, 9, 41);
      expect(nowInTimeZone('Invalid/Zone', now: instant), instant.toLocal());
    });
  });
}
