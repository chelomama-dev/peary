import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workmanager/workmanager.dart';

/// The periodic background task that sends my position (ADR 0011). It runs
/// only while `GET /api/me` says I share with at least one group.
abstract interface class LocationTaskScheduler {
  /// Registers the task, keeping the one already registered.
  Future<void> start();

  /// Cancels it. Doing so when there is none is fine.
  Future<void> stop();
}

/// No background task: demo mode, tests and platforms without WorkManager.
class NoopLocationTaskScheduler implements LocationTaskScheduler {
  const NoopLocationTaskScheduler();

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}
}

/// Android's WorkManager, every 15 minutes (its minimum) with a network.
///
/// Never throws: the next `/api/me` load tries again.
class WorkmanagerLocationTaskScheduler implements LocationTaskScheduler {
  WorkmanagerLocationTaskScheduler({
    required this.callbackDispatcher,
    Workmanager? workmanager,
    this.initializeFirst = true,
  }) : _workmanager = workmanager ?? Workmanager();

  static const uniqueName = 'peary-location';
  static const taskName = 'sendMyLocation';

  /// The top-level function WorkManager starts in the background isolate.
  final Function callbackDispatcher;

  /// In the background isolate WorkManager is already set up: only the app
  /// initializes it.
  final bool initializeFirst;

  final Workmanager _workmanager;
  Future<void>? _initialized;

  Future<void> _ensureInitialized() {
    if (!initializeFirst) return Future.value();
    return _initialized ??= _workmanager
        .initialize(callbackDispatcher)
        .catchError((Object error) {
      _initialized = null;
      throw error;
    });
  }

  @override
  Future<void> start() async {
    try {
      await _ensureInitialized();
      await _workmanager.registerPeriodicTask(
        uniqueName,
        taskName,
        frequency: const Duration(minutes: 15),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        constraints: Constraints(networkType: NetworkType.connected),
      );
    } on Object catch (error) {
      debugPrint('Location task not registered: ${error.runtimeType}');
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _ensureInitialized();
      await _workmanager.cancelByUniqueName(uniqueName);
    } on Object catch (error) {
      debugPrint('Location task not cancelled: ${error.runtimeType}');
    }
  }
}

/// Off unless `main` sets up WorkManager (Android, not demo).
final locationTaskSchedulerProvider = Provider<LocationTaskScheduler>(
  (ref) => const NoopLocationTaskScheduler(),
);
