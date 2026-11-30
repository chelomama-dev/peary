import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/push/push_registration.dart';
import 'package:peary/core/push/push_store.dart';

import '../../support/fake_push.dart';

void main() {
  late FakePushMessaging messaging;
  late FakeDevicesRepository devices;
  late InMemoryPushStore store;

  const firstPut = 'PUT install-1 android fid-1';
  const secondPut = 'PUT install-1 android fid-2';
  const delete = 'DELETE install-1';

  PushRegistration newRegistration() => PushRegistration(
    messaging: messaging,
    store: store,
    repository: () => devices,
  );

  /// Registers and lets the FID arrive and be sent.
  Future<void> register(PushRegistration registration) async {
    await registration.register();
    await pumpEventQueue();
  }

  setUp(() {
    messaging = FakePushMessaging();
    devices = FakeDevicesRepository();
    store = InMemoryPushStore();
  });

  group('register', () {
    test('asks for permission and registers the FID once', () async {
      final registration = newRegistration();

      await register(registration);
      await register(registration);

      expect(messaging.permissionRequests, 1);
      expect(messaging.native, ['register']);
      expect(devices.calls, [firstPut]);
      expect(store.current, PushStoreStatus.registered);
    });

    test('a denied or failing permission request changes nothing', () async {
      messaging.permissionError = StateError('denied');

      await register(newRegistration());

      expect(devices.calls, [firstPut]);
    });

    test('an FID that arrives late is sent', () async {
      messaging.fid = null;
      await register(newRegistration());
      expect(devices.calls, isEmpty);

      messaging.registered.add('fid-1');
      await pumpEventQueue();

      expect(devices.calls, [firstPut]);
    });

    test('an FID that never arrives is asked for again on the next '
        '/me load', () async {
      messaging.fid = null;
      final registration = newRegistration();
      await register(registration);
      messaging.fid = 'fid-1';

      await register(registration);

      expect(messaging.native, ['register', 'register']);
      expect(devices.calls, [firstPut]);
    });

    test('a failed native registration is retried on the next /me load, '
        'without asking for permission again', () async {
      messaging.registerError = StateError('no Google Play services');
      final registration = newRegistration();
      await register(registration);
      expect(devices.calls, isEmpty);
      messaging.registerError = null;

      await register(registration);

      expect(devices.calls, [firstPut]);
      expect(messaging.permissionRequests, 1);
    });

    test('a failed PUT is retried on the next /me load', () async {
      devices.registerError = StateError('offline');
      final registration = newRegistration();
      await register(registration);
      devices.registerError = null;

      await register(registration);

      expect(devices.calls, [firstPut, firstPut]);
    });

    test('a failed PUT of a changed FID is retried on the next /me '
        'load', () async {
      final registration = newRegistration();
      await register(registration);
      devices.registerError = StateError('offline');
      messaging.fid = 'fid-2';
      messaging.registered.add('fid-2');
      await pumpEventQueue();
      devices.registerError = null;

      await register(registration);

      expect(devices.calls, [firstPut, secondPut, secondPut]);
    });

    test('a registration in flight is not started twice', () async {
      final native = messaging.registerGate = Completer<void>();
      final put = devices.gate = Completer<void>();
      final registration = newRegistration();
      unawaited(registration.register());
      await pumpEventQueue();

      unawaited(registration.register());
      await pumpEventQueue();
      native.complete();
      await pumpEventQueue();
      unawaited(registration.register());
      await pumpEventQueue();
      put.complete();
      await pumpEventQueue();

      expect(messaging.native, ['register']);
      expect(devices.calls, [firstPut]);
    });

    test('a changed FID is sent again', () async {
      final registration = newRegistration();
      await register(registration);

      messaging.registered.add('fid-2');
      await pumpEventQueue();

      expect(devices.calls, [firstPut, secondPut]);
    });

    test('the same FID announced again is not sent again', () async {
      await register(newRegistration());

      messaging.registered.add('fid-1');
      await pumpEventQueue();

      expect(devices.calls, [firstPut]);
    });

    test('an FID announced before signing in is not sent', () async {
      newRegistration();

      messaging.registered.add('fid-2');
      await pumpEventQueue();

      expect(devices.calls, isEmpty);
    });

    test('an FID announced before this session registered is not '
        'taken for its own', () async {
      final registration = newRegistration();
      await register(registration);
      await registration.release();
      devices.calls.clear();
      final gate = messaging.unregisterGate = Completer<void>();
      await store.setStatus(PushStoreStatus.releasing);
      unawaited(registration.register());
      await pumpEventQueue();

      messaging.registered.add('fid-1');
      await pumpEventQueue();
      expect(devices.calls, isEmpty);

      gate.complete();
      await pumpEventQueue();
      expect(devices.calls, [firstPut]);
    });

    test('an FID that stops working is registered again on the next /me '
        'load', () async {
      final registration = newRegistration();
      await register(registration);

      messaging.unregistered.add('fid-1');
      await register(registration);

      expect(messaging.native, ['register', 'register']);
      expect(devices.calls, [firstPut, firstPut]);
    });
  });

  group('signOut', () {
    test('removes the registration', () async {
      final registration = newRegistration();
      await register(registration);

      await registration.signOut();

      expect(devices.calls, [firstPut, delete]);
    });

    test('nothing registers the phone again until it has signed out', () async {
      final registration = newRegistration();
      await register(registration);
      await registration.signOut();

      // The session is still open while the browser closes it.
      await register(registration);
      messaging.registered.add('fid-2');
      await pumpEventQueue();

      expect(devices.calls, [firstPut, delete]);
    });

    test('a sign-out that fails lets the phone register again', () async {
      final registration = newRegistration();
      await register(registration);
      await registration.signOut();

      registration.signOutFailed();
      await register(registration);

      expect(devices.calls, [firstPut, delete, firstPut]);
    });

    test('waits for a PUT in flight before removing it', () async {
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

    test('does not wait for a native registration', () async {
      messaging.registerGate = Completer<void>();
      final registration = newRegistration();
      unawaited(registration.register());
      await pumpEventQueue();

      await registration.signOut();

      expect(devices.calls, [delete]);
    });

    test('an FID that arrives after signing out is not sent', () async {
      final gate = messaging.registerGate = Completer<void>();
      final registration = newRegistration();
      unawaited(registration.register());
      await pumpEventQueue();
      await registration.signOut();

      gate.complete();
      await pumpEventQueue();

      expect(devices.calls, [delete]);
    });

    test('a changed FID waiting behind another is dropped', () async {
      final registration = newRegistration();
      await register(registration);
      final gate = devices.gate = Completer<void>();
      messaging.registered.add('fid-2');
      await pumpEventQueue();
      messaging.registered.add('fid-3');

      final signedOut = registration.signOut();
      gate.complete();
      await signedOut;

      expect(devices.calls, [firstPut, secondPut, delete]);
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
    test('unregisters from Firebase without calling the API', () async {
      final registration = newRegistration();
      await register(registration);

      await registration.release();

      expect(messaging.native, ['register', 'unregister']);
      expect(devices.calls, [firstPut]);
      expect(store.current, PushStoreStatus.none);
    });

    test('does nothing on a phone that never registered', () async {
      await newRegistration().release();

      expect(messaging.native, isEmpty);
    });

    test('a store that cannot be read counts as registered', () async {
      store.readError = StateError('keystore');

      await newRegistration().release();

      expect(messaging.unregistrations, 1);
    });

    test('remembers that it is pending, and retries it later', () async {
      await register(newRegistration());
      messaging.unregisterError = StateError('offline');
      await newRegistration().release();
      expect(store.current, PushStoreStatus.releasing);
      messaging.unregisterError = null;

      await newRegistration().release();

      expect(messaging.unregistrations, 1);
      expect(store.current, PushStoreStatus.none);
    });

    test('one still running is waited for before registering, however long '
        'it takes', () async {
      final registration = newRegistration();
      await register(registration);
      final gate = messaging.unregisterGate = Completer<void>();
      unawaited(registration.release());
      await pumpEventQueue();

      unawaited(registration.register());
      await pumpEventQueue();
      expect(messaging.native, ['register', 'unregister']);

      gate.complete();
      await pumpEventQueue();
      expect(messaging.native, ['register', 'unregister', 'register']);
      expect(store.current, PushStoreStatus.registered);
    });

    test('one that never finishes leaves push off and blocks nothing '
        'else', () async {
      final registration = newRegistration();
      await register(registration);
      messaging.unregisterGate = Completer<void>();
      unawaited(registration.release());
      unawaited(registration.register());
      await pumpEventQueue();

      await registration.signOut();

      expect(messaging.native, ['register', 'unregister']);
      expect(devices.calls, [firstPut, delete]);
      expect(store.current, PushStoreStatus.releasing);
    });

    test('one that failed is finished before registering, also in another '
        'process', () async {
      await register(newRegistration());
      messaging.unregisterError = StateError('offline');
      await newRegistration().release();
      messaging.unregisterError = null;
      messaging.native.clear();

      await register(newRegistration());

      expect(messaging.native, ['unregister', 'register']);
      expect(store.current, PushStoreStatus.registered);
    });

    test('while it keeps failing, nothing registers; the next /me load '
        'tries again', () async {
      store.current = PushStoreStatus.releasing;
      messaging.unregisterError = StateError('offline');
      final registration = newRegistration();
      await register(registration);
      expect(messaging.native, ['unregister']);
      expect(devices.calls, isEmpty);
      messaging.unregisterError = null;

      await register(registration);

      expect(messaging.native, ['unregister', 'unregister', 'register']);
      expect(devices.calls, [firstPut]);
    });

    test('waits for a native registration in flight, or it would land '
        'afterwards', () async {
      final gate = messaging.registerGate = Completer<void>();
      final registration = newRegistration();
      unawaited(registration.register());
      await pumpEventQueue();

      unawaited(registration.release());
      await pumpEventQueue();
      expect(messaging.native, ['register']);

      gate.complete();
      await pumpEventQueue();
      expect(messaging.native, ['register', 'unregister']);
      expect(store.current, PushStoreStatus.none);
    });

    test('a registration of an ended session never starts', () async {
      final registration = newRegistration();
      await register(registration);
      final gate = messaging.unregisterGate = Completer<void>();
      unawaited(registration.release());
      unawaited(registration.register());
      unawaited(registration.release());

      gate.complete();
      await pumpEventQueue();

      expect(messaging.registrations, 1);
      expect(store.current, PushStoreStatus.none);
    });

    test('the next user registers the phone again, with the same FID', () async {
      final registration = newRegistration();
      await register(registration);
      await registration.signOut();
      await registration.release();

      await register(registration);

      expect(devices.calls, [firstPut, delete, firstPut]);
      expect(messaging.permissionRequests, 2);
    });

    test('clears the notifications in the tray at once', () async {
      messaging.unregisterGate = Completer<void>();
      store.current = PushStoreStatus.registered;

      unawaited(newRegistration().release());
      await pumpEventQueue();

      expect(messaging.notificationClears, 1);
    });

    test('a tray that cannot be cleared changes nothing', () async {
      messaging.clearError = StateError('no channel');
      store.current = PushStoreStatus.registered;

      await newRegistration().release();

      expect(messaging.unregistrations, 1);
    });
  });

  test('with push off nothing is asked, stored or sent', () async {
    messaging = FakePushMessaging(platform: null);
    final registration = newRegistration();

    await register(registration);
    await registration.signOut();
    await registration.release();

    expect(messaging.permissionRequests, 0);
    expect(messaging.notificationClears, 0);
    expect(devices.calls, isEmpty);
    expect(store.reads, 0);
  });
}
