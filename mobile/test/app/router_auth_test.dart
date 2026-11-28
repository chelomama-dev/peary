import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/app/app.dart';
import 'package:peary/core/auth/auth_state.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/invitations/data/invitations_repository.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';
import 'package:peary/features/tasks/data/tasks_repository.dart';

class _ConfigurableAuthenticator implements Authenticator {
  _ConfigurableAuthenticator({
    this._signedIn = false,
    this.onSignIn,
  });

  bool _signedIn;
  Future<void> Function()? onSignIn;
  int signInCalls = 0;
  int signOutCalls = 0;

  @override
  Future<String?> getAccessToken({bool forceRefresh = false}) async =>
      _signedIn ? 'token-1' : null;

  @override
  Future<bool> isSignedIn() async => _signedIn;

  @override
  Future<void> signIn() async {
    signInCalls++;
    if (onSignIn != null) {
      await onSignIn!();
    }
    _signedIn = true;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    _signedIn = false;
  }
}

class _CountingMeRepository implements MeRepository {
  _CountingMeRepository(this._inner);

  final MeRepository _inner;
  int getMeCalls = 0;

  @override
  Future<MeResponse> getMe() {
    getMeCalls++;
    return _inner.getMe();
  }

  @override
  Future<GroupDetail> acceptInvitation(String invitationId) =>
      _inner.acceptInvitation(invitationId);

  @override
  Future<void> declineInvitation(String invitationId) =>
      _inner.declineInvitation(invitationId);
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting(kSpanishLocale);
  });

  testWidgets('redirects to SignInScreen when signed out without calling /api/me',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    final meRepo = _CountingMeRepository(DemoMeRepository(store));
    final auth = _ConfigurableAuthenticator(signedIn: false);

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          tasksRepositoryProvider.overrideWithValue(DemoTasksRepository(store)),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Peary'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.text('Crear cuenta'), findsOneWidget);
    expect(meRepo.getMeCalls, 0);

    // Resuming the app while signed out must not call /api/me either.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(meRepo.getMeCalls, 0);
  });

  testWidgets('Iniciar sesión and Crear cuenta open the same flow and enter the app',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    final meRepo = _CountingMeRepository(DemoMeRepository(store));
    final auth = _ConfigurableAuthenticator(signedIn: false);

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          tasksRepositoryProvider.overrideWithValue(DemoTasksRepository(store)),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Crear cuenta'));
    await tester.pumpAndSettle();

    expect(auth.signInCalls, 1);
    expect(meRepo.getMeCalls, 1);
    expect(find.text('Nueva tarea'), findsOneWidget);
  });

  testWidgets('cancelling the browser flow stays gracefully on SignInScreen without error',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    final meRepo = _CountingMeRepository(DemoMeRepository(store));
    final auth = _ConfigurableAuthenticator(
      signedIn: false,
      onSignIn: () async => throw const AuthCancelledException(),
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          tasksRepositoryProvider.overrideWithValue(DemoTasksRepository(store)),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();

    expect(auth.signInCalls, 1);
    expect(meRepo.getMeCalls, 0);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.text('No se pudo iniciar sesión'), findsNothing);
  });

  testWidgets('shows Spanish error and Reintentar when sign-in fails',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    var attempts = 0;
    final auth = _ConfigurableAuthenticator(
      signedIn: false,
      onSignIn: () async {
        attempts++;
        if (attempts == 1) {
          throw const AuthException(
            'No se ha podido conectar con el servicio de inicio de sesión.',
          );
        }
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(DemoMeRepository(store)),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          tasksRepositoryProvider.overrideWithValue(DemoTasksRepository(store)),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();

    expect(find.text('No se pudo iniciar sesión'), findsOneWidget);
    expect(
      find.text('No se ha podido conectar con el servicio de inicio de sesión.'),
      findsOneWidget,
    );
    expect(find.text('Reintentar'), findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('Nueva tarea'), findsOneWidget);
  });

  testWidgets('shows clear Spanish error when Entra defines are missing in non-demo run',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    final meRepo = _CountingMeRepository(DemoMeRepository(store));

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'http://10.0.2.2:5080', demoMode: false),
          ),
          meRepositoryProvider.overrideWithValue(meRepo),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Configuración incompleta'), findsOneWidget);
    expect(find.textContaining('ENTRA_TENANT_ID'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsNothing);
    expect(meRepo.getMeCalls, 0);
  });

  testWidgets('Cerrar sesión in GroupScreen signs out and redirects to SignInScreen',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    final meRepo = _CountingMeRepository(DemoMeRepository(store));
    final auth = _ConfigurableAuthenticator(signedIn: true);

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          tasksRepositoryProvider.overrideWithValue(DemoTasksRepository(store)),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(meRepo.getMeCalls, 1);

    await tester.tap(find.text('Grupo'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cerrar sesión'));
    await tester.pumpAndSettle();

    // Confirm sign-out dialog.
    expect(
      find.text('¿Seguro que quieres cerrar sesión en este dispositivo?'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
    await tester.pumpAndSettle();

    expect(auth.signOutCalls, 1);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(meRepo.getMeCalls, 1);
  });

  testWidgets('session expiration redirects signed-in user to SignInScreen with Spanish notice',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    final auth = _ConfigurableAuthenticator(signedIn: true);
    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(DemoMeRepository(store)),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          tasksRepositoryProvider.overrideWithValue(DemoTasksRepository(store)),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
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

    expect(find.text('Nueva tarea'), findsOneWidget);

    await container.read(authStateProvider.notifier).handleSessionExpired();
    await tester.pumpAndSettle();

    expect(find.text('Sesión caducada'), findsOneWidget);
    expect(
      find.text('Tu sesión ha caducado. Vuelve a iniciar sesión.'),
      findsOneWidget,
    );
    expect(find.text('Iniciar sesión'), findsOneWidget);
  });

  testWidgets('DEMO=true starts signed in without Entra config or network',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'http://10.0.2.2:5080', demoMode: true),
          ),
          demoStoreProvider.overrideWithValue(store),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nueva tarea'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsNothing);
    expect(find.text('Configuración incompleta'), findsNothing);
  });
}
