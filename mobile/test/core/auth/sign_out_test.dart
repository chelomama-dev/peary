import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/auth/auth_state.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/auth/entra_authenticator.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/push/push_messaging.dart';
import 'package:peary/core/push/push_registration.dart';
import 'package:peary/core/push/push_store.dart';
import 'package:peary/features/auth/presentation/sign_in_screen.dart';

import '../../support/fake_push.dart';

class _Storage implements TokenStorage {
  StoredAuthSession? session;

  @override
  Future<StoredAuthSession?> read() async => session;

  @override
  Future<StoredAuthSession?> readOrThrow() async => session;

  @override
  Future<void> write(StoredAuthSession value) async => session = value;

  @override
  Future<void> clear() async => session = null;
}

/// Entra, with a refresh token it no longer accepts unless [refreshed] is set.
class _Oidc implements OidcClient {
  String? refreshed;

  final endedSessions = <String>[];
  Object? endSessionError;
  Completer<void>? endSessionGate;
  Completer<void>? refreshGate;
  int refreshes = 0;
  int signIns = 0;

  @override
  Future<OidcTokenResult> refreshToken({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required String refreshToken,
    required List<String> scopes,
  }) async {
    refreshes++;
    await refreshGate?.future;
    if (refreshed case final token?) return OidcTokenResult(accessToken: token);
    throw const AuthException('caducada', isSessionExpired: true);
  }

  @override
  Future<void> endSession({
    required String idTokenHint,
    required String postLogoutRedirectUrl,
    required String discoveryUrl,
  }) async {
    endedSessions.add(idTokenHint);
    await endSessionGate?.future;
    if (endSessionError case final error?) throw error;
  }

  @override
  Future<OidcTokenResult?> resumePendingAuthorization() async => null;

  @override
  Future<OidcTokenResult> authorizeAndExchangeCode({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required List<String> scopes,
  }) async {
    signIns++;
    // Like AppAuth: it runs one operation at a time, and answers a second one
    // by failing the first. The second is never answered.
    final gate = endSessionGate ?? refreshGate;
    if (gate != null && !gate.isCompleted) {
      gate.completeError(const AuthException('interrumpido'));
      return Completer<OidcTokenResult>().future;
    }
    return const OidcTokenResult(
      accessToken: 'access-b',
      refreshToken: 'refresh-b',
      idToken: 'id-b',
    );
  }
}

class _Adapter implements HttpClientAdapter {
  final requests = <String>[];
  Completer<void>? gate;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(
      '${options.method} ${options.path} ${options.headers['Authorization']}',
    );
    await gate?.future;
    return ResponseBody.fromString('', 401);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Storage storage;
  late _Oidc oidc;
  late _Adapter adapter;
  late ProviderContainer container;

  final now = DateTime.utc(2026, 11, 30, 12);

  Future<void> start({required DateTime accessTokenExpiry}) async {
    storage = _Storage()
      ..session = StoredAuthSession(
        accessToken: 'access-1',
        refreshToken: 'refresh-1',
        idToken: 'id-1',
        expiresAtUtc: accessTokenExpiry,
      );
    oidc = _Oidc();
    adapter = _Adapter();
    container = ProviderContainer(
      retry: (retryCount, error) => null,
      overrides: [
        appConfigProvider.overrideWithValue(
          const AppConfig(apiBaseUrl: 'http://api.test', demoMode: false),
        ),
        authenticatorProvider.overrideWithValue(
          EntraAuthenticator(
            config: EntraConfig(
              tenantId: 'tenant',
              clientId: 'client',
              apiScope: 'scope',
              redirectUri: 'dev.test://auth',
            ),
            oidcClient: oidc,
            tokenStorage: storage,
            now: () => now,
          ),
        ),
        dioProvider.overrideWith(
          (ref) => createDio(
            baseUrl: 'http://api.test',
            authenticator: ref.watch(authenticatorProvider),
            onUnauthorized: () =>
                ref.read(authStateProvider.notifier).handleSessionExpired(),
            httpClientAdapter: adapter,
          ),
        ),
        pushMessagingProvider.overrideWithValue(FakePushMessaging()),
        pushStoreProvider.overrideWithValue(InMemoryPushStore()),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);
  }

  AuthController controller() => container.read(authStateProvider.notifier);

  const signedOut = AuthState(status: AuthStatus.signedOut);

  test('an expired access token with a dead refresh token still ends the '
      'session in the browser', () async {
    await start(accessTokenExpiry: now.subtract(const Duration(hours: 1)));

    await controller().signOut();

    expect(oidc.endedSessions, ['id-1']);
    expect(storage.session, isNull);
    expect(container.read(authStateProvider).value, signedOut);
    // Without a token there was nothing to send.
    expect(adapter.requests, isEmpty);
  });

  test('an expired access token is not refreshed to stop the notifications', () async {
    await start(accessTokenExpiry: now.subtract(const Duration(hours: 1)));
    oidc.refreshed = 'access-2';
    final states = <AuthState?>[];
    container.listen(authStateProvider, (_, next) => states.add(next.value));

    await controller().signOut();

    // It could still be under way when the browser has to end the session.
    expect(oidc.refreshes, 0);
    expect(adapter.requests, isEmpty);
    expect(oidc.endedSessions, ['id-1']);
    expect(storage.session, isNull);
    expect(states, [signedOut]);
  });

  testWidgets('a browser that never answers does not hold the sign-out', (
    tester,
  ) async {
    await start(accessTokenExpiry: now.subtract(const Duration(hours: 1)));
    oidc.endSessionGate = Completer<void>();

    unawaited(controller().signOut());
    await tester.pump(const Duration(seconds: 29));
    expect(container.read(authStateProvider).value, isNot(signedOut));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();

    expect(container.read(authStateProvider).value, signedOut);
    expect(storage.session, isNull);
  });

  group('signing in with the browser still ending the last session', () {
    Future<void> showSignIn(WidgetTester tester) => tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SignInScreen()),
      ),
    );

