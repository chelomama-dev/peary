import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/location/data/device_settings.dart';
import 'package:peary/features/location/data/location_formatting.dart';

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  final now = DateTime.utc(2026, 12, 11, 18);
  DateTime ago(Duration d) => now.subtract(d);

  test('the age of a position, in Spanish', () {
    expect(
      formatLocationAge(ago(const Duration(seconds: 20)), now),
      'ahora mismo',
    );
    expect(
      formatLocationAge(ago(const Duration(minutes: 12)), now),
      'hace 12 min',
    );
    expect(formatLocationAge(ago(const Duration(hours: 2)), now), 'hace 2 h');
    expect(
      formatLocationAge(ago(const Duration(hours: 2, minutes: 5)), now),
      'hace 2 h 5 min',
    );
    expect(
      formatLocationAge(ago(const Duration(hours: 25)), now),
      'hace más de un día',
    );
  });

  test('stale after an hour, not before', () {
    expect(isLocationStale(ago(const Duration(minutes: 59)), now), isFalse);
    expect(isLocationStale(ago(const Duration(minutes: 60)), now), isFalse);
    expect(isLocationStale(ago(const Duration(minutes: 61)), now), isTrue);
  });

  test('the accuracy, rounded', () {
    expect(formatAccuracy(18.5), '± 19 m');
    expect(formatAccuracy(65), '± 65 m');
    expect(formatAccuracy(1250), '± 1,3 km');
  });

  test('the time it was captured, on the phone clock', () {
    expect(formatLocationTime(now), startsWith('a las '));
  });

  test('Xiaomi, Redmi and Poco get the detailed steps', () {
    expect(brandFromName('Xiaomi POCO'), DeviceBrand.xiaomi);
    expect(brandFromName('Xiaomi Redmi'), DeviceBrand.xiaomi);
    expect(brandFromName('samsung samsung'), DeviceBrand.other);
    expect(brandFromName(null), DeviceBrand.other);
  });
}
