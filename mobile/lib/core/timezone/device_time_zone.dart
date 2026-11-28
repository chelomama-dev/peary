import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

const String kFallbackTimeZone = 'UTC';

/// Reads the device's current IANA time zone identifier (e.g. `Europe/Madrid`).
abstract interface class DeviceTimeZoneReader {
  Future<String> getLocalTimeZone();
}

/// Default implementation backed by `flutter_timezone`, with a safe UTC
/// fallback when platform channels are unavailable (e.g. in tests).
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
      return trimmed.isEmpty ? kFallbackTimeZone : trimmed;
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
