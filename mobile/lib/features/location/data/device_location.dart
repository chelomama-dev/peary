import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/config.dart';

/// How far the user lets Peary read the location.
enum LocationAccess {
  /// Not allowed yet; asking again may show the system dialog.
  denied,

  /// Refused for good: only the app's settings can change it.
  deniedForever,

  /// "Mientras se usa la app": shares only while Peary is open.
  whileInUse,

  /// "Permitir todo el tiempo": also from the background.
  always;

  bool get allowsForeground => this == whileInUse || this == always;
}

/// One reading of where the phone is.
@immutable
class PositionFix {
  const PositionFix({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.capturedAt,
  });

  final double latitude;
  final double longitude;

  /// Metres.
  final double accuracy;
  final DateTime capturedAt;
}

/// The phone's location and its permissions, behind an interface so the
/// engine (geolocator today) can change and tests can fake it (ADR 0011).
abstract interface class DeviceLocation {
  Future<LocationAccess> access();

  /// Shows the system dialog for "Mientras se usa la app".
  Future<LocationAccess> requestForeground();

  /// Asks for "Permitir todo el tiempo". On Android 11+ the system opens the
  /// app's location settings page instead of a dialog.
  Future<LocationAccess> requestBackground();

  /// The app's settings page, where the user can change the permission.
  Future<void> openAppSettings();

  Future<bool> isServiceEnabled();

  /// One fix, never continuous updates: waits up to [timeLimit] and falls back
  /// to the last known position. `null` if there is none.
  Future<PositionFix?> currentFix({required Duration timeLimit});
}

class GeolocatorDeviceLocation implements DeviceLocation {
  const GeolocatorDeviceLocation();

  @override
  Future<LocationAccess> access() async =>
      _map(await Geolocator.checkPermission());

  @override
  Future<LocationAccess> requestForeground() async {
    final current = await Geolocator.checkPermission();
    if (current == LocationPermission.whileInUse ||
        current == LocationPermission.always) {
      return _map(current);
    }
    return _map(await Geolocator.requestPermission());
  }

  @override
  Future<LocationAccess> requestBackground() async {
    final current = await Geolocator.checkPermission();
    if (current != LocationPermission.whileInUse) return _map(current);
    // With the foreground permission granted and ACCESS_BACKGROUND_LOCATION in
    // the manifest, geolocator asks for the background one.
    return _map(await Geolocator.requestPermission());
  }

  @override
  Future<void> openAppSettings() async {
    await Geolocator.openAppSettings();
  }

  @override
  Future<bool> isServiceEnabled() => Geolocator.isLocationServiceEnabled();

  @override
  Future<PositionFix?> currentFix({required Duration timeLimit}) async {
    Position? position;
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeLimit,
        ),
      );
    } on TimeoutException {
      position = await Geolocator.getLastKnownPosition();
    }
    if (position == null) return null;
    return PositionFix(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
      capturedAt: position.timestamp.toUtc(),
    );
  }

  static LocationAccess _map(LocationPermission permission) =>
      switch (permission) {
        LocationPermission.always => LocationAccess.always,
        LocationPermission.whileInUse => LocationAccess.whileInUse,
        LocationPermission.deniedForever => LocationAccess.deniedForever,
        LocationPermission.denied ||
        LocationPermission.unableToDetermine =>
          LocationAccess.denied,
      };
}

/// Demo mode: everything is allowed and the phone is always at the same
/// made-up place (the contract's example).
class DemoDeviceLocation implements DeviceLocation {
  DemoDeviceLocation({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  @override
  Future<LocationAccess> access() async => LocationAccess.always;

  @override
  Future<LocationAccess> requestForeground() async => LocationAccess.always;

  @override
  Future<LocationAccess> requestBackground() async => LocationAccess.always;

  @override
  Future<void> openAppSettings() async {}

  @override
  Future<bool> isServiceEnabled() async => true;

  @override
  Future<PositionFix?> currentFix({required Duration timeLimit}) async =>
      PositionFix(
        latitude: 40.4168,
        longitude: -3.7038,
        accuracy: 18.5,
        capturedAt: _clock().toUtc(),
      );
}

final deviceLocationProvider = Provider<DeviceLocation>((ref) {
  if (ref.watch(appConfigProvider).demoMode) return DemoDeviceLocation();
  return const GeolocatorDeviceLocation();
});

/// The location permission there is now, for what the screens show. Read it
/// again (invalidate it) when it may have changed: back from Settings.
final locationAccessProvider = FutureProvider.autoDispose<LocationAccess>(
  (ref) => ref.watch(deviceLocationProvider).access(),
);
