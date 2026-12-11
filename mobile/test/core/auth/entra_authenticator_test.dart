import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/auth/entra_authenticator.dart';
import 'package:peary/core/config.dart';

class _InMemoryTokenStorage implements TokenStorage {
  StoredAuthSession? session;
  int writeCount = 0;
  int clearCount = 0;

  @override
  Future<StoredAuthSession?> read() async => session;

  @override
  Future<StoredAuthSession?> readOrThrow() async => session;

  @override
  Future<void> write(StoredAuthSession value) async {
    writeCount++;
    session = value;
  }

  @override
  Future<void> clear() async {
    clearCount++;
    session = null;
  }
}

class _FakeOidcClient implements OidcClient {
  Future<OidcTokenResult> Function({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required List<String> scopes,
  })? onAuthorize;

  Future<OidcTokenResult> Function({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required String refreshToken,
    required List<String> scopes,
  })? onRefresh;

  Future<void> Function({
    required String idTokenHint,
    required String postLogoutRedirectUrl,
    required String discoveryUrl,
  })? onEndSession;

  Future<OidcTokenResult?> Function()? onResume;

  int authorizeCalls = 0;
  int refreshCalls = 0;
  int endSessionCalls = 0;
  int resumeCalls = 0;

  @override
  Future<OidcTokenResult> authorizeAndExchangeCode({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required List<String> scopes,
  }) async {
    authorizeCalls++;
    return onAuthorize!(
      clientId: clientId,
      redirectUrl: redirectUrl,
      discoveryUrl: discoveryUrl,
      scopes: scopes,
    );
  }

  @override
  Future<OidcTokenResult> refreshToken({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required String refreshToken,
    required List<String> scopes,
  }) async {
    refreshCalls++;
    return onRefresh!(
      clientId: clientId,
      redirectUrl: redirectUrl,
      discoveryUrl: discoveryUrl,
      refreshToken: refreshToken,
      scopes: scopes,
    );
  }

  @override
  Future<void> endSession({
    required String idTokenHint,
    required String postLogoutRedirectUrl,
    required String discoveryUrl,
  }) async {
    endSessionCalls++;
    if (onEndSession != null) {
      await onEndSession!(
        idTokenHint: idTokenHint,
        postLogoutRedirectUrl: postLogoutRedirectUrl,
        discoveryUrl: discoveryUrl,
      );
    }
  }

  @override
  Future<OidcTokenResult?> resumePendingAuthorization() async {
    resumeCalls++;
    return onResume?.call();
  }
}

