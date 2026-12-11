import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/auth/entra_authenticator.dart';
import 'package:peary/core/config.dart';

/// The secure storage both isolates read and write.
class _SharedStorage implements TokenStorage {
  StoredAuthSession? session;
  int clears = 0;

  /// How many of the next reads fail, as a keystore does now and then.
  int failingReads = 0;

  bool _fails() {
    if (failingReads == 0) return false;
    failingReads--;
    return true;
  }

  /// Like [SecureTokenStorage.read]: an unreadable session is cleared.
  @override
  Future<StoredAuthSession?> read() async {
    if (_fails()) {
      await clear();
      return null;
    }
    return session;
  }

  @override
  Future<StoredAuthSession?> readOrThrow() async {
    if (_fails()) throw Exception('keystore');
    return session;
  }

  @override
  Future<void> write(StoredAuthSession value) async => session = value;

  @override
  Future<void> clear() async {
    clears++;
    session = null;
  }
}

/// An identity provider that rotates refresh tokens: each one works once.
class _RotatingProvider implements OidcClient {
  _RotatingProvider(String firstRefreshToken) {
    _valid.add(firstRefreshToken);
  }

  final _valid = <String>{};
  int _issued = 0;
  final used = <String>[];

  /// While set, a refresh waits for it after the provider has answered but
  /// before the caller sees the answer (the network on the way back).
  Completer<void>? answerGate;

  @override
  Future<OidcTokenResult> refreshToken({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required String refreshToken,
    required List<String> scopes,
  }) async {
    used.add(refreshToken);
    if (!_valid.remove(refreshToken)) {
      await answerGate?.future;
      throw const AuthException('invalid_grant', isSessionExpired: true);
    }
    _issued++;
    final next = 'refresh-$_issued';
    _valid.add(next);
    final gate = answerGate;
    if (gate != null) await gate.future;
    return OidcTokenResult(
      accessToken: 'access-$_issued',
      refreshToken: next,
      accessTokenExpirationDateTime: DateTime.utc(2026, 12, 11, 19),
    );
  }

