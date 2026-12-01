import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/push/firebase_push_messaging.dart';
import 'package:peary/core/push/push_messaging.dart';

/// Firebase Messaging as a log of the calls it gets.
class _FakeFirebaseMessaging implements FirebaseMessaging {
  final calls = <String>[];
  Object? registerError;
  Object? unregisterError;
  final registered = StreamController<String>.broadcast();
  final unregistered = StreamController<String>.broadcast();

  @override
  Future<void> register({
    String? vapidKey,
    String? serviceWorkerScriptPath,
  }) async {
    calls.add('register');
    if (registerError case final error?) throw error;
  }

  @override
  Future<void> unregister() async {
    calls.add('unregister');
    if (unregisterError case final error?) throw error;
  }

  @override
  Future<void> setAutoInitEnabled(bool enabled) async =>
      calls.add('autoInit $enabled');

  @override
  Stream<String> get onRegistered => registered.stream;

  @override
  Stream<String> get onUnregistered => unregistered.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const config = AppConfig(apiBaseUrl: 'http://api.test', demoMode: false);

  test('demo mode never touches Firebase', () async {
    var initialized = false;

    final messaging = await createPushMessaging(
      const AppConfig(apiBaseUrl: 'http://api.test', demoMode: true),
      initialize: () async => initialized = true,
      platform: TargetPlatform.android,
    );

    expect(messaging, isA<NoopPushMessaging>());
    expect(initialized, isFalse);
  });

  test('a build without Firebase configuration runs with push off', () async {
    final messaging = await createPushMessaging(
      config,
      initialize: () async => throw StateError('no default options'),
      platform: TargetPlatform.android,
    );

    expect(messaging, isA<NoopPushMessaging>());
    expect(messaging.platform, isNull);
  });

  test('the real initialization fails quietly in a test, without a '
      'device', () async {
    final messaging = await createPushMessaging(
      config,
      platform: TargetPlatform.android,
    );

    expect(messaging, isA<NoopPushMessaging>());
  });

  test('platforms the contract does not describe yet have push off', () async {
    var initialized = false;

    final messaging = await createPushMessaging(
      config,
      initialize: () async => initialized = true,
      platform: TargetPlatform.iOS,
    );

    expect(messaging, isA<NoopPushMessaging>());
    expect(initialized, isFalse);
  });

  test('a Firebase message keeps its data and its text', () {
    final message = toPushMessage(
      const RemoteMessage(
        messageId: 'm-1',
        data: {'type': 'taskAssigned'},
        notification: RemoteNotification(title: 'Hola', body: 'Una tarea'),
      ),
    );

    expect(message.id, 'm-1');
    expect(message.data, {'type': 'taskAssigned'});
    expect(message.title, 'Hola');
    expect(message.body, 'Una tarea');
  });

  testWidgets('an initialization that never answers does not hold the '
      'start', (tester) async {
    PushMessaging? messaging;
    createPushMessaging(
      config,
      initialize: () => Completer<void>().future,
      platform: TargetPlatform.android,
    ).then((value) => messaging = value);

    await tester.pump(const Duration(seconds: 6));

    expect(messaging, isA<NoopPushMessaging>());
  });

  group('FirebasePushMessaging', () {
    late _FakeFirebaseMessaging firebase;
    late FirebasePushMessaging messaging;

    setUp(() {
      firebase = _FakeFirebaseMessaging();
      messaging = FirebasePushMessaging(
        platform: 'android',
        messaging: firebase,
      );
    });

    test('turns auto-init on once registered, so Firebase keeps the '
        'registration fresh', () async {
      await messaging.register();

      expect(firebase.calls, ['register', 'autoInit true']);
    });

    test('leaves auto-init off when the registration fails', () async {
      firebase.registerError = StateError('offline');

      await expectLater(messaging.register(), throwsStateError);

      expect(firebase.calls, ['register']);
    });

    test('turns auto-init off before unregistering, or Firebase would '
        'register again', () async {
      firebase.unregisterError = StateError('offline');

      await expectLater(messaging.unregister(), throwsStateError);

      expect(firebase.calls, ['autoInit false', 'unregister']);
    });

    test('passes on the FIDs', () async {
      final registered = expectLater(messaging.onRegistered, emits('fid-1'));
      final unregistered = expectLater(
        messaging.onUnregistered,
        emits('fid-2'),
      );
      firebase.registered.add('fid-1');
      firebase.unregistered.add('fid-2');

      await registered;
      await unregistered;
    });

    test('clears the tray through the platform channel', () async {
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('dev.chelomama.peary/notifications');
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await messaging.clearNotifications();

      expect(calls, ['cancelAll']);
    });
  });
}