void main() {
  final entraConfig = EntraConfig(
    tenantId: '11111111-1111-1111-1111-111111111111',
    clientId: '22222222-2222-2222-2222-222222222222',
    apiScope: 'api://33333333-3333-3333-3333-333333333333/access_as_user',
  );

  group('EntraConfig', () {
    test('derives CIAM authority, discovery URL, redirect URI and scopes', () {
      expect(
        entraConfig.authority,
        'https://11111111-1111-1111-1111-111111111111.ciamlogin.com/11111111-1111-1111-1111-111111111111/v2.0',
      );
      expect(
        entraConfig.discoveryUrl,
        'https://11111111-1111-1111-1111-111111111111.ciamlogin.com/11111111-1111-1111-1111-111111111111/v2.0/.well-known/openid-configuration',
      );
      expect(entraConfig.redirectUri, 'dev.chelomama.peary://auth');
      expect(
        entraConfig.scopes,
        [
          'api://33333333-3333-3333-3333-333333333333/access_as_user',
          'openid',
          'offline_access',
          'profile',
          'email',
        ],
      );
    });
  });

  group('EntraAuthenticator', () {
    late _FakeOidcClient oidcClient;
    late _InMemoryTokenStorage storage;
    late DateTime currentTime;
    late EntraAuthenticator authenticator;

    setUp(() {
      oidcClient = _FakeOidcClient();
      storage = _InMemoryTokenStorage();
      currentTime = DateTime.utc(2026, 11, 28, 12, 0);
      authenticator = EntraAuthenticator(
        config: entraConfig,
        oidcClient: oidcClient,
        tokenStorage: storage,
        now: () => currentTime,
      );
    });

    test('signIn exchanges code, persists session, and returns access token',
        () async {
      String? capturedClientId;
      String? capturedDiscoveryUrl;
      String? capturedRedirectUrl;
      List<String>? capturedScopes;

      oidcClient.onAuthorize = ({
        required clientId,
        required redirectUrl,
        required discoveryUrl,
        required scopes,
      }) async {
        capturedClientId = clientId;
        capturedRedirectUrl = redirectUrl;
        capturedDiscoveryUrl = discoveryUrl;
        capturedScopes = scopes;
        return OidcTokenResult(
          accessToken: 'access-1',
          refreshToken: 'refresh-1',
          idToken: 'id-1',
          accessTokenExpirationDateTime:
              currentTime.add(const Duration(hours: 1)),
        );
      };

      expect(await authenticator.isSignedIn(), isFalse);

      await authenticator.signIn();

      expect(capturedClientId, entraConfig.clientId);
      expect(capturedRedirectUrl, entraConfig.redirectUri);
      expect(capturedDiscoveryUrl, entraConfig.discoveryUrl);
      expect(capturedScopes, entraConfig.scopes);
      expect(await authenticator.isSignedIn(), isTrue);
      expect(await authenticator.getAccessToken(), 'access-1');
      expect(oidcClient.refreshCalls, 0);
      expect(storage.writeCount, 1);
    });

    test('signIn propagates AuthCancelledException without saving session',
        () async {
      oidcClient.onAuthorize = ({
        required clientId,
        required redirectUrl,
        required discoveryUrl,
        required scopes,
      }) async {
        throw const AuthCancelledException();
      };

      await expectLater(
        authenticator.signIn(),
        throwsA(isA<AuthCancelledException>()),
      );
      expect(storage.session, isNull);
      expect(await authenticator.isSignedIn(), isFalse);
    });

    test('getAccessToken silently refreshes expired token and keeps previous refresh/id tokens when omitted',
        () async {
      storage.session = StoredAuthSession(
        accessToken: 'expired-access',
        refreshToken: 'refresh-1',
        idToken: 'id-1',
        expiresAtUtc: currentTime.add(const Duration(seconds: 30)),
      );

      String? usedRefreshToken;
      oidcClient.onRefresh = ({
        required clientId,
        required redirectUrl,
        required discoveryUrl,
        required refreshToken,
        required scopes,
      }) async {
        usedRefreshToken = refreshToken;
        return OidcTokenResult(
          accessToken: 'fresh-access',
          refreshToken: null,
          idToken: null,
          accessTokenExpirationDateTime:
              currentTime.add(const Duration(hours: 1)),
        );
      };

      final token = await authenticator.getAccessToken();

      expect(token, 'fresh-access');
      expect(usedRefreshToken, 'refresh-1');
      expect(oidcClient.refreshCalls, 1);
      expect(storage.session?.accessToken, 'fresh-access');
      expect(storage.session?.refreshToken, 'refresh-1');
      expect(storage.session?.idToken, 'id-1');
    });

    group('a pending account deletion', () {
      setUp(() {
        storage.session = StoredAuthSession(
          accessToken: 'access-1',
          refreshToken: 'refresh-1',
          idToken: 'id-1',
          expiresAtUtc: currentTime.add(const Duration(hours: 1)),
        );
      });

      test('is stored with the session and survives a restart', () async {
        await authenticator.setAccountDeletionPending(true);
        final restarted = EntraAuthenticator(
          config: entraConfig,
          oidcClient: oidcClient,
          tokenStorage: _InMemoryTokenStorage()
            ..session = StoredAuthSession.fromJson(storage.session!.toJson()),
          now: () => currentTime,
        );

        expect(await restarted.isAccountDeletionPending(), isTrue);
        expect(await restarted.getAccessToken(), 'access-1');
      });

      test('can be cleared', () async {
        await authenticator.setAccountDeletionPending(true);
        await authenticator.setAccountDeletionPending(false);

        expect(await authenticator.isAccountDeletionPending(), isFalse);
        expect(storage.session?.deletionPending, isFalse);
      });

      test('is kept across a refresh', () async {
        await authenticator.setAccountDeletionPending(true);
        oidcClient.onRefresh = ({
          required clientId,
          required redirectUrl,
          required discoveryUrl,
          required refreshToken,
          required scopes,
        }) async =>
            OidcTokenResult(
              accessToken: 'fresh-access',
              accessTokenExpirationDateTime:
                  currentTime.add(const Duration(hours: 1)),
            );

        expect(
          await authenticator.getAccessToken(forceRefresh: true),
          'fresh-access',
        );
        expect(storage.session?.deletionPending, isTrue);
      });

      test('goes with the session', () async {
        await authenticator.setAccountDeletionPending(true);
        await authenticator.clearLocalSession();

        expect(await authenticator.isAccountDeletionPending(), isFalse);
      });
    });

    test('forceRefresh deduplicates concurrent refresh requests', () async {
      storage.session = StoredAuthSession(
        accessToken: 'valid-access',
        refreshToken: 'refresh-1',
        idToken: 'id-1',
        expiresAtUtc: currentTime.add(const Duration(hours: 1)),
      );

      final completer = Completer<OidcTokenResult>();
      oidcClient.onRefresh = ({
        required clientId,
        required redirectUrl,
        required discoveryUrl,
        required refreshToken,
        required scopes,
      }) =>
          completer.future;

      final first = authenticator.getAccessToken(forceRefresh: true);
      final second = authenticator.getAccessToken(forceRefresh: true);

      completer.complete(
        OidcTokenResult(
          accessToken: 'rotated-access',
          refreshToken: 'refresh-2',
          idToken: 'id-2',
          accessTokenExpirationDateTime:
              currentTime.add(const Duration(hours: 1)),
        ),
      );

      expect(await Future.wait([first, second]), [
        'rotated-access',
        'rotated-access',
      ]);
      expect(oidcClient.refreshCalls, 1);
      expect(storage.session?.refreshToken, 'refresh-2');
    });

    test('clears session and returns null when refresh fails with expired grant',
        () async {
      storage.session = StoredAuthSession(
        accessToken: 'expired-access',
        refreshToken: 'revoked-refresh',
        expiresAtUtc: currentTime.subtract(const Duration(minutes: 5)),
      );

      oidcClient.onRefresh = ({
        required clientId,
        required redirectUrl,
        required discoveryUrl,
        required refreshToken,
        required scopes,
      }) async {
        throw const AuthException(
          'Tu sesión ha caducado. Vuelve a iniciar sesión.',
          isSessionExpired: true,
        );
      };

      expect(await authenticator.getAccessToken(), isNull);
      expect(storage.session, isNull);
      expect(storage.clearCount, 1);
    });

    test('preserves stored session and rethrows on transient refresh failure',
        () async {
      storage.session = StoredAuthSession(
        accessToken: 'expired-access',
        refreshToken: 'valid-refresh',
        expiresAtUtc: currentTime.subtract(const Duration(minutes: 5)),
      );

      oidcClient.onRefresh = ({
        required clientId,
        required redirectUrl,
        required discoveryUrl,
        required refreshToken,
        required scopes,
      }) async {
        throw const AuthException('Sin conexión.');
      };

      await expectLater(
        authenticator.getAccessToken(),
        throwsA(isA<AuthException>()),
      );
      expect(storage.session?.refreshToken, 'valid-refresh');
      expect(storage.clearCount, 0);
    });

    test('signOut clears storage and calls endSession, ignoring cancel/network errors',
        () async {
      storage.session = StoredAuthSession(
        accessToken: 'access-1',
        refreshToken: 'refresh-1',
        idToken: 'id-1',
        expiresAtUtc: currentTime.add(const Duration(hours: 1)),
      );

      String? capturedIdToken;
      String? capturedPostLogout;
      oidcClient.onEndSession = ({
        required idTokenHint,
        required postLogoutRedirectUrl,
        required discoveryUrl,
      }) async {
        capturedIdToken = idTokenHint;
        capturedPostLogout = postLogoutRedirectUrl;
        throw const AuthCancelledException();
      };

      await authenticator.signOut();

      expect(capturedIdToken, 'id-1');
      expect(capturedPostLogout, entraConfig.redirectUri);
      expect(oidcClient.endSessionCalls, 1);
      expect(storage.session, isNull);
      expect(await authenticator.isSignedIn(), isFalse);
    });

    test('clearLocalSession clears storage without invoking endSession',
        () async {
      storage.session = StoredAuthSession(
        accessToken: 'access-1',
        refreshToken: 'refresh-1',
        idToken: 'id-1',
        expiresAtUtc: currentTime.add(const Duration(hours: 1)),
      );

      await authenticator.clearLocalSession();

      expect(oidcClient.endSessionCalls, 0);
      expect(storage.session, isNull);
      expect(await authenticator.isSignedIn(), isFalse);
    });

    test('signOut while a refresh is in flight prevents stale tokens from being saved',
        () async {
      storage.session = StoredAuthSession(
        accessToken: 'expired-access',
        refreshToken: 'refresh-1',
        idToken: 'id-1',
        expiresAtUtc: currentTime.subtract(const Duration(minutes: 5)),
      );

      final refreshCompleter = Completer<OidcTokenResult>();
      oidcClient.onRefresh = ({
        required clientId,
        required redirectUrl,
        required discoveryUrl,
        required refreshToken,
        required scopes,
      }) =>
          refreshCompleter.future;

      final inFlight = authenticator.getAccessToken();
      await Future<void>.delayed(Duration.zero);

      await authenticator.signOut();
      expect(storage.session, isNull);
      expect(await authenticator.isSignedIn(), isFalse);

      refreshCompleter.complete(
        OidcTokenResult(
          accessToken: 'stale-refreshed-access',
          refreshToken: 'stale-refreshed-refresh',
          idToken: 'stale-refreshed-id',
          accessTokenExpirationDateTime:
              currentTime.add(const Duration(hours: 1)),
        ),
      );

      expect(await inFlight, isNull);
      expect(storage.writeCount, 0);
      expect(storage.session, isNull);
      expect(await authenticator.isSignedIn(), isFalse);
    });

    test('clearLocalSession resets in-flight refresh so a new sign-in uses its own refresh',
        () async {
      storage.session = StoredAuthSession(
        accessToken: 'user-a-expired',
        refreshToken: 'user-a-refresh',
        idToken: 'user-a-id',
        expiresAtUtc: currentTime.subtract(const Duration(minutes: 5)),
      );

      final userARefresh = Completer<OidcTokenResult>();
      final userBRefresh = Completer<OidcTokenResult>();
      oidcClient.onRefresh = ({
        required clientId,
        required redirectUrl,
        required discoveryUrl,
        required refreshToken,
        required scopes,
      }) {
        if (refreshToken == 'user-a-refresh') {
          return userARefresh.future;
        }
        return userBRefresh.future;
      };
      oidcClient.onAuthorize = ({
        required clientId,
        required redirectUrl,
        required discoveryUrl,
        required scopes,
      }) async {
        return OidcTokenResult(
          accessToken: 'user-b-initial',
          refreshToken: 'user-b-refresh',
          idToken: 'user-b-id',
          accessTokenExpirationDateTime:
              currentTime.add(const Duration(hours: 1)),
        );
      };

      final userAFuture = authenticator.getAccessToken();
      await Future<void>.delayed(Duration.zero);

      await authenticator.clearLocalSession();
      await authenticator.signIn();

      final userBFuture = authenticator.getAccessToken(forceRefresh: true);
      await Future<void>.delayed(Duration.zero);

      expect(oidcClient.refreshCalls, 2);

      userARefresh.complete(
        OidcTokenResult(
          accessToken: 'user-a-late-token',
          refreshToken: 'user-a-late-refresh',
          accessTokenExpirationDateTime:
              currentTime.add(const Duration(hours: 1)),
        ),
      );
      userBRefresh.complete(
        OidcTokenResult(
          accessToken: 'user-b-fresh-token',
          refreshToken: 'user-b-fresh-refresh',
          accessTokenExpirationDateTime:
              currentTime.add(const Duration(hours: 1)),
        ),
      );

      expect(await userAFuture, isNull);
      expect(await userBFuture, 'user-b-fresh-token');
      expect(storage.session?.accessToken, 'user-b-fresh-token');
      expect(storage.session?.refreshToken, 'user-b-fresh-refresh');
    });

    test('isSignedIn recovers pending Android authorization result', () async {
      oidcClient.onResume = () async => OidcTokenResult(
            accessToken: 'resumed-access',
            refreshToken: 'resumed-refresh',
            idToken: 'resumed-id',
            accessTokenExpirationDateTime:
                currentTime.add(const Duration(hours: 1)),
          );

      expect(await authenticator.isSignedIn(), isTrue);
      expect(oidcClient.resumeCalls, 1);
      expect(await authenticator.getAccessToken(), 'resumed-access');
    });

    test('isSignedIn clears expired session when no refresh token exists',
        () async {
      storage.session = StoredAuthSession(
        accessToken: 'expired-only',
        expiresAtUtc: currentTime.subtract(const Duration(minutes: 10)),
      );

      expect(await authenticator.isSignedIn(), isFalse);
      expect(storage.session, isNull);
    });
  });

  group('authenticatorProvider & UnconfiguredAuthenticator', () {
    test('UnconfiguredAuthenticator fails signIn with Spanish message', () async {
      const auth = UnconfiguredAuthenticator();
      expect(await auth.isSignedIn(), isFalse);
      expect(await auth.getAccessToken(), isNull);
      await expectLater(
        auth.signIn(),
        throwsA(
          isA<AuthConfigurationException>()
              .having((e) => e.message, 'message', contains('ENTRA_TENANT_ID')),
        ),
      );
    });

    test('returns FakeAuthenticator in demo mode, Unconfigured without Entra, EntraAuthenticator when configured',
        () {
      final demoContainer = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: true),
          ),
        ],
      );
      addTearDown(demoContainer.dispose);
      expect(demoContainer.read(authenticatorProvider), isA<FakeAuthenticator>());

      final unconfiguredContainer = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: false),
          ),
        ],
      );
      addTearDown(unconfiguredContainer.dispose);
      expect(
        unconfiguredContainer.read(authenticatorProvider),
        isA<UnconfiguredAuthenticator>(),
      );

      final configuredContainer = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig(
              apiBaseUrl: 'http://localhost:5080',
              demoMode: false,
              entra: entraConfig,
            ),
          ),
        ],
      );
      addTearDown(configuredContainer.dispose);
      expect(
        configuredContainer.read(authenticatorProvider),
        isA<EntraAuthenticator>(),
      );
    });
  });
}
