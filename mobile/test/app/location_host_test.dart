import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/app/app.dart';
import 'package:peary/core/auth/auth_state.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/location/data/device_location.dart';
import 'package:peary/features/location/data/location_repository.dart';
import 'package:peary/features/location/data/location_task_scheduler.dart';
import 'package:peary/features/me/data/me_repository.dart';

import '../support/fake_location.dart';

/// The app in demo mode, with the location side faked.
class _App {
  final store = DemoStore(now: DateTime(2026, 11, 28, 12));
  final location = FakeLocationRepository();
  final device = FakeDeviceLocation(current: LocationAccess.always);
  final scheduler = FakeLocationTaskScheduler();
  late ProviderContainer container;

  void shareIn(String groupId, bool value) => store.updateMembership(
        groupId,
        UpdateMembershipRequest(sharesLocation: value),
      );

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: true),
          ),
          demoStoreProvider.overrideWithValue(store),
          locationRepositoryProvider.overrideWithValue(location),
          deviceLocationProvider.overrideWithValue(device),
          locationTaskSchedulerProvider.overrideWithValue(scheduler),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const PearyApp();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(() async {
    initializeAppTimeZones();
    await initializeDateFormatting(kSpanishLocale);
  });

  testWidgets('sharing with no group: the task is cancelled, nothing sent', (
    tester,
  ) async {
    final app = _App();
    await app.start(tester);

    expect(app.scheduler.calls, ['stop']);
    expect(app.location.calls, isEmpty);
  });

  testWidgets('sharing with a group: the task runs and the app sends once', (
    tester,
  ) async {
    final app = _App()..shareIn(DemoStore.playaGroupId, true);
    await app.start(tester);

    expect(app.scheduler.calls, ['start']);
    expect(app.location.calls, ['put']);

    // Another /api/me load right after doesn't send again.
    await app.container.read(meProvider.notifier).refresh();
    await tester.pumpAndSettle();
    expect(app.location.calls, ['put']);
    expect(app.scheduler.calls, ['start']);
  });

  testWidgets('"while in use": no task, it sends only with the app open', (
    tester,
  ) async {
    final app = _App()..shareIn(DemoStore.playaGroupId, true);
    app.device.current = LocationAccess.whileInUse;
    await app.start(tester);

    expect(app.scheduler.running, isFalse);
    expect(app.scheduler.calls, isNot(contains('start')));
    expect(app.location.calls, ['put']);

    // "Permitir todo el tiempo" granted in Settings, then back to Peary.
    app.device.current = LocationAccess.always;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(app.scheduler.calls.last, 'start');
  });

  testWidgets('"always" taken away: the task stops when the app comes back', (
    tester,
  ) async {
    final app = _App()..shareIn(DemoStore.playaGroupId, true);
    await app.start(tester);
    expect(app.scheduler.calls, ['start']);

    app.device.current = LocationAccess.whileInUse;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(app.scheduler.calls, ['start', 'stop']);
  });

  testWidgets('turned off in the last group: the task stops', (tester) async {
    final app = _App()..shareIn(DemoStore.casaGroupId, true);
    await app.start(tester);
    app.shareIn(DemoStore.casaGroupId, false);

    await app.container.read(meProvider.notifier).refresh();
    await tester.pumpAndSettle();

    expect(app.scheduler.calls, ['start', 'stop']);
  });

  testWidgets('the API says sharing: false, so the task stops', (
    tester,
  ) async {
    final app = _App()..shareIn(DemoStore.casaGroupId, true);
    // Turned off from another phone after /api/me was read.
    app.location
      ..sharing = false
      ..onSend = () => app.shareIn(DemoStore.casaGroupId, false);
    await app.start(tester);

    expect(app.scheduler.calls, ['start', 'stop']);
    // /api/me is read again, and agrees.
    expect(
      app.container.read(meProvider).value?.sharesLocationAnywhere,
      isFalse,
    );
  });

  testWidgets('signing out deletes my position and cancels the task', (
    tester,
  ) async {
    final app = _App()..shareIn(DemoStore.casaGroupId, true);
    await app.start(tester);

    await app.container.read(authStateProvider.notifier).signOut();
    await tester.pumpAndSettle();

    expect(app.location.calls, ['put', 'delete']);
    expect(app.scheduler.calls.last, 'stop');
  });
}
