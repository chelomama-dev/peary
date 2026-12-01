import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';
import 'package:peary/features/calendar/data/shifts_repository.dart';
import 'package:peary/features/calendar/presentation/shift_type_form_screen.dart';
import 'package:peary/features/calendar/presentation/shift_types_screen.dart';

import 'calendar_test_app.dart';

Widget _app(DemoStore store, {RecordingShiftsRepository? shifts}) =>
    buildCalendarTestApp(
      store: store,
      overrides: [
        if (shifts != null) shiftsRepositoryProvider.overrideWithValue(shifts),
      ],
      initialLocation: '/calendar/shift-types',
      routes: [
        GoRoute(
          path: '/calendar/shift-types',
          builder: (_, _) => const ShiftTypesScreen(),
          routes: [
            GoRoute(
              path: 'new',
              builder: (_, _) => const ShiftTypeFormScreen(),
            ),
            GoRoute(
              path: ':shiftTypeId',
              builder: (_, state) => ShiftTypeFormScreen(
                shiftTypeId: state.pathParameters['shiftTypeId'],
              ),
            ),
          ],
        ),
      ],
    );

void _deleteAllTypes(DemoStore store) {
  for (final type in store.listShiftTypes()) {
    store.deleteShiftType(type.shiftTypeId);
  }
}

bool _iShareInCasa(DemoStore store) => store
    .getGroup(DemoStore.casaGroupId)
    .members
    .firstWhere((m) => m.userId == DemoStore.currentUserId)
    .sharesShifts;

Future<void> _fillAndSave(
  WidgetTester tester, {
  required String name,
  required String code,
}) async {
  await tester.enterText(find.widgetWithText(TextFormField, 'Nombre'), name);
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Abreviatura'),
    code,
  );
  await tester.pump();
  final save = find.text('Crear turno');
  await tester.ensureVisible(save);
  await tester.pumpAndSettle();
  await tester.tap(save);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  late DemoStore store;
  setUp(() => store = DemoStore(now: kTestNow));

  testWidgets('lists my types with their hours', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    expect(find.text('Mis turnos'), findsOneWidget);
    expect(find.text('Noche'), findsOneWidget);
    expect(find.text('23:00–07:00 (+1)'), findsOneWidget);
    expect(find.text('Sin horario'), findsOneWidget);
    expect(find.text('Nuevo turno'), findsOneWidget);
  });

  testWidgets('says so when there are none', (tester) async {
    usePhoneScreen(tester);
    _deleteAllTypes(store);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    expect(find.text('Aún no has creado ningún turno'), findsOneWidget);
  });

  testWidgets('deleting asks first and warns about the painted days', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    final tile = find.ancestor(
      of: find.text('Noche'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: tile, matching: find.byTooltip('Borrar turno')),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Se borrarán también los días con este turno.'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Borrar'));
    await tester.pumpAndSettle();

    expect(find.text('Noche'), findsNothing);
    expect(store.listShiftTypes().any((t) => t.name == 'Noche'), isFalse);
  });

  testWidgets('the first type offers sharing, and only turns it on if asked', (
    tester,
  ) async {
    usePhoneScreen(tester);
    _deleteAllTypes(store);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nuevo turno'));
    await tester.pumpAndSettle();
    await _fillAndSave(tester, name: 'Mañana', code: 'M');

    expect(find.text('¿Compartir tus turnos con «Casa»?'), findsOneWidget);
    expect(_iShareInCasa(store), isFalse);
    await tester.tap(find.text('Compartir'));
    await tester.pumpAndSettle();

    expect(_iShareInCasa(store), isTrue);
    expect(store.listShiftTypes().single.name, 'Mañana');
    expect(find.text('Mis turnos'), findsOneWidget);
  });

  testWidgets('a first type that is not saved offers nothing', (tester) async {
    usePhoneScreen(tester);
    _deleteAllTypes(store);
    await tester.pumpWidget(
      _app(
        store,
        shifts: RecordingShiftsRepository(store)
          ..failTypeWith = const ApiException(message: 'Sin conexión.'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nuevo turno'));
    await tester.pumpAndSettle();
    await _fillAndSave(tester, name: 'Mañana', code: 'M');

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Sin conexión.'), findsOneWidget);
    expect(find.text('Crear turno'), findsOneWidget);
  });

  testWidgets('"Ahora no" keeps my shifts private', (tester) async {
    usePhoneScreen(tester);
    _deleteAllTypes(store);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nuevo turno'));
    await tester.pumpAndSettle();
    await _fillAndSave(tester, name: 'Libre', code: 'L');
    await tester.tap(find.text('Ahora no'));
    await tester.pumpAndSettle();

    expect(_iShareInCasa(store), isFalse);
  });

  testWidgets('validates on the client before sending', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nuevo turno'));
    await tester.pumpAndSettle();
    await _fillAndSave(tester, name: 'noche', code: '');

    expect(find.text('Ya tienes un turno que se llama así.'), findsOneWidget);
    expect(find.text('Pon una abreviatura, como "M".'), findsOneWidget);
    expect(store.listShiftTypes(), hasLength(4));
  });

  testWidgets("shows the API's 409 detail on the 21st type", (tester) async {
    usePhoneScreen(tester);
    for (var i = 0; i < 16; i++) {
      store.createShiftType(
        CreateShiftTypeRequest(name: 'Tipo $i', code: '$i', color: '#F4A261'),
      );
    }
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nuevo turno'));
    await tester.pumpAndSettle();
    await _fillAndSave(tester, name: 'Guardia', code: 'G');

    expect(
      find.textContaining('Ya tienes 20 tipos de turno, el máximo.'),
      findsOneWidget,
    );
  });

  testWidgets('editing an overnight type keeps its hours', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Noche'));
    await tester.pumpAndSettle();
    expect(find.text('Editar turno'), findsOneWidget);
    expect(find.text('07:00 del día siguiente'), findsOneWidget);

    await tester.tap(find.text('Sin horario'));
    await tester.pumpAndSettle();
    final save = find.text('Guardar cambios');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final noche = store.listShiftTypes().firstWhere((t) => t.name == 'Noche');
    expect(noche.hasHours, isFalse);
  });
}
