import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:peary/app/theme.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';
import 'package:peary/features/calendar/data/shifts_repository.dart';
import 'package:peary/features/calendar/presentation/day_screen.dart';

/// "Now" for every calendar widget test: Sunday 29 November 2026, noon.
final DateTime kTestNow = DateTime(2026, 11, 29, 12);

/// A phone-sized screen (412 x 915 dp) so the month and its agenda fit.
void usePhoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1236, 2745);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// A screen of [size] dp, at three pixels per dp.
void useScreen(WidgetTester tester, Size size) {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// The day view and the screens it opens, at [kTestNow].
List<RouteBase> calendarDayTestRoutes() => [
  GoRoute(
    path: '/calendar/day/:date',
    redirect: (_, state) =>
        calendarDayFromPath(state.pathParameters['date']) == null
        ? '/calendar'
        : null,
    pageBuilder: (_, state) => calendarDayPage(state, now: kTestNow),
  ),
  GoRoute(
    path: '/errands/new',
    builder: (_, state) =>
        Scaffold(body: Text('nuevo ${state.uri.queryParameters['date']}')),
  ),
  GoRoute(
    path: '/errands/:errandId',
    builder: (_, state) =>
        Scaffold(body: Text('recado ${state.pathParameters['errandId']}')),
  ),
];

/// The app in demo mode on [initialLocation], with [routes] and a stub screen
/// for every other path the calendar navigates to.
Widget buildCalendarTestApp({
  required DemoStore store,
  required String initialLocation,
  required List<RouteBase> routes,
  List<Override> overrides = const [],
  ThemeData? theme,
}) {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      ...routes,
      GoRoute(
        path: '/stub/:what',
        builder: (_, state) =>
            Scaffold(body: Text('stub ${state.pathParameters['what']}')),
      ),
    ],
    errorBuilder: (_, state) => Scaffold(body: Text('route ${state.uri}')),
  );
  return ProviderScope(
    retry: (retryCount, error) => null,
    overrides: [
      appConfigProvider.overrideWithValue(
        const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: true),
      ),
      demoStoreProvider.overrideWithValue(store),
      ...overrides,
    ],
    child: MaterialApp.router(
      routerConfig: router,
      theme: theme ?? PearyTheme.light(),
      locale: const Locale('es', 'ES'),
      supportedLocales: const [Locale('es', 'ES')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    ),
  );
}

/// The demo shifts repository, recording every batch painted and able to
/// fail on demand.
class RecordingShiftsRepository extends DemoShiftsRepository {
  RecordingShiftsRepository(super.store);

  final List<List<ShiftDay>> painted = [];
  Object? failPaintWith;

  /// Holds every batch until completed.
  Completer<void>? paintGate;
  Object? failTypesWith;

  /// Holds and fails the shift types that are saved.
  Completer<void>? typeGate;
  Object? failTypeWith;
  int typeSaves = 0;

  @override
  Future<ShiftType> createShiftType(CreateShiftTypeRequest request) async {
    typeSaves++;
    await typeGate?.future;
    if (failTypeWith case final error?) throw error;
    return super.createShiftType(request);
  }

  Object? failGroupShiftsWith;

  @override
  Future<void> paintShifts(List<ShiftDay> days) async {
    painted.add(days);
    final error = failPaintWith;
    final gate = paintGate;
    if (gate != null) await gate.future;
    if (error != null) throw error;
    return super.paintShifts(days);
  }

  @override
  Future<List<ShiftType>> listShiftTypes() async {
    final error = failTypesWith;
    if (error != null) throw error;
    return super.listShiftTypes();
  }

  @override
  Future<GroupShifts> listGroupShifts(
    String groupId, {
    required String from,
    required String to,
  }) async {
    final error = failGroupShiftsWith;
    if (error != null) throw error;
    return super.listGroupShifts(groupId, from: from, to: to);
  }
}
