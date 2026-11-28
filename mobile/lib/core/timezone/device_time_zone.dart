import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

const String kFallbackTimeZone = 'UTC';

/// Matches `UTC` or slash-separated IANA `Area/Location` (and
/// `Area/SubArea/Location`) identifiers such as `Europe/Madrid` or
/// `America/Argentina/Buenos_Aires`, rejecting offset IDs like `GMT+01:00`.
final RegExp _ianaTimeZonePattern = RegExp(
  r'^(?:UTC|[A-Za-z][A-Za-z0-9_+-]*(?:/[A-Za-z0-9_+-]+){1,2})$',
);

/// Returns whether [value] looks like a valid IANA time zone identifier.
bool isValidIanaTimeZone(String value) {
  if (value == 'Etc/Unknown') return false;
  return _ianaTimeZonePattern.hasMatch(value);
}

/// Reads the device's current IANA time zone identifier (e.g. `Europe/Madrid`).
abstract interface class DeviceTimeZoneReader {
  Future<String> getLocalTimeZone();
}

/// Default implementation backed by `flutter_timezone`, with a safe UTC
/// fallback when platform channels are unavailable or return a non-IANA ID.
class PlatformDeviceTimeZoneReader implements DeviceTimeZoneReader {
  const PlatformDeviceTimeZoneReader({
    this.readTimeZone,
  });

  final Future<String> Function()? readTimeZone;

  @override
  Future<String> getLocalTimeZone() async {
    try {
      final raw = readTimeZone != null
          ? await readTimeZone!()
          : (await FlutterTimezone.getLocalTimezone()).identifier;
      final trimmed = raw.trim();
      return isValidIanaTimeZone(trimmed) ? trimmed : kFallbackTimeZone;
    } on MissingPluginException {
      return kFallbackTimeZone;
    } on PlatformException {
      return kFallbackTimeZone;
    }
  }
}

final deviceTimeZoneReaderProvider = Provider<DeviceTimeZoneReader>((ref) {
  return const PlatformDeviceTimeZoneReader();
});
