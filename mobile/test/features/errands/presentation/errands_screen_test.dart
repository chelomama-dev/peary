import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/core/models/user_ref.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';

import 'errand_test_app.dart';

Errand _errand(
  String title, {
  String date = '2026-11-29',
  String? startTime,
  ErrandRecurrence recurrence = ErrandRecurrence.none,
  ErrandStatus status = ErrandStatus.open,
  UserRef? completedBy,
}) => Errand(
  errandId: title,
  title: title,
  category: ErrandCategory.other,
  notes: null,
  assignee: null,
  date: date,
  startTime: startTime,
  endTime: null,
  location: null,
  recurrence: recurrence,
  reminder: ErrandReminder.none,
  status: status,
  completedAt: status == ErrandStatus.done
      ? DateTime.utc(2026, 11, 28, 18)
      : null,
  completedBy: completedBy,
  createdBy: null,
  createdAt: DateTime.utc(2026, 11, 20),
  updatedAt: DateTime.utc(2026, 11, 20),
);

/// Holds the group, and so its time zone, until [gate] completes.
class _SlowGroupsRepository extends DemoGroupsRepository {
  _SlowGroupsRepository(super.store);

  final gate = Completer<void>();

  @override
  Future<GroupDetail> getGroup(String groupId) async {
    await gate.future;
    return super.getGroup(groupId);
  }
}

Finder _card(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(Card));

Finder _inCard(String title, Finder finder) =>
    find.descendant(of: _card(title), matching: finder);

