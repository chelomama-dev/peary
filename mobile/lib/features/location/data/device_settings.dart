import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config.dart';

/// Brands whose system stops background work unless the user exempts the app,
/// with screens Peary knows how to open (ADR 0011: the family uses Xiaomi and
/// Poco).
enum DeviceBrand {
  /// Xiaomi, Redmi and Poco (MIUI / HyperOS).
  xiaomi,
  other,
}

/// The screen that actually opened.
enum SettingsScreen {
  /// MIUI's "Inicio automático" list.
  autostart,

  /// MIUI's battery saver for Peary.
  batterySaver,

  /// Peary's page in the system settings, the fallback.
  appDetails,

  /// Nothing could be opened.
  none,
}

/// Opens the settings screens that keep the background task alive, without
/// `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (a restricted permission in Play).
abstract interface class DeviceSettings {
  /// Known after [detectBrand]; [DeviceBrand.other] before.
  DeviceBrand get brand;

  Future<DeviceBrand> detectBrand();

  /// "Inicio automático" on Xiaomi; Peary's settings page elsewhere.
  Future<SettingsScreen> openAutostart();

  /// Peary's battery saver on Xiaomi; Peary's settings page elsewhere, where
  /// "Batería" is one tap away.
  Future<SettingsScreen> openBatterySaver();
}

/// The other end is `MainActivity.kt`.
class ChannelDeviceSettings implements DeviceSettings {
  ChannelDeviceSettings();

  static const _channel = MethodChannel('dev.chelomama.peary/device_settings');

  @override
  DeviceBrand brand = DeviceBrand.other;

  @override
  Future<DeviceBrand> detectBrand() async {
    try {
      final name = await _channel.invokeMethod<String>('brand');
      brand = brandFromName(name);
    } on Object catch (error) {
      debugPrint('Brand unknown: ${error.runtimeType}');
    }
    return brand;
  }

  @override
  Future<SettingsScreen> openAutostart() => _open('openAutostart');

  @override
  Future<SettingsScreen> openBatterySaver() => _open('openBatterySaver');

  Future<SettingsScreen> _open(String method) async {
    try {
      final opened = await _channel.invokeMethod<String>(method);
      return SettingsScreen.values.firstWhere(
        (screen) => screen.name == opened,
        orElse: () => SettingsScreen.none,
      );
    } on Object catch (error) {
      debugPrint('Settings not opened: ${error.runtimeType}');
      return SettingsScreen.none;
    }
  }
}

/// `Build.MANUFACTURER` and `Build.BRAND`, joined by the native side.
@visibleForTesting
DeviceBrand brandFromName(String? name) {
  final lower = name?.toLowerCase() ?? '';
  const xiaomi = ['xiaomi', 'redmi', 'poco'];
  return xiaomi.any(lower.contains) ? DeviceBrand.xiaomi : DeviceBrand.other;
}

class DemoDeviceSettings implements DeviceSettings {
  @override
  DeviceBrand get brand => DeviceBrand.other;

  @override
  Future<DeviceBrand> detectBrand() async => brand;

  @override
  Future<SettingsScreen> openAutostart() async => SettingsScreen.none;

  @override
  Future<SettingsScreen> openBatterySaver() async => SettingsScreen.none;
}

final deviceSettingsProvider = Provider<DeviceSettings>((ref) {
  if (ref.watch(appConfigProvider).demoMode) return DemoDeviceSettings();
  return ChannelDeviceSettings();
});
