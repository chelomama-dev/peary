import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peary/app/app.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/auth_state.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/core/push/devices_repository.dart';
import 'package:peary/core/push/push_messaging.dart';
import 'package:peary/core/push/push_store.dart';
import 'package:peary/features/calendar/data/event_dtos.dart';
import 'package:peary/features/calendar/data/events_repository.dart';
import 'package:peary/features/calendar/data/shifts_repository.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/invitations/data/invitations_repository.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';
import 'package:peary/features/tasks/data/tasks_repository.dart';

import '../support/fake_push.dart';

const _boiler = 'Revisar la presión de la caldera';
const _boilerId = '11111111-1111-4111-8111-111111111111';
const _breadId = '22222222-2222-4222-8222-222222222222';
const _bread = 'Comprar pan y leche';
const _tutoriaId = '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a8b';

class _LoggingAuthenticator extends FakeAuthenticator {
  _LoggingAuthenticator(this.log, {super.signedIn});

  final List<String> log;

  @override
  Future<void> signOut() {
    log.add('signOut');
    return super.signOut();
  }
}

class _FlakyMeRepository extends DemoMeRepository {
  _FlakyMeRepository(super.store);

  bool failing = false;
  int calls = 0;
  String? userIdOverride;
  Completer<void>? gate;

  @override
  Future<MeResponse> getMe() async {
    calls++;
    await gate?.future;
    if (failing) throw const ApiException(message: 'Sin conexión.');
    final response = await super.getMe();
    final override = userIdOverride;
    if (override == null) return response;
    return MeResponse(
      userId: override,
      name: response.name,
      email: response.email,
      groups: response.groups,
      invitations: response.invitations,
    );
  }
}

class _CountingTasksRepository extends DemoTasksRepository {
  _CountingTasksRepository(super.store);

  int getTaskCalls = 0;

  @override
  Future<TaskItem> getTask(String groupId, String taskId) {
    getTaskCalls++;
    return super.getTask(groupId, taskId);
  }
}

class _CountingEventsRepository extends DemoEventsRepository {
  _CountingEventsRepository(super.store);

  int listEventsCalls = 0;
  int getEventCalls = 0;

  @override
  Future<List<EventItem>> listEvents(
    String groupId, {
    required String from,
    required String to,
  }) {
    listEventsCalls++;
    return super.listEvents(groupId, from: from, to: to);
  }

  @override
  Future<EventItem> getEvent(String groupId, String eventId) {
    getEventCalls++;
    return super.getEvent(groupId, eventId);
  }
}

/// The whole app on demo data, with the push provider faked.
class _App {
  _App({bool signedIn = true, DemoStore? store, FakePushMessaging? messaging})
    : store = store ?? DemoStore(now: DateTime(2026, 11, 28, 12)),
      log = [] {
    this.messaging = messaging ?? FakePushMessaging(log: log);
    devices = FakeDevicesRepository(log: log);
    auth = _LoggingAuthenticator(log, signedIn: signedIn);
    me = _FlakyMeRepository(this.store);
    tasks = _CountingTasksRepository(this.store);
    events = _CountingEventsRepository(this.store);
  }

