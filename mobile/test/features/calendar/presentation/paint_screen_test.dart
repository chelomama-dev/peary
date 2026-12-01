import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/calendar/data/calendar_dates.dart';
import 'package:peary/features/calendar/data/calendar_providers.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';
import 'package:peary/features/calendar/data/shifts_repository.dart';
import 'package:peary/features/calendar/presentation/calendar_widgets.dart';
import 'package:peary/features/calendar/presentation/paint_screen.dart';

import 'calendar_test_app.dart';

const _debounce = Duration(milliseconds: 600);
const _nocheId = '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a81';
const _libreId = '6f7a8b9c-0d1e-4f2a-9b3c-4d5e6f7a8b92';

Widget _app(
  DemoStore store,
  RecordingShiftsRepository shifts, {
  DateTime? now,
  List<Override> overrides = const [],
}) =>
    buildCalendarTestApp(
      store: store,
      initialLocation: '/start',
      overrides: [
        shiftsRepositoryProvider.overrideWithValue(shifts),
        ...overrides,
      ],
      routes: [
        GoRoute(
          path: '/start',
          builder: (context, _) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => context.push('/calendar/paint'),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/calendar/paint',
          builder: (_, _) => PaintScreen(
            now: now ?? kTestNow,
            debounce: _debounce,
          ),
        ),
        GoRoute(
          path: '/calendar/shift-types',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => context.pop(),
              child: const Text('Volver'),
            ),
          ),
        ),
      ],
    );

ProviderContainer _container(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(Scaffold).last),
  listen: false,
);

Finder _day(String date) => find.byKey(ValueKey('paint-day-$date'));

String? _codeOn(WidgetTester tester, String date) {
  final chips = tester.widgetList<ShiftCodeChip>(
    find.descendant(of: _day(date), matching: find.byType(ShiftCodeChip)),
  );
  return chips.isEmpty ? null : chips.single.code;
}

