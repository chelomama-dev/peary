import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
import 'package:peary/features/attachments/data/attachments_repository.dart';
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

import '../features/calendar/presentation/calendar_test_app.dart';
import '../support/fake_push.dart';
import 'package:peary/core/models/patch_field.dart';

const _boiler = 'Revisar la presión de la caldera';
const _boilerId = '11111111-1111-4111-8111-111111111111';
const _breadId = '22222222-2222-4222-8222-222222222222';
const _bread = 'Comprar pan y leche';
const _tutoriaId = '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a8b';

class _LoggingAuthenticator extends FakeAuthenticator {
  _LoggingAuthenticator(this.log, {super.signedIn});

  final List<String> log;

  /// Holds and fails reading the stored session.
  Completer<void>? readGate;
  Object? readError;

  @override
  Future<bool> isSignedIn() async {
    await readGate?.future;
    if (readError case final error?) throw error;
    return super.isSignedIn();
  }

  @override
  Future<void> signOut({String? idTokenHint}) {
    log.add('signOut');
    return super.signOut();
  }
}

class _FlakyMeRepository extends DemoMeRepository {
  _FlakyMeRepository(super.store);

  bool failing = false;
  int calls = 0;
  String? userIdOverride;

  /// A group of the demo the user is no longer in.
  String? leftGroupId;
  Completer<void>? gate;

  @override
  Future<MeResponse> getMe() async {
    calls++;
    await gate?.future;
    if (failing) throw const ApiException(message: 'Sin conexión.');
    final response = await super.getMe();
    return MeResponse(
      userId: userIdOverride ?? response.userId,
      name: response.name,
      email: response.email,
      groups: [
        for (final group in response.groups)
          if (group.groupId != leftGroupId) group,
      ],
      invitations: response.invitations,
    );
  }
}

class _GatedGroupsRepository extends DemoGroupsRepository {
  _GatedGroupsRepository(super.store);

  Completer<void>? gate;

  @override
  Future<GroupDetail> getGroup(String groupId) async {
    await gate?.future;
    return super.getGroup(groupId);
  }
}

class _CountingTasksRepository extends DemoTasksRepository {
  _CountingTasksRepository(super.store);

  int getTaskCalls = 0;
  Object? readError;

  /// Holds and fails what is saved.
  Completer<void>? saveGate;
  Object? saveError;

  int saves = 0;

  Future<void> _save() async {
    saves++;
    await saveGate?.future;
    if (saveError case final error?) throw error;
  }

  @override
  Future<TaskItem> getTask(String groupId, String taskId) async {
    getTaskCalls++;
    if (readError case final error?) throw error;
    return super.getTask(groupId, taskId);
  }

  @override
  Future<TasksPage> listTasks(
    String groupId, {
    TaskStatus status = TaskStatus.open,
    String? assignee,
    String? cursor,
    int limit = 50,
  }) async {
    if (readError case final error?) throw error;
    return super.listTasks(
      groupId,
      status: status,
      assignee: assignee,
      cursor: cursor,
      limit: limit,
    );
  }

  @override
  Future<TaskItem> createTask(String groupId, CreateTaskRequest request) async {
    await _save();
    return super.createTask(groupId, request);
  }

  @override
  Future<TaskItem> updateTask(
    String groupId,
    String taskId,
    UpdateTaskRequest request,
  ) async {
    await _save();
    return super.updateTask(groupId, taskId, request);
  }

  @override
  Future<void> deleteTask(String groupId, String taskId) async {
    await _save();
    return super.deleteTask(groupId, taskId);
  }
}

class _CountingEventsRepository extends DemoEventsRepository {
  _CountingEventsRepository(super.store);

  int listEventsCalls = 0;
  int getEventCalls = 0;
  Object? readError;

  /// Holds and fails what is saved.
  Completer<void>? saveGate;
  Object? saveError;

  int saves = 0;

  Future<void> _save() async {
    saves++;
    await saveGate?.future;
    if (saveError case final error?) throw error;
  }

  @override
  Future<EventItem> createEvent(
    String groupId,
    CreateEventRequest request,
  ) async {
    await _save();
    return super.createEvent(groupId, request);
  }

  @override
  Future<EventItem> updateEvent(
    String groupId,
    String eventId,
    UpdateEventRequest request,
  ) async {
    await _save();
    return super.updateEvent(groupId, eventId, request);
  }

  @override
  Future<List<EventItem>> listEvents(
    String groupId, {
    required String from,
    required String to,
  }) async {
    listEventsCalls++;
    if (readError case final error?) throw error;
    return super.listEvents(groupId, from: from, to: to);
  }