  final DemoStore store;
  final List<String> log;
  final pushStore = InMemoryPushStore();
  late final FakePushMessaging messaging;
  late final FakeDevicesRepository devices;
  late final _LoggingAuthenticator auth;
  late final _FlakyMeRepository me;
  late final _CountingTasksRepository tasks;
  late final _CountingEventsRepository events;
  late ProviderContainer container;

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          pushMessagingProvider.overrideWithValue(messaging),
          pushStoreProvider.overrideWithValue(pushStore),
          devicesRepositoryProvider.overrideWithValue(devices),
          meRepositoryProvider.overrideWithValue(me),
          groupsRepositoryProvider.overrideWithValue(
            DemoGroupsRepository(store),
          ),
          tasksRepositoryProvider.overrideWithValue(tasks),
          invitationsRepositoryProvider.overrideWithValue(
            DemoInvitationsRepository(store),
          ),
          eventsRepositoryProvider.overrideWithValue(events),
          shiftsRepositoryProvider.overrideWithValue(
            DemoShiftsRepository(store),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const PearyApp();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  AuthController get session => container.read(authStateProvider.notifier);

  String? get groupId => container.read(currentGroupIdProvider);
}

PushMessage _taskPush(String taskId, {String? groupId, String? type}) =>
    PushMessage(
      title: 'Lucía te ha asignado',
      body: 'Una tarea',
      data: {
        'type': type ?? 'taskAssigned',
        'groupId': groupId ?? DemoStore.casaGroupId,
        'taskId': taskId,
      },
    );

PushMessage _eventPush({String? groupId, String? eventId}) => PushMessage(
  data: {
    'type': 'eventReminder',
    'groupId': groupId ?? DemoStore.casaGroupId,
    'eventId': eventId ?? _tutoriaId,
  },
);

Finder _taskScreen(String title) => find.widgetWithText(TextFormField, title);

void main() {
  setUpAll(() async {
    initializeAppTimeZones();
    await initializeDateFormatting(kSpanishLocale);
  });

  group('registration', () {
    testWidgets('registers once the signed-in user is loaded', (tester) async {
      final app = _App();

      await app.start(tester);

      expect(app.messaging.permissionRequests, 1);
      expect(app.devices.calls, ['PUT install-1 android fid-1']);
    });

    testWidgets('waits until /api/me answers', (tester) async {
      final app = _App()..me.failing = true;
      await app.start(tester);
      expect(app.devices.calls, isEmpty);

      app.me.failing = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(app.devices.calls, hasLength(1));
    });

    testWidgets('signed out, nothing is asked or sent until signing in', (
      tester,
    ) async {
      final app = _App(signedIn: false);
      await app.start(tester);
      expect(app.messaging.permissionRequests, 0);
      expect(app.devices.calls, isEmpty);
      expect(app.me.calls, 0);

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(app.devices.calls, hasLength(1));
    });

    testWidgets('the app works when the permission is denied', (tester) async {
      final app = _App();
      app.messaging.permissionError = StateError('denied');

      await app.start(tester);

      expect(find.text(_boiler), findsOneWidget);
      expect(app.devices.calls, hasLength(1));
    });

    testWidgets('a failing registration does not block the app', (tester) async {
      final app = _App();
      app.devices.registerError = const ApiException(message: 'Sin conexión.');

      await app.start(tester);

      expect(find.text(_boiler), findsOneWidget);
    });
  });

  group('end of the session', () {
    testWidgets('signing out removes the registration while the session is '
        'still valid, then unregisters', (tester) async {
      final app = _App();
      await app.start(tester);
      app.log.clear();

      await app.session.signOut();
      await tester.pumpAndSettle();

      expect(app.log, ['DELETE install-1', 'signOut', 'unregister']);
      expect(find.text('Iniciar sesión'), findsOneWidget);
    });

    testWidgets('signing out works offline', (tester) async {
      final app = _App();
      await app.start(tester);
      app.devices.unregisterError = const ApiException(message: 'Sin red.');

      await app.session.signOut();
      await tester.pumpAndSettle();

      expect(find.text('Iniciar sesión'), findsOneWidget);
    });

    testWidgets('an expired session unregisters without calling the API', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.devices.calls.clear();

      await app.session.handleSessionExpired();
      await tester.pumpAndSettle();

      expect(app.devices.calls, isEmpty);
      expect(app.messaging.unregistrations, 1);
    });

    testWidgets('an unregistration still pending is retried on resume', (
      tester,
    ) async {
      final app = _App(signedIn: false);
      app.pushStore.current = PushStoreStatus.registered;
      app.messaging.unregisterError = StateError('offline');
      await app.start(tester);
      expect(app.messaging.unregistrations, 0);
      app.messaging.unregisterError = null;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(app.messaging.unregistrations, 1);
      expect(app.devices.calls, isEmpty);
    });
  });

  group('in the foreground', () {
    testWidgets('shows the notification and refreshes the task list', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.store.createTask(
        DemoStore.casaGroupId,
        const CreateTaskRequest(
          title: 'Sacar la basura',
          dueDate: '2026-11-20',
        ),
      );
      expect(find.text('Sacar la basura'), findsNothing);

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text('Lucía te ha asignado\nUna tarea'), findsOneWidget);
      expect(find.text('Sacar la basura'), findsOneWidget);
    });

