import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/calendar/data/event_dtos.dart';
import 'package:peary/features/calendar/data/events_repository.dart';
import 'package:peary/features/calendar/presentation/event_form_screen.dart';

import 'calendar_test_app.dart';

const _tutoriaId = '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a8b';

class _RecordingEventsRepository extends DemoEventsRepository {
  _RecordingEventsRepository(super.store);

  final List<Map<String, dynamic>> created = [];
  final List<Map<String, dynamic>> updated = [];
  Object? failWith;

  @override
  Future<EventItem> createEvent(
    String groupId,
    CreateEventRequest request,
  ) async {
    created.add(request.toJson());
    final error = failWith;
    if (error != null) throw error;
    return super.createEvent(groupId, request);
  }

  @override
  Future<EventItem> updateEvent(
    String groupId,
    String eventId,
    UpdateEventRequest request,
  ) async {
    updated.add(request.toJson());
    return super.updateEvent(groupId, eventId, request);
  }
}

Widget _app(
  DemoStore store,
  _RecordingEventsRepository events, {
  required String location,
}) =>
    buildCalendarTestApp(
      store: store,
      initialLocation: '/start',
      overrides: [eventsRepositoryProvider.overrideWithValue(events)],
      routes: [
        GoRoute(
          path: '/start',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => context.push(location),
              child: const Text('Abrir'),
            ),
          ),
        ),
        GoRoute(
          path: '/groups/:groupId/events/new',
          builder: (_, state) => EventFormScreen(
            groupId: state.pathParameters['groupId']!,
            initialDate: state.uri.queryParameters['date'],
            now: kTestNow,
          ),
        ),
        GoRoute(
          path: '/groups/:groupId/events/:eventId',
          builder: (_, state) => EventFormScreen(
            groupId: state.pathParameters['groupId']!,
            eventId: state.pathParameters['eventId'],
            now: kTestNow,
          ),
        ),
      ],
    );

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('Abrir'));
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester, String label) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  late DemoStore store;
  late _RecordingEventsRepository events;

  setUp(() {
    store = DemoStore(now: kTestNow);
    events = _RecordingEventsRepository(store);
  });

  testWidgets('creates a whole-day event for the chosen day and the group', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      _app(
        store,
        events,
        location: '/groups/${DemoStore.casaGroupId}/events/new?date=2026-12-24',
      ),
    );
    await _open(tester);

    expect(find.text('Nueva cita'), findsOneWidget);
    expect(find.text('jue, 24 dic 2026'), findsNWidgets(2));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Título'),
      'Cena de Nochebuena',
    );
    await tester.tap(find.text('Todo el día'));
    await tester.pumpAndSettle();
    await _save(tester, 'Guardar cita');

    expect(events.created.single, {
      'title': 'Cena de Nochebuena',
      'notes': null,
      'location': null,
      'startDate': '2026-12-24',
      'startTime': null,
      'endDate': '2026-12-24',
      'endTime': null,
      'participantIds': <String>[],
      'reminderMinutesBefore': null,
    });
    expect(find.text('Abrir'), findsOneWidget);
  });

  testWidgets('validates on the client exactly as the contract says', (
    tester,
  ) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      _app(
        store,
        events,
        location: '/groups/${DemoStore.casaGroupId}/events/new?date=2026-12-24',
      ),
    );
    await _open(tester);

    await _save(tester, 'Guardar cita');
    expect(find.text('Escribe un título para la cita.'), findsOneWidget);
    expect(events.created, isEmpty);
  });

  testWidgets('shows the API message when saving fails', (tester) async {
    usePhoneScreen(tester);
    events.failWith = const ApiException(
      statusCode: 400,
      message: 'Los datos enviados no son válidos.',
      validationErrors: {
        'endTime': ['The event must end after it starts.'],
      },
    );
    await tester.pumpWidget(
      _app(
        store,
        events,
        location: '/groups/${DemoStore.casaGroupId}/events/new?date=2026-12-24',
      ),
    );
    await _open(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Título'),
      'Cena',
    );
    await _save(tester, 'Guardar cita');
    expect(find.text('Revisa la hora de fin.'), findsOneWidget);
  });

  testWidgets('opens an event and sends only what changed', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      _app(
        store,
        events,
        location: '/groups/${DemoStore.casaGroupId}/events/$_tutoriaId',
      ),
    );
    await _open(tester);

    expect(find.text('Cita'), findsOneWidget);
    expect(find.text('Tutoría de Pablo'), findsOneWidget);
    expect(find.text('17:00'), findsOneWidget);
    expect(find.text('17:45'), findsOneWidget);
    expect(find.text('1 hora antes'), findsOneWidget);

    // Switching to a whole-day event clears the times and the reminder.
    await tester.tap(find.text('Todo el día'));
    await tester.pumpAndSettle();
    await _save(tester, 'Guardar cambios');

    expect(events.updated.single, {
      'startTime': null,
      'endTime': null,
      'reminderMinutesBefore': null,
    });
  });

  testWidgets('deleting asks first', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      _app(
        store,
        events,
        location: '/groups/${DemoStore.casaGroupId}/events/$_tutoriaId',
      ),
    );
    await _open(tester);

    await tester.tap(find.byTooltip('Borrar cita'));
    await tester.pumpAndSettle();
    expect(find.text('¿Borrar la cita?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Borrar'));
    await tester.pumpAndSettle();

    expect(
      () => store.getEvent(DemoStore.casaGroupId, _tutoriaId),
      throwsA(isA<ApiException>()),
    );
  });

  testWidgets('a missing event says so with "Reintentar"', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      _app(
        store,
        events,
        location: '/groups/${DemoStore.casaGroupId}/events/no-such-event',
      ),
    );
    await _open(tester);

    expect(find.text('Esta cita ya no está'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
  });
}
