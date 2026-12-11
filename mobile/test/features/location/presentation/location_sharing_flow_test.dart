import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/presentation/group_screen.dart';
import 'package:peary/features/location/data/device_location.dart';
import 'package:peary/features/location/data/device_settings.dart';
import 'package:peary/features/location/data/location_providers.dart';
import 'package:peary/features/location/data/location_repository.dart';
import 'package:peary/features/location/presentation/map_screen.dart';

import '../../../support/fake_location.dart';
import '../../calendar/presentation/calendar_test_app.dart';

bool _iShareLocationIn(DemoStore store, String groupId) => store
    .getGroup(groupId)
    .members
    .firstWhere((m) => m.userId == DemoStore.currentUserId)
    .sharesLocation;

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  late DemoStore store;
  late FakeLocationRepository repository;
  late FakeDeviceLocation device;
  late FakeDeviceSettings settings;

  final switchTile = find.byKey(const ValueKey('share-location-switch'));

  setUp(() {
    store = DemoStore(now: kTestNow);
    repository = FakeLocationRepository();
    device = FakeDeviceLocation();
    settings = FakeDeviceSettings();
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
          deviceSettingsProvider.overrideWithValue(settings),
          mapClockProvider.overrideWithValue(() => kTestNow),
          locationRefreshDelayProvider.overrideWithValue(Duration.zero),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the disclosure comes first; "Ahora no" asks for nothing', (
    tester,
  ) async {
    await pumpMap(tester);
    await tester.tap(switchTile);
    await tester.pumpAndSettle();

    expect(find.text('Compartir tu ubicación'), findsOneWidget);
    expect(find.textContaining('«Casa»'), findsWidgets);
    expect(find.text('Qué se comparte'), findsOneWidget);
    expect(find.text('Cómo parar'), findsOneWidget);
    expect(find.textContaining('24 horas'), findsOneWidget);
    expect(find.textContaining('15 minutos'), findsOneWidget);

    await tester.tap(find.text('Ahora no'));
    await tester.pumpAndSettle();
    expect(device.calls, isEmpty);
    expect(_iShareLocationIn(store, DemoStore.casaGroupId), isFalse);
  });

  testWidgets(
    'disclosure → foreground → PATCH → "todo el tiempo" → battery step',
    (tester) async {
      await pumpMap(tester);
      await tester.tap(switchTile);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aceptar y continuar'));
      await tester.pumpAndSettle();

      // Foreground granted: it shares from now on, while open.
      expect(device.calls.first, 'requestForeground');
      expect(_iShareLocationIn(store, DemoStore.casaGroupId), isTrue);
      expect(
        _iShareLocationIn(store, DemoStore.playaGroupId),
        isFalse,
        reason: 'only the group the user was asked about',
      );
      expect(repository.calls, contains('put'));
      expect(find.text('Con la app cerrada'), findsOneWidget);

      await tester.tap(find.text('Abrir ajustes'));
      await tester.pumpAndSettle();
      expect(device.calls, contains('requestBackground'));

      // "Que funcione en tu móvil", for Xiaomi / Poco.
      expect(find.text('Que funcione en tu móvil'), findsOneWidget);
      await tester.tap(find.text('Abrir ahorro de batería'));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
      find.text('Abrir inicio automático'),
      find.byType(ListView).last,
      const Offset(0, -150),
    );
    await tester.drag(find.byType(ListView).last, const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abrir inicio automático'));
      await tester.pumpAndSettle();
      expect(settings.calls, ['battery', 'autostart']);

      await tester.tap(find.text('Hecho'));
      await tester.pumpAndSettle();
      expect(find.text('Compartes tu ubicación con «Casa».'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(switchTile).value, isTrue);
    },
  );

  testWidgets('only "while in use": it shares while open and says so', (
    tester,
  ) async {
    await pumpMap(tester);
    await tester.tap(switchTile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aceptar y continuar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solo con la app abierta'));
    await tester.pumpAndSettle();

    expect(_iShareLocationIn(store, DemoStore.casaGroupId), isTrue);
    expect(find.text('Que funcione en tu móvil'), findsNothing);
    expect(
      find.text(
        'Compartes tu ubicación con «Casa» solo mientras Peary está abierta.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a refused background permission sends to the app settings', (
    tester,
  ) async {
    device.afterBackground = LocationAccess.whileInUse;
    await pumpMap(tester);
    await tester.tap(switchTile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aceptar y continuar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abrir ajustes'));
    await tester.pumpAndSettle();

    expect(
      device.calls,
      containsAllInOrder(['requestBackground', 'openAppSettings']),
    );
    expect(
      find.text('Aún no está en «Permitir todo el tiempo».'),
      findsOneWidget,
    );
  });

  testWidgets('foreground refused: nothing is shared', (tester) async {
    device.afterForeground = LocationAccess.denied;
    await pumpMap(tester);
    await tester.tap(switchTile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aceptar y continuar'));
    await tester.pumpAndSettle();

    expect(_iShareLocationIn(store, DemoStore.casaGroupId), isFalse);
    expect(repository.calls, isNot(contains('put')));
    expect(
      find.text('Sin permiso de ubicación no se puede compartir.'),
      findsOneWidget,
    );
  });

  testWidgets('foreground refused for good: offers the settings', (
    tester,
  ) async {
    device.afterForeground = LocationAccess.deniedForever;
    await pumpMap(tester);
    await tester.tap(switchTile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aceptar y continuar'));
    // The switch's spinner turns behind the dialog: no settling.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Permiso de ubicación desactivado'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Abrir ajustes'));
    await tester.pumpAndSettle();
    expect(device.calls.last, 'openAppSettings');
    expect(_iShareLocationIn(store, DemoStore.casaGroupId), isFalse);
  });

  testWidgets('turning it off is only the PATCH', (tester) async {
    store.updateMembership(
      DemoStore.casaGroupId,
      const UpdateMembershipRequest(sharesLocation: true),
    );
    await pumpMap(tester);
    device.calls.clear();
    await tester.tap(switchTile);
    await tester.pumpAndSettle();

    expect(find.text('Compartir tu ubicación'), findsNothing);
    expect(device.calls, isEmpty);
    expect(_iShareLocationIn(store, DemoStore.casaGroupId), isFalse);
    expect(
      find.text('Has dejado de compartir tu ubicación con «Casa».'),
      findsOneWidget,
    );
  });

  testWidgets('other brands get general steps', (tester) async {
    settings = FakeDeviceSettings(brand: DeviceBrand.other);
    device.afterForeground = LocationAccess.always;
    await pumpMap(tester);
    await tester.tap(switchTile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aceptar y continuar'));
    await tester.pumpAndSettle();

    // Already "always": straight to the battery step.
    expect(find.text('Con la app cerrada'), findsNothing);
    expect(find.text('Que funcione en tu móvil'), findsOneWidget);
    expect(find.text('Abrir ajustes de Peary'), findsOneWidget);
    expect(find.text('Abrir inicio automático'), findsNothing);
  });

  testWidgets('the group screen has the same switch, next to the shifts one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      buildCalendarTestApp(
        store: store,
        initialLocation: '/group',
        routes: [
          GoRoute(path: '/group', builder: (_, _) => const GroupScreen()),
        ],
        overrides: [
          locationRepositoryProvider.overrideWithValue(repository),
          deviceLocationProvider.overrideWithValue(device),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      switchTile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Comparten su ubicación: Lucía, Pablo.'), findsOneWidget);

    await tester.tap(switchTile);
    await tester.pumpAndSettle();
    expect(find.text('Compartir tu ubicación'), findsOneWidget);
  });
}