    testWidgets('«Ver» opens what the notification is about', (tester) async {
      final app = _App();
      await app.start(tester);

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver'));
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsOneWidget);
    });

    testWidgets('the notice goes away on its own', (tester) async {
      final app = _App();
      await app.start(tester);

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('nothing is shown when signed out', (tester) async {
      final app = _App(signedIn: false);
      await app.start(tester);

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('refreshes the open task detail', (tester) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      final before = app.tasks.getTaskCalls;

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(app.tasks.getTaskCalls, greaterThan(before));
    });

    testWidgets('event push refreshes the calendar and open event detail', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_eventPush());
      await tester.pumpAndSettle();
      final listBefore = app.events.listEventsCalls;
      final detailBefore = app.events.getEventCalls;

      app.messaging.foreground.add(_eventPush());
      await tester.pumpAndSettle();

      expect(app.events.getEventCalls, greaterThan(detailBefore));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(app.events.listEventsCalls, greaterThan(listBefore));
    });
  });

  group('tap with the app in the background', () {
    for (final type in ['taskAssigned', 'taskReminder']) {
      testWidgets('$type opens the task, over the task list', (tester) async {
        final app = _App();
        await app.start(tester);

        app.messaging.opened.add(_taskPush(_boilerId, type: type));
        await tester.pumpAndSettle();
        expect(_taskScreen(_boiler), findsOneWidget);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Nueva tarea'), findsOneWidget);
      });
    }

    testWidgets('eventReminder opens the event, over the calendar', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);

      app.messaging.opened.add(_eventPush());
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(TextFormField, 'Tutoría de Pablo'),
        findsOneWidget,
      );

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Nueva cita'), findsOneWidget);
    });

    testWidgets('a second task replaces the one on screen', (tester) async {
      final app = _App();
      await app.start(tester);

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      app.messaging.opened.add(_taskPush(_breadId));
      await tester.pumpAndSettle();

      expect(_taskScreen(_bread), findsOneWidget);
      expect(_taskScreen(_boiler), findsNothing);
    });

    testWidgets('a task of another group selects that group first', (
      tester,
    ) async {
      final app = _App();
      final task = app.store.createTask(
        DemoStore.playaGroupId,
        const CreateTaskRequest(title: 'Regar las plantas'),
      );
      await app.start(tester);
      expect(app.groupId, DemoStore.casaGroupId);

      app.messaging.opened.add(
        _taskPush(task.taskId, groupId: DemoStore.playaGroupId),
      );
      await tester.pumpAndSettle();

      expect(app.groupId, DemoStore.playaGroupId);
      expect(_taskScreen('Regar las plantas'), findsOneWidget);
    });

    testWidgets('a group joined since the last /api/me is found', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      final joined = app.store.createGroup(
        const CreateGroupRequest(name: 'Piso', timeZone: 'Europe/Madrid'),
      );
      final task = app.store.createTask(
        joined.groupId,
        const CreateTaskRequest(title: 'Pagar la luz'),
      );

      app.messaging.opened.add(
        _taskPush(task.taskId, groupId: joined.groupId),
      );
      await tester.pumpAndSettle();

      expect(app.groupId, joined.groupId);
      expect(_taskScreen('Pagar la luz'), findsOneWidget);
    });

    testWidgets('a group the user is no longer in shows the error state', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);

      app.messaging.opened.add(
        _taskPush('t-1', groupId: DemoStore.abuelaGroupId),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reintentar'), findsOneWidget);
      expect(app.groupId, DemoStore.casaGroupId);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a task that is gone shows the error state', (tester) async {
      final app = _App();
      await app.start(tester);

      app.messaging.opened.add(_taskPush('gone'));
      await tester.pumpAndSettle();

      expect(find.text('Reintentar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an event that is gone shows the error state', (tester) async {
      final app = _App();
      await app.start(tester);

      app.messaging.opened.add(_eventPush(eventId: 'gone'));
      await tester.pumpAndSettle();

      expect(find.text('Esta cita ya no está'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('unknown types and malformed data are ignored', (tester) async {
      final app = _App();
      await app.start(tester);

      app.messaging.opened.add(const PushMessage(data: {'type': 'other'}));
      app.messaging.opened.add(const PushMessage());
      await tester.pumpAndSettle();

      expect(find.text('Nueva tarea'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('tap that starts the app', () {
    testWidgets('opens the task once the app is ready', (tester) async {
      final app = _App()..messaging.initialMessage = _taskPush(_boilerId);

      await app.start(tester);

      expect(_taskScreen(_boiler), findsOneWidget);
    });

    testWidgets('opens the event once the app is ready', (tester) async {
      final app = _App()..messaging.initialMessage = _eventPush();

      await app.start(tester);

      expect(
        find.widgetWithText(TextFormField, 'Tutoría de Pablo'),
        findsOneWidget,
      );
    });

    testWidgets('waits through the startup error', (tester) async {
      final app = _App()
        ..me.failing = true
        ..messaging.initialMessage = _taskPush(_boilerId);
      await app.start(tester);

      app.me.failing = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsOneWidget);
    });

    testWidgets('waits through the onboarding', (tester) async {
      final app = _App(
        store: DemoStore(
          now: DateTime(2026, 11, 28, 12),
          startWithoutGroups: true,
        ),
      )..messaging.initialMessage = _taskPush(
        _boilerId,
        groupId: DemoStore.abuelaGroupId,
      );
      await app.start(tester);
      expect(find.text('Reintentar'), findsNothing);

      await app.container
          .read(meProvider.notifier)
          .acceptInvitation(DemoStore.abuelaInvitationId);
      await tester.pumpAndSettle();

      // In the group now, but the task is not there: the error state.
      expect(app.groupId, DemoStore.abuelaGroupId);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets(
      'pending tap for user A is dropped on session expiry before user B '
      'in the same group signs in',
      (tester) async {
        final app = _App()..me.userIdOverride = 'user-a';
        await app.start(tester);

        // User A opens a dirty form so the tap waits on the confirmation
        // dialog, then the session expires before confirming.
        await tester.tap(find.text('Nueva tarea'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).first, 'Borrador');
        app.messaging.opened.add(_taskPush(_boilerId));
        await tester.pumpAndSettle();
        expect(find.text('¿Descartar los cambios?'), findsOneWidget);

        await app.session.handleSessionExpired();
        await tester.pumpAndSettle();

        app.me.userIdOverride = 'user-b';
        await tester.tap(find.text('Iniciar sesión'));
        await tester.pumpAndSettle();

        expect(find.text('Nueva tarea'), findsOneWidget);
        expect(_taskScreen(_boiler), findsNothing);
      },
    );

    testWidgets(
      'cold start with A dead session drops the initial tap before user B '
      'in the same group signs in',
      (tester) async {
        final app = _App()
          ..me.userIdOverride = 'user-a'
          ..me.failing = true
          ..messaging.initialMessage = _taskPush(_boilerId);
        await app.start(tester);

        await app.session.handleSessionExpired();
        await tester.pumpAndSettle();

        app.me
          ..failing = false
          ..userIdOverride = 'user-b';
        await tester.tap(find.text('Iniciar sesión'));
        await tester.pumpAndSettle();

        expect(find.text('Nueva tarea'), findsOneWidget);
        expect(_taskScreen(_boiler), findsNothing);
      },
    );

    testWidgets(
      'tap received on the sign-in screen after A signed out is ignored '
      'when user B in the same group signs in',
      (tester) async {
        final app = _App()..me.userIdOverride = 'user-a';
        await app.start(tester);

        await app.session.signOut();
        await tester.pumpAndSettle();

        app.messaging.opened.add(_taskPush(_boilerId));
        await tester.pumpAndSettle();

        app.me.userIdOverride = 'user-b';
        await tester.tap(find.text('Iniciar sesión'));
        await tester.pumpAndSettle();

        expect(find.text('Nueva tarea'), findsOneWidget);
        expect(_taskScreen(_boiler), findsNothing);
      },
    );

    testWidgets('is not replayed after signing out', (tester) async {
      final app = _App()
        ..me.failing = true
        ..messaging.initialMessage = _taskPush(_boilerId);
      await app.start(tester);

      await app.session.signOut();
      await tester.pumpAndSettle();
      app.me.failing = false;
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(find.text('Nueva tarea'), findsOneWidget);
      expect(_taskScreen(_boiler), findsNothing);
    });

    testWidgets('an opened notification is not opened again after signing '
        'in again', (tester) async {
      final app = _App()..messaging.initialMessage = _taskPush(_boilerId);
      await app.start(tester);

      await app.session.signOut();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(find.text('Nueva tarea'), findsOneWidget);
    });

    testWidgets(
      'in-flight /api/me refresh from user A does not navigate after user B '
      'signs in',
      (tester) async {
        final app = _App()..me.userIdOverride = 'user-a';
        await app.start(tester);

        final gate = Completer<void>();
        app.me.gate = gate;
        // Group not in cached /api/me triggers a refresh inside _open.
        app.messaging.opened.add(
          _taskPush(_boilerId, groupId: DemoStore.abuelaGroupId),
        );
        await tester.pump();
        await tester.pump();

        // While user A's refresh is paused, A signs out and B signs in.
        app.me.gate = null;
        await app.session.signOut();
        await tester.pumpAndSettle();
        app.me.userIdOverride = 'user-b';
        await tester.tap(find.text('Iniciar sesión'));
        await tester.pumpAndSettle();

        gate.complete();
        await tester.pumpAndSettle();

        expect(find.text('Nueva tarea'), findsOneWidget);
        expect(find.text('Reintentar'), findsNothing);
      },
    );
  });

  group('unsaved changes guard', () {
    testWidgets('dirty task form asks before navigating; cancelling keeps it', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);

      await tester.tap(find.text('Nueva tarea'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Sin guardar',
      );

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text('¿Descartar los cambios?'), findsOneWidget);
      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, 'Sin guardar'), findsOneWidget);
      expect(_taskScreen(_boiler), findsNothing);
    });

    testWidgets('dirty task form navigates when discarding via «Ver»', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);

      await tester.tap(find.text('Nueva tarea'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Sin guardar',
      );

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver'));
      await tester.pumpAndSettle();

      expect(find.text('¿Descartar los cambios?'), findsOneWidget);
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsOneWidget);
    });

    testWidgets('clean task form opens notification without asking', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);

      await tester.tap(find.text('Nueva tarea'));
      await tester.pumpAndSettle();

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text('¿Descartar los cambios?'), findsNothing);
      expect(_taskScreen(_boiler), findsOneWidget);
    });

    testWidgets('a second tap while the discard dialog is open does not '
        'stack dialogs', (tester) async {
      final app = _App();
      await app.start(tester);

      await tester.tap(find.text('Nueva tarea'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Sin guardar',
      );

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      app.messaging.opened.add(_taskPush(_breadId));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();

      // After discarding, the form is gone, so the queued second tap opens.
      expect(_taskScreen(_bread), findsOneWidget);
    });

    testWidgets('dirty event form asks before navigating', (tester) async {
      final app = _App();
      await app.start(tester);

      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nueva cita'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Cita borrador',
      );

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text('¿Descartar los cambios?'), findsOneWidget);
      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(TextFormField, 'Cita borrador'),
        findsOneWidget,
      );
    });

    testWidgets('dirty shift type form asks before navigating', (tester) async {
      final app = _App();
      await app.start(tester);

      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Pintar mis turnos'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mis turnos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nuevo turno'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Guardia');

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text('¿Descartar los cambios?'), findsOneWidget);
      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, 'Guardia'), findsOneWidget);
    });

    testWidgets('paint screen with unsaved days asks before navigating', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);

      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Pintar mis turnos'));
      await tester.pumpAndSettle();
      // Tap a day cell to create an unsaved change before debounce fires.
      await tester.tap(find.text('15').first);
      await tester.pump(const Duration(milliseconds: 100));

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pump();
      await tester.pump();

      expect(find.text('¿Descartar los cambios?'), findsOneWidget);
      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();

      expect(find.text('Pintar mis turnos'), findsOneWidget);
      expect(_taskScreen(_boiler), findsNothing);
    });
  });
}