  @override
  Future<EventItem> getEvent(String groupId, String eventId) async {
    getEventCalls++;
    if (readError case final error?) throw error;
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
    groups = _GatedGroupsRepository(this.store);
    tasks = _CountingTasksRepository(this.store);
    events = _CountingEventsRepository(this.store);
    shifts = RecordingShiftsRepository(this.store);
  }

  final DemoStore store;
  final List<String> log;
  final pushStore = InMemoryPushStore();
  late final FakePushMessaging messaging;
  late final FakeDevicesRepository devices;
  late final _LoggingAuthenticator auth;
  late final _FlakyMeRepository me;
  late final _GatedGroupsRepository groups;
  late final _CountingTasksRepository tasks;
  late final _CountingEventsRepository events;
  late final RecordingShiftsRepository shifts;
  late ProviderContainer container;

  Future<void> start(WidgetTester tester, {bool settle = true}) async {
    await tester.pumpWidget(
      ProviderScope(
        // Another start is another process.
        key: UniqueKey(),
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          pushMessagingProvider.overrideWithValue(messaging),
          pushStoreProvider.overrideWithValue(pushStore),
          devicesRepositoryProvider.overrideWithValue(devices),
          meRepositoryProvider.overrideWithValue(me),
          groupsRepositoryProvider.overrideWithValue(groups),
          tasksRepositoryProvider.overrideWithValue(tasks),
          attachmentsRepositoryProvider.overrideWithValue(
            DemoAttachmentsRepository(store),
          ),
          invitationsRepositoryProvider.overrideWithValue(
            DemoInvitationsRepository(store),
          ),
          eventsRepositoryProvider.overrideWithValue(events),
          shiftsRepositoryProvider.overrideWithValue(shifts),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const PearyApp();
          },
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  AuthController get session => container.read(authStateProvider.notifier);

  int get saves => tasks.saves + events.saves + shifts.typeSaves;

  String? get groupId => container.read(currentGroupIdProvider);

  /// Somebody else renames what is on screen.
  void renameTask(String title) => store.updateTask(
    DemoStore.casaGroupId,
    _boilerId,
    UpdateTaskRequest(title: PatchField.value(title)),
  );

  void renameEvent(String title) => store.updateEvent(
    DemoStore.casaGroupId,
    _tutoriaId,
    UpdateEventRequest(title: title),
  );
}

PushMessage _taskPush(
  String taskId, {
  String? groupId,
  String? type,
  String? id,
}) => PushMessage(
      id: id,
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

const _offline = ApiException(message: 'Sin conexión.');

/// A filled in form with its save button tapped, and how to end that save.
typedef _Saving = Future<Completer<void>> Function(
  WidgetTester tester,
  _App app, {
  Object? error,
});

Future<void> _tapSave(WidgetTester tester, String label) async {
  // The text field scrolls to its cursor first.
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pump();
}

Future<void> _openNewTask(WidgetTester tester) async {
  await tester.tap(find.text('Nueva tarea'));
  await tester.pumpAndSettle();
}

Future<void> _openNewEvent(WidgetTester tester) async {
  await tester.tap(find.text('Calendario'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Nueva cita'));
  await tester.pumpAndSettle();
}

Future<void> _openShiftTypes(WidgetTester tester) async {
  await tester.tap(find.text('Calendario'));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Pintar mis turnos'));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Mis turnos'));
  await tester.pumpAndSettle();
}

Future<void> _openNewShiftType(WidgetTester tester) async {
  await _openShiftTypes(tester);
  await tester.tap(find.text('Nuevo turno'));
  await tester.pumpAndSettle();
}

Future<void> _fillInShiftType(WidgetTester tester) async {
  await tester.enterText(find.byType(TextFormField).first, 'Borrador');
  await tester.enterText(find.byType(TextFormField).at(1), 'B');
}

/// How to open each form.
final _forms = <String, Future<void> Function(WidgetTester tester)>{
  'a new task': _openNewTask,
  'a task': (tester) async {
    await tester.tap(find.text(_bread));
    await tester.pumpAndSettle();
  },
  'a new event': _openNewEvent,
  'an event': (tester) async {
    await _openNewEvent(tester);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    final router = GoRouter.of(tester.element(find.text('Nueva cita')));
    unawaited(
      router.push('/groups/${DemoStore.casaGroupId}/events/$_tutoriaId'),
    );
    await tester.pumpAndSettle();
  },
  'a new shift type': _openNewShiftType,
  'a shift type': (tester) async {
    await _openShiftTypes(tester);
    await tester.tap(find.text('Noche'));
    await tester.pumpAndSettle();
  },
};

final _saves = <String, _Saving>{
  'a new task': (tester, app, {error}) async {
    await _openNewTask(tester);
    await tester.enterText(find.byType(TextFormField).first, 'Borrador');
    app.tasks.saveError = error;
    final gate = app.tasks.saveGate = Completer<void>();
    await _tapSave(tester, 'Crear tarea');
    return gate;
  },
  'a changed task': (tester, app, {error}) async {
    await tester.tap(find.text(_bread));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Borrador');
    app.tasks.saveError = error;
    final gate = app.tasks.saveGate = Completer<void>();
    await _tapSave(tester, 'Guardar cambios');
    return gate;
  },
  'a new event': (tester, app, {error}) async {
    await _openNewEvent(tester);
    await tester.enterText(find.byType(TextFormField).first, 'Borrador');
    app.events.saveError = error;
    final gate = app.events.saveGate = Completer<void>();
    await _tapSave(tester, 'Guardar cita');
    return gate;
  },
  'a new shift type': (tester, app, {error}) async {
    await _openNewShiftType(tester);
    await _fillInShiftType(tester);
    app.shifts.failTypeWith = error;
    final gate = app.shifts.typeGate = Completer<void>();
    await _tapSave(tester, 'Crear turno');
    return gate;
  },
};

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

    testWidgets('signing out takes the notice on screen away', (tester) async {
      final app = _App();
      await app.start(tester);
      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      expect(find.text('Ver'), findsOneWidget);

      await app.session.signOut();
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('signing in clears the tray of what came in meanwhile', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      await app.session.signOut();
      await tester.pumpAndSettle();
      app.messaging.tray.add('late');

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(app.messaging.tray, isEmpty);
    });

    testWidgets('starting the app signed in leaves the tray alone', (
      tester,
    ) async {
      final app = _App();
      app.messaging.tray.add('mine');

      await app.start(tester);

      expect(app.messaging.tray, ['mine']);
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

  group('what a foreground push refreshes', () {
    testWidgets('a task push, the calendar too', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      app.store.createTask(
        DemoStore.casaGroupId,
        CreateTaskRequest(
          title: 'Sacar la basura',
          dueDate: formatApiDate(todayInTimeZone('Europe/Madrid')),
        ),
      );

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(
        find.text('Sacar la basura', skipOffstage: false),
        findsOneWidget,
      );
    });

    for (final type in ['taskAssigned', 'somethingNew']) {
      testWidgets('$type of another group, not this group\'s list', (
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

        app.messaging.foreground.add(
          _taskPush('t-1', groupId: DemoStore.playaGroupId, type: type),
        );
        await tester.pumpAndSettle();
        expect(find.text('Sacar la basura'), findsNothing);

        app.messaging.foreground.add(_taskPush('t-1', type: type));
        await tester.pumpAndSettle();
        expect(find.text('Sacar la basura'), findsOneWidget);
      });
    }

    testWidgets('nothing without a group yet', (tester) async {
      final app = _App(
        store: DemoStore(
          now: DateTime(2026, 11, 28, 12),
          startWithoutGroups: true,
        ),
      );
      await app.start(tester);
      app.tasks.readError = _offline;

      app.messaging.foreground.add(
        _taskPush('t-1', groupId: DemoStore.abuelaGroupId),
      );
      await tester.pumpAndSettle();

      expect(find.text('Lucía te ha asignado\nUna tarea'), findsOneWidget);
      expect(tester.takeException(), isNull);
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

  group('a tap replayed after the process died', () {
    testWidgets('is ignored when it had started the app', (tester) async {
      final app = _App();
      app.messaging.initialMessage = _taskPush(_boilerId, id: 'm-1');
      await app.start(tester);
      expect(_taskScreen(_boiler), findsOneWidget);

      app.messaging.initialMessage = _taskPush(_boilerId, id: 'm-1');
      await app.start(tester);

      expect(find.text('Nueva tarea'), findsOneWidget);
      expect(_taskScreen(_boiler), findsNothing);
    });

    testWidgets('opens the first time even if it can not be remembered', (
      tester,
    ) async {
      final app = _App()..pushStore.tapError = StateError('keystore');
      app.messaging.initialMessage = _taskPush(_boilerId, id: 'm-1');

      await app.start(tester);

      expect(_taskScreen(_boiler), findsOneWidget);
    });

    testWidgets('opens in the background even if it can not be remembered', (
      tester,
    ) async {
      final app = _App()..pushStore.tapError = StateError('keystore');
      await app.start(tester);

      app.messaging.opened.add(_taskPush(_boilerId, id: 'm-1'));
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is ignored when it had opened in the background', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_taskPush(_boilerId, id: 'm-1'));
      await tester.pumpAndSettle();

      app.messaging.initialMessage = _taskPush(_boilerId, id: 'm-1');
      await app.start(tester);

      expect(_taskScreen(_boiler), findsNothing);
    });

    testWidgets('is ignored for the next user too', (tester) async {
      final app = _App()..me.userIdOverride = 'user-a';
      app.messaging.initialMessage = _taskPush(_boilerId, id: 'm-1');
      await app.start(tester);
      await app.session.signOut();
      await tester.pumpAndSettle();
      app.me.userIdOverride = 'user-b';
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      app.messaging.initialMessage = _taskPush(_boilerId, id: 'm-1');
      await app.start(tester);

      expect(find.text('Nueva tarea'), findsOneWidget);
      expect(_taskScreen(_boiler), findsNothing);
    });

    testWidgets('a new one opens', (tester) async {
      final app = _App();
      app.messaging.initialMessage = _taskPush(_boilerId, id: 'm-1');
      await app.start(tester);

      app.messaging.initialMessage = _taskPush(_breadId, id: 'm-2');
      await app.start(tester);

      expect(_taskScreen(_bread), findsOneWidget);
    });
  });

  group('a session that could not be read', () {
    testWidgets('drops the tap that started the app', (tester) async {
      final app = _App()..messaging.initialMessage = _taskPush(_boilerId);
      app.auth.readError = StateError('keystore');
      await app.start(tester);

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(find.text('Nueva tarea'), findsOneWidget);
      expect(_taskScreen(_boiler), findsNothing);
    });

    testWidgets('drops a tap that came before it failed', (tester) async {
      final app = _App();
      final gate = app.auth.readGate = Completer<void>();
      app.auth.readError = StateError('keystore');
      await app.start(tester, settle: false);
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsNothing);
    });

    testWidgets('drops a tap on the sign-in screen', (tester) async {
      final app = _App();
      app.auth.readError = StateError('keystore');
      await app.start(tester);
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pump();

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsNothing);
    });

    testWidgets('takes away what was left of it when signing in', (
      tester,
    ) async {
      final app = _App();
      app.auth.readError = StateError('keystore');
      app.pushStore.current = PushStoreStatus.registered;
      app.messaging.tray.add('previous user');
      await app.start(tester);

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(app.messaging.tray, isEmpty);
      expect(app.messaging.native, ['unregister', 'register']);
      expect(app.devices.calls, ['PUT install-1 android fid-1']);
    });

    testWidgets('keeps everything when it can be read after all', (
      tester,
    ) async {
      final app = _App();
      app.auth.readError = StateError('keystore');
      app.pushStore.current = PushStoreStatus.registered;
      app.messaging.tray.add('mine');
      await app.start(tester);

      app.auth.readError = null;
      app.container.invalidate(authStateProvider);
      await tester.pumpAndSettle();

      expect(find.text('Nueva tarea'), findsOneWidget);
      expect(app.messaging.tray, ['mine']);
      expect(app.messaging.native, ['register']);
    });

    testWidgets('a tap still being read when nobody was signed in is not for '
        'whoever signs in', (tester) async {
      final app = _App(signedIn: false);
      app.messaging.initialMessage = _taskPush(_boilerId);
      final gate = app.messaging.initialMessageGate = Completer<void>();
      await app.start(tester);
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      gate.complete();
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsNothing);
    });
  });

  group('the screen is already open', () {
    for (final tap in [true, false]) {
      testWidgets('an untouched task shows the new data after a '
          '${tap ? 'tap' : 'foreground push'}', (tester) async {
        final app = _App();
        await app.start(tester);
        app.messaging.opened.add(_taskPush(_boilerId));
        await tester.pumpAndSettle();
        app.renameTask('Título nuevo');

        (tap ? app.messaging.opened : app.messaging.foreground).add(
          _taskPush(_boilerId),
        );
        await tester.pumpAndSettle();

        expect(_taskScreen('Título nuevo'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('an untouched event shows the new data after a '
          '${tap ? 'tap' : 'foreground push'}', (tester) async {
        final app = _App();
        await app.start(tester);
        app.messaging.opened.add(_eventPush());
        await tester.pumpAndSettle();
        app.renameEvent('Título nuevo');

        (tap ? app.messaging.opened : app.messaging.foreground).add(
          _eventPush(),
        );
        await tester.pumpAndSettle();

        expect(_taskScreen('Título nuevo'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a foreground push keeps the cursor of an untouched task', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(EditableText).first);
      final controller = tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller;
      const inTheMiddle = TextSelection.collapsed(offset: 3);
      controller.selection = inTheMiddle;
      await tester.pump();

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(controller.selection, inTheMiddle);
    });

    testWidgets('a foreground push keeps the space being typed', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_boiler));
      await tester.pumpAndSettle();
      await tester.enterText(_taskScreen(_boiler), '$_boiler ');

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(
        tester.widget<EditableText>(find.byType(EditableText).first).controller.text,
        '$_boiler ',
      );
    });

    testWidgets('a foreground push that renames the task keeps the cursor', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_boiler));
      await tester.pumpAndSettle();
      await tester.tap(_taskScreen(_boiler));
      await tester.pump();
      final title = tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller;
      title.selection = const TextSelection.collapsed(offset: 3);

      app.renameTask('Otra');
      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      expect(title.text, 'Otra');
      expect(title.selection.baseOffset, 3);

      app.renameTask('Ya');
      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      expect(title.text, 'Ya');
      expect(title.selection.baseOffset, 2);
    });

    testWidgets('«Descartar» drops the errors of that same task too', (
      tester,
    ) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.enterText(_taskScreen(_boiler), '');
      await _tapSave(tester, 'Guardar cambios');
      await tester.pump();
      expect(find.text('Escribe un título para la tarea.'), findsOneWidget);

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsOneWidget);
      expect(find.text('Escribe un título para la tarea.'), findsNothing);
    });

    testWidgets('a foreground push keeps the draft of a task', (tester) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Mi borrador');
      app.renameTask('Título nuevo');

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(_taskScreen('Mi borrador'), findsOneWidget);
    });

    testWidgets('a foreground push keeps the draft of an event', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_eventPush());
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Mi borrador');
      app.renameEvent('Título nuevo');

      app.messaging.foreground.add(_eventPush());
      await tester.pumpAndSettle();

      expect(_taskScreen('Mi borrador'), findsOneWidget);
    });

    testWidgets('«Descartar» drops the draft of that same task', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Mi borrador');
      app.renameTask('Título nuevo');

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();

      expect(_taskScreen('Título nuevo'), findsOneWidget);
    });

    testWidgets('«Descartar» drops the draft even if the refresh fails', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Mi borrador');
      app.tasks.readError = const ApiException(message: 'Sin conexión.');

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsOneWidget);
    });

