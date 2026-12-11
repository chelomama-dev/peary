import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/location/data/device_location.dart';
import 'package:peary/features/location/data/location_dtos.dart';
import 'package:peary/features/location/data/location_providers.dart';
import 'package:peary/features/location/data/location_repository.dart';
import 'package:peary/features/location/presentation/map_screen.dart';

import '../../../support/fake_location.dart';
import '../../calendar/presentation/calendar_test_app.dart';

MemberLocation _at(String userId, String name, Duration age) => MemberLocation(
  userId: userId,
  name: name,
  latitude: 40.4531,
  longitude: -3.6883,
  accuracy: 65,
  capturedAt: kTestNow.toUtc().subtract(age),
);

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  late DemoStore store;
  late FakeLocationRepository repository;
  late FakeDeviceLocation device;
  late DateTime clock;

  setUp(() {
    clock = kTestNow;
    store = DemoStore(now: kTestNow);
    repository = FakeLocationRepository();
    device = FakeDeviceLocation(current: LocationAccess.always)
      ..fix = PositionFix(
        latitude: 40.4168,
        longitude: -3.7038,
        accuracy: 18.5,
        capturedAt: kTestNow.toUtc(),
      );
  });

  Future<void> pumpMap(WidgetTester tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      buildCalendarTestApp(
        store: store,
        initialLocation: '/map',
        routes: [GoRoute(path: '/map', builder: (_, _) => const MapScreen())],
        overrides: [
          locationRepositoryProvider.overrideWithValue(repository),
          deviceLocationProvider.overrideWithValue(device),
          mapClockProvider.overrideWithValue(() => clock),
          locationRefreshDelayProvider.overrideWithValue(Duration.zero),
        ],
      ),
    );
  }

  testWidgets('loading, then the members on the map and in the list', (
    tester,
  ) async {
    repository
      ..getGate = Completer<void>()
      ..locations = GroupLocations(
        members: [
          _at(DemoStore.luciaUserId, 'Lucía', const Duration(minutes: 12)),
          _at(
            DemoStore.pabloUserId,
            'Pablo',
            const Duration(hours: 2, minutes: 5),
          ),
        ],
      );
    await pumpMap(tester);
    await tester.pump();
    expect(find.text('Buscando a tu grupo…'), findsOneWidget);

    repository.getGate!.complete();
    await tester.pumpAndSettle();

    // On the marker and in the list.
    expect(find.text('hace 12 min'), findsNWidgets(2));
    expect(find.text('desactualizada'), findsOneWidget);
    expect(
      find.textContaining('Desactualizada · hace 2 h 5 min'),
      findsOneWidget,
    );
    expect(find.text('± 65 m'), findsNWidgets(2));
  });

  testWidgets('a position older than an hour is grey', (tester) async {
    repository.locations = GroupLocations(
      members: [
        _at(DemoStore.luciaUserId, 'Lucía', const Duration(minutes: 12)),
        _at(DemoStore.pabloUserId, 'Pablo', const Duration(hours: 2)),
      ],
    );
    await pumpMap(tester);
    await tester.pumpAndSettle();

    final scheme = Theme.of(tester.element(find.byType(MapScreen))).colorScheme;
    CircleAvatar avatarOf(String userId) => tester.widget<CircleAvatar>(
      find.descendant(
        of: find.byKey(ValueKey('member-location-$userId')),
        matching: find.byType(CircleAvatar),
      ),
    );
    expect(avatarOf(DemoStore.pabloUserId).backgroundColor, scheme.outline);
    expect(avatarOf(DemoStore.luciaUserId).backgroundColor, scheme.primary);
  });

  testWidgets('empty: nobody shares, and how to start', (tester) async {
    await pumpMap(tester);
    await tester.pumpAndSettle();

    expect(
      find.text('Nadie comparte su ubicación en este grupo'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Activa «Compartir mi ubicación con este grupo»'),
      findsOneWidget,
    );
    expect(find.text('Compartir mi ubicación con este grupo'), findsOneWidget);
  });

  testWidgets('error with "Reintentar"', (tester) async {
    repository.getError = Exception('sin red');
    await pumpMap(tester);
    await tester.pumpAndSettle();

    expect(find.text('No se ha podido cargar el mapa'), findsOneWidget);
    repository
      ..getError = null
      ..locations = GroupLocations(
        members: [
          _at(DemoStore.luciaUserId, 'Lucía', const Duration(minutes: 12)),
        ],
      );
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('hace 12 min'), findsNWidgets(2));
  });

  testWidgets('opening it asks for fresh positions and reads them again', (
    tester,
  ) async {
    await pumpMap(tester);
    await tester.pumpAndSettle();

    const casa = DemoStore.casaGroupId;
    // The first read, then refresh and the reads after it. Not sharing:
    // no PUT of my own.
    expect(repository.calls, [
      'get $casa',
      'refresh $casa',
      'get $casa',
      'get $casa',
    ]);

    repository.calls.clear();
    await tester.tap(find.byTooltip('Actualizar ahora'));
    await tester.pumpAndSettle();
    expect(repository.calls, ['refresh $casa', 'get $casa', 'get $casa']);
  });

  testWidgets('when I share, my position goes too; stale: the hint', (
    tester,
  ) async {
    store.updateMembership(
      DemoStore.casaGroupId,
      const UpdateMembershipRequest(sharesLocation: true),
    );
    // My last position is two hours old: the phone isn't sending it.
    repository.locations = GroupLocations(
      members: [
        _at(DemoStore.currentUserId, 'Roberto', const Duration(hours: 2)),
      ],
    );
    await pumpMap(tester);
    await tester.pumpAndSettle();

    expect(repository.calls.first, 'get ${DemoStore.casaGroupId}');
    expect(repository.calls.skip(1).take(2), unorderedEquals([
      'put',
      'refresh ${DemoStore.casaGroupId}',
    ]));
    expect(find.byKey(const ValueKey('stale-location-hint')), findsOneWidget);
    await tester.tap(find.text('Revisar'));
    await tester.pumpAndSettle();
    expect(find.text('Que funcione en tu móvil'), findsOneWidget);
  });

  testWidgets('the others are asked without waiting for my own fix', (
    tester,
  ) async {
    store.updateMembership(
      DemoStore.casaGroupId,
      const UpdateMembershipRequest(sharesLocation: true),
    );
    device.fixGate = Completer<void>();
    await pumpMap(tester);
    await tester.pump();
    await tester.pump();

    // My GPS is still looking: their phones are already asked.
    expect(repository.calls, contains('refresh ${DemoStore.casaGroupId}'));
    expect(repository.calls, isNot(contains('put')));

    device.fixGate!.complete();
    await tester.pumpAndSettle();
    expect(repository.calls, contains('put'));
    // Read again once both are done, so my own position shows too.
    expect(repository.calls.last, 'get ${DemoStore.casaGroupId}');
  });

  testWidgets('no battery hint before my first position', (tester) async {
    store.updateMembership(
      DemoStore.casaGroupId,
      const UpdateMembershipRequest(sharesLocation: true),
    );
    // Just turned on: the API has nothing of mine yet.
    await pumpMap(tester);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('stale-location-hint')), findsNothing);
    expect(
      find.byKey(const ValueKey('background-permission-hint')),
      findsNothing,
    );
  });

  testWidgets('"while in use": the hint is "Permitir todo el tiempo"', (
    tester,
  ) async {
    store.updateMembership(
      DemoStore.casaGroupId,
      const UpdateMembershipRequest(sharesLocation: true),
    );
    device.current = LocationAccess.whileInUse;
    repository.locations = GroupLocations(
      members: [
        _at(DemoStore.currentUserId, 'Roberto', const Duration(hours: 2)),
      ],
    );
    await pumpMap(tester);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('stale-location-hint')), findsNothing);
    expect(
      find.byKey(const ValueKey('background-permission-hint')),
      findsOneWidget,
    );
    expect(find.textContaining('Permitir todo el tiempo'), findsWidgets);

    // Granted in Settings: the hint goes.
    await tester.tap(find.text('Permitir'));
    await tester.pumpAndSettle();
    expect(find.text('Con la app cerrada'), findsOneWidget);
    await tester.tap(find.text('Abrir ajustes'));
    await tester.pumpAndSettle();
    expect(device.current, LocationAccess.always);
    expect(
      find.byKey(const ValueKey('background-permission-hint')),
      findsNothing,
    );
  });

  testWidgets('the ages stay current while the map is open', (tester) async {
    repository.locations = GroupLocations(
      members: [
        _at(DemoStore.luciaUserId, 'Lucía', const Duration(minutes: 59)),
      ],
    );
    await pumpMap(tester);
    await tester.pumpAndSettle();
    expect(find.text('hace 59 min'), findsNWidgets(2));
    final scheme = Theme.of(tester.element(find.byType(MapScreen))).colorScheme;
    CircleAvatar avatar() => tester.widget<CircleAvatar>(
      find.descendant(
        of: find.byKey(const ValueKey('member-location-${DemoStore.luciaUserId}')),
        matching: find.byType(CircleAvatar),
      ),
    );
    expect(avatar().backgroundColor, scheme.primary);

    clock = clock.add(const Duration(minutes: 2));
    await tester.pump(const Duration(minutes: 1));

    expect(find.text('hace 59 min'), findsNothing);
    expect(avatar().backgroundColor, scheme.outline);
  });

  testWidgets('no hint when my position is fresh', (tester) async {
    store.updateMembership(
      DemoStore.casaGroupId,
      const UpdateMembershipRequest(sharesLocation: true),
    );
    repository.locations = GroupLocations(
      members: [
        _at(DemoStore.currentUserId, 'Roberto', const Duration(minutes: 3)),
      ],
    );
    await pumpMap(tester);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('stale-location-hint')), findsNothing);
    expect(find.text('Roberto (tú)'), findsOneWidget);
  });
}
