import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/auth_state.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/config.dart';

class _ScriptedAuthenticator implements Authenticator {
  @override
  Future<void> setAccountDeletionPending(bool pending) async {}

  @override
  Future<bool> isAccountDeletionPending() async => false;

  _ScriptedAuthenticator({
    required this.onGetAccessToken,
  });

  final Future<String?> Function({required bool forceRefresh}) onGetAccessToken;
  bool signedIn = true;
  int signOutCalls = 0;

  @override
  Future<String?> getAccessToken({
    bool forceRefresh = false,
    bool allowRefresh = true,
  }) =>
      onGetAccessToken(forceRefresh: forceRefresh);

  @override
  Future<bool> isSignedIn() async => signedIn;

  @override
  Future<void> signIn() async {
    signedIn = true;
  }

  @override
  Future<String?> currentIdToken() async => null;

  @override
  Future<void> clearLocalSession() => signOut();

  @override
  Future<void> signOut({String? idTokenHint}) async {
    signOutCalls++;
    signedIn = false;
  }
}

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final ResponseBody Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(int statusCode, Map<String, dynamic> body) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: const {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
}

void main() {
  group('createDio authentication interceptor', () {
    test('attaches Authorization Bearer header from authenticator', () async {
      final adapter = _StubAdapter(
        (_) => _jsonResponse(200, {'ok': true}),
      );
      final dio = createDio(
        baseUrl: 'https://api.example.com',
        authenticator: FakeAuthenticator(accessToken: 'initial-token'),
        httpClientAdapter: adapter,
      );
      final client = ApiClient(dio);

      final result = await client.getJson('/api/me');

      expect(result, {'ok': true});
      expect(adapter.requests, hasLength(1));
      expect(
        adapter.requests.single.headers['Authorization'],
        'Bearer initial-token',
      );
    });

    test('on 401 refreshes silently once and retries with the new token',
        () async {
      var refreshAttempts = 0;
      var unauthorizedCalls = 0;

      final auth = _ScriptedAuthenticator(
        onGetAccessToken: ({required forceRefresh}) async {
          if (forceRefresh) {
            refreshAttempts++;
            return 'refreshed-token';
          }
          return 'stale-token';
        },
      );

      final adapter = _StubAdapter((options) {
        if (options.headers['Authorization'] == 'Bearer refreshed-token') {
          return _jsonResponse(200, {'userId': 'u-1'});
        }
        return _jsonResponse(401, {'status': 401, 'title': 'Unauthorized'});
      });

      final dio = createDio(
        baseUrl: 'https://api.example.com',
        authenticator: auth,
        onUnauthorized: () async => unauthorizedCalls++,
        httpClientAdapter: adapter,
      );
      final client = ApiClient(dio);

      final result = await client.getJson('/api/me');

      expect(result, {'userId': 'u-1'});
      expect(refreshAttempts, 1);
      expect(unauthorizedCalls, 0);
      expect(adapter.requests, hasLength(2));
      expect(adapter.requests[0].headers['Authorization'], 'Bearer stale-token');
      expect(
        adapter.requests[1].headers['Authorization'],
        'Bearer refreshed-token',
      );
    });

    test('on 401 when refresh returns null calls onUnauthorized and throws 401 ApiException',
        () async {
      var refreshAttempts = 0;
      var unauthorizedCalls = 0;

      final auth = _ScriptedAuthenticator(
        onGetAccessToken: ({required forceRefresh}) async {
          if (forceRefresh) {
            refreshAttempts++;
            return null;
          }
          return 'stale-token';
        },
      );

      final adapter = _StubAdapter(
        (_) => _jsonResponse(401, {'status': 401, 'title': 'Unauthorized'}),
      );

      final dio = createDio(
        baseUrl: 'https://api.example.com',
        authenticator: auth,
        onUnauthorized: () async => unauthorizedCalls++,
        httpClientAdapter: adapter,
      );
      final client = ApiClient(dio);

      await expectLater(
        client.getJson('/api/me'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue),
        ),
      );
      expect(refreshAttempts, 1);
      expect(unauthorizedCalls, 1);
      expect(adapter.requests, hasLength(1));
    });

    test('on 401 when retried request still returns 401 does not loop and calls onUnauthorized once',
        () async {
      var refreshAttempts = 0;
      var unauthorizedCalls = 0;

      final auth = _ScriptedAuthenticator(
        onGetAccessToken: ({required forceRefresh}) async {
          if (forceRefresh) {
            refreshAttempts++;
            return 'still-rejected-token';
          }
          return 'stale-token';
        },
      );

      final adapter = _StubAdapter(
        (_) => _jsonResponse(401, {'status': 401, 'title': 'Unauthorized'}),
      );

      final dio = createDio(
        baseUrl: 'https://api.example.com',
        authenticator: auth,
        onUnauthorized: () async => unauthorizedCalls++,
        httpClientAdapter: adapter,
      );
      final client = ApiClient(dio);

      await expectLater(
        client.getJson('/api/me'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue),
        ),
      );
      expect(refreshAttempts, 1);
      expect(unauthorizedCalls, 1);
      expect(adapter.requests, hasLength(2));
    });

    test('does not refresh or trigger onUnauthorized on 403/404/500', () async {
      var refreshAttempts = 0;
      var unauthorizedCalls = 0;

      final auth = _ScriptedAuthenticator(
        onGetAccessToken: ({required forceRefresh}) async {
          if (forceRefresh) refreshAttempts++;
          return 'valid-token';
        },
      );

      final adapter = _StubAdapter(
        (_) => _jsonResponse(404, {'status': 404, 'title': 'Not Found'}),
      );

      final dio = createDio(
        baseUrl: 'https://api.example.com',
        authenticator: auth,
        onUnauthorized: () async => unauthorizedCalls++,
        httpClientAdapter: adapter,
      );
      final client = ApiClient(dio);

      await expectLater(
        client.getJson('/api/groups/unknown'),
        throwsA(isA<ApiException>().having((e) => e.isNotFound, 'isNotFound', isTrue)),
      );
      expect(refreshAttempts, 0);
      expect(unauthorizedCalls, 0);
    });

    test('surfaces transient AuthException from onRequest as Spanish ApiException',
        () async {
      final auth = _ScriptedAuthenticator(
        onGetAccessToken: ({required forceRefresh}) async {
          throw const AuthException('No se ha podido renovar la sesión.');
        },
      );

      final adapter = _StubAdapter((_) => _jsonResponse(200, {}));
      final dio = createDio(
        baseUrl: 'https://api.example.com',
        authenticator: auth,
        httpClientAdapter: adapter,
      );
      final client = ApiClient(dio);

      await expectLater(
        client.getJson('/api/me'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'No se ha podido renovar la sesión.',
          ),
        ),
      );
      expect(adapter.requests, isEmpty);
    });

    test('dioProvider triggers authStateProvider signedOut(sessionExpired: true) on unrecoverable 401',
        () async {
      final auth = _ScriptedAuthenticator(
        onGetAccessToken: ({required forceRefresh}) async =>
            forceRefresh ? null : 'expired-token',
      );
      final adapter = _StubAdapter(
        (_) => _jsonResponse(401, {'status': 401, 'title': 'Unauthorized'}),
      );

      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'https://api.example.com', demoMode: false),
          ),
          authenticatorProvider.overrideWithValue(auth),
          dioProvider.overrideWith((ref) {
            return createDio(
              baseUrl: 'https://api.example.com',
              authenticator: ref.watch(authenticatorProvider),
              onUnauthorized: () =>
                  ref.read(authStateProvider.notifier).handleSessionExpired(),
              httpClientAdapter: adapter,
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      expect(
        await container.read(authStateProvider.future),
        const AuthState(status: AuthStatus.signedIn),
      );

      await expectLater(
        container.read(apiClientProvider).getJson('/api/me'),
        throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', isTrue)),
      );

      expect(
        container.read(authStateProvider).value,
        const AuthState(status: AuthStatus.signedOut, sessionExpired: true),
      );
      expect(auth.signOutCalls, 1);
    });

    test('on 401 when refresh fails with transient AuthException surfaces the error and keeps the session',
        () async {
      var refreshAttempts = 0;
      var unauthorizedCalls = 0;

      final auth = _ScriptedAuthenticator(
        onGetAccessToken: ({required forceRefresh}) async {
          if (forceRefresh) {
            refreshAttempts++;
            throw const AuthException(
              'No se ha podido conectar con el servicio de inicio de sesión.',
            );
          }
          return 'stale-token';
        },
      );

      final adapter = _StubAdapter(
        (_) => _jsonResponse(401, {'status': 401, 'title': 'Unauthorized'}),
      );

      final dio = createDio(
        baseUrl: 'https://api.example.com',
        authenticator: auth,
        onUnauthorized: () async => unauthorizedCalls++,
        httpClientAdapter: adapter,
      );
      final client = ApiClient(dio);

      await expectLater(
        client.getJson('/api/me'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.isUnauthorized, 'isUnauthorized', isFalse)
              .having(
                (e) => e.message,
                'message',
                'No se ha podido conectar con el servicio de inicio de sesión.',
              ),
        ),
      );
      expect(refreshAttempts, 1);
      expect(unauthorizedCalls, 0);
      expect(auth.signedIn, isTrue);
      expect(auth.signOutCalls, 0);
      expect(adapter.requests, hasLength(1));
    });

    test('on 401 when refresh throws a generic network error keeps the session and surfaces the error',
        () async {
      var unauthorizedCalls = 0;

      final auth = _ScriptedAuthenticator(
        onGetAccessToken: ({required forceRefresh}) async {
          if (forceRefresh) {
            throw StateError('transient socket failure');
          }
          return 'stale-token';
        },
      );

      final adapter = _StubAdapter(
        (_) => _jsonResponse(401, {'status': 401, 'title': 'Unauthorized'}),
      );

      final dio = createDio(
        baseUrl: 'https://api.example.com',
        authenticator: auth,
        onUnauthorized: () async => unauthorizedCalls++,
        httpClientAdapter: adapter,
      );
      final client = ApiClient(dio);

      await expectLater(
        client.getJson('/api/me'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.isUnauthorized, 'isUnauthorized', isFalse),
        ),
      );
      expect(unauthorizedCalls, 0);
      expect(auth.signedIn, isTrue);
    });

    test('on 401 when refresh throws AuthException(isSessionExpired: true) calls onUnauthorized',
        () async {
      var unauthorizedCalls = 0;

      final auth = _ScriptedAuthenticator(
        onGetAccessToken: ({required forceRefresh}) async {
          if (forceRefresh) {
            throw const AuthException(
              'Tu sesión ha caducado. Vuelve a iniciar sesión.',
              isSessionExpired: true,
            );
          }
          return 'stale-token';
        },
      );

      final adapter = _StubAdapter(
        (_) => _jsonResponse(401, {'status': 401, 'title': 'Unauthorized'}),
      );

      final dio = createDio(
        baseUrl: 'https://api.example.com',
        authenticator: auth,
        onUnauthorized: () async => unauthorizedCalls++,
        httpClientAdapter: adapter,
      );
      final client = ApiClient(dio);

      await expectLater(
        client.getJson('/api/me'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue),
        ),
      );
      expect(unauthorizedCalls, 1);
    });
  });
}
