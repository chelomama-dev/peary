import 'dart:async';

import 'package:peary/features/location/data/device_location.dart';
import 'package:peary/features/location/data/device_settings.dart';
import 'package:peary/features/location/data/location_dtos.dart';
import 'package:peary/features/location/data/location_repository.dart';
import 'package:peary/features/location/data/location_task_scheduler.dart';

/// A phone whose permissions and position the test decides. Made-up place.
class FakeDeviceLocation implements DeviceLocation {
  FakeDeviceLocation({
    this.current = LocationAccess.denied,
    this.afterForeground = LocationAccess.whileInUse,
    this.afterBackground = LocationAccess.always,
  });

  LocationAccess current;
  LocationAccess afterForeground;
  LocationAccess afterBackground;
  bool serviceEnabled = true;
  Object? fixError;

  /// While set, a fix waits for it (the GPS takes its time).
  Completer<void>? fixGate;
  PositionFix? fix = PositionFix(
    latitude: 40.4168,
    longitude: -3.7038,
    accuracy: 18.5,
    capturedAt: DateTime.utc(2026, 12, 11, 17, 46),
  );

  /// Every call, in order, to check the steps of a flow.
  final calls = <String>[];

  @override
  Future<LocationAccess> access() async {
    calls.add('access');
    return current;
  }

  @override
  Future<LocationAccess> requestForeground() async {
    calls.add('requestForeground');
    return current = afterForeground;
  }

  @override
  Future<LocationAccess> requestBackground() async {
    calls.add('requestBackground');
    return current = afterBackground;
  }

  @override
  Future<void> openAppSettings() async => calls.add('openAppSettings');

  @override
  Future<bool> isServiceEnabled() async => serviceEnabled;

  @override
  Future<PositionFix?> currentFix({required Duration timeLimit}) async {
    calls.add('currentFix');
    await fixGate?.future;
    if (fixError case final error?) throw error;
    return fix;
  }
}

class FakeLocationTaskScheduler implements LocationTaskScheduler {
  final calls = <String>[];
  bool get running => calls.isNotEmpty && calls.last == 'start';

  @override
  Future<void> start() async => calls.add('start');

  @override
  Future<void> stop() async => calls.add('stop');
}

class FakeLocationRepository implements LocationRepository {
  final sent = <MyLocationRequest>[];
  final calls = <String>[];
  bool sharing = true;

  /// Runs on each PUT, before it answers.
  void Function()? onSend;
  Object? sendError;
  Object? getError;
  Completer<void>? getGate;
  GroupLocations locations = const GroupLocations(members: []);

  @override
  Future<bool> sendMyLocation(MyLocationRequest request) async {
    calls.add('put');
    onSend?.call();
    if (sendError case final error?) throw error;
    sent.add(request);
    return sharing;
  }

  @override
  Future<void> deleteMyLocation() async => calls.add('delete');

  @override
  Future<GroupLocations> getGroupLocations(String groupId) async {
    calls.add('get $groupId');
    await getGate?.future;
    if (getError case final error?) throw error;
    return locations;
  }

  @override
  Future<void> requestFreshLocations(String groupId) async =>
      calls.add('refresh $groupId');
}

class FakeDeviceSettings implements DeviceSettings {
  FakeDeviceSettings({this.brand = DeviceBrand.xiaomi});

  @override
  final DeviceBrand brand;
  final calls = <String>[];

  @override
  Future<DeviceBrand> detectBrand() async => brand;

  @override
  Future<SettingsScreen> openAutostart() async {
    calls.add('autostart');
    return SettingsScreen.autostart;
  }

  @override
  Future<SettingsScreen> openBatterySaver() async {
    calls.add('battery');
    return SettingsScreen.batterySaver;
  }
}
