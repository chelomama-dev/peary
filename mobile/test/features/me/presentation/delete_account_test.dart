import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peary/app/app.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/auth_state.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/core/push/push_messaging.dart';
import 'package:peary/core/push/push_store.dart';
import 'package:peary/features/attachments/data/attachment_cache.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';

import '../../../support/account_api.dart';
import '../../../support/fake_push.dart';

/// The demo repository, with a deletion that can be held or made to fail.
class _MeRepository extends DemoMeRepository {
  _MeRepository(super.store);

  Completer<void>? gate;
  Object? deleteError;
  Object? getMeError;
  int deletions = 0;
  int reads = 0;

  @override
  Future<MeResponse> getMe() async {
    reads++;
    if (getMeError case final error?) throw error;
    return super.getMe();
  }

  @override
  Future<void> deleteAccount() async {
    deletions++;
    await gate?.future;
    if (deleteError case final error?) throw error;
    return super.deleteAccount();
  }
}

const _deletedNotice = 'Tu cuenta se ha eliminado';
const _unconfirmedNotice =
    'No sabemos si tu cuenta se eliminó. Espera unos minutos antes de volver a '
    'entrar.';

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  late DemoStore store;
  late _MeRepository me;

  void useStore({bool withoutGroups = false}) {
    store = DemoStore(
      now: DateTime(2026, 12, 2, 12),
      startWithoutGroups: withoutGroups,
    );
    me = _MeRepository(store);
  }

  setUp(useStore);

  Future<void> pumpApp(WidgetTester tester, List<Override> overrides) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          attachmentCacheProvider.overrideWithValue(const NoAttachmentCache()),
          ...overrides,
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The app as `--dart-define=DEMO=true` builds it.
  Future<void> pumpDemoApp(WidgetTester tester) => pumpApp(tester, [
    appConfigProvider.overrideWithValue(
      const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: true),
    ),
    demoStoreProvider.overrideWithValue(store),
    meRepositoryProvider.overrideWithValue(me),
  ]);

  Future<void> openGroupTab(WidgetTester tester) async {
    await tester.tap(find.text('Grupo'));
    await tester.pumpAndSettle();
  }

  Future<void> chooseDeleteAccount(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar cuenta'));
    await tester.pumpAndSettle();
  }

  AuthState? authState(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(PearyApp)),
  ).read(authStateProvider).value;

  void resume(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  testWidgets('deletes the account from the group menu in demo mode', (
    tester,
  ) async {
    await pumpDemoApp(tester);
    await openGroupTab(tester);

    await chooseDeleteAccount(tester);

    // What goes and what stays, as the contract says.
    final dialog = find.byType(AlertDialog);
    for (final fact in [
      'no se puede deshacer',
      'turnos',
      'grupos en los que solo estás tú',
      'sin tu nombre',
      'quedan para todos',
      'más tiempo en el grupo',
    ]) {
      expect(
        find.descendant(of: dialog, matching: find.textContaining(fact)),
        findsWidgets,
        reason: fact,
      );
    }
    expect(me.deletions, 0);
    final button = find.widgetWithText(FilledButton, 'Eliminar mi cuenta');
    final context = tester.element(button);
    expect(
      tester.widget<FilledButton>(button).style?.backgroundColor?.resolve({}),
      Theme.of(context).colorScheme.error,
    );

    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.text(_deletedNotice), findsOneWidget);
    expect(store.getMe().groups, isEmpty);

    // In demo mode, signing in again is a new, empty user.
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Crea tu primer grupo'), findsOneWidget);
  });

  testWidgets('Cancelar deletes nothing', (tester) async {
    await pumpDemoApp(tester);
    await openGroupTab(tester);
    await chooseDeleteAccount(tester);

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(me.deletions, 0);
    expect(authState(tester)?.isSignedIn, isTrue);
  });

  testWidgets('stays on the dialog, loading, until the API answers', (
    tester,
  ) async {
    await pumpDemoApp(tester);
    await openGroupTab(tester);
    await chooseDeleteAccount(tester);
    final gate = me.gate = Completer<void>();

    await tester.tap(find.text('Eliminar mi cuenta'));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    for (final button in [
      find.byType(FilledButton),
      find.widgetWithText(TextButton, 'Cancelar'),
    ]) {
      final inDialog = find.descendant(
        of: find.byType(AlertDialog),
        matching: button,
      );
      expect(tester.widget<ButtonStyleButton>(inDialog).onPressed, isNull);
    }
    // Neither the back button nor a tap outside closes it.
    await tester.binding.handlePopRoute();
    await tester.tapAt(const Offset(5, 5));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AlertDialog), findsOneWidget);
    // Coming back to the app meanwhile asks for nothing, nor complains.
    final reads = me.reads;
    resume(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(me.reads, reads);
    expect(find.byType(SnackBar), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text(_deletedNotice), findsOneWidget);
    expect(me.deletions, 1);
  });

  testWidgets('an error offers Reintentar and keeps the user signed in', (
    tester,
  ) async {
    await pumpDemoApp(tester);
    await openGroupTab(tester);
    await chooseDeleteAccount(tester);
    me.deleteError = const ApiException(
      message: 'No se ha podido conectar con el servidor.',
    );

    await tester.tap(find.text('Eliminar mi cuenta'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.text('No se ha podido conectar con el servidor.'),
      findsOneWidget,
    );
    expect(authState(tester)?.isSignedIn, isTrue);
    expect(find.text(_deletedNotice), findsNothing);

    me.deleteError = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(me.deletions, 2);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.text(_deletedNotice), findsOneWidget);
  });

  group('when the answer is lost', () {
    Future<void> loseTheAnswer(WidgetTester tester) async {
      await pumpDemoApp(tester);
      await openGroupTab(tester);
      await chooseDeleteAccount(tester);
      me.deleteError = const ApiOutcomeUnknownException(
        message: 'No se ha podido conectar con el servidor.',
      );
      await tester.tap(find.text('Eliminar mi cuenta'));
      await tester.pumpAndSettle();
    }

    testWidgets('says it may be deleted and offers Reintentar', (
      tester,
    ) async {
      await loseTheAnswer(tester);

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('No sabemos si tu cuenta'), findsOneWidget);
      expect(authState(tester)?.isSignedIn, isTrue);

      me.deleteError = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(me.deletions, 2);
      expect(find.text(_deletedNotice), findsOneWidget);
    });

    testWidgets('Cancelar signs out without asking the API', (tester) async {
      await loseTheAnswer(tester);
      final reads = me.reads;

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(find.text(_unconfirmedNotice), findsOneWidget);
      expect(me.reads, reads);
    });

    testWidgets('the back button signs out too', (tester) async {
      await loseTheAnswer(tester);
      final reads = me.reads;

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(find.text(_unconfirmedNotice), findsOneWidget);
      expect(me.reads, reads);
    });
  });

  testWidgets('is offered to someone without a group yet', (tester) async {
    useStore(withoutGroups: true);
    await pumpDemoApp(tester);
    expect(find.byTooltip('Cerrar sesión'), findsOneWidget);

    await chooseDeleteAccount(tester);
    await tester.tap(find.text('Eliminar mi cuenta'));
    await tester.pumpAndSettle();

    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.text(_deletedNotice), findsOneWidget);
  });

  testWidgets('is offered when the app could not load', (tester) async {
    me.getMeError = const ApiException(message: 'Error de red.');
    await pumpDemoApp(tester);
    expect(find.text('No se pudo iniciar'), findsOneWidget);
    expect(find.byTooltip('Cerrar sesión'), findsOneWidget);

    await chooseDeleteAccount(tester);
    await tester.tap(find.text('Eliminar mi cuenta'));
    await tester.pumpAndSettle();

    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.text(_deletedNotice), findsOneWidget);
  });

  testWidgets('over HTTP, nothing reaches the API after DELETE /api/me', (
    tester,
  ) async {
    final api = AccountApi();
    final oidc = AccountOidc()..endSessionGate = Completer<void>();
    final storage = MemoryTokenStorage();
    final authenticator = signedInAuthenticator(storage, oidc);
    final messaging = FakePushMessaging();
    await pumpApp(tester, [
      appConfigProvider.overrideWithValue(
        const AppConfig(apiBaseUrl: 'http://api.test', demoMode: false),
      ),
      authenticatorProvider.overrideWithValue(authenticator),
      dioProvider.overrideWith(
        (ref) => createDio(
          baseUrl: 'http://api.test',
          authenticator: authenticator,
          gate: ref.read(apiGateProvider),
          onUnauthorized: () =>
              ref.read(authStateProvider.notifier).handleSessionExpired(),
          httpClientAdapter: api,
        ),
      ),
      pushMessagingProvider.overrideWithValue(messaging),
      pushStoreProvider.overrideWithValue(InMemoryPushStore()),
    ]);
    // Every tab alive, as after using the app for a while.
    await tester.tap(find.text('Calendario'));
    await tester.pumpAndSettle();
    await openGroupTab(tester);
    expect(api.requests, contains('PUT /api/me/devices/install-1'));
    await chooseDeleteAccount(tester);
    // Coming back to the app just before: its GET /api/me is on its way, and
    // will be refused with a 401 that the app would retry.
    final meGate = api.meGate = Completer<void>();
    api.expireNextMe = true;
    resume(tester);
    await tester.pump();
    api.requests.clear();
    final deleteGate = api.deleteGate = Completer<void>();

    await tester.tap(find.text('Eliminar mi cuenta'));
    await tester.pump();
    meGate.complete();
    await tester.pump();
    await tester.pump();
    // Meanwhile a new FID arrives and the app comes back to the foreground.
    messaging.registered.add('fid-2');
    resume(tester);
    await tester.pump();
    deleteGate.complete();
    await tester.pumpAndSettle();
    // Back from the browser's Custom Tab, still ending the Entra session.
    resume(tester);
    await tester.pumpAndSettle();
    expect(oidc.endedSessions, ['id-1']);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    oidc.endSessionGate!.complete();
    await tester.pumpAndSettle();
    resume(tester);
    await tester.pumpAndSettle();

    expect(api.requests, ['DELETE /api/me']);
    expect(find.text(_deletedNotice), findsOneWidget);
    expect(storage.session, isNull);
    expect(messaging.unregistrations, 1);
  });
}
