import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/auth_state.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/auth/entra_authenticator.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/push/devices_repository.dart';
import 'package:peary/core/push/push_messaging.dart';
import 'package:peary/core/push/push_registration.dart';
import 'package:peary/core/push/push_store.dart';
import 'package:peary/features/attachments/data/attachment_cache.dart';
import 'package:peary/features/calendar/data/calendar_providers.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/invitations/data/invitations_repository.dart';
import 'package:peary/features/location/data/location_task_scheduler.dart';
import 'package:peary/features/me/data/me_repository.dart';
import 'package:peary/features/errands/data/errands_providers.dart';

import '../../support/account_api.dart';
import '../../support/fake_location.dart';
import '../../support/fake_push.dart';

/// After `DELETE /api/me`, any call with the token that is still valid would
/// create the user again (docs/api.md, "Delete my account").
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const signedOut = AuthState(status: AuthStatus.signedOut);
  const deleted = AuthState(
    status: AuthStatus.signedOut,
    accountDeleted: true,
  );

  late AccountApi api;
  late AccountOidc oidc;
  late MemoryTokenStorage storage;
  late FakePushMessaging messaging;
  late FakeLocationTaskScheduler scheduler;
  late ProviderContainer container;

  AuthController controller() => container.read(authStateProvider.notifier);
  AuthState? authState() => container.read(authStateProvider).value;
  PushRegistration push() => container.read(pushRegistrationProvider);

  /// Signed in with a group on screen, as in the app: everything that could
  /// ask the API again is being listened to.
  Future<void> start({
    bool registerPush = true,
    bool deletionPending = false,
    bool clearRequests = true,
  }) async {
    api = AccountApi();
    oidc = AccountOidc();
    storage = MemoryTokenStorage(
      deletionPending
          ? StoredAuthSession(
              accessToken: 'access-1',
              refreshToken: 'refresh-1',
              idToken: 'id-1',
              expiresAtUtc: DateTime.utc(2100),
              deletionPending: true,
            )
          : null,
    );
    messaging = FakePushMessaging();
    scheduler = FakeLocationTaskScheduler();
    final authenticator = signedInAuthenticator(storage, oidc);
    container = ProviderContainer(
      retry: (retryCount, error) => null,
      overrides: [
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
        apiGateProvider.overrideWithValue(
          ApiGate(settleTimeout: const Duration(milliseconds: 50)),
        ),
        pushMessagingProvider.overrideWithValue(messaging),
        pushStoreProvider.overrideWithValue(InMemoryPushStore()),
        attachmentCacheProvider.overrideWithValue(const NoAttachmentCache()),
        locationTaskSchedulerProvider.overrideWithValue(scheduler),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);
    for (final provider in [
      meProvider,
      currentGroupProvider,
      groupInvitationsProvider,
      errandsListProvider,
      myShiftTypesProvider,
    ]) {
      container.listen(provider, (_, _) {});
    }
    await pumpEventQueue();
    if (registerPush) {
      await push().register();
      await pumpEventQueue();
    }
    if (clearRequests) api.requests.clear();
  }

  test('signOutAfterAccountDeletion makes no API call', () async {
    await start();

    await controller().signOutAfterAccountDeletion();
    await pumpEventQueue();

    expect(api.requests, isEmpty);
    expect(oidc.endedSessions, ['id-1']);
    expect(storage.session, isNull);
    expect(authState(), deleted);
    // Push is only undone on the phone: the server already dropped the device.
    expect(messaging.unregistrations, 1);
  });

  test('the location task stops with the deleted account', () async {
    await start();
    scheduler.calls.clear();

    await controller().deleteAccount();
    await pumpEventQueue();

    expect(scheduler.calls, ['stop']);
  });

  test('the location task stops when the session expires', () async {
    await start();
    scheduler.calls.clear();

    await controller().handleSessionExpired();
    await pumpEventQueue();

    expect(scheduler.calls, ['stop']);
    expect(
      authState(),
      const AuthState(status: AuthStatus.signedOut, sessionExpired: true),
    );
  });

  test('nothing reaches the API afterwards either', () async {
    await start();
    await controller().signOutAfterAccountDeletion();

    await container.read(meProvider.notifier).refresh();
    await expectLater(
      container.read(devicesRepositoryProvider).unregister('install-1'),
      throwsA(isA<ApiException>()),
    );
    await pumpEventQueue();

    expect(api.requests, isEmpty);
  });

  test('deleteAccount sends DELETE /api/me and nothing else', () async {
    await start();

    await controller().deleteAccount();
    await pumpEventQueue();

    expect(api.requests, ['DELETE /api/me']);
    expect(storage.session, isNull);
    expect(authState(), deleted);
  });

  test('a 404 means it is already deleted', () async {
    await start();
    api.deleteStatus = 404;

    await controller().deleteAccount();
    await pumpEventQueue();

    expect(api.requests, ['DELETE /api/me']);
    expect(authState(), deleted);
  });

  test('a failed deletion keeps the session, with the API and push working', () async {
    await start();
    api.deleteStatus = 500;
    final states = <AuthState?>[];
    container.listen(authStateProvider, (_, next) => states.add(next.value));

    await expectLater(
      controller().deleteAccount(),
      throwsA(isA<ApiException>()),
    );
    api.requests.clear();
    await container.read(meProvider.notifier).refresh();
    await push().register();
    await pumpEventQueue();

    expect(states, isEmpty);
    expect(storage.session, isNotNull);
    expect(oidc.endedSessions, isEmpty);
    expect(api.requests, contains('GET /api/me'));
    expect(api.requests, contains('PUT /api/me/devices/install-1'));
  });

  group('when the answer to DELETE /api/me is lost', () {
    const unconfirmed = AuthState(
      status: AuthStatus.signedOut,
      accountDeletionUnconfirmed: true,
    );

    Future<void> loseTheAnswer() async {
      api.loseDeleteAnswer = true;
      await expectLater(
        controller().deleteAccount(),
        throwsA(isA<ApiOutcomeUnknownException>()),
      );
      api.loseDeleteAnswer = false;
      api.requests.clear();
    }

    test('the API stays closed: the account may be gone', () async {
      await start();
      await loseTheAnswer();

      await container.read(meProvider.notifier).refresh();
      await push().register();
      await pumpEventQueue();

      expect(api.requests, isEmpty);
      expect(controller().isDeletionUnconfirmed, isTrue);
      // Still signed in, until the user retries or gives up.
      expect(authState()?.isSignedIn, isTrue);
      expect(storage.session, isNotNull);
    });

    test('Reintentar deletes it', () async {
      await start();
      await loseTheAnswer();
      api.deleteStatus = 404;

      await controller().deleteAccount();

      expect(api.requests, ['DELETE /api/me']);
      expect(authState(), deleted);
    });

    test('a later failure keeps the API closed all the same', () async {
      await start();
      await loseTheAnswer();
      api.deleteStatus = 500;

      await expectLater(
        controller().deleteAccount(),
        throwsA(isA<ApiException>()),
      );
      api.requests.clear();
      await container.read(meProvider.notifier).refresh();
      await push().register();
      await pumpEventQueue();

      expect(api.requests, isEmpty);
      expect(controller().isDeletionUnconfirmed, isTrue);
    });

    test('giving up signs out without calling the API', () async {
      await start();
      await loseTheAnswer();

      await controller().signOutAfterAccountDeletion(confirmed: false);
      await pumpEventQueue();

      expect(api.requests, isEmpty);
      expect(storage.session, isNull);
      expect(oidc.endedSessions, ['id-1']);
      expect(authState(), unconfirmed);
    });

    test('signing in again opens the API', () async {
      await start();
      await loseTheAnswer();
      await controller().signOutAfterAccountDeletion(confirmed: false);

      await controller().signIn();
      await pumpEventQueue();

      expect(controller().isDeletionUnconfirmed, isFalse);
      expect(api.requests, contains('GET /api/me'));
    });
  });

  group('a deletion that may have been sent is remembered', () {
    test('before DELETE /api/me leaves', () async {
      await start();
      final gate = api.deleteGate = Completer<void>();

      final done = controller().deleteAccount();
      await pumpEventQueue();

      expect(api.requests, ['DELETE /api/me']);
      expect(storage.session?.deletionPending, isTrue);
      gate.complete();
      await done;
      expect(storage.session, isNull);
    });

    test('and forgotten when it definitely failed', () async {
      await start();
      api.deleteStatus = 500;

      await expectLater(
        controller().deleteAccount(),
        throwsA(isA<ApiException>()),
      );

      expect(storage.session?.deletionPending, isFalse);
    });

    test('but not when its answer is lost', () async {
      await start();
      api.loseDeleteAnswer = true;

      await expectLater(
        controller().deleteAccount(),
        throwsA(isA<ApiOutcomeUnknownException>()),
      );

      expect(storage.session?.deletionPending, isTrue);
    });

    test('so the next start signs out without calling the API', () async {
      await start(
        deletionPending: true,
        registerPush: false,
        clearRequests: false,
      );
      await pumpEventQueue();

      expect(api.requests, isEmpty);
      expect(storage.session, isNull);
      expect(
        authState(),
        const AuthState(
          status: AuthStatus.signedOut,
          accountDeletionUnconfirmed: true,
        ),
      );

      await controller().signIn();
      await pumpEventQueue();
      expect(api.requests, contains('GET /api/me'));
      expect(storage.session?.deletionPending, isFalse);
    });
  });

  test('nothing else is sent while the account is being deleted', () async {
    await start();
    final gate = api.deleteGate = Completer<void>();

    final done = controller().deleteAccount();
    await pumpEventQueue();
    // The app comes back to the foreground, a new FID arrives.
    await container.read(meProvider.notifier).refresh();
    messaging.registered.add('fid-2');
    await pumpEventQueue();
    expect(api.requests, ['DELETE /api/me']);

    gate.complete();
    await done;
    await pumpEventQueue();
    expect(api.requests, ['DELETE /api/me']);
  });

  test('waits for a registration on its way before deleting', () async {
    await start(registerPush: false);
    final gate = api.deviceGate = Completer<void>();
    await push().register();
    await pumpEventQueue();
    expect(api.requests, ['PUT /api/me/devices/install-1']);

    final done = controller().deleteAccount();
    await pumpEventQueue();
    // Sent now, it could be handled before the registration.
    expect(api.requests, hasLength(1));

    gate.complete();
    await done;
    expect(api.requests, ['PUT /api/me/devices/install-1', 'DELETE /api/me']);
  });

  test('waits for a request already on its way before deleting', () async {
    await start();
    final meGate = api.meGate = Completer<void>();
    final refresh = container.read(meProvider.notifier).refresh();
    await pumpEventQueue();

    final done = controller().deleteAccount();
    await pumpEventQueue();
    // Sent now, the server could handle the read after the deletion.
    expect(api.requests, ['GET /api/me']);

    meGate.complete();
    await refresh;
    await done;
    expect(api.requests, ['GET /api/me', 'DELETE /api/me']);
    expect(authState(), deleted);
  });

  test('drops a request that does not come back in time', () async {
    await start();
    final meGate = api.meGate = Completer<void>();
    addTearDown(meGate.complete);
    final refresh = container.read(meProvider.notifier).refresh();
    await pumpEventQueue();

    await controller().deleteAccount();

    expect(await refresh, isA<ApiException>());
    expect(api.aborted, 1);
    expect(api.requests, ['GET /api/me', 'DELETE /api/me']);
    expect(authState(), deleted);
  });

  test('a request refused with 401 meanwhile is not sent again', () async {
    await start();
    final meGate = api.meGate = Completer<void>();
    api.expireNextMe = true;
    final refresh = container.read(meProvider.notifier).refresh();
    await pumpEventQueue();
    final deleteGate = api.deleteGate = Completer<void>();

    final done = controller().deleteAccount();
    await pumpEventQueue();
    meGate.complete();
    await refresh;
    deleteGate.complete();
    await done;

    expect(api.requests, ['GET /api/me', 'DELETE /api/me']);
  });

  test('the session is over before the browser comes back', () async {
    await start();
    final gate = oidc.endSessionGate = Completer<void>();

    final done = controller().deleteAccount();
    await pumpEventQueue();

    expect(authState(), signedOut);
    expect(storage.session, isNull);

    gate.complete();
    await done;
    expect(authState(), deleted);
  });

  test('a browser that fails to end the session changes nothing', () async {
    await start();
    oidc.endSessionError = StateError('unmapped');

    await expectLater(controller().deleteAccount(), completes);

    expect(authState(), deleted);
    expect(storage.session, isNull);
  });

  test('signing in again opens the API', () async {
    await start();
    await controller().deleteAccount();
    api.requests.clear();

    await controller().signIn();
    await pumpEventQueue();

    expect(authState()?.isSignedIn, isTrue);
    expect(api.requests, contains('GET /api/me'));
  });
}
