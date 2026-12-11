import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../groups/data/groups_repository.dart';
import '../../me/data/me_repository.dart';
import 'device_location.dart';
import 'location_dtos.dart';
import 'location_reporter.dart';
import 'location_repository.dart';
import 'location_task_scheduler.dart';

/// Sends my position from the app (not the background).
final locationReporterProvider = Provider<LocationReporter>((ref) {
  return LocationReporter(
    device: ref.watch(deviceLocationProvider),
    repository: ref.watch(locationRepositoryProvider),
    scheduler: ref.watch(locationTaskSchedulerProvider),
    inBackground: false,
  );
});

/// How long after asking for fresh positions the map reads them again: the
/// phones answer the push in a few seconds (docs/api.md, "Ask for fresh
/// locations").
final locationRefreshDelayProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 6),
);

/// Signing out: the task stops and my position is deleted, while the token
/// still works. Best effort and bounded, so signing out also works offline.
class LocationSignOut {
  LocationSignOut(this._ref, {this.timeout = const Duration(seconds: 5)});

  final Ref _ref;
  final Duration timeout;

  Future<void> run() async {
    await _ref.read(locationTaskSchedulerProvider).stop();
    // Nothing is stored for somebody who shares with no group (the API
    // deletes it with the last one), so only then is there a call to make.
    // Not knowing, it is made. Never loaded here: that would be a call too.
    final me = _ref.read(meProvider.exists) ? _ref.read(meProvider).value : null;
    if (me != null && !me.sharesLocationAnywhere) return;
    try {
      await _ref
          .read(locationRepositoryProvider)
          .deleteMyLocation()
          .timeout(timeout);
    } on Object catch (error) {
      // The API deletes it anyway 24 hours after the last update.
      debugPrint('Location not deleted: ${error.runtimeType}');
    }
  }
}

final locationSignOutProvider = Provider<LocationSignOut>(LocationSignOut.new);

/// The last positions in the current group, for the map.
class GroupLocationsNotifier extends AsyncNotifier<GroupLocations?> {
  Timer? _reread;

  @override
  FutureOr<GroupLocations?> build() {
    ref.onDispose(() => _reread?.cancel());
    final groupId = ref.watch(currentGroupIdProvider);
    if (groupId == null) return null;
    return ref.watch(locationRepositoryProvider).getGroupLocations(groupId);
  }

  /// Opening the map and "Actualizar ahora": sends my own position if I
  /// share and, at the same time, asks the others' phones for theirs (my
  /// fix can take up to 20 s; theirs shouldn't wait for it). Then reads what
  /// there is now and again a few seconds later. Returns the error of the
  /// read, if any.
  Future<Object?> refreshNow() async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) return null;
    final repository = ref.read(locationRepositoryProvider);
    final me = ref.read(meProvider).value;
    await Future.wait([
      if (me?.sharesLocationAnywhere ?? false)
        ref.read(locationReporterProvider).report(),
      _requestFresh(repository, groupId),
    ]);
    if (!ref.mounted) return null;
    final error = await reload();
    _reread?.cancel();
    _reread = Timer(ref.read(locationRefreshDelayProvider), () {
      if (ref.mounted) unawaited(reload());
    });
    return error;
  }

  Future<void> _requestFresh(
    LocationRepository repository,
    String groupId,
  ) async {
    try {
      await repository.requestFreshLocations(groupId);
    } on Object catch (error) {
      // The map still shows what there is.
      debugPrint('Fresh locations not requested: ${error.runtimeType}');
    }
  }

  /// Reads the positions again, keeping the ones shown while it does.
  Future<Object?> reload() async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) return null;
    if (state.hasError && !state.hasValue) state = const AsyncLoading();
    final next = await AsyncValue.guard(
      () => ref.read(locationRepositoryProvider).getGroupLocations(groupId),
    );
    if (!ref.mounted || ref.read(currentGroupIdProvider) != groupId) {
      return null;
    }
    if (next.hasError && state.hasValue) {
      // Keeps showing the last positions; the caller says it failed.
      return next.error;
    }
    state = next;
    return next.hasError ? next.error : null;
  }
}

final groupLocationsProvider =
    AsyncNotifierProvider<GroupLocationsNotifier, GroupLocations?>(
  GroupLocationsNotifier.new,
);
