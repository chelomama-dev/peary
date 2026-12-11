import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/features/location/data/device_location.dart';
import 'package:peary/features/location/data/location_reporter.dart';

import '../../../support/fake_location.dart';

void main() {
  final now = DateTime.utc(2026, 12, 11, 18);

  late FakeDeviceLocation device;
  late FakeLocationRepository repository;
  late FakeLocationTaskScheduler scheduler;

  LocationReporter reporter({required bool inBackground}) => LocationReporter(
    device: device,
    repository: repository,
    scheduler: scheduler,
    inBackground: inBackground,
    now: () => now,
  );

  setUp(() {
    device = FakeDeviceLocation(current: LocationAccess.always);
    repository = FakeLocationRepository();
    scheduler = FakeLocationTaskScheduler();
  });

  group('decisions', () {
    test(
      'the background needs "always"; the app is fine with "while in use"',
      () {
        expect(
          canReadLocation(LocationAccess.always, inBackground: true),
          isTrue,
        );
        expect(
          canReadLocation(LocationAccess.whileInUse, inBackground: true),
          isFalse,
        );
        expect(
          canReadLocation(LocationAccess.whileInUse, inBackground: false),
          isTrue,
        );
        expect(
          canReadLocation(LocationAccess.denied, inBackground: false),
          isFalse,
        );
        expect(
          canReadLocation(LocationAccess.deniedForever, inBackground: false),
          isFalse,
        );
      },
    );

    test('only a locationRequest push is one', () {
      expect(isLocationRequest({'type': 'locationRequest'}), isTrue);
      expect(
        isLocationRequest({
          'type': 'errandAssigned',
          'groupId': 'g',
          'errandId': 'e',
        }),
        isFalse,
      );
      expect(isLocationRequest({}), isFalse);
    });

    test('a fix from the future is sent as now', () {
      expect(clampCapturedAt(now.add(const Duration(minutes: 3)), now), now);
      final earlier = now.subtract(const Duration(minutes: 3));
      expect(clampCapturedAt(earlier, now), earlier);
    });

    test('the task runs while I share with some group, with "always"', () {
      bool run(bool shares, LocationAccess access) => shouldRunBackgroundTask(
        sharesWithAnyGroup: shares,
        access: access,
      );
      expect(run(true, LocationAccess.always), isTrue);
      expect(run(true, LocationAccess.whileInUse), isFalse);
      expect(run(true, LocationAccess.denied), isFalse);
      expect(run(false, LocationAccess.always), isFalse);
    });
  });

  group('LocationReporter', () {
    test('I share: one fix, one PUT, the task stays', () async {
      final outcome = await reporter(inBackground: true).report();
      expect(outcome, ReportOutcome.sent);
      expect(device.calls.where((c) => c == 'currentFix'), hasLength(1));
      expect(repository.sent.single.latitude, 40.4168);
      expect(scheduler.calls, isEmpty);
    });

    test('sharing: false cancels the task', () async {
      repository.sharing = false;
      final outcome = await reporter(inBackground: true).report();
      expect(outcome, ReportOutcome.stoppedSharing);
      expect(scheduler.calls, ['stop']);
    });

    test('no background permission: skipped, nothing read or sent', () async {
      device.current = LocationAccess.whileInUse;
      final outcome = await reporter(inBackground: true).report();
      expect(outcome, ReportOutcome.noPermission);
      expect(device.calls, ['access']);
      expect(repository.calls, isEmpty);
      expect(scheduler.calls, isEmpty);
    });

    test('with the app open, "while in use" is enough', () async {
      device.current = LocationAccess.whileInUse;
      final outcome = await reporter(inBackground: false).report();
      expect(outcome, ReportOutcome.sent);
    });

    test('location turned off: skipped', () async {
      device.serviceEnabled = false;
      expect(
        await reporter(inBackground: true).report(),
        ReportOutcome.locationOff,
      );
      expect(repository.calls, isEmpty);
    });

    test('no fix, or the fix fails: nothing sent', () async {
      device.fix = null;
      expect(await reporter(inBackground: true).report(), ReportOutcome.noFix);
      device.fixError = Exception('gps');
      expect(await reporter(inBackground: true).report(), ReportOutcome.noFix);
      expect(repository.calls, isEmpty);
    });

    test('a 401 is "not signed in", other errors keep the task', () async {
      repository.sendError = const ApiException(statusCode: 401, message: 'No');
      expect(
        await reporter(inBackground: true).report(),
        ReportOutcome.notSignedIn,
      );
      repository.sendError = const ApiException(message: 'Sin red');
      expect(await reporter(inBackground: true).report(), ReportOutcome.failed);
      expect(scheduler.calls, isEmpty);
    });

    test('a future capturedAt is sent as now', () async {
      device.fix = PositionFix(
        latitude: 40.4,
        longitude: -3.7,
        accuracy: 10,
        capturedAt: now.add(const Duration(minutes: 10)),
      );
      await reporter(inBackground: false).report();
      expect(repository.sent.single.capturedAt, now);
    });

    test('two calls at once send once', () async {
      final r = reporter(inBackground: false);
      final results = await Future.wait([r.report(), r.report()]);
      expect(results, [ReportOutcome.sent, ReportOutcome.sent]);
      expect(repository.sent, hasLength(1));
    });
  });
}
