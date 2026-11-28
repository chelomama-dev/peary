import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/timezone/device_time_zone.dart';

void main() {
  group('PlatformDeviceTimeZoneReader', () {
    test('returns trimmed IANA time zone when available', () async {
      final reader = PlatformDeviceTimeZoneReader(
        readTimeZone: () async => '  Europe/Madrid  ',
      );

      expect(await reader.getLocalTimeZone(), 'Europe/Madrid');
    });

    test('falls back to UTC when time zone is empty', () async {
      final reader = PlatformDeviceTimeZoneReader(
        readTimeZone: () async => '   ',
      );

      expect(await reader.getLocalTimeZone(), kFallbackTimeZone);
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
