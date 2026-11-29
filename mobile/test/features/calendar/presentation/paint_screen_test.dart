import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';
import 'package:peary/features/calendar/data/shifts_repository.dart';
import 'package:peary/features/calendar/presentation/calendar_widgets.dart';
import 'package:peary/features/calendar/presentation/paint_screen.dart';

import 'calendar_test_app.dart';

const _debounce = Duration(milliseconds: 600);
const _nocheId = '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a81';
const _libreId = '6f7a8b9c-0d1e-4f2a-9b3c-4d5e6f7a8b92';

Widget _app(DemoStore store, RecordingShiftsRepository shifts) =>
    buildCalendarTestApp(
      store: store,
      initialLocation: '/start',
      overrides: [shiftsRepositoryProvider.overrideWithValue(shifts)],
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
          builder: (_, _) => PaintScreen(now: kTestNow, debounce: _debounce),
        ),
      ],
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
