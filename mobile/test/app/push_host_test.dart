import 'dart:async';

import 'package:flutter/services.dart';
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
import 'package:peary/features/attachments/data/attachments_repository.dart';
import 'package:peary/features/calendar/data/shifts_repository.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';
import 'package:peary/features/errands/data/errands_repository.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/invitations/data/invitations_repository.dart';
import 'package:peary/features/location/data/device_location.dart';
import 'package:peary/features/location/data/location_repository.dart';
import 'package:peary/features/location/data/location_task_scheduler.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';

import '../features/calendar/presentation/calendar_test_app.dart';
import '../support/fake_location.dart';
import '../support/fake_push.dart';

const _boiler = 'Revisar la presión de la caldera';
const _boilerId = '11111111-1111-4111-8111-111111111111';
const _breadId = '22222222-2222-4222-8222-222222222222';
const _bread = 'Comprar pan y leche';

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

class _CountingErrandsRepository extends DemoErrandsRepository {
  _CountingErrandsRepository(super.store);

  int getCalls = 0;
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
  Future<Errand> getErrand(String groupId, String errandId) async {
    getCalls++;
    if (readError case final error?) throw error;
    return super.getErrand(groupId, errandId);
  }

  @override
  Future<ErrandsPage> listErrands(
    String groupId, {
    ErrandStatusFilter status = ErrandStatusFilter.open,
    String? assignee,
    ErrandCategory? category,
    String? from,
    String? to,
    String? cursor,
    int limit = 50,
  }) async {
    if (readError case final error?) throw error;
    return super.listErrands(
      groupId,
      status: status,
      assignee: assignee,
      category: category,
      from: from,
      to: to,
      cursor: cursor,
      limit: limit,
    );
  }

  @override
  Future<Errand> createErrand(
    String groupId,
    CreateErrandRequest request,
  ) async {
    await _save();
    return super.createErrand(groupId, request);
  }

  @override
  Future<Errand> updateErrand(
    String groupId,
    String errandId,
    UpdateErrandRequest request,
  ) async {
    await _save();
    return super.updateErrand(groupId, errandId, request);
  }

  @override
  Future<void> deleteErrand(String groupId, String errandId) async {
    await _save();
    return super.deleteErrand(groupId, errandId);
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
    errands = _CountingErrandsRepository(this.store);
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
  late final _CountingErrandsRepository errands;
  late final RecordingShiftsRepository shifts;
  final location = FakeLocationRepository();
  final device = FakeDeviceLocation(current: LocationAccess.whileInUse);
  final scheduler = FakeLocationTaskScheduler();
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
          errandsRepositoryProvider.overrideWithValue(errands),
          attachmentsRepositoryProvider.overrideWithValue(
            DemoAttachmentsRepository(store),
          ),
          invitationsRepositoryProvider.overrideWithValue(
            DemoInvitationsRepository(store),
          ),
          shiftsRepositoryProvider.overrideWithValue(shifts),
          locationRepositoryProvider.overrideWithValue(location),
          deviceLocationProvider.overrideWithValue(device),
          locationTaskSchedulerProvider.overrideWithValue(scheduler),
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

  int get saves => errands.saves + shifts.typeSaves;

  String? get groupId => container.read(currentGroupIdProvider);

  /// Somebody else renames what is on screen.
  void renameErrand(String title) => store.updateErrand(
    DemoStore.casaGroupId,
    _boilerId,
    UpdateErrandRequest(title: title),
  );
}

PushMessage _errandPush(
  String errandId, {
  String? groupId,
  String? type,
  String? id,
}) => PushMessage(
  id: id,
  title: 'Lucía te ha asignado',
  body: 'Un recado',
  data: {
    'type': type ?? 'errandAssigned',
    'groupId': groupId ?? DemoStore.casaGroupId,
    'errandId': errandId,
  },
);

Finder _errandScreen(String title) =>
    find.widgetWithText(TextFormField, title);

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

Future<void> _openNewErrand(WidgetTester tester) async {
  await tester.tap(find.text('Nuevo recado'));
  await tester.pumpAndSettle();
}

Future<void> _openNewFromCalendar(WidgetTester tester) async {
  await tester.tap(find.text('Calendario'));
  await tester.pumpAndSettle();
  await _openNewErrand(tester);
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
  'a new errand': _openNewErrand,
  'an errand': (tester) async {
    await tester.tap(find.text(_bread));
    await tester.pumpAndSettle();
  },
  'a new errand from the calendar': _openNewFromCalendar,
  'a new shift type': _openNewShiftType,
  'a shift type': (tester) async {
    await _openShiftTypes(tester);
    await tester.tap(find.text('Noche'));
    await tester.pumpAndSettle();
  },
};

final _saves = <String, _Saving>{
  'a new errand': (tester, app, {error}) async {
    await _openNewErrand(tester);
    await tester.enterText(find.byType(TextFormField).first, 'Borrador');
    app.errands.saveError = error;
    final gate = app.errands.saveGate = Completer<void>();
    await _tapSave(tester, 'Crear recado');
    return gate;
  },
  'a changed errand': (tester, app, {error}) async {
    await tester.tap(find.text(_bread));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Borrador');
    app.errands.saveError = error;
    final gate = app.errands.saveGate = Completer<void>();
    await _tapSave(tester, 'Guardar cambios');
    return gate;
  },
  'a new errand from the calendar': (tester, app, {error}) async {
    await _openNewFromCalendar(tester);
    await tester.enterText(find.byType(TextFormField).first, 'Borrador');
    app.errands.saveError = error;
    final gate = app.errands.saveGate = Completer<void>();
    await _tapSave(tester, 'Crear recado');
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
      app.messaging.foreground.add(_errandPush(_boilerId));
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
    testWidgets('shows the notification and refreshes the errand list', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.store.createErrand(
        DemoStore.casaGroupId,
        const CreateErrandRequest(
          title: 'Sacar la basura',
          date: '2026-11-20',
        ),
      );
      expect(find.text('Sacar la basura'), findsNothing);

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text('Lucía te ha asignado\nUn recado'), findsOneWidget);
      expect(find.text('Sacar la basura'), findsOneWidget);
    });

