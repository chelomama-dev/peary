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
import 'package:peary/features/groups/data/group_dtos.dart';

import 'calendar_test_app.dart';

Widget _app(
  DemoStore store, {
  RecordingShiftsRepository? shifts,
  ThemeData? theme,
  DateTime Function()? clock,
}) =>
    buildCalendarTestApp(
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
        GoRoute(
          path: '/errands/new',
          builder: (_, state) => Scaffold(
            body: Text('nuevo ${state.uri.queryParameters['date']}'),
          ),
        ),
        GoRoute(
          path: '/errands/:errandId',
          builder: (_, state) => Scaffold(
            body: Text('recado ${state.pathParameters['errandId']}'),
          ),
        ),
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
    expect(
      tester.getSemantics(_day('2026-11-29')).label,
      contains('hoy'),
    );
  });

  testWidgets("the agenda shows today's errands, whole-day first", (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    expect(find.text('Domingo, 29 de noviembre'), findsOneWidget);
    expect(find.text('Revisión del coche'), findsOneWidget);
    expect(find.textContaining('10:00–11:00 · Taller Hermanos Gil'),
        findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Comprar pan y leche'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Comprar pan y leche'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Comprar pan y leche')).dy,
      lessThan(tester.getTopLeft(find.text('Revisión del coche')).dy),
    );
  });

  testWidgets('a day shows the category of its errands and how many', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    // Today has three: the first two categories and "+1".
    Finder mark(String text) => find.descendant(
      of: _day('2026-11-29'),
      matching: find.text(text),
    );
    expect(mark('🛒'), findsOneWidget);
    expect(mark('🚗'), findsOneWidget);
    expect(mark('+1'), findsOneWidget);
    expect(
      tester.getSemantics(_day('2026-11-29')).label,
      contains('3 recados'),
    );
    // Done errands count too: the calendar asks for every status.
    expect(
      tester.getSemantics(_day('2026-11-28')).label,
      contains('recado'),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Nuevo recado" starts on the chosen day', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.tap(_day('2026-11-30'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nuevo recado'));
    await tester.pumpAndSettle();

    expect(find.text('nuevo 2026-11-30'), findsOneWidget);
  });

  testWidgets('only members who share show their shifts, in their colour', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    // Monday 30 November: Lucía works mornings; Roberto doesn't share.
    final cell = _day('2026-11-30');
    final chips = tester.widgetList<ShiftCodeChip>(
      find.descendant(of: cell, matching: find.byType(ShiftCodeChip)),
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

    await tester.tap(cell);
    await tester.pumpAndSettle();
    expect(find.text('Lunes, 30 de noviembre'), findsOneWidget);
    expect(find.text('Turnos'), findsOneWidget);
    expect(find.text('Lucía'), findsOneWidget);
    expect(find.text('Mañana 08:00–15:00'), findsOneWidget);
    final avatar = tester.widget<CircleAvatar>(
      find.descendant(
        of: find.byType(MemberAvatar),
        matching: find.byType(CircleAvatar),
      ),
    );
    expect(
      avatar.backgroundColor,
      PearyPalette.light.memberColorAt(slots[DemoStore.luciaUserId]!),
    );
  });

  testWidgets('the arrows change month and "Hoy" comes back', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Mes siguiente'));
    await tester.pumpAndSettle();
    expect(find.text('Diciembre de 2026'), findsOneWidget);
    expect(find.text('Martes, 1 de diciembre'), findsOneWidget);

    await tester.tap(find.text('Hoy').first);
    await tester.pumpAndSettle();
    expect(find.text('Noviembre de 2026'), findsOneWidget);
    expect(find.text('Domingo, 29 de noviembre'), findsOneWidget);
  });

  testWidgets('swiping changes month', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.fling(_day('2026-11-18'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Diciembre de 2026'), findsOneWidget);
  });

  testWidgets('a trailing day opens its month with that day chosen', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.tap(_day('2026-12-03'));
    await tester.pumpAndSettle();
    expect(find.text('Diciembre de 2026'), findsOneWidget);
    expect(find.text('Jueves, 3 de diciembre'), findsOneWidget);
    expect(find.text('Tutoría de Pablo'), findsOneWidget);
  });

  testWidgets('tapping an errand opens it', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Revisión del coche'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisión del coche'));
    await tester.pumpAndSettle();
    expect(
      find.text('recado 8b9c0d1e-2f3a-4b4c-9d5e-6f7a8b9c0db4'),
      findsOneWidget,
    );
  });

  testWidgets('shows the error with "Reintentar" and recovers', (
    tester,
  ) async {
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
    await tester.ensureVisible(find.text('Reintentar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Revisión del coche'), findsOneWidget);
  });

  testWidgets('a quiet day says so', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();

    // Sunday 6 December: no shifts shared and no errands.
    await tester.tap(_day('2026-12-06'));
    await tester.pumpAndSettle();
    expect(find.text('Día tranquilo'), findsOneWidget);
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
    expect(find.text('Lunes, 30 de noviembre'), findsOneWidget);

    // Midnight: the day that was today moves on, with its month.
    now = DateTime.utc(2026, 12, 1, 11);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.text('Diciembre de 2026'), findsOneWidget);
    expect(find.text('Martes, 1 de diciembre'), findsOneWidget);

    // Another day chosen by the user stays; only the today mark moves.
    await tester.tap(_day('2026-12-10'));
    await tester.pumpAndSettle();
    now = DateTime.utc(2026, 12, 2, 20);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Jueves, 10 de diciembre'), findsOneWidget);
    final mark = tester.widget<DayNumber>(
      find.descendant(of: _day('2026-12-02'), matching: find.byType(DayNumber)),
    );
    expect(mark.isToday, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('renders in dark mode', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(_app(store, theme: PearyTheme.dark()));
    await tester.pumpAndSettle();
    expect(find.text('Noviembre de 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