  @override
  Future<OidcTokenResult> authorizeAndExchangeCode({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required List<String> scopes,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> endSession({
    required String idTokenHint,
    required String postLogoutRedirectUrl,
    required String discoveryUrl,
  }) async {}

  @override
  Future<OidcTokenResult?> resumePendingAuthorization() async => null;
}

void main() {
  final config = EntraConfig(
    tenantId: '11111111-1111-1111-1111-111111111111',
    clientId: '22222222-2222-2222-2222-222222222222',
    apiScope: 'api://33333333-3333-3333-3333-333333333333/access_as_user',
  );
  final now = DateTime.utc(2026, 12, 11, 18);
  final expired = StoredAuthSession(
    accessToken: 'access-0',
    refreshToken: 'refresh-0',
    idToken: 'id-0',
    expiresAtUtc: now.subtract(const Duration(minutes: 1)),
  );

  late _SharedStorage storage;
  late _RotatingProvider provider;

  EntraAuthenticator isolate({required bool app}) => EntraAuthenticator(
        config: config,
        oidcClient: provider,
        tokenStorage: storage,
        now: () => now,
        mayEndSession: app,
        rotationGrace: Duration.zero,
      );

  setUp(() {
    storage = _SharedStorage()..session = expired;
    provider = _RotatingProvider('refresh-0');
  });

  test('the app uses what the background just refreshed, without refreshing',
      () async {
    final app = isolate(app: true);
    // The app read the session before the background refreshed it.
    expect(await app.isSignedIn(), isTrue);

    final background = isolate(app: false);
    expect(await background.getAccessToken(), 'access-1');

    expect(await app.getAccessToken(), 'access-1');
    expect(provider.used, ['refresh-0']);
    expect(storage.session?.refreshToken, 'refresh-1');
  });

  test('the app refreshes with the rotated token, not its cached one',
      () async {
    final app = isolate(app: true);
    await app.isSignedIn();
    final background = isolate(app: false);
    await background.getAccessToken();
    // The background's new token has expired too by the time the app looks.
    storage.session = StoredAuthSession(
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
      expiresAtUtc: now.subtract(const Duration(minutes: 1)),
    );

    expect(await app.getAccessToken(), 'access-2');
    expect(provider.used, ['refresh-0', 'refresh-1']);
  });

  test('a 401 retry takes the other isolate\'s newer token', () async {
    final app = isolate(app: true);
    storage.session = StoredAuthSession(
      accessToken: 'access-0',
      refreshToken: 'refresh-0',
      expiresAtUtc: now.add(const Duration(minutes: 30)),
    );
    await app.isSignedIn();
    storage.session = StoredAuthSession(
      accessToken: 'access-9',
      refreshToken: 'refresh-9',
      expiresAtUtc: now.add(const Duration(minutes: 50)),
    );

    expect(await app.getAccessToken(forceRefresh: true), 'access-9');
    expect(provider.used, isEmpty);
  });

  test('both refresh at once: the loser recovers the winner\'s session',
      () async {
    final app = isolate(app: true);
    final background = isolate(app: false);
    await app.isSignedIn();
    await background.isSignedIn();

    // Both send refresh-0. The background's answer is held on the way back,
    // so the app's invalid_grant arrives before the winner has stored
    // anything.
    provider.answerGate = Completer<void>();
    final backgroundToken = background.getAccessToken();
    await Future<void>.delayed(Duration.zero);
    final appToken = app.getAccessToken();
    await Future<void>.delayed(Duration.zero);
    provider.answerGate!.complete();

    expect(await backgroundToken, 'access-1');
    expect(await appToken, 'access-1');
    // The app did get invalid_grant for the same token, and recovered.
    expect(provider.used, ['refresh-0', 'refresh-0']);
    expect(storage.clears, 0);
    expect(storage.session?.refreshToken, 'refresh-1');
  });

  test('the background loses the race: it recovers too, and never clears',
      () async {
    final app = isolate(app: true);
    final background = isolate(app: false);
    await app.isSignedIn();
    await background.isSignedIn();

    provider.answerGate = Completer<void>();
    final appToken = app.getAccessToken();
    await Future<void>.delayed(Duration.zero);
    final backgroundToken = background.getAccessToken();
    await Future<void>.delayed(Duration.zero);
    provider.answerGate!.complete();

    expect(await appToken, 'access-1');
    expect(await backgroundToken, 'access-1');
    expect(provider.used, ['refresh-0', 'refresh-0']);
    expect(storage.clears, 0);
  });

  test('a dead session: the background gives up and keeps it stored',
      () async {
    storage.session = StoredAuthSession(
      accessToken: 'access-0',
      refreshToken: 'revoked',
      expiresAtUtc: now.subtract(const Duration(minutes: 1)),
    );
    final background = isolate(app: false);

    expect(await background.getAccessToken(), isNull);
    expect(storage.clears, 0);
    expect(storage.session?.refreshToken, 'revoked');
    expect(provider.used, ['revoked']);
  });

  test('a dead session: the app retries once, then signs out', () async {
    storage.session = StoredAuthSession(
      accessToken: 'access-0',
      refreshToken: 'revoked',
      expiresAtUtc: now.subtract(const Duration(minutes: 1)),
    );
    final app = isolate(app: true);

    expect(await app.getAccessToken(), isNull);
    expect(provider.used, ['revoked']);
    expect(storage.session, isNull);
  });

  test('the background never writes back a session the app signed out of',
      () async {
    final background = isolate(app: false);
    provider.answerGate = Completer<void>();
    final token = background.getAccessToken();
    await Future<void>.delayed(Duration.zero);

    // The app signs out while the background's refresh is on its way.
    await isolate(app: true).clearLocalSession();
    provider.answerGate!.complete();

    expect(await token, isNull);
    expect(storage.session, isNull);
  });

  test('a refresh never overwrites the session of who signed in meanwhile',
      () async {
    final background = isolate(app: false);
    provider.answerGate = Completer<void>();
    final token = background.getAccessToken();
    await Future<void>.delayed(Duration.zero);

    // In the app, A signs out and B signs in while A's refresh is on its way.
    await isolate(app: true).clearLocalSession();
    storage.session = StoredAuthSession(
      accessToken: 'access-b',
      refreshToken: 'refresh-b',
      idToken: 'id-b',
      expiresAtUtc: now.add(const Duration(minutes: 50)),
    );
    provider.answerGate!.complete();

    // A's answer is dropped: what is stored is B's, and B's it stays.
    expect(await token, 'access-b');
    expect(storage.session?.refreshToken, 'refresh-b');
    expect(storage.session?.accessToken, 'access-b');
  });

  test('a refresh keeps a deletion marked while it was under way', () async {
    final background = isolate(app: false);
    provider.answerGate = Completer<void>();
    final token = background.getAccessToken();
    await Future<void>.delayed(Duration.zero);

    // The app starts deleting the account meanwhile.
    storage.session = storage.session!.withDeletionPending(true);
    provider.answerGate!.complete();

    expect(await token, 'access-1');
    expect(storage.session?.refreshToken, 'refresh-1');
    expect(storage.session?.deletionPending, isTrue);
  });

  test('a failed re-read before refreshing keeps the session', () async {
    final app = isolate(app: true);
    expect(await app.isSignedIn(), isTrue);
    storage.failingReads = 1;

    expect(await app.getAccessToken(), 'access-1');
    expect(storage.clears, 0);
    expect(storage.session?.refreshToken, 'refresh-1');
  });

  test('a failed re-read after refreshing keeps the session too', () async {
    final app = isolate(app: true);
    expect(await app.isSignedIn(), isTrue);
    provider.answerGate = Completer<void>();
    final token = app.getAccessToken();
    await Future<void>.delayed(Duration.zero);
    storage.failingReads = 1;
    provider.answerGate!.complete();

    expect(await token, 'access-1');
    expect(storage.clears, 0);
    expect(storage.session?.refreshToken, 'refresh-1');
  });

  test('the background never clears a session it could not read', () async {
    final background = isolate(app: false);
    storage.failingReads = 1;

    expect(await background.getAccessToken(), isNull);
    expect(storage.clears, 0);
    expect(storage.session?.refreshToken, 'refresh-0');
  });

  test('no refresh token: the background gives up without clearing',
      () async {
    storage.session = StoredAuthSession(
      accessToken: 'access-0',
      expiresAtUtc: now.subtract(const Duration(minutes: 1)),
    );
    final background = isolate(app: false);

    expect(await background.getAccessToken(), isNull);
    expect(storage.clears, 0);
  });
}