    Future<void> signOutWithoutAnswer(WidgetTester tester) async {
      await start(accessTokenExpiry: now.add(const Duration(hours: 1)));
      oidc.endSessionGate = Completer<void>();
      unawaited(controller().signOut());
      await tester.pump(const Duration(seconds: 31));
      await showSignIn(tester);
    }

    testWidgets('says so, and the next try works', (tester) async {
      await signOutWithoutAnswer(tester);

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Aún se estaba cerrando la sesión anterior. Inténtalo de nuevo.',
        ),
        findsOneWidget,
      );
      expect(storage.session, isNull);

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();
      expect(storage.session?.accessToken, 'access-b');
      expect(container.read(authStateProvider).value?.isSignedIn, isTrue);
    });

    testWidgets('recovers from a refresh of the last session too', (
      tester,
    ) async {
      await start(accessTokenExpiry: now.subtract(const Duration(hours: 1)));
      oidc.refreshGate = Completer<void>();
      final authenticator = container.read(authenticatorProvider);
      unawaited(authenticator.getAccessToken());
      await tester.pump();
      await authenticator.clearLocalSession();
      await showSignIn(tester);

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(storage.session?.accessToken, 'access-b');
    });

    testWidgets('works at once if it has answered, even late', (tester) async {
      await signOutWithoutAnswer(tester);
      oidc.endSessionGate!.completeError(const AuthException('tarde'));
      await tester.pump();

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(storage.session?.accessToken, 'access-b');
    });

    testWidgets('keeps the new session when it answers after signing in', (
      tester,
    ) async {
      await signOutWithoutAnswer(tester);
      // Its answer got lost: nothing is under way in the browser any more.
      final lost = oidc.endSessionGate!;
      oidc.endSessionGate = null;

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();
      expect(storage.session?.accessToken, 'access-b');

      lost.complete();
      await tester.pumpAndSettle();
      expect(storage.session?.accessToken, 'access-b');
      expect(container.read(authStateProvider).value?.isSignedIn, isTrue);
    });
  });

  test('a 401 to the DELETE neither refreshes nor expires the session', () async {
    await start(accessTokenExpiry: now.add(const Duration(hours: 1)));
    final states = <AuthState?>[];
    container.listen(authStateProvider, (_, next) => states.add(next.value));

    await controller().signOut();

    // My position, then this phone's push registration.
    expect(adapter.requests, [
      'DELETE /api/me/location Bearer access-1',
      startsWith('DELETE /api/me/devices/'),
    ]);
    expect(adapter.requests.last, endsWith(' Bearer access-1'));
    expect(oidc.refreshes, 0);
    expect(oidc.endedSessions, ['id-1']);
    expect(states, [signedOut]);
  });

  test('a 401 to another request while signing out does not stop it '
      'either', () async {
    await start(accessTokenExpiry: now.add(const Duration(hours: 1)));
    final states = <AuthState?>[];
    container.listen(authStateProvider, (_, next) => states.add(next.value));
    final gate = adapter.gate = Completer<void>();
    final other = container
        .read(apiClientProvider)
        .getJson('/api/me')
        .then<void>((_) {}, onError: (Object _) {});
    await pumpEventQueue();

    final done = controller().signOut();
    await pumpEventQueue();
    gate.complete();
    await Future.wait([done, other]);

    expect(oidc.endedSessions, ['id-1']);
    expect(states, [signedOut]);
  });

  test('a second tap joins the sign-out under way', () async {
    await start(accessTokenExpiry: now.add(const Duration(hours: 1)));
    final gate = oidc.endSessionGate = Completer<void>();

    final first = controller().signOut();
    final second = controller().signOut();
    await pumpEventQueue();
    gate.complete();
    await Future.wait([first, second]);

    // One sign-out: my position and the push registration, once each.
    expect(adapter.requests, hasLength(2));
    expect(oidc.endedSessions, ['id-1']);
  });

  test('a sign-out that fails can be tried again', () async {
    await start(accessTokenExpiry: now.add(const Duration(hours: 1)));
    oidc.endSessionError = StateError('unmapped');
    await expectLater(controller().signOut(), throwsStateError);
    oidc.endSessionError = null;

    await controller().signOut();

    expect(container.read(authStateProvider).value, signedOut);
  });

  test('a sign-out that fails lets the phone register again', () async {
    await start(accessTokenExpiry: now.add(const Duration(hours: 1)));
    oidc.endSessionError = StateError('unmapped');
    await expectLater(controller().signOut(), throwsStateError);
    adapter.requests.clear();

    final registration = container.read(pushRegistrationProvider);
    await registration.register();
    await pumpEventQueue();

    final messaging =
        container.read(pushMessagingProvider) as FakePushMessaging;
    expect(messaging.registrations, 1);
  });

  test('a session that expires after a failed sign-out is handled', () async {
    await start(accessTokenExpiry: now.add(const Duration(hours: 1)));
    oidc.endSessionError = StateError('unmapped');
    await expectLater(controller().signOut(), throwsStateError);

    await controller().handleSessionExpired();

    expect(
      container.read(authStateProvider).value,
      const AuthState(status: AuthStatus.signedOut, sessionExpired: true),
    );
  });
}
