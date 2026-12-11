import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/app/theme.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/calendar/data/shifts_repository.dart';
import 'package:peary/features/calendar/presentation/calendar_screen.dart';
import 'package:peary/features/calendar/presentation/day_screen.dart';

import 'calendar_test_app.dart';

Widget _app(
  DemoStore store, {
  String initialLocation = '/calendar',
  RecordingShiftsRepository? shifts,
  ThemeData? theme,
}) => buildCalendarTestApp(
  store: store,
  initialLocation: initialLocation,
  theme: theme,
  overrides: [
    if (shifts != null) shiftsRepositoryProvider.overrideWithValue(shifts),
  ],
  routes: [
    GoRoute(
      path: '/calendar',
      builder: (_, _) => CalendarScreen(now: kTestNow),
    ),
    ...calendarDayTestRoutes(),
  ],
);

Finder _day(String date) => find.byKey(ValueKey('calendar-day-$date'));
Finder _errand(String id) => find.byKey(ValueKey('calendar-day-errand-$id'));
Finder _shift(String userId, String start, {bool continued = false}) {
  final minutes = parseMinutes(start);
  final suffix = continued ? '-continued' : '';
  return find.byKey(ValueKey('calendar-day-shift-$userId-$minutes$suffix'));
}

int parseMinutes(String time) =>
    int.parse(time.substring(0, 2)) * 60 + int.parse(time.substring(3));

