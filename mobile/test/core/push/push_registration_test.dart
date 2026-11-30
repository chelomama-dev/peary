import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/push/push_registration.dart';

import '../../support/fake_push.dart';

void main() {
  late FakePushMessaging messaging;
  late FakeDevicesRepository devices;
  late InMemoryPushStore store;

  const firstPut = 'PUT install-1 android token-1';
  const delete = 'DELETE install-1';

  PushRegistration newRegistration() => PushRegistration(
    messaging: messaging,
    store: store,
    repository: () => devices,
  );

  setUp(() {
    messaging = FakePushMessaging();
    devices = FakeDevicesRepository();
    store = InMemoryPushStore();
  });

  group('register', () {
    test('asks for permission and registers the token once', () async {
      final registration = newRegistration();

      await registration.register();
      await registration.register();

      expect(messaging.permissionRequests, 1);
      expect(devices.calls, [firstPut]);
      expect(store.registered, isTrue);
    });

    test('a denied or failing permission request changes nothing', () async {
      messaging.permissionError = StateError('denied');

      await newRegistration().register();

      expect(devices.calls, [firstPut]);
    });

    test('without a token there is nothing to send', () async {
      messaging.token = null;

      await newRegistration().register();

      expect(devices.calls, isEmpty);
    });

    test('a failure is silent and retried on the next start', () async {
      messaging.tokenError = StateError('no Google Play services');
      await newRegistration().register();
      messaging.tokenError = null;
      devices.registerError = StateError('offline');
      await newRegistration().register();
      devices.registerError = null;

      await newRegistration().register();

      expect(devices.calls, [firstPut, firstPut]);
    });

    test('a rotated token is sent again', () async {
      final registration = newRegistration();
      await registration.register();

      messaging.tokenRefreshes.add('token-2');
      await pumpEventQueue();

      expect(devices.calls, [firstPut, 'PUT install-1 android token-2']);
    });

    test('a token rotated before signing in is not sent', () async {
      newRegistration();

      messaging.tokenRefreshes.add('token-2');
      await pumpEventQueue();

      expect(devices.calls, isEmpty);
    });
  });

  group('signOut', () {
    test('removes the registration', () async {
      final registration = newRegistration();
      await registration.register();

      await registration.signOut();

      expect(devices.calls, [firstPut, delete]);
    });

    test('nothing registers the phone again until it has signed out', () async {
      final registration = newRegistration();
      await registration.register();
      await registration.signOut();

      // The session is still open while the browser closes it.
      await registration.register();
      messaging.tokenRefreshes.add('token-2');
      await pumpEventQueue();

      expect(devices.calls, [firstPut, delete]);
    });

    test('waits for a registration in flight before removing it', () async {
      final gate = devices.gate = Completer<void>();
      final registration = newRegistration();
      unawaited(registration.register());
      await pumpEventQueue();

      final signedOut = registration.signOut();
      await pumpEventQueue();
      expect(devices.calls, [firstPut]);
      gate.complete();
      await signedOut;

      expect(devices.calls, [firstPut, delete]);
    });

    test('a rotation waiting behind another is dropped', () async {
      final registration = newRegistration();
      await registration.register();
      final gate = devices.gate = Completer<void>();
      messaging.tokenRefreshes.add('token-2');
      await pumpEventQueue();
      messaging.tokenRefreshes.add('token-3');

      final signedOut = registration.signOut();
      gate.complete();
      await signedOut;

      expect(devices.calls, [
        firstPut,
        'PUT install-1 android token-2',
        delete,
      ]);
    });

    test('works offline', () async {
      devices.unregisterError = StateError('offline');

      await expectLater(newRegistration().signOut(), completes);
    });

    // testWidgets: its clock is fake, so the timeout passes at once.
    testWidgets('does not wait for a server that never answers', (tester) async {
      devices.gate = Completer<void>();
      var done = false;

      unawaited(newRegistration().signOut().then((_) => done = true));
      await tester.pump(const Duration(seconds: 6));

      expect(done, isTrue);
    });

    testWidgets('a removal given up on is not sent later, without a session', (
      tester,
    ) async {
      final gate = devices.gate = Completer<void>();
      final registration = newRegistration();
      unawaited(registration.register());
      await tester.pump();

      unawaited(registration.signOut());
      await tester.pump(const Duration(seconds: 6));
      gate.complete();
      await tester.pump();

      expect(devices.calls, [firstPut]);
    });
  });

  group('release (the phone is signed out)', () {
    test('deletes the push token without calling the API', () async {
      final registration = newRegistration();
      await registration.register();

      await registration.release();

      expect(messaging.tokenDeletions, 1);
      expect(devices.calls, [firstPut]);
      expect(store.registered, isFalse);
    });

    test('does nothing on a phone that never registered', () async {
      await newRegistration().release();

      expect(messaging.tokenDeletions, 0);
    });

    test('a token that could not be deleted is retried later', () async {
      await newRegistration().register();
      messaging.deleteTokenError = StateError('offline');
      await newRegistration().release();
      expect(store.registered, isTrue);
      messaging.deleteTokenError = null;

      await newRegistration().release();

      expect(messaging.tokenDeletions, 1);
      expect(store.registered, isFalse);
    });

    test('the next user registers the phone again', () async {
      final registration = newRegistration();
      await registration.register();
      await registration.signOut();
      await registration.release();
      messaging.token = 'token-2';

      await registration.register();

      expect(devices.calls.last, 'PUT install-1 android token-2');
    });
  });

  test('with push off nothing is asked, stored or sent', () async {
    messaging = FakePushMessaging(platform: null);
    final registration = newRegistration();

    await registration.register();
    await registration.signOut();
    await registration.release();

    expect(messaging.permissionRequests, 0);
    expect(devices.calls, isEmpty);
    expect(store.reads, 0);
  });
}
