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
import 'package:peary/features/calendar/presentation/calendar_widgets.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';
import 'package:peary/features/groups/data/group_dtos.dart';

import 'calendar_test_app.dart';

Widget _app(
  DemoStore store, {
  RecordingShiftsRepository? shifts,
  ThemeData? theme,
  DateTime Function()? clock,
}) => buildCalendarTestApp(
  store: store,
  initialLocation: '/calendar',
  theme: theme,
  overrides: [
    if (shifts != null) shiftsRepositoryProvider.overrideWithValue(shifts),
  ],
  routes: [
    GoRoute(
      path: '/calendar',
      builder: (_, _) => CalendarScreen(now: kTestNow, clock: clock),
    ),
    ...calendarDayTestRoutes(),
  ],
);

Finder _day(String date) => find.byKey(ValueKey('calendar-day-$date'));

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  late DemoStore store;
  setUp(() => store = DemoStore(now: kTestNow));

  testWidgets('shows the month Monday first, with today marked', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    expect(find.text('Noviembre de 2026'), findsOneWidget);
    // November 2026 starts on a Sunday: six leading days from 26 October.
    expect(_day('2026-10-26'), findsOneWidget);
    expect(_day('2026-10-25'), findsNothing);
    expect(_day('2026-12-06'), findsOneWidget);
    final headers = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(WeekdayHeader),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data)
        .toList();
    expect(headers, ['L', 'M', 'X', 'J', 'V', 'S', 'D']);

    final today = tester.widget<DayNumber>(
      find.descendant(of: _day('2026-11-29'), matching: find.byType(DayNumber)),
    );
    expect(today.isToday, isTrue);
    expect(tester.getSemantics(_day('2026-11-29')).label, contains('hoy'));
    // No agenda under the month any more.
    expect(find.text('Domingo, 29 de noviembre'), findsNothing);
  });

  testWidgets('the month fills the screen with only the weeks it needs', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    // Six weeks in November: the rows share the space under the headers.
    final grid = tester.getRect(find.byType(MonthGridView));
    final screen = tester.getRect(find.byType(Scaffold).first);
    expect(screen.bottom - grid.bottom, lessThan(8));
    final novemberRow = tester.getSize(_day('2026-11-18')).height;
    expect(novemberRow, greaterThan(100));

    // December needs five, so its rows are taller.
    await tester.tap(find.byTooltip('Mes siguiente'));
    await tester.pumpAndSettle();
    expect(_day('2027-01-03'), findsOneWidget);
    expect(_day('2027-01-04'), findsNothing);
    expect(
      tester.getSize(_day('2026-12-16')).height,
      greaterThan(novemberRow + 10),
    );
  });

  testWidgets('a day shows its shifts and errands, and "+N" for the rest', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    Finder inDay(String date, Finder finder) =>
        find.descendant(of: _day(date), matching: finder);

    // Today: three errands, each a bar with its emoji and title.
    expect(
      inDay('2026-11-29', find.text('🛒 Comprar pan y leche')),
      findsOneWidget,
    );
    expect(
      inDay('2026-11-29', find.text('🚗 Revisión del coche')),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(_day('2026-11-29')).label,
      contains('3 recados'),
    );

    // A done errand is dimmed and struck through.
    final done = tester.widget<Text>(
      inDay('2026-11-28', find.text('🏠 Cambiar las sábanas')),
    );
    expect(done.style?.decoration, TextDecoration.lineThrough);

    // More than fit: as many as fit, then how many more.
    for (var i = 0; i < 9; i++) {
      store.createErrand(
        DemoStore.casaGroupId,
        CreateErrandRequest(title: 'Recado $i', date: '2026-11-25'),
      );
    }
    await tester.fling(_day('2026-11-18'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(_day('2026-11-25')).label,
      contains('1 turno, 9 recados'),
    );
    final more = tester
        .widgetList<Text>(inDay('2026-11-25', find.byType(Text)))
        .map((t) => t.data!)
        .where((text) => text.startsWith('+'));
    expect(more, hasLength(1));
    final shown = tester
        .widgetList(inDay('2026-11-25', find.byType(MonthErrandBar)))
        .length;
    expect(shown + 1 + int.parse(more.single.substring(1)), 10);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only members who share show their shifts, in their colour', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    // Monday 30 November: Lucía works mornings; Roberto doesn't share.
    final chips = tester.widgetList<ShiftCodeChip>(
      find.descendant(
        of: _day('2026-11-30'),
        matching: find.byType(ShiftCodeChip),
      ),
    );
    expect(chips.map((c) => c.code), ['M']);
    final slots = PearyPalette.assignMemberSlots([
      DemoStore.currentUserId,
      DemoStore.luciaUserId,
      DemoStore.pabloUserId,
    ]);
    expect(
      chips.single.ownerColor,
      PearyPalette.light.memberColorAt(slots[DemoStore.luciaUserId]!),
    );
  });

  testWidgets('"Nuevo recado" starts today, or on the 1st of another month', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nuevo recado'));
    await tester.pumpAndSettle();
    expect(find.text('nuevo 2026-11-29'), findsOneWidget);

    GoRouter.of(tester.element(find.text('nuevo 2026-11-29'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mes siguiente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nuevo recado'));
    await tester.pumpAndSettle();
    expect(find.text('nuevo 2026-12-01'), findsOneWidget);
  });

  testWidgets('the arrows change month and "Hoy" comes back', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Mes siguiente'));
    await tester.pumpAndSettle();
    expect(find.text('Diciembre de 2026'), findsOneWidget);

    await tester.tap(find.text('Hoy'));
    await tester.pumpAndSettle();
    expect(find.text('Noviembre de 2026'), findsOneWidget);
  });

  testWidgets('swiping changes month', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.fling(_day('2026-11-18'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Diciembre de 2026'), findsOneWidget);
  });

  testWidgets('shows the error with "Reintentar" and recovers', (tester) async {
    usePhoneScreen(tester);
    final shifts = RecordingShiftsRepository(store)
      ..failGroupShiftsWith = const ApiException(
        statusCode: 500,
        message: 'El servidor ha tenido un problema.',
      );
    await tester.pumpWidget(_app(store, shifts: shifts));
    await tester.pumpAndSettle();

    expect(find.text('No se ha podido cargar el calendario'), findsOneWidget);
    shifts.failGroupShiftsWith = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('🚗 Revisión del coche'), findsOneWidget);
  });

  testWidgets('a refresh that fails keeps the month and says so', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final shifts = RecordingShiftsRepository(store);
    await tester.pumpWidget(_app(store, shifts: shifts));
    await tester.pumpAndSettle();

    shifts.failGroupShiftsWith = const ApiException(message: 'Sin conexión.');
    await tester.fling(_day('2026-11-18'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(find.text('Sin conexión.'), findsOneWidget);
    expect(find.text('Puede que falten los últimos cambios.'), findsOneWidget);
    expect(find.text('🚗 Revisión del coche'), findsOneWidget);
  });

  testWidgets("starts on the group's today and follows its midnight", (
    tester,
  ) async {
    usePhoneScreen(tester);
    // The group is far enough west for its date to differ from any device
    // east of it: 30 November 23:59 there is 1 December almost everywhere.
    store.updateGroup(
      DemoStore.casaGroupId,
      const UpdateGroupRequest(timeZone: 'Pacific/Pago_Pago'),
    );
    var now = DateTime.utc(2026, 12, 1, 10, 59);
    await tester.pumpWidget(_app(store, clock: () => now));
    await tester.pumpAndSettle();
    expect(find.text('Noviembre de 2026'), findsOneWidget);
    bool isToday(String date) => tester
        .widget<DayNumber>(
          find.descendant(of: _day(date), matching: find.byType(DayNumber)),
        )
        .isToday;
    expect(isToday('2026-11-30'), isTrue);

    // Midnight: today moves on, and the month with it.
    now = DateTime.utc(2026, 12, 1, 11);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.text('Diciembre de 2026'), findsOneWidget);
    expect(isToday('2026-12-01'), isTrue);

    // Another month chosen by the user stays; only the today mark moves.
    await tester.tap(find.byTooltip('Mes siguiente'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mes anterior'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mes anterior'));
    await tester.pumpAndSettle();
    now = DateTime.utc(2026, 12, 2, 20);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Noviembre de 2026'), findsOneWidget);
    expect(isToday('2026-12-02'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (name, size) in [
    ('a small phone', const Size(360, 640)),
    ('a tablet', const Size(1280, 800)),
  ]) {
    for (final dark in [false, true]) {
      testWidgets('fits $name${dark ? ' in dark mode' : ''}', (tester) async {
        useScreen(tester, size);
        await tester.pumpWidget(
          _app(store, theme: dark ? PearyTheme.dark() : null),
        );
        await tester.pumpAndSettle();
        expect(find.text('Noviembre de 2026'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(_day('2026-11-30'));
        await tester.pumpAndSettle();
        expect(find.text('Lunes, 30 de noviembre'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