    testWidgets('«Ver» opens what the notification is about', (tester) async {
      final app = _App();
      await app.start(tester);

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver'));
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsOneWidget);
    });

    testWidgets('the notice goes away on its own', (tester) async {
      final app = _App();
      await app.start(tester);

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a locationRequest is answered quietly, with no notice', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      final errandReads = app.errands.getCalls;

      app.messaging.foreground.add(
        const PushMessage(id: 'loc-1', data: {'type': 'locationRequest'}),
      );
      await tester.pumpAndSettle();

      expect(app.location.calls, ['put']);
      expect(find.byType(SnackBar), findsNothing);
      expect(app.errands.getCalls, errandReads);

      // And errand pushes still work as before.
      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      expect(find.text('Lucía te ha asignado\nUn recado'), findsOneWidget);
    });

    testWidgets('a locationRequest when signed out sends nothing', (
      tester,
    ) async {
      final app = _App(signedIn: false);
      await app.start(tester);

      app.messaging.foreground.add(
        const PushMessage(data: {'type': 'locationRequest'}),
      );
      await tester.pumpAndSettle();

      expect(app.location.calls, isEmpty);
    });

    testWidgets('nothing is shown when signed out', (tester) async {
      final app = _App(signedIn: false);
      await app.start(tester);

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('refreshes the open errand detail', (tester) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      final before = app.errands.getCalls;

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(app.errands.getCalls, greaterThan(before));
    });

  });

  group('what a foreground push refreshes', () {
    testWidgets('an errand push, the calendar too', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      final today = formatApiDate(todayInTimeZone('Europe/Madrid'));
      final cell = find.byKey(ValueKey('calendar-day-$today'));
      final before = tester.getSemantics(cell).label;
      app.store.createErrand(
        DemoStore.casaGroupId,
        CreateErrandRequest(title: 'Sacar la basura', date: today),
      );

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      // The month counts it, and its day shows it.
      expect(tester.getSemantics(cell).label, isNot(before));
      await tester.tap(cell);
      await tester.pumpAndSettle();
      expect(find.textContaining('Sacar la basura'), findsOneWidget);
    });

    for (final type in ['errandAssigned', 'somethingNew']) {
      testWidgets('$type of another group, not this group\'s list', (
        tester,
      ) async {
        final app = _App();
        await app.start(tester);
        app.store.createErrand(
          DemoStore.casaGroupId,
          const CreateErrandRequest(
            title: 'Sacar la basura',
            date: '2026-11-20',
          ),
        );

        app.messaging.foreground.add(
          _errandPush('t-1', groupId: DemoStore.playaGroupId, type: type),
        );
        await tester.pumpAndSettle();
        expect(find.text('Sacar la basura'), findsNothing);

        app.messaging.foreground.add(_errandPush('t-1', type: type));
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
      app.errands.readError = _offline;

      app.messaging.foreground.add(
        _errandPush('t-1', groupId: DemoStore.abuelaGroupId),
      );
      await tester.pumpAndSettle();

      expect(find.text('Lucía te ha asignado\nUn recado'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('tap with the app in the background', () {
    for (final type in ['errandAssigned', 'errandReminder']) {
      testWidgets('$type opens the errand, over the errand list', (tester) async {
        final app = _App();
        await app.start(tester);

        app.messaging.opened.add(_errandPush(_boilerId, type: type));
        await tester.pumpAndSettle();
        expect(_errandScreen(_boiler), findsOneWidget);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Nuevo recado'), findsOneWidget);
      });
    }

    testWidgets('a second errand replaces the one on screen', (tester) async {
      final app = _App();
      await app.start(tester);

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      app.messaging.opened.add(_errandPush(_breadId));
      await tester.pumpAndSettle();

      expect(_errandScreen(_bread), findsOneWidget);
      expect(_errandScreen(_boiler), findsNothing);
    });

    testWidgets('an errand of another group selects that group first', (
      tester,
    ) async {
      final app = _App();
      final errand = app.store.createErrand(
        DemoStore.playaGroupId,
        const CreateErrandRequest(
          title: 'Regar las plantas',
          date: '2026-11-30',
        ),
      );
      await app.start(tester);
      expect(app.groupId, DemoStore.casaGroupId);

      app.messaging.opened.add(
        _errandPush(errand.errandId, groupId: DemoStore.playaGroupId),
      );
      await tester.pumpAndSettle();

      expect(app.groupId, DemoStore.playaGroupId);
      expect(_errandScreen('Regar las plantas'), findsOneWidget);
    });

    testWidgets('a group joined since the last /api/me is found', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      final joined = app.store.createGroup(
        const CreateGroupRequest(name: 'Piso', timeZone: 'Europe/Madrid'),
      );
      final errand = app.store.createErrand(
        joined.groupId,
        const CreateErrandRequest(
          title: 'Pagar la luz',
          date: '2026-11-30',
        ),
      );

      app.messaging.opened.add(
        _errandPush(errand.errandId, groupId: joined.groupId),
      );
      await tester.pumpAndSettle();

      expect(app.groupId, joined.groupId);
      expect(_errandScreen('Pagar la luz'), findsOneWidget);
    });

    testWidgets('a group the user is no longer in shows the error state', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);

      app.messaging.opened.add(
        _errandPush('t-1', groupId: DemoStore.abuelaGroupId),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reintentar'), findsOneWidget);
      expect(app.groupId, DemoStore.casaGroupId);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an errand that is gone shows the error state', (tester) async {
      final app = _App();
      await app.start(tester);

      app.messaging.opened.add(_errandPush('gone'));
      await tester.pumpAndSettle();

      expect(find.text('Reintentar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('unknown types and malformed data are ignored', (tester) async {
      final app = _App();
      await app.start(tester);

      app.messaging.opened.add(const PushMessage(data: {'type': 'other'}));
      app.messaging.opened.add(const PushMessage());
      await tester.pumpAndSettle();

      expect(find.text('Nuevo recado'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('tap that starts the app', () {
    testWidgets('opens the errand once the app is ready', (tester) async {
      final app = _App()..messaging.initialMessage = _errandPush(_boilerId);

      await app.start(tester);

      expect(_errandScreen(_boiler), findsOneWidget);
    });

    testWidgets('waits through the startup error', (tester) async {
      final app = _App()
        ..me.failing = true
        ..messaging.initialMessage = _errandPush(_boilerId);
      await app.start(tester);

      app.me.failing = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsOneWidget);
    });

    testWidgets('waits through the onboarding', (tester) async {
      final app = _App(
        store: DemoStore(
          now: DateTime(2026, 11, 28, 12),
          startWithoutGroups: true,
        ),
      )..messaging.initialMessage = _errandPush(
        _boilerId,
        groupId: DemoStore.abuelaGroupId,
      );
      await app.start(tester);
      expect(find.text('Reintentar'), findsNothing);

      await app.container
          .read(meProvider.notifier)
          .acceptInvitation(DemoStore.abuelaInvitationId);
      await tester.pumpAndSettle();

      // In the group now, but the errand is not there: the error state.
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
        await tester.tap(find.text('Nuevo recado'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).first, 'Borrador');
        app.messaging.opened.add(_errandPush(_boilerId));
        await tester.pumpAndSettle();
        expect(find.text('¿Descartar los cambios?'), findsOneWidget);

        await app.session.handleSessionExpired();
        await tester.pumpAndSettle();

        app.me.userIdOverride = 'user-b';
        await tester.tap(find.text('Iniciar sesión'));
        await tester.pumpAndSettle();

        expect(find.text('Nuevo recado'), findsOneWidget);
        expect(_errandScreen(_boiler), findsNothing);
      },
    );

    testWidgets(
      'cold start with A dead session drops the initial tap before user B '
      'in the same group signs in',
      (tester) async {
        final app = _App()
          ..me.userIdOverride = 'user-a'
          ..me.failing = true
          ..messaging.initialMessage = _errandPush(_boilerId);
        await app.start(tester);

        await app.session.handleSessionExpired();
        await tester.pumpAndSettle();

        app.me
          ..failing = false
          ..userIdOverride = 'user-b';
        await tester.tap(find.text('Iniciar sesión'));
        await tester.pumpAndSettle();

        expect(find.text('Nuevo recado'), findsOneWidget);
        expect(_errandScreen(_boiler), findsNothing);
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

        app.messaging.opened.add(_errandPush(_boilerId));
        await tester.pumpAndSettle();

        app.me.userIdOverride = 'user-b';
        await tester.tap(find.text('Iniciar sesión'));
        await tester.pumpAndSettle();

        expect(find.text('Nuevo recado'), findsOneWidget);
        expect(_errandScreen(_boiler), findsNothing);
      },
    );

    testWidgets('is not replayed after signing out', (tester) async {
      final app = _App()
        ..me.failing = true
        ..messaging.initialMessage = _errandPush(_boilerId);
      await app.start(tester);

      await app.session.signOut();
      await tester.pumpAndSettle();
      app.me.failing = false;
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(find.text('Nuevo recado'), findsOneWidget);
      expect(_errandScreen(_boiler), findsNothing);
    });

    testWidgets('an opened notification is not opened again after signing '
        'in again', (tester) async {
      final app = _App()..messaging.initialMessage = _errandPush(_boilerId);
      await app.start(tester);

      await app.session.signOut();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(find.text('Nuevo recado'), findsOneWidget);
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
          _errandPush(_boilerId, groupId: DemoStore.abuelaGroupId),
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

        expect(find.text('Nuevo recado'), findsOneWidget);
        expect(find.text('Reintentar'), findsNothing);
      },
    );
  });

  group('a tap replayed after the process died', () {
    testWidgets('is ignored when it had started the app', (tester) async {
      final app = _App();
      app.messaging.initialMessage = _errandPush(_boilerId, id: 'm-1');
      await app.start(tester);
      expect(_errandScreen(_boiler), findsOneWidget);

      app.messaging.initialMessage = _errandPush(_boilerId, id: 'm-1');
      await app.start(tester);

      expect(find.text('Nuevo recado'), findsOneWidget);
      expect(_errandScreen(_boiler), findsNothing);
    });

    testWidgets('opens the first time even if it can not be remembered', (
      tester,
    ) async {
      final app = _App()..pushStore.tapError = StateError('keystore');
      app.messaging.initialMessage = _errandPush(_boilerId, id: 'm-1');

      await app.start(tester);

      expect(_errandScreen(_boiler), findsOneWidget);
    });

    testWidgets('opens in the background even if it can not be remembered', (
      tester,
    ) async {
      final app = _App()..pushStore.tapError = StateError('keystore');
      await app.start(tester);

      app.messaging.opened.add(_errandPush(_boilerId, id: 'm-1'));
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is ignored when it had opened in the background', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_errandPush(_boilerId, id: 'm-1'));
      await tester.pumpAndSettle();

      app.messaging.initialMessage = _errandPush(_boilerId, id: 'm-1');
      await app.start(tester);

      expect(_errandScreen(_boiler), findsNothing);
    });

    testWidgets('is ignored for the next user too', (tester) async {
      final app = _App()..me.userIdOverride = 'user-a';
      app.messaging.initialMessage = _errandPush(_boilerId, id: 'm-1');
      await app.start(tester);
      await app.session.signOut();
      await tester.pumpAndSettle();
      app.me.userIdOverride = 'user-b';
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      app.messaging.initialMessage = _errandPush(_boilerId, id: 'm-1');
      await app.start(tester);

      expect(find.text('Nuevo recado'), findsOneWidget);
      expect(_errandScreen(_boiler), findsNothing);
    });

    testWidgets('a new one opens', (tester) async {
      final app = _App();
      app.messaging.initialMessage = _errandPush(_boilerId, id: 'm-1');
      await app.start(tester);

      app.messaging.initialMessage = _errandPush(_breadId, id: 'm-2');
      await app.start(tester);

      expect(_errandScreen(_bread), findsOneWidget);
    });
  });

  group('a session that could not be read', () {
    testWidgets('drops the tap that started the app', (tester) async {
      final app = _App()..messaging.initialMessage = _errandPush(_boilerId);
      app.auth.readError = StateError('keystore');
      await app.start(tester);

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(find.text('Nuevo recado'), findsOneWidget);
      expect(_errandScreen(_boiler), findsNothing);
    });

    testWidgets('drops a tap that came before it failed', (tester) async {
      final app = _App();
      final gate = app.auth.readGate = Completer<void>();
      app.auth.readError = StateError('keystore');
      await app.start(tester, settle: false);
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsNothing);
    });

    testWidgets('drops a tap on the sign-in screen', (tester) async {
      final app = _App();
      app.auth.readError = StateError('keystore');
      await app.start(tester);
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pump();

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsNothing);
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

      expect(find.text('Nuevo recado'), findsOneWidget);
      expect(app.messaging.tray, ['mine']);
      expect(app.messaging.native, ['register']);
    });

    testWidgets('a tap still being read when nobody was signed in is not for '
        'whoever signs in', (tester) async {
      final app = _App(signedIn: false);
      app.messaging.initialMessage = _errandPush(_boilerId);
      final gate = app.messaging.initialMessageGate = Completer<void>();
      await app.start(tester);
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      gate.complete();
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsNothing);
    });
  });

  group('the screen is already open', () {
    for (final tap in [true, false]) {
      testWidgets('an untouched errand shows the new data after a '
          '${tap ? 'tap' : 'foreground push'}', (tester) async {
        final app = _App();
        await app.start(tester);
        app.messaging.opened.add(_errandPush(_boilerId));
        await tester.pumpAndSettle();
        app.renameErrand('Título nuevo');

        (tap ? app.messaging.opened : app.messaging.foreground).add(
          _errandPush(_boilerId),
        );
        await tester.pumpAndSettle();

        expect(_errandScreen('Título nuevo'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

    }

    testWidgets('a foreground push keeps the cursor of an untouched errand', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(EditableText).first);
      final controller = tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller;
      const inTheMiddle = TextSelection.collapsed(offset: 3);
      controller.selection = inTheMiddle;
      await tester.pump();

      app.messaging.foreground.add(_errandPush(_boilerId));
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
      await tester.enterText(_errandScreen(_boiler), '$_boiler ');

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(
        tester.widget<EditableText>(find.byType(EditableText).first).controller.text,
        '$_boiler ',
      );
    });

    testWidgets('a foreground push that renames the errand keeps the cursor', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_boiler));
      await tester.pumpAndSettle();
      await tester.tap(_errandScreen(_boiler));
      await tester.pump();
      final title = tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller;
      title.selection = const TextSelection.collapsed(offset: 3);

      app.renameErrand('Otra');
      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      expect(title.text, 'Otra');
      expect(title.selection.baseOffset, 3);

      app.renameErrand('Ya');
      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      expect(title.text, 'Ya');
      expect(title.selection.baseOffset, 2);
    });

    testWidgets('«Descartar» drops the errors of that same errand too', (
      tester,
    ) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.enterText(_errandScreen(_boiler), '');
      await _tapSave(tester, 'Guardar cambios');
      await tester.pump();
      expect(find.text('Escribe un título para el recado.'), findsOneWidget);

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsOneWidget);
      expect(find.text('Escribe un título para el recado.'), findsNothing);
    });

    testWidgets('a foreground push keeps the draft of an errand', (tester) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Mi borrador');
      app.renameErrand('Título nuevo');

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(_errandScreen('Mi borrador'), findsOneWidget);
    });

    testWidgets('«Descartar» drops the draft of that same errand', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Mi borrador');
      app.renameErrand('Título nuevo');

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();

      expect(_errandScreen('Título nuevo'), findsOneWidget);
    });

    testWidgets('«Descartar» drops the draft even if the refresh fails', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Mi borrador');
      app.errands.readError = const ApiException(message: 'Sin conexión.');

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsOneWidget);
    });

    testWidgets('a refresh that fails keeps the errand being edited', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Mi borrador');
      app.errands.readError = const ApiException(message: 'Sin conexión.');

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(_errandScreen('Mi borrador'), findsOneWidget);
    });

    testWidgets('a refresh that fails keeps the errand list', (tester) async {
      final app = _App();
      await app.start(tester);
      app.errands.readError = const ApiException(message: 'Sin conexión.');

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text(_boiler), findsOneWidget);
      expect(find.text('Algo ha salido mal'), findsNothing);
    });

    testWidgets('pull to refresh keeps the errand list and tells the error', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      app.errands.readError = const ApiException(message: 'Sin conexión.');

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
      app.errands.readError = const ApiException(message: 'Sin conexión.');

      app.messaging.foreground.add(_errandPush(_boilerId));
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

    testWidgets('an errand says so, and comes back with "Reintentar"', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_boiler));
      await tester.pumpAndSettle();
      app.errands.readError = notFound;

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      expect(find.text('Este recado ya no está'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.byTooltip('Eliminar recado'), findsNothing);
      expect(find.text('Copiar'), findsNothing);

      app.errands.readError = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(_errandScreen(_boiler), findsOneWidget);
    });

    testWidgets('an errand of a group the user left says so', (tester) async {
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_boiler));
      await tester.pumpAndSettle();
      app.errands.readError = notFound;
      app.me.leftGroupId = DemoStore.casaGroupId;

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text('Este recado ya no está'), findsOneWidget);
    });

    testWidgets('an errand with a draft lets it be copied', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_boiler));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Mi título');
      await tester.enterText(find.byType(TextFormField).at(1), 'Mis notas');
      app.errands.readError = notFound;

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      expect(find.text('Este recado ya no está'), findsOneWidget);
      expect(find.textContaining('Mis notas'), findsOneWidget);

      await tester.tap(find.text('Copiar'));
      await tester.pump();
      expect(copied, contains('Mi título'));
      expect(copied, contains('Mis notas'));
      await tester.pumpAndSettle();

      // A tap still asks: it is the only copy.
      app.messaging.opened.add(_errandPush(_breadId));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });

  });

  group('a save whose refresh fails', () {
    const notice = 'Puede que falten los últimos cambios.';

    testWidgets('a new errand: says so until "Reintentar" works', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await _openNewErrand(tester);
      await tester.enterText(find.byType(TextFormField).first, 'Regar');
      app.errands.readError = _offline;
      await _tapSave(tester, 'Crear recado');
      await tester.pumpAndSettle();
      expect(find.text('Regar'), findsNothing);
      expect(find.text(notice), findsOneWidget);

      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text(notice), findsOneWidget);

      app.errands.readError = null;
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

    testWidgets('a deleted errand: says so', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_bread));
      await tester.pumpAndSettle();
      app.errands.readError = _offline;
      await tester.tap(find.byTooltip('Eliminar recado'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();

      expect(find.text(notice), findsOneWidget);
    });

    testWidgets('an errand: completing another one does not take it away', (
      tester,
    ) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      app.errands.readError = _offline;
      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      expect(find.text(notice), findsOneWidget);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();

      expect(find.text('Recado hecho.'), findsOneWidget);
      expect(find.text(notice), findsOneWidget);
    });

    testWidgets('a new errand from the calendar: says so until "Reintentar" works', (
      tester,
    ) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nuevo recado'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Dentista');
      app.errands.readError = _offline;
      await _tapSave(tester, 'Crear recado');
      await tester.pumpAndSettle();
      expect(find.text('Dentista'), findsNothing);
      expect(find.text(notice), findsOneWidget);

      app.errands.readError = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text(notice), findsNothing);
      final today = formatApiDate(todayInTimeZone('Europe/Madrid'));
      await tester.tap(find.byKey(ValueKey('calendar-day-$today')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Dentista'), findsOneWidget);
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
      app.errands.readError = const ApiException(
        statusCode: 404,
        message: 'No está.',
      );
      app.me.leftGroupId = DemoStore.casaGroupId;
      return app;
    }

    testWidgets('opens another group after a push', (tester) async {
      final app = await openCalendar(tester);

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text('Casa'), findsNothing);
      expect(app.groupId, isNot(DemoStore.casaGroupId));
    });

    testWidgets('opens another group after pulling to refresh, and tells why', (
      tester,
    ) async {
      final app = await openCalendar(tester);

      await tester.fling(
        find.byKey(
          ValueKey(
            'calendar-day-${formatApiDate(todayInTimeZone('Europe/Madrid'))}',
          ),
        ),
        const Offset(0, 400),
        1000,
      );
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
      app.errands.readError = _offline;

      await tester.fling(
        find.byKey(
          ValueKey(
            'calendar-day-${formatApiDate(todayInTimeZone('Europe/Madrid'))}',
          ),
        ),
        const Offset(0, 400),
        1000,
      );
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

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsOneWidget);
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

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsOneWidget);
      expect(app.shifts.painted, hasLength(2));
      expect(app.shifts.painted.last, app.shifts.painted.first);
      expect(find.textContaining('No se han guardado'), findsNothing);
    });

    testWidgets('tells when the days could not be saved', (tester) async {
      final app = _App();
      await app.start(tester);
      app.shifts.failPaintWith = const ApiException(message: 'Sin conexión.');
      await eraseADay(tester);

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsOneWidget);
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
      'a new errand': 'Crear recado',
      'a new errand from the calendar': 'Crear recado',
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

        final gate = app.errands.saveGate = app.shifts.typeGate =
            Completer<void>();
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

        app.messaging.opened.add(_errandPush(_boilerId));
        await tester.pump(const Duration(seconds: 1));
        expect(_errandScreen('Borrador'), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);

        gate.complete();
        await tester.pumpAndSettle();
        expect(_errandScreen(_boiler), findsOneWidget);
        expect(_errandScreen('Borrador'), findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$name stays with the error if it fails', (tester) async {
        usePhoneScreen(tester);
        final app = _App();
        await app.start(tester);
        final gate = await startSaving(tester, app, error: _offline);

        app.messaging.opened.add(_errandPush(_boilerId));
        await tester.pump();
        gate.complete();
        await tester.pumpAndSettle();

        expect(_errandScreen('Borrador'), findsOneWidget);
        expect(find.text('Sin conexión.'), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        expect(_errandScreen(_boiler), findsNothing);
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
        expect(_errandScreen('Borrador'), findsOneWidget);

        app.messaging.opened.add(_errandPush(_boilerId));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(_errandScreen(_boiler), findsOneWidget);
      });

      testWidgets('$name, left with the back button meanwhile, opens it even '
          'if the save fails', (tester) async {
        usePhoneScreen(tester);
        final app = _App();
        await app.start(tester);
        final gate = await startSaving(tester, app, error: _offline);
        app.messaging.opened.add(_errandPush(_boilerId));
        await tester.pump();
        await tester.tap(find.byType(BackButton));
        // The button shows a spinner: there is nothing to settle on.
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(_errandScreen('Borrador'), findsNothing);

        gate.complete();
        await tester.pumpAndSettle();

        expect(_errandScreen(_boiler), findsOneWidget);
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
            'a new shift type' => 'Nuevo turno',
            _ => 'Nuevo recado',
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
      final gate = await _saves['a new errand']!(tester, app, error: _offline);
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pump();
      app.messaging.opened.add(_errandPush(_breadId));
      await tester.pump();

      gate.complete();
      await tester.pumpAndSettle();

      expect(_errandScreen('Borrador'), findsOneWidget);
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

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pump();
      loading.complete();
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(_errandScreen(_boiler), findsOneWidget);
    });

    testWidgets('is dropped if the session ends meanwhile, also for who signs '
        'in next', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      final gate = await _saves['a new errand']!(tester, app);
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pump();

      await app.session.handleSessionExpired();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Nuevo recado'), findsOneWidget);
      expect(_errandScreen(_boiler), findsNothing);
    });

    testWidgets('an errand being deleted opens it once deleted', (tester) async {
      usePhoneScreen(tester);
      final app = _App();
      await app.start(tester);
      await tester.tap(find.text(_bread));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Eliminar recado'));
      await tester.pumpAndSettle();
      final gate = app.errands.saveGate = Completer<void>();
      await tester.tap(find.text('Eliminar'));
      await tester.pump();

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pump(const Duration(seconds: 1));
      expect(_errandScreen(_boiler), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsOneWidget);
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

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(_errandScreen(_boiler), findsOneWidget);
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

        app.messaging.opened.add(_errandPush(_boilerId));
        await tester.pumpAndSettle();
        expect(find.text('¿Descartar los cambios?'), findsOneWidget);
        await tester.tap(find.text('Descartar'));
        await tester.pumpAndSettle();

        expect(_errandScreen(_boiler), findsOneWidget);
      });

      testWidgets('untouched, opens a tap at once', (tester) async {
        usePhoneScreen(tester);
        final app = _App();
        await app.start(tester);
        await open(tester);
        expect(find.byType(TextFormField), findsWidgets);

        app.messaging.opened.add(_errandPush(_boilerId));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(_errandScreen(_boiler), findsOneWidget);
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
        expect(_errandScreen('Borrador'), findsNothing);

        app.messaging.opened.add(_errandPush(_boilerId));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(_errandScreen(_boiler), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  }

  group('unsaved changes guard', () {
    testWidgets('dirty errand form asks before navigating; cancelling keeps it', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);

      await tester.tap(find.text('Nuevo recado'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Sin guardar',
      );

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text('¿Descartar los cambios?'), findsOneWidget);
      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, 'Sin guardar'), findsOneWidget);
      expect(_errandScreen(_boiler), findsNothing);
    });

    testWidgets('dirty errand form navigates when discarding via «Ver»', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);

      await tester.tap(find.text('Nuevo recado'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Sin guardar',
      );

      app.messaging.foreground.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver'));
      await tester.pumpAndSettle();

      expect(find.text('¿Descartar los cambios?'), findsOneWidget);
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();

      expect(_errandScreen(_boiler), findsOneWidget);
    });

    testWidgets('clean errand form opens notification without asking', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);

      await tester.tap(find.text('Nuevo recado'));
      await tester.pumpAndSettle();

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text('¿Descartar los cambios?'), findsNothing);
      expect(_errandScreen(_boiler), findsOneWidget);
    });

    testWidgets('a second tap while the discard dialog is open does not '
        'stack dialogs', (tester) async {
      final app = _App();
      await app.start(tester);

      await tester.tap(find.text('Nuevo recado'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Sin guardar',
      );

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      app.messaging.opened.add(_errandPush(_breadId));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();

      // After discarding, the form is gone, so the queued second tap opens.
      expect(_errandScreen(_bread), findsOneWidget);
    });

    testWidgets('a second tap while the discard dialog is open does not ask '
        'again after «Seguir editando»', (tester) async {
      final app = _App();
      await app.start(tester);
      await _openNewErrand(tester);
      await tester.enterText(find.byType(TextFormField).first, 'Sin guardar');
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      app.messaging.opened.add(_errandPush(_breadId));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(_errandScreen('Sin guardar'), findsOneWidget);
      // A later tap does ask.
      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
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

      app.messaging.opened.add(_errandPush(_boilerId));
      await tester.pumpAndSettle();

      expect(find.text('¿Descartar los cambios?'), findsOneWidget);
      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, 'Guardia'), findsOneWidget);
    });
  });
}