Future<void> _pickTool(WidgetTester tester, String typeId) async {
  final tool = find.byKey(ValueKey('tool-$typeId'));
  await tester.ensureVisible(tool);
  await tester.pumpAndSettle();
  await tester.tap(tool);
  await tester.pump();
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('Abrir'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  late DemoStore store;
  late RecordingShiftsRepository shifts;

  setUp(() {
    store = DemoStore(now: kTestNow);
    shifts = RecordingShiftsRepository(store);
  });

  testWidgets('shows my month and my types to paint with', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);

    expect(find.text('Pintar mis turnos'), findsOneWidget);
    expect(find.text('Noviembre de 2026'), findsOneWidget);
    // The demo rotation puts a shift on every day.
    expect(_codeOn(tester, '2026-11-29'), isNotNull);
    expect(find.byKey(const ValueKey('tool-eraser')), findsOneWidget);
    for (final name in ['Libre', 'Mañana', 'Noche', 'Tarde']) {
      expect(find.text(name), findsOneWidget);
    }
  });

  testWidgets('a tap paints at once and saves after the debounce', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);

    await _pickTool(tester, _nocheId);
    await tester.tap(_day('2026-11-30'));
    await tester.pump();
    expect(_codeOn(tester, '2026-11-30'), 'N');
    expect(shifts.painted, isEmpty);
    expect(find.text('Guardando…'), findsOneWidget);

    await tester.pump(_debounce);
    await tester.pumpAndSettle();
    expect(shifts.painted, [
      const [ShiftDay(date: '2026-11-30', shiftTypeId: _nocheId)],
    ]);
    expect(store.listMyShifts('2026-11-30', '2026-11-30').single.shiftTypeId,
        _nocheId);
  });

  testWidgets('dragging paints every day it crosses, in one batch', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);

    await _pickTool(tester, _libreId);
    final from = tester.getCenter(_day('2026-11-30'));
    final to = tester.getCenter(_day('2026-12-03'));
    final gesture = await tester.startGesture(from);
    for (var i = 1; i <= 12; i++) {
      await gesture.moveTo(Offset.lerp(from, to, i / 12)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    for (final date in ['2026-11-30', '2026-12-01', '2026-12-02', '2026-12-03']) {
      expect(_codeOn(tester, date), 'L', reason: date);
    }

    await tester.pump(_debounce);
    await tester.pumpAndSettle();
    expect(shifts.painted, hasLength(1));
    expect(
      shifts.painted.single.map((d) => d.date),
      ['2026-11-30', '2026-12-01', '2026-12-02', '2026-12-03'],
    );
  });

  testWidgets('the eraser sends an explicit null', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);

    await tester.tap(find.text('Borrar'));
    await tester.pump();
    await tester.tap(_day('2026-11-29'));
    await tester.pump();
    expect(_codeOn(tester, '2026-11-29'), isNull);

    await tester.pump(_debounce);
    await tester.pumpAndSettle();
    expect(shifts.painted.single.single.toJson(),
        {'date': '2026-11-29', 'shiftTypeId': null});
    expect(store.listMyShifts('2026-11-29', '2026-11-29'), isEmpty);
  });

  testWidgets('a failed save reverts and offers "Reintentar"', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);
    final before = _codeOn(tester, '2026-11-30');

    shifts.failPaintWith = const ApiException(
      message: 'No se ha podido conectar con el servidor.',
    );
    await _pickTool(tester, _libreId);
    await tester.tap(_day('2026-11-30'));
    await tester.pump(_debounce);
    await tester.pumpAndSettle();

    expect(_codeOn(tester, '2026-11-30'), before);
    expect(find.text('Reintentar'), findsOneWidget);

    shifts.failPaintWith = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(_codeOn(tester, '2026-11-30'), 'L');
    expect(shifts.painted, hasLength(2));
  });

  testWidgets('leaving saves what is pending first', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);

    await _pickTool(tester, _nocheId);
    await tester.tap(_day('2026-12-01'));
    await tester.pump();
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();

    expect(shifts.painted.single,
        const [ShiftDay(date: '2026-12-01', shiftTypeId: _nocheId)]);
    expect(find.text('Abrir'), findsOneWidget);
  });

  testWidgets('"Listo" stays if the batch in flight fails', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);

    final gate = shifts.paintGate = Completer<void>();
    shifts.failPaintWith = const ApiException(message: 'Sin conexión.');
    await _pickTool(tester, _nocheId);
    await tester.tap(_day('2026-12-01'));
    await tester.pump(_debounce);
    expect(shifts.painted, hasLength(1));

    await tester.tap(find.text('Listo'));
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Pintar mis turnos'), findsOneWidget);

    shifts.failPaintWith = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(_codeOn(tester, '2026-12-01'), 'N');
  });

  testWidgets('leaving after a failed save takes "Reintentar" away', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);

    shifts.failPaintWith = const ApiException(message: 'Sin conexión.');
    await _pickTool(tester, _nocheId);
    await tester.tap(_day('2026-12-01'));
    await tester.pump(_debounce);
    await tester.pumpAndSettle();
    expect(find.text('Reintentar'), findsOneWidget);

    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    expect(find.text('Abrir'), findsOneWidget);
    expect(find.text('Reintentar'), findsNothing);
  });

  testWidgets('"Reintentar" goes away once the day is painted and saved', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);

    shifts.failPaintWith = const ApiException(message: 'Sin conexión.');
    await _pickTool(tester, _nocheId);
    await tester.tap(_day('2026-12-01'));
    await tester.pump(_debounce);
    await tester.pumpAndSettle();
    expect(find.text('Reintentar'), findsOneWidget);

    shifts.failPaintWith = null;
    await tester.tap(_day('2026-12-01'));
    await tester.pump(_debounce);
    await tester.pumpAndSettle();
    expect(find.text('Reintentar'), findsNothing);
    expect(_codeOn(tester, '2026-12-01'), 'N');
  });

  testWidgets('"Listo" does not close Mis turnos opened meanwhile', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);

    final gate = shifts.paintGate = Completer<void>();
    await _pickTool(tester, _nocheId);
    await tester.tap(_day('2026-12-01'));
    await tester.pump();
    await tester.tap(find.text('Listo'));
    await tester.pump();
    await tester.tap(find.byTooltip('Mis turnos'));
    await tester.pumpAndSettle();
    expect(find.text('Pintar mis turnos'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Pintar mis turnos'), findsNothing);
    expect(find.text('Abrir'), findsNothing);
  });

  testWidgets('the months stop at the edges of the contract', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts, now: DateTime(2100, 12, 15)));
    await _open(tester);
    IconButton arrow(String tooltip) => tester.widget<IconButton>(
      find.widgetWithIcon(
        IconButton,
        tooltip == 'Mes siguiente' ? Icons.chevron_right : Icons.chevron_left,
      ),
    );
    expect(find.text('Diciembre de 2100'), findsOneWidget);
    expect(arrow('Mes siguiente').onPressed, isNull);
    expect(arrow('Mes anterior').onPressed, isNotNull);

    // A trailing day of 2101 can't be painted.
    await tester.tap(_day('2101-01-01'));
    await tester.pump(_debounce);
    expect(shifts.painted, isEmpty);
  });

  testWidgets('the first month has no previous one', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts, now: DateTime(2000, 1, 15)));
    await _open(tester);
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.chevron_left),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('a type deleted in Mis turnos is forgotten with its days', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);

    shifts.failPaintWith = const ApiException(message: 'Sin conexión.');
    await _pickTool(tester, _nocheId);
    await tester.tap(_day('2026-12-01'));
    await tester.pump(_debounce);
    await tester.pumpAndSettle();
    shifts.failPaintWith = null;

    await tester.tap(find.byTooltip('Mis turnos'));
    await tester.pumpAndSettle();
    await _container(tester).read(myShiftTypesProvider.notifier).delete(_nocheId);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('tool-$_nocheId')), findsNothing);
    // Another type is chosen to paint with.
    final chosen = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .where((chip) => chip.selected);
    expect(chosen, hasLength(1));
    expect(find.text('No se han guardado los últimos días.'), findsNothing);
    // Nothing is sent again for the deleted type.
    await tester.pump(_debounce);
    expect(shifts.painted, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed or loading types list forgets nothing', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);

    final gate = shifts.paintGate = Completer<void>();
    await _pickTool(tester, _nocheId);
    await tester.tap(_day('2026-12-01'));
    await tester.pump();
    shifts.failTypesWith = const ApiException(message: 'Sin conexión.');
    await tester.tap(find.byTooltip('Mis turnos'));
    await tester.pumpAndSettle(const Duration(milliseconds: 10));
    _container(tester).invalidate(myShiftTypesProvider);
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();

    shifts.failTypesWith = null;
    await _container(tester).read(myShiftTypesProvider.notifier).refresh();
    gate.complete();
    await tester.pump(_debounce);
    await tester.pumpAndSettle();
    expect(_codeOn(tester, '2026-12-01'), 'N');
    expect(
      store.listMyShifts('2026-12-01', '2026-12-01').single.shiftTypeId,
      _nocheId,
    );
  });

  testWidgets('leaving some other way saves and then refreshes the calendar', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final loads = <int>[];
    await tester.pumpWidget(
      _app(
        store,
        shifts,
        overrides: [
          calendarMonthProvider.overrideWith((ref, key) async {
            // What the server has when the calendar loads.
            loads.add(
              store.listMyShifts('2026-12-01', '2026-12-01')
                      .where((d) => d.shiftTypeId == _nocheId)
                      .length,
            );
            return CalendarMonthData(
              grid: MonthGrid(key.month),
              shifts: const GroupShifts(members: []),
              events: const [],
              tasks: const [],
            );
          }),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final container = _container(tester);
    final sub = container.listen(
      calendarMonthProvider((groupId: 'g', month: DateTime(2026, 12))),
      (_, _) {},
    );
    addTearDown(sub.close);
    await _open(tester);
    expect(loads, [0]);

    await _pickTool(tester, _nocheId);
    await tester.tap(_day('2026-12-01'));
    await tester.pump();
    GoRouter.of(tester.element(find.byType(PaintScreen))).go('/start');
    await tester.pumpAndSettle();

    expect(find.byType(PaintScreen), findsNothing);
    expect(shifts.painted, hasLength(1));
    expect(loads, [0, 1]);
  });

  testWidgets('a save that fails with the app gone tells nobody', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await tester.pumpAndSettle();
    await _open(tester);
    final gate = shifts.paintGate = Completer<void>();
    shifts.failPaintWith = const ApiException(message: 'Sin conexión.');
    await _pickTool(tester, _nocheId);
    await tester.tap(_day('2026-12-01'));
    await tester.pump();

    await tester.pumpWidget(const SizedBox());
    gate.complete();
    await tester.pumpAndSettle();

    expect(shifts.painted, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a vertical drag paints too when the month fits', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);
    await _pickTool(tester, _libreId);
    final gesture = await tester.startGesture(
      tester.getCenter(_day('2026-11-09')),
    );
    final to = tester.getCenter(_day('2026-11-23'));
    for (var i = 1; i <= 12; i++) {
      await gesture.moveTo(
        Offset.lerp(tester.getCenter(_day('2026-11-09')), to, i / 12)!,
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump(_debounce);
    await tester.pumpAndSettle();
    expect(shifts.painted.single.map((d) => d.date), [
      '2026-11-09',
      '2026-11-16',
      '2026-11-23',
    ]);
  });

  for (final height in [220.0, 288.0, 360.0]) {
    testWidgets('fits a $height dp tall screen and still paints', (
      tester,
    ) async {
      tester.view.physicalSize = Size(800, height);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(store, shifts));
      await _open(tester);
      expect(tester.takeException(), isNull);

      await _pickTool(tester, _libreId);
      final day = find.byKey(
        const ValueKey('paint-day-2026-12-01'),
        skipOffstage: false,
      );
      await tester.ensureVisible(day);
      await tester.pumpAndSettle();
      await tester.tap(_day('2026-12-01'));
      await tester.pump(_debounce);
      await tester.pumpAndSettle();
      expect(shifts.painted.single.single.date, '2026-12-01');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('without types it invites to create the first one', (
    tester,
  ) async {
    usePhoneScreen(tester);
    for (final type in store.listShiftTypes()) {
      store.deleteShiftType(type.shiftTypeId);
    }
    await tester.pumpWidget(_app(store, shifts));
    await _open(tester);

    expect(find.text('Aún no has creado ningún turno'), findsOneWidget);
    expect(find.text('Crear turno'), findsOneWidget);
  });
}
