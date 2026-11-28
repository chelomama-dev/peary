import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/timezone/device_time_zone.dart';

void main() {
  group('PlatformDeviceTimeZoneReader', () {
    test('returns trimmed IANA time zone when available', () async {
      for (final raw in [
        '  Europe/Madrid  ',
        'UTC',
        'America/Argentina/Buenos_Aires',
        'America/Port-au-Prince',
        'Etc/GMT+2',
      ]) {
        final reader = PlatformDeviceTimeZoneReader(
          readTimeZone: () async => raw,
        );
        expect(await reader.getLocalTimeZone(), raw.trim());
      }
    });

    test('falls back to UTC for empty or non-IANA time zone IDs', () async {
      for (final raw in [
        '   ',
        'GMT+01:00',
        'GMT-05:00',
        'UTC+02:00',
        'CET',
        'GMT',
        'Etc/Unknown',
        'Europe/',
        '/Madrid',
        'Europe/Mad rid',
      ]) {
        final reader = PlatformDeviceTimeZoneReader(
          readTimeZone: () async => raw,
        );
        expect(
          await reader.getLocalTimeZone(),
          kFallbackTimeZone,
          reason: 'Expected "$raw" to fall back to UTC',
        );
      }
    });

    test('falls back to UTC when platform plugin is missing or fails', () async {
      final missingReader = PlatformDeviceTimeZoneReader(
        readTimeZone: () async => throw MissingPluginException(),
      );
      expect(await missingReader.getLocalTimeZone(), kFallbackTimeZone);

      final platformReader = PlatformDeviceTimeZoneReader(
        readTimeZone: () async => throw PlatformException(code: 'ERR'),
      );
      expect(await platformReader.getLocalTimeZone(), kFallbackTimeZone);
    });
  });
}