    testWidgets('a refresh that fails keeps the task being edited', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Mi borrador');
      app.tasks.readError = const ApiException(message: 'Sin conexión.');

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(_taskScreen('Mi borrador'), findsOneWidget);
    });

    testWidgets('a refresh that fails keeps the task list', (tester) async {
      final app = _App();
      await app.start(tester);
      app.tasks.readError = const ApiException(message: 'Sin conexión.');

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text(_boiler), findsOneWidget);
      expect(find.text('Algo ha salido mal'), findsNothing);
    });

    testWidgets('pull to refresh keeps the task list and tells the error', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.tasks.readError = const ApiException(message: 'Sin conexión.');

      await tester.fling(find.text(_boiler), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(find.text(_boiler), findsOneWidget);
      expect(find.text('Sin conexión.'), findsOneWidget);
    });

    testWidgets('a refresh that fails keeps the calendar', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      app.events.readError = const ApiException(message: 'Sin conexión.');

      app.messaging.foreground.add(_eventPush());
      await tester.pumpAndSettle();

      expect(find.text('No se ha podido cargar el calendario'), findsNothing);
    });
  });

  group('what is open has gone', () {
    const notFound = ApiException(statusCode: 404, message: 'No está.');

    /// What "Copiar" put on the clipboard.
    String? copied;

    setUp(() {
      copied = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String;
            }
            return null;
          });
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    testWidgets('a task says so, and comes back with "Reintentar"', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_boiler));
      await tester.pumpAndSettle();
      app.tasks.readError = notFound;

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      expect(find.text('Esta tarea ya no está'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.byTooltip('Eliminar tarea'), findsNothing);
      expect(find.text('Copiar'), findsNothing);

      app.tasks.readError = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(_taskScreen(_boiler), findsOneWidget);
    });

    testWidgets('a task of a group the user left says so', (tester) async {
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_boiler));
      await tester.pumpAndSettle();
      app.tasks.readError = notFound;
      app.me.leftGroupId = DemoStore.casaGroupId;

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text('Esta tarea ya no está'), findsOneWidget);
    });

    testWidgets('a task with a draft lets it be copied', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_boiler));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Mi título');
      await tester.enterText(find.byType(TextFormField).at(1), 'Mis notas');
      app.tasks.readError = notFound;

      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      expect(find.text('Esta tarea ya no está'), findsOneWidget);
      expect(find.textContaining('Mis notas'), findsOneWidget);

      await tester.tap(find.text('Copiar'));
      await tester.pump();
      expect(copied, contains('Mi título'));
      expect(copied, contains('Mis notas'));
      await tester.pumpAndSettle();

      // A tap still asks: it is the only copy.
      app.messaging.opened.add(_taskPush(_breadId));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('an event says so', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await _forms['an event']!(tester);
      app.events.readError = notFound;

      app.messaging.foreground.add(_eventPush());
      await tester.pumpAndSettle();

      expect(find.text('Esta cita ya no está'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.byTooltip('Borrar cita'), findsNothing);
      expect(find.text('Copiar'), findsNothing);
    });

    testWidgets('an event with a draft lets it be copied', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await _forms['an event']!(tester);
      await tester.enterText(find.byType(TextFormField).first, 'Mi cita');
      app.events.readError = notFound;

      app.messaging.foreground.add(_eventPush());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copiar'));
      await tester.pumpAndSettle();

      expect(copied, contains('Mi cita'));
    });
  });

  group('a save whose refresh fails', () {
    const notice = 'Puede que falten los últimos cambios.';

    testWidgets('a new task: says so until "Reintentar" works', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await _openNewTask(tester);
      await tester.enterText(find.byType(TextFormField).first, 'Regar');
      app.tasks.readError = _offline;
      await _tapSave(tester, 'Crear tarea');
      await tester.pumpAndSettle();
      expect(find.text('Regar'), findsNothing);
      expect(find.text(notice), findsOneWidget);

      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text(notice), findsOneWidget);

      app.tasks.readError = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text(notice), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Regar'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Regar'), findsOneWidget);
    });

    testWidgets('a deleted task: says so', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_bread));
      await tester.pumpAndSettle();
      app.tasks.readError = _offline;
      await tester.tap(find.byTooltip('Eliminar tarea'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();

      expect(find.text(notice), findsOneWidget);
    });

    testWidgets('a task: completing another one does not take it away', (
      tester,
    ) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      app.tasks.readError = _offline;
      app.messaging.foreground.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      expect(find.text(notice), findsOneWidget);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();

      expect(find.text('Tarea completada.'), findsOneWidget);
      expect(find.text(notice), findsOneWidget);
    });

    testWidgets('a new event: says so until "Reintentar" works', (
      tester,
    ) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nueva cita'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Dentista');
      app.events.readError = _offline;
      await _tapSave(tester, 'Guardar cita');
      await tester.pumpAndSettle();
      expect(find.text('Dentista'), findsNothing);
      expect(find.text(notice), findsOneWidget);

      app.events.readError = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Dentista'), findsOneWidget);
      expect(find.text(notice), findsNothing);
    });

    testWidgets('a deleted event: says so', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await _forms['an event']!(tester);
      app.events.readError = _offline;
      await tester.tap(find.byTooltip('Borrar cita'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Borrar'));
      await tester.pumpAndSettle();

      expect(find.text(notice), findsOneWidget);
    });
  });

  group('the calendar of a group the user is no longer in', () {
    Future<_App> openCalendar(WidgetTester tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      expect(find.text('Casa'), findsOneWidget);
      app.events.readError = const ApiException(
        statusCode: 404,
        message: 'No está.',
      );
      app.me.leftGroupId = DemoStore.casaGroupId;
      return app;
    }

    testWidgets('opens another group after a push', (tester) async {
      final app = await openCalendar(tester);

      app.messaging.foreground.add(_eventPush());
      await tester.pumpAndSettle();

      expect(find.text('Casa'), findsNothing);
      expect(app.groupId, isNot(DemoStore.casaGroupId));
    });

    testWidgets('opens another group after pulling to refresh, and tells why', (
      tester,
    ) async {
      final app = await openCalendar(tester);

      await tester.fling(find.text('L').first, const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(find.text('Casa'), findsNothing);
      expect(app.groupId, isNot(DemoStore.casaGroupId));
      expect(find.widgetWithText(SnackBar, 'No está.'), findsOneWidget);
    });

    testWidgets('a refresh that fails tells what failed', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      app.events.readError = _offline;

      await tester.fling(find.text('L').first, const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(find.text('Sin conexión.'), findsOneWidget);
    });
  });

  group('a tap while painting', () {
    Future<void> eraseADay(WidgetTester tester) async {
      usePhoneScreen(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Pintar mis turnos'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tool-eraser')));
      await tester.pump();
      await tester.tap(find.text('15').first);
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('opens it without asking, and saves what was painted', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      await eraseADay(tester);

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsOneWidget);
      expect(app.shifts.painted.single.single.shiftTypeId, isNull);
    });

    testWidgets('sends again the days whose save had failed', (tester) async {
      final app = _App();
      await app.start(tester);
      app.shifts.failPaintWith = const ApiException(message: 'Sin conexión.');
      await eraseADay(tester);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(find.text('Reintentar'), findsOneWidget);
      app.shifts.failPaintWith = null;

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsOneWidget);
      expect(app.shifts.painted, hasLength(2));
      expect(app.shifts.painted.last, app.shifts.painted.first);
      expect(find.textContaining('No se han guardado'), findsNothing);
    });

    testWidgets('tells when the days could not be saved', (tester) async {
      final app = _App();
      await app.start(tester);
      app.shifts.failPaintWith = const ApiException(message: 'Sin conexión.');
      await eraseADay(tester);

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsOneWidget);
      expect(
        find.text('No se han guardado los últimos días. Sin conexión.'),
        findsOneWidget,
      );
      // The controller that would send them again is gone.
      expect(find.text('Reintentar'), findsNothing);
    });
  });

  group('what is left to paint when the session ends', () {
    Future<_App> paint(WidgetTester tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Pintar mis turnos'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tool-eraser')));
      await tester.pump();
      return app;
    }

    Future<void> tapDay(WidgetTester tester, String day) async {
      await tester.tap(find.text(day).first);
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('is not sent', (tester) async {
      final app = await paint(tester);
      await tapDay(tester, '15');

      await app.session.handleSessionExpired();
      await tester.pumpAndSettle();

      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(app.shifts.painted, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('is not sent again if it had failed', (tester) async {
      final app = await paint(tester);
      app.shifts.failPaintWith = _offline;
      await tapDay(tester, '15');
      await tester.pumpAndSettle();
      expect(app.shifts.painted, hasLength(1));

      await app.session.handleSessionExpired();
      await tester.pumpAndSettle();

      expect(app.shifts.painted, hasLength(1));
    });

    testWidgets('is not sent for the next user after a slow batch', (
      tester,
    ) async {
      final app = await paint(tester);
      final gate = app.shifts.paintGate = Completer<void>();
      await tapDay(tester, '15');
      await tester.pump(const Duration(seconds: 1));
      await tapDay(tester, '16');
      // "Listo": waits for that batch before sending the rest.
      await tester.tap(find.text('Listo'));
      await tester.pump();

      await app.session.handleSessionExpired();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();

      expect(app.shifts.painted, hasLength(1));
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('tapping save twice before the first answers', () {
    for (final MapEntry(key: name, value: label) in {
      'a new task': 'Crear tarea',
      'a new event': 'Guardar cita',
      'a new shift type': 'Crear turno',
    }.entries) {
      testWidgets('$name is saved once', (tester) async {
        usePhoneScreen(tester);
        final app = _App();
        await app.start(tester);
        await _forms[name]!(tester);
        await tester.enterText(find.byType(TextFormField).first, 'Doble');
        if (name == 'a new shift type') {
          await tester.enterText(find.byType(TextFormField).at(1), 'D');
        }
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();

        final gate = app.tasks.saveGate = app.events.saveGate =
            app.shifts.typeGate = Completer<void>();
        await tester.tap(find.text(label));
        await tester.tap(find.text(label));
        gate.complete();
        await tester.pumpAndSettle();

        expect(app.saves, 1);
      });
    }
  });

  group('a tap while saving', () {
    for (final MapEntry(key: name, value: startSaving) in _saves.entries) {
      testWidgets('$name opens it once saved, without asking', (tester) async {
        usePhoneScreen(tester);
        final app = _App();
        await app.start(tester);
        final gate = await startSaving(tester, app);

        app.messaging.opened.add(_taskPush(_boilerId));
        await tester.pump(const Duration(seconds: 1));
        expect(_taskScreen('Borrador'), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);

        gate.complete();
        await tester.pumpAndSettle();
        expect(_taskScreen(_boiler), findsOneWidget);
        expect(_taskScreen('Borrador'), findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$name stays with the error if it fails', (tester) async {
        usePhoneScreen(tester);
        final app = _App();
        await app.start(tester);
        final gate = await startSaving(tester, app, error: _offline);

        app.messaging.opened.add(_taskPush(_boilerId));
        await tester.pump();
        gate.complete();
        await tester.pumpAndSettle();

        expect(_taskScreen('Borrador'), findsOneWidget);
        expect(find.text('Sin conexión.'), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        expect(_taskScreen(_boiler), findsNothing);
      });

      testWidgets('$name, just saved, does not ask while the form closes', (
        tester,
      ) async {
        usePhoneScreen(tester);
        final app = _App();
        await app.start(tester);
        final gate = await startSaving(tester, app);
        gate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(_taskScreen('Borrador'), findsOneWidget);

        app.messaging.opened.add(_taskPush(_boilerId));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(_taskScreen(_boiler), findsOneWidget);
      });

      testWidgets('$name, left with the back button meanwhile, opens it even '
          'if the save fails', (tester) async {
        usePhoneScreen(tester);
        final app = _App();
        await app.start(tester);
        final gate = await startSaving(tester, app, error: _offline);
        app.messaging.opened.add(_taskPush(_boilerId));
        await tester.pump();
        await tester.tap(find.byType(BackButton));
        // The button shows a spinner: there is nothing to settle on.
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(_taskScreen('Borrador'), findsNothing);

        gate.complete();
        await tester.pumpAndSettle();

        expect(_taskScreen(_boiler), findsOneWidget);
      });

      testWidgets('$name, left with the back button meanwhile, closes nothing '
          'else', (tester) async {
        usePhoneScreen(tester);
        final app = _App();
        await app.start(tester);
        final gate = await startSaving(tester, app);
        await tester.tap(find.byType(BackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        gate.complete();
        await tester.pumpAndSettle();

        expect(
          find.text(switch (name) {
            'a new event' => 'Nueva cita',
            'a new shift type' => 'Nuevo turno',
            _ => 'Nueva tarea',
          }),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a second one is dropped too if the save fails', (
      tester,
    ) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      final gate = await _saves['a new task']!(tester, app, error: _offline);
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pump();
      app.messaging.opened.add(_taskPush(_breadId));
      await tester.pump();

      gate.complete();
      await tester.pumpAndSettle();

      expect(_taskScreen('Borrador'), findsOneWidget);
      expect(find.text('Sin conexión.'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('the sharing question does not come up over what was opened', (
      tester,
    ) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      for (final type in await app.shifts.listShiftTypes()) {
        await app.shifts.deleteShiftType(type.shiftTypeId);
      }
      await app.container
          .read(currentGroupProvider.notifier)
          .setSharesShifts(false);
      await _openNewShiftType(tester);
      await _fillInShiftType(tester);
      final loading = app.groups.gate = Completer<void>();
      app.container.invalidate(currentGroupProvider);
      await _tapSave(tester, 'Crear turno');

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pump();
      loading.complete();
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(_taskScreen(_boiler), findsOneWidget);
    });

    testWidgets('is dropped if the session ends meanwhile, also for who signs '
        'in next', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      final gate = await _saves['a new task']!(tester, app);
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pump();

      await app.session.handleSessionExpired();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Nueva tarea'), findsOneWidget);
      expect(_taskScreen(_boiler), findsNothing);
    });

    testWidgets('an event opens over the calendar once saved', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      final gate = await _saves['a new task']!(tester, app);

      app.messaging.opened.add(_eventPush());
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();

      expect(_taskScreen('Tutoría de Pablo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a task being deleted opens it once deleted', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_bread));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Eliminar tarea'));
      await tester.pumpAndSettle();
      final gate = app.tasks.saveGate = Completer<void>();
      await tester.tap(find.text('Eliminar'));
      await tester.pump();

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pump(const Duration(seconds: 1));
      expect(_taskScreen(_boiler), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();

      expect(_taskScreen(_boiler), findsOneWidget);
    });

    testWidgets('the sharing question of the first shift type is answered by '
        'leaving, without asking to discard', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      for (final type in await app.shifts.listShiftTypes()) {
        await app.shifts.deleteShiftType(type.shiftTypeId);
      }
      await app.container.read(currentGroupProvider.notifier)
          .setSharesShifts(false);
      await _openNewShiftType(tester);
      await _fillInShiftType(tester);
      await _tapSave(tester, 'Crear turno');
      await tester.pumpAndSettle();
      expect(find.textContaining('¿Compartir tus turnos'), findsOneWidget);

      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(_taskScreen(_boiler), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  for (final MapEntry(key: name, value: open) in _forms.entries) {
    group('$name on screen', () {
      testWidgets('with edits, asks before opening a tap', (tester) async {
        usePhoneScreen(tester);
        final app = _App();
        await app.start(tester);
        await open(tester);
        await tester.enterText(find.byType(TextFormField).first, 'Borrador');

        app.messaging.opened.add(_taskPush(_boilerId));
        await tester.pumpAndSettle();
        expect(find.text('¿Descartar los cambios?'), findsOneWidget);
        await tester.tap(find.text('Descartar'));
        await tester.pumpAndSettle();

        expect(_taskScreen(_boiler), findsOneWidget);
      });

      testWidgets('untouched, opens a tap at once', (tester) async {
        usePhoneScreen(tester);
        final app = _App();
        await app.start(tester);
        await open(tester);
        expect(find.byType(TextFormField), findsWidgets);

        app.messaging.opened.add(_taskPush(_boilerId));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(_taskScreen(_boiler), findsOneWidget);
      });

      testWidgets('once left with edits, has nothing to ask about', (
        tester,
      ) async {
        usePhoneScreen(tester);
        final app = _App();
        await app.start(tester);
        await open(tester);
        await tester.enterText(find.byType(TextFormField).first, 'Borrador');
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(_taskScreen('Borrador'), findsNothing);

        app.messaging.opened.add(_taskPush(_boilerId));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(_taskScreen(_boiler), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  }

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

    testWidgets('a second tap while the discard dialog is open does not ask '
        'again after «Seguir editando»', (tester) async {
      final app = _App();
      await app.start(tester);
      await _openNewTask(tester);
      await tester.enterText(find.byType(TextFormField).first, 'Sin guardar');
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      app.messaging.opened.add(_taskPush(_breadId));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(_taskScreen('Sin guardar'), findsOneWidget);
      // A later tap does ask.
      app.messaging.opened.add(_taskPush(_boilerId));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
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
  });
}
