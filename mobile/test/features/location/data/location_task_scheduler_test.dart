import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/location/data/location_task_scheduler.dart';
import 'package:workmanager/workmanager.dart';

/// WorkManager's Dart side, recording what it is asked.
class _Workmanager implements Workmanager {
  final calls = <String>[];
  Object? error;
  Object? initializeError;
  ExistingPeriodicWorkPolicy? policy;
  Constraints? constraints;
  Duration? frequency;
  ForegroundServiceConfig? foregroundServiceConfig;

  @override
  Future<void> initialize(
    Function callbackDispatcher, {
    bool isInDebugMode = false,
  }) async {
    calls.add('initialize');
    if (initializeError case final e?) throw e;
  }

  @override
  Future<void> registerPeriodicTask(
    String uniqueName,
    String taskName, {
    Duration? frequency,
    Duration? flexInterval,
    Map<String, dynamic>? inputData,
    Duration? initialDelay,
    Constraints? constraints,
    ExistingPeriodicWorkPolicy? existingWorkPolicy,
    BackoffPolicy? backoffPolicy,
    Duration? backoffPolicyDelay,
    String? tag,
    ForegroundServiceConfig? foregroundServiceConfig,
  }) async {
    calls.add('register $uniqueName $taskName');
    this.frequency = frequency;
    this.constraints = constraints;
    policy = existingWorkPolicy;
    this.foregroundServiceConfig = foregroundServiceConfig;
    if (error case final e?) throw e;
  }

  @override
  Future<void> cancelByUniqueName(String uniqueName) async {
    calls.add('cancel $uniqueName');
    if (error case final e?) throw e;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void _dispatcher() {}

void main() {
  late _Workmanager workmanager;

  WorkmanagerLocationTaskScheduler scheduler({bool initializeFirst = true}) =>
      WorkmanagerLocationTaskScheduler(
        callbackDispatcher: _dispatcher,
        workmanager: workmanager,
        initializeFirst: initializeFirst,
      );

  setUp(() => workmanager = _Workmanager());

  test('every 15 minutes with a network, keeping the one registered',
      () async {
    await scheduler().start();

    expect(workmanager.calls, [
      'initialize',
      'register peary-location sendMyLocation',
    ]);
    expect(workmanager.frequency, const Duration(minutes: 15));
    // Re-registering on every /api/me load must not restart its clock.
    expect(workmanager.policy, ExistingPeriodicWorkPolicy.keep);
    expect(workmanager.constraints?.networkType, NetworkType.connected);
    // No foreground service (ADR 0011).
    expect(workmanager.foregroundServiceConfig, isNull);
  });

  test('initializes once, and cancels by the same name', () async {
    final s = scheduler();
    await s.start();
    await s.stop();

    expect(workmanager.calls, [
      'initialize',
      'register peary-location sendMyLocation',
      'cancel peary-location',
    ]);
  });

  test('the background isolate does not initialize it again', () async {
    await scheduler(initializeFirst: false).stop();

    expect(workmanager.calls, ['cancel peary-location']);
  });

  test('never throws', () async {
    workmanager.error = Exception('platform');
    final s = scheduler();

    await expectLater(s.start(), completes);
    await expectLater(s.stop(), completes);
  });

  test('a failed initialization is tried again next time', () async {
    workmanager.initializeError = Exception('platform');
    final s = scheduler();
    await expectLater(s.start(), completes);
    expect(workmanager.calls, ['initialize']);

    workmanager.initializeError = null;
    await s.start();
    expect(workmanager.calls, [
      'initialize',
      'initialize',
      'register peary-location sendMyLocation',
    ]);
  });
}
