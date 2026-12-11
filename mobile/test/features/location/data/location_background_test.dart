import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/auth/entra_authenticator.dart';
import 'package:peary/core/config.dart';
import 'package:peary/features/location/data/device_location.dart';
import 'package:peary/features/location/data/location_background.dart';
import 'package:peary/features/location/data/location_reporter.dart';

import '../../../support/fake_location.dart';

/// The secure storage the app shares with the background isolate.
class _Storage implements TokenStorage {
  _Storage(this.session);

  StoredAuthSession? session;
  Object? readError;
  int clears = 0;

  @override
  Future<StoredAuthSession?> read() async {
    if (readError != null) {
      await clear();
      return null;
    }
    return session;
  }

  @override
  Future<StoredAuthSession?> readOrThrow() async {
    if (readError case final error?) throw error;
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

/// Entra refusing the refresh token: the session expired, or the account
/// was deleted.
class _RefusingOidc implements OidcClient {
  int refreshes = 0;

  @override
  Future<OidcTokenResult> refreshToken({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required String refreshToken,
    required List<String> scopes,
  }) async {
    refreshes++;
    throw const AuthException('invalid_grant', isSessionExpired: true);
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
  final now = DateTime.utc(2026, 12, 11, 18);
  final valid = StoredAuthSession(
    accessToken: 'access-0',
    refreshToken: 'refresh-0',
    expiresAtUtc: now.add(const Duration(minutes: 30)),
  );

  late _Storage storage;
  late FakeDeviceLocation device;
  late FakeLocationRepository repository;
  late FakeLocationTaskScheduler scheduler;

  setUp(() {
    storage = _Storage(valid);
    device = FakeDeviceLocation(current: LocationAccess.always);
    repository = FakeLocationRepository();
    scheduler = FakeLocationTaskScheduler();
  });

  Future<ReportOutcome> run({Authenticator? authenticator}) =>
      runBackgroundReport(
        storage: storage,
        scheduler: scheduler,
        authenticator: authenticator ?? FakeAuthenticator(accessToken: 'a'),
        reporter: LocationReporter(
          device: device,
          repository: repository,
          scheduler: scheduler,
          inBackground: true,
          now: () => now,
        ),
      );

  test('a session: one fix, one PUT, the task stays', () async {
    expect(await run(), ReportOutcome.sent);
    expect(device.calls, contains('currentFix'));
    expect(repository.sent, hasLength(1));
    expect(scheduler.calls, isEmpty);
  });

  test('no session stored: the task stops, nothing read or sent', () async {
    storage.session = null;

    expect(await run(), ReportOutcome.notSignedIn);
    expect(scheduler.calls, ['stop']);
    expect(device.calls, isEmpty);
    expect(repository.calls, isEmpty);
  });

  test('the session can\'t be read: the task stays, nothing cleared',
      () async {
    storage.readError = Exception('keystore');

    expect(await run(), ReportOutcome.failed);
    expect(scheduler.calls, isEmpty);
    expect(storage.clears, 0);
    expect(device.calls, isEmpty);
    expect(repository.calls, isEmpty);
  });

  test('the account is being deleted: nothing read or sent', () async {
    storage.session = valid.withDeletionPending(true);

    expect(await run(), ReportOutcome.notSignedIn);
    expect(device.calls, isEmpty);
    expect(repository.calls, isEmpty);
    expect(storage.session?.deletionPending, isTrue);
  });

  test('an expired session: no fix is taken, nothing is cleared', () async {
    storage.session = StoredAuthSession(
      accessToken: 'access-0',
      refreshToken: 'revoked',
      expiresAtUtc: now.subtract(const Duration(minutes: 1)),
    );
    final oidc = _RefusingOidc();
    final authenticator = EntraAuthenticator(
      config: EntraConfig(
        tenantId: '11111111-1111-1111-1111-111111111111',
        clientId: '22222222-2222-2222-2222-222222222222',
        apiScope: 'api://33333333-3333-3333-3333-333333333333/access_as_user',
      ),
      oidcClient: oidc,
      tokenStorage: storage,
      now: () => now,
      mayEndSession: false,
      rotationGrace: Duration.zero,
    );

    expect(await run(authenticator: authenticator), ReportOutcome.notSignedIn);
    expect(oidc.refreshes, 1);
    expect(device.calls, isEmpty);
    expect(repository.calls, isEmpty);
    expect(storage.clears, 0);
    expect(storage.session?.refreshToken, 'revoked');
  });

  test('the token can\'t be had right now: skipped without a fix', () async {
    final offline = _ThrowingAuthenticator();

    expect(await run(authenticator: offline), ReportOutcome.failed);
    expect(device.calls, isEmpty);
    expect(scheduler.calls, isEmpty);
  });
}

class _ThrowingAuthenticator extends FakeAuthenticator {
  @override
  Future<String?> getAccessToken({
    bool forceRefresh = false,
    bool allowRefresh = true,
  }) async =>
      throw const AuthException('Sin red');
}