/// The list is lazy: scrolls until [text] is built.
Future<void> _scrollTo(WidgetTester tester, String text) =>
    tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  late DemoStore store;
  late RecordingErrandsRepository errands;
  setUp(() {
    store = DemoStore(now: kTestNow);
    errands = RecordingErrandsRepository(store);
  });

  Future<void> pump(
    WidgetTester tester, {
    DateTime Function()? clock,
    ThemeData? theme,
  }) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      buildErrandsTestApp(
        store: store,
        errands: errands,
        clock: clock,
        theme: theme,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows loading while the errands come', (tester) async {
    errands.onList = (_) => Completer<ErrandsPage>().future;
    await tester.pumpWidget(
      buildErrandsTestApp(store: store, errands: errands),
    );
    await tester.pump();

    expect(find.text('Cargando recados…'), findsOneWidget);
  });

  testWidgets('says when there is nothing to do', (tester) async {
    errands.onList = (_) async =>
        const ErrandsPage(items: [], nextCursor: null);
    await pump(tester);

    expect(find.text('Nada pendiente. ¡Qué tranquilidad!'), findsOneWidget);
    expect(find.text('Nuevo recado'), findsOneWidget);
    expect(find.byType(RefreshIndicator), findsOneWidget);
  });

  testWidgets('shows the error with "Reintentar" and recovers', (tester) async {
    errands.failListWith = const ApiException(
      statusCode: 500,
      message: 'El servidor ha tenido un problema.',
    );
    await pump(tester);
    expect(find.text('El servidor ha tenido un problema.'), findsOneWidget);

    errands.failListWith = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Revisar la presión de la caldera'), findsOneWidget);
  });

  testWidgets('pulling down loads again', (tester) async {
    await pump(tester);
    store.createErrand(
      DemoStore.casaGroupId,
      const CreateErrandRequest(title: 'Recién apuntado', date: '2026-11-20'),
    );

    await tester.fling(
      find.text('Revisar la presión de la caldera'),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();

    expect(find.text('Recién apuntado'), findsOneWidget);
  });

  testWidgets('each errand says its category, when, where and who', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Atrasados'), findsOneWidget);
    expect(find.text('Hoy'), findsAtLeastNWidgets(1));
    const car = 'Revisión del coche';
    await _scrollTo(tester, car);
    expect(_inCard(car, find.text('🚗')), findsOneWidget);
    expect(_inCard(car, find.text('Hoy · 10:00–11:00')), findsOneWidget);
    expect(_inCard(car, find.text('Taller Hermanos Gil')), findsOneWidget);
    expect(_inCard(car, find.text('Roberto')), findsOneWidget);

    const bread = 'Comprar pan y leche';
    expect(_inCard(bread, find.text('Todos')), findsOneWidget);
    expect(_inCard(bread, find.text('Hoy')), findsOneWidget);
    expect(_inCard(bread, find.text('Cada día')), findsOneWidget);
  });

  testWidgets('an overdue date stands out in the error colour', (tester) async {
    await pump(tester);

    const boiler = 'Revisar la presión de la caldera';
    final date = tester.widget<Text>(_inCard(boiler, find.text('Ayer')));
    final scheme = Theme.of(tester.element(find.text(boiler))).colorScheme;
    expect(date.style?.color, scheme.error);
    expect(
      tester.widget<Text>(find.text('Atrasados')).style?.color,
      scheme.error,
    );
  });

  testWidgets('"Míos" shows what is mine or for everyone', (tester) async {
    await pump(tester);

    await tester.tap(find.widgetWithText(FilterChip, 'Míos'));
    await tester.pumpAndSettle();

    expect(find.text('Revisar la presión de la caldera'), findsOneWidget);
    expect(find.text('Comprar pan y leche'), findsOneWidget);
    // Lucía's.
    expect(find.text('Recoger la secadora'), findsNothing);
  });

  testWidgets('filters by category, and a tap again shows all', (tester) async {
    await pump(tester);
    final health = find.widgetWithText(FilterChip, '🩺 Salud');
    await tester.scrollUntilVisible(
      health,
      100,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('errand-filters')),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    await tester.tap(health);
    await tester.pumpAndSettle();
    expect(find.text('Dentista de Pablo'), findsOneWidget);
    expect(find.text('Comprar pan y leche'), findsNothing);

    await tester.tap(health);
    await tester.pumpAndSettle();
    expect(find.text('Comprar pan y leche'), findsOneWidget);
  });

  testWidgets('an empty filter offers to see them all', (tester) async {
    errands.onList = (_) async =>
        const ErrandsPage(items: [], nextCursor: null);
    await pump(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'Míos'));
    await tester.pumpAndSettle();
    expect(find.text('No hay recados con este filtro'), findsOneWidget);

    await tester.tap(find.text('Ver todos'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Míos'))
          .selected,
      isFalse,
    );
  });

  testWidgets('"Hechos" shows the done ones and reopens them', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Hechos'));
    await tester.pumpAndSettle();
    expect(find.text('Cambiar las sábanas'), findsOneWidget);
    expect(find.textContaining('Hecho por Lucía'), findsOneWidget);

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(find.text('Recado reabierto.'), findsOneWidget);
    expect(find.text('Cambiar las sábanas'), findsNothing);
  });

  testWidgets('says "Cuenta eliminada" for who did it', (tester) async {
    errands.onList = (_) async => ErrandsPage(
      items: [_errand('Regar', status: ErrandStatus.done)],
      nextCursor: null,
    );
    await pump(tester);

    expect(find.textContaining('Hecho por Cuenta eliminada'), findsOneWidget);
  });

  testWidgets('completing a repeating errand says when the next one is', (
    tester,
  ) async {
    await pump(tester);

    await _scrollTo(tester, 'Comprar pan y leche');
    await scrollAndTap(
      tester,
      _inCard('Comprar pan y leche', find.byType(Checkbox)),
    );

    expect(find.text('Recado hecho. Siguiente: Mañana'), findsOneWidget);
    expect(_inCard('Comprar pan y leche', find.text('Mañana')), findsOneWidget);
  });

  testWidgets('shows the API message when completing fails', (tester) async {
    errands.failCompleteWith = const ApiException(
      statusCode: 409,
      detail: 'Este recado ya está hecho.',
      message: 'Este recado ya está hecho.',
    );
    await pump(tester);

    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();

    expect(find.text('Este recado ya está hecho.'), findsOneWidget);
  });

  testWidgets('loads more, and retries a page that failed', (tester) async {
    var fail = true;
    errands.onList = (cursor) async {
      if (cursor == null) {
        return ErrandsPage(items: [_errand('Primero')], nextCursor: 'two');
      }
      if (fail) {
        fail = false;
        throw const ApiException(statusCode: 500, message: 'Sin conexión.');
      }
      return ErrandsPage(items: [_errand('Segundo')], nextCursor: null);
    };
    await pump(tester);

    await tester.tap(find.text('Cargar más'));
    await tester.pumpAndSettle();
    expect(find.text('Primero'), findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Segundo'), findsOneWidget);
    expect(find.text('Cargar más'), findsNothing);
  });

  testWidgets("today is the group's, and moves with its midnight", (
    tester,
  ) async {
    errands.onList = (_) async => ErrandsPage(
      items: [
        _errand('El 29', date: '2026-11-29'),
        _errand('El 30', date: '2026-11-30'),
      ],
      nextCursor: null,
    );
    // 29 November 23:59 in Madrid.
    var now = DateTime.utc(2026, 11, 29, 22, 59);
    await pump(tester, clock: () => now);
    expect(find.text('Atrasados'), findsNothing);
    expect(find.text('Próximos'), findsOneWidget);

    now = DateTime.utc(2026, 11, 29, 23);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.text('Atrasados'), findsOneWidget);
    expect(find.text('Próximos'), findsNothing);

    now = DateTime.utc(2026, 12, 3, 10);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Hoy'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("waits for the group's time zone before sorting by day", (
    tester,
  ) async {
    store.updateGroup(
      DemoStore.casaGroupId,
      const UpdateGroupRequest(timeZone: 'America/Los_Angeles'),
    );
    errands.onList = (_) async => ErrandsPage(
      items: [_errand('El 28', date: '2026-11-28')],
      nextCursor: null,
    );
    // Still the 28th in Los Angeles.
    final now = DateTime.utc(2026, 11, 29, 2);
    await pump(tester, clock: () => now);

    expect(find.text('Hoy'), findsAtLeastNWidgets(1));
    expect(find.text('Atrasados'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("no day is sorted before the group's time zone is known", (
    tester,
  ) async {
    usePhoneScreen(tester);
    final groups = _SlowGroupsRepository(store);
    await tester.pumpWidget(
      buildErrandsTestApp(
        store: store,
        errands: errands,
        overrides: [groupsRepositoryProvider.overrideWithValue(groups)],
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Cargando recados…'), findsOneWidget);
    expect(find.text('Atrasados'), findsNothing);

    groups.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Atrasados'), findsOneWidget);
  });

  testWidgets('tapping an errand opens it', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Revisar la presión de la caldera'));
    await tester.pumpAndSettle();

    expect(find.text('Marcar como hecho'), findsOneWidget);
  });

  testWidgets('renders in dark mode with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, theme: ThemeData.dark(useMaterial3: true));

    expect(tester.takeException(), isNull);
  });
}