const _carId = '8b9c0d1e-2f3a-4b4c-9d5e-6f7a8b9c0db4';
const _dryerId = '33333333-3333-4333-8333-333333333333';
const _footballId = 'a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d';
const _bankId = 'b2c3d4e5-f6a7-4b8c-9d0e-1f2a3b4c5d6e';
const _lucia = DemoStore.luciaUserId;

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  late DemoStore store;
  setUp(() => store = DemoStore(now: kTestNow));

  testWidgets('a tap on a day grows it into the day view, and back', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();
    final cell = tester.getRect(_day('2026-11-30'));

    await tester.tap(_day('2026-11-30'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // Mid-way, the page is a rect between the cell and the whole screen.
    final growing = tester.getRect(
      find.descendant(
        of: find.byType(GrowFromRect),
        matching: find.byType(ClipRRect),
      ),
    );
    final screen = tester.getRect(find.byType(Navigator).first);
    expect(growing.width, greaterThan(cell.width));
    expect(growing.width, lessThan(screen.width));

    await tester.pumpAndSettle();
    expect(find.text('Lunes, 30 de noviembre'), findsOneWidget);
    expect(find.byKey(const ValueKey('calendar-day-today-mark')), findsNothing);
    expect(find.text('00:00'), findsOneWidget);

    // Android back.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Noviembre de 2026'), findsOneWidget);
    expect(find.text('Lunes, 30 de noviembre'), findsNothing);
  });

  testWidgets('today is marked, with the current time and opens on it', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.tap(_day('2026-11-29'));
    await tester.pumpAndSettle();

    expect(find.text('Domingo, 29 de noviembre'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('calendar-day-today-mark')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('calendar-day-now')), findsOneWidget);
    final scroll = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const ValueKey('calendar-day-timeline')),
        matching: find.byType(Scrollable),
      ),
    );
    // Noon, give or take the device's offset from the group's zone.
    expect(scroll.position.pixels, greaterThan(0));
  });

  testWidgets('whole-day items go in the band, timed ones on the hours', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      _app(store, initialLocation: '/calendar/day/2026-11-29'),
    );
    await tester.pumpAndSettle();

    final band = find.byKey(const ValueKey('calendar-day-all-day'));
    expect(
      find.descendant(of: band, matching: find.text('🛒 Comprar pan y leche')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: band, matching: find.textContaining('coche')),
      findsNothing,
    );

    // 10:00–11:00 is an hour tall; 19:00 with no end takes an hour too.
    final car = tester.getRect(_errand(_carId));
    final dryer = tester.getRect(_errand(_dryerId));
    expect(car.height, closeTo(56, 3));
    expect(dryer.height, closeTo(56, 3));
    expect(dryer.top - car.top, closeTo(9 * 56, 1));
    expect(find.text('10:00–11:00 · Taller Hermanos Gil'), findsOneWidget);

    // Where it opens depends on "now" in the group's zone, which moves with
    // the machine's zone: bring the block to the middle before tapping it.
    unawaited(
      Scrollable.ensureVisible(tester.element(_errand(_carId)), alignment: 0.5),
    );
    await tester.pumpAndSettle();
    await tester.tap(_errand(_carId));
    await tester.pumpAndSettle();
    expect(find.text('recado $_carId'), findsOneWidget);
  });

  testWidgets('overlapping items sit side by side', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      _app(store, initialLocation: '/calendar/day/2026-11-30'),
    );
    await tester.pumpAndSettle();

    // Lucía works 08:00–15:00 alone: the whole width.
    final shift = tester.getRect(_shift(_lucia, '08:00'));
    expect(find.text('M · Mañana'), findsOneWidget);
    // Football 17:00–18:30 and the bank 17:30–18:00 share it.
    await tester.drag(
      find.byKey(const ValueKey('calendar-day-timeline')),
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();
    final football = tester.getRect(_errand(_footballId));
    final bank = tester.getRect(_errand(_bankId));
    expect(football.width, closeTo(bank.width, 1));
    expect(football.width, lessThan(shift.width / 2 + 1));
    expect(bank.left, greaterThan(football.right - 1));
    expect(football.left, closeTo(shift.left, 1));
  });

  testWidgets('a night shift runs into the next day', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      _app(store, initialLocation: '/calendar/day/2026-12-11'),
    );
    await tester.pumpAndSettle();

    // Friday 11 December: Lucía's night from 23:00 until midnight.
    expect(find.text('Viernes, 11 de diciembre'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('calendar-day-timeline')),
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
    final evening = tester.getRect(_shift(_lucia, '23:00'));
    expect(evening.height, closeTo(56, 3));

    // Saturday: the rest of it, from 00:00 to 07:00.
    await tester.fling(
      find.byKey(const ValueKey('calendar-day-timeline')),
      const Offset(-300, 0),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text('Sábado, 12 de diciembre'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('calendar-day-timeline')),
      const Offset(0, 2000),
    );
    await tester.pumpAndSettle();
    final morning = tester.getRect(_shift(_lucia, '00:00', continued: true));
    expect(morning.height, closeTo(7 * 56, 3));
    expect(find.text('23:00–07:00 (+1)'), findsOneWidget);
  });

  testWidgets('swiping crosses into the next month, and back shows it', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();
    await tester.tap(_day('2026-11-30'));
    await tester.pumpAndSettle();

    await tester.fling(
      find.byKey(const ValueKey('calendar-day-timeline')),
      const Offset(-300, 0),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text('Martes, 1 de diciembre'), findsOneWidget);
    expect(_shift(_lucia, '08:00'), findsOneWidget);

    // "Nuevo recado" starts on the day shown.
    await tester.tap(find.text('Nuevo recado'));
    await tester.pumpAndSettle();
    expect(find.text('nuevo 2026-12-01'), findsOneWidget);
    GoRouter.of(tester.element(find.text('nuevo 2026-12-01'))).pop();
    await tester.pumpAndSettle();

    // Android back.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Diciembre de 2026'), findsOneWidget);
  });

  testWidgets('a day of the next month opens without turning the month', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    // November's last row holds 1 to 6 December.
    await tester.tap(_day('2026-12-02'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Noviembre de 2026', skipOffstage: false), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Miércoles, 2 de diciembre'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Noviembre de 2026'), findsOneWidget);
  });

  testWidgets('after a swipe, back fades instead of shrinking into the cell', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();
    await tester.tap(_day('2026-11-30'));
    await tester.pumpAndSettle();
    await tester.fling(
      find.byKey(const ValueKey('calendar-day-timeline')),
      const Offset(-300, 0),
      1000,
    );
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // The 30 November cell isn't where 1 December is: no growing rect.
    expect(
      find.descendant(
        of: find.byType(GrowFromRect),
        matching: find.byType(ClipRRect),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(GrowFromRect),
        matching: find.byType(FadeTransition),
      ),
      findsWidgets,
    );
    await tester.pumpAndSettle();
    expect(find.text('Diciembre de 2026'), findsOneWidget);
  });

  testWidgets('a quiet day says so without hiding the hours', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      _app(store, initialLocation: '/calendar/day/2026-12-06'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Día tranquilo'), findsOneWidget);
    expect(find.text('07:00'), findsOneWidget);
    expect(find.byKey(const ValueKey('calendar-day-all-day')), findsNothing);
  });

  testWidgets('shows the error with "Reintentar" and recovers', (tester) async {
    usePhoneScreen(tester);
    final shifts = RecordingShiftsRepository(store)
      ..failGroupShiftsWith = const ApiException(
        statusCode: 500,
        message: 'El servidor ha tenido un problema.',
      );
    await tester.pumpWidget(
      _app(store, shifts: shifts, initialLocation: '/calendar/day/2026-11-30'),
    );
    await tester.pumpAndSettle();

    expect(find.text('No se ha podido cargar el día'), findsOneWidget);
    shifts.failGroupShiftsWith = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(_shift(_lucia, '08:00'), findsOneWidget);
  });

  testWidgets('a bad date goes back to the month', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      _app(store, initialLocation: '/calendar/day/2026-13-40'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Noviembre de 2026'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('fits a small phone${dark ? ' in dark mode' : ''}', (
      tester,
    ) async {
      useScreen(tester, const Size(360, 640));
      await tester.pumpWidget(
        _app(
          store,
          theme: dark ? PearyTheme.dark() : null,
          initialLocation: '/calendar/day/2026-11-29',
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.drag(
          find.byKey(const ValueKey('calendar-day-timeline')),
          const Offset(0, -500),
        );
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }
}
