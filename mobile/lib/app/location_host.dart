import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api/api_client.dart';
import '../core/auth/auth_state.dart';
import '../features/location/data/location_providers.dart';
import '../features/location/data/location_reporter.dart';
import '../features/location/data/location_task_scheduler.dart';
import '../features/me/data/me_dtos.dart';
import '../features/me/data/me_repository.dart';

/// Keeps location sharing in step with `GET /api/me` (ADR 0011): the
/// background task runs while I share with at least one group, and my
/// position is sent when the app opens or comes back.
class LocationHost extends ConsumerStatefulWidget {
  const LocationHost({
    super.key,
    required this.child,
    this.minReportInterval = const Duration(minutes: 2),
  });

  final Widget child;

  /// `/api/me` loads several times in a row: one report covers them.
  final Duration minReportInterval;

  @override
  ConsumerState<LocationHost> createState() => _LocationHostState();
}

class _LocationHostState extends ConsumerState<LocationHost> {
  ProviderSubscription<AsyncValue<MeResponse>>? _meSubscription;

  /// What the task was last set to in this session, `null` if not yet.
  bool? _taskRunning;
  DateTime? _lastReport;

  @override
  void initState() {
    super.initState();
    ref.listenManual(authStateProvider, _onAuth, fireImmediately: true);
  }

  @override
  void dispose() {
    _meSubscription?.close();
    super.dispose();
  }

  void _onAuth(AsyncValue<AuthState>? previous, AsyncValue<AuthState> next) {
    if (next.value?.status == AuthStatus.signedIn) {
      // Only now: listening while signed out would call /api/me.
      _meSubscription ??= ref.listenManual(
        meProvider,
        (_, me) => _onMe(me),
        fireImmediately: true,
      );
      return;
    }
    _meSubscription?.close();
    _meSubscription = null;
    _taskRunning = null;
    _lastReport = null;
  }

  void _onMe(AsyncValue<MeResponse> me) {
    final value = me.value;
    if (me.isLoading || me.hasError || value == null) return;
    // The account is being deleted: nothing may be sent.
    if (ref.read(apiGateProvider).isClosed) return;
    final sharing = shouldRunBackgroundTask(
      sharesWithAnyGroup: value.sharesLocationAnywhere,
    );
    if (_taskRunning != sharing) {
      _taskRunning = sharing;
      final scheduler = ref.read(locationTaskSchedulerProvider);
      unawaited(sharing ? scheduler.start() : scheduler.stop());
    }
    if (sharing) _reportSoon();
  }

  void _reportSoon() {
    final now = DateTime.now();
    final last = _lastReport;
    if (last != null && now.difference(last) < widget.minReportInterval) {
      return;
    }
    _lastReport = now;
    unawaited(_report());
  }

  Future<void> _report() async {
    final outcome = await ref.read(locationReporterProvider).report();
    if (!mounted || outcome != ReportOutcome.stoppedSharing) return;
    // Turned off elsewhere (another phone, removed from the group).
    _taskRunning = false;
    unawaited(ref.read(meProvider.notifier).refresh());
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
