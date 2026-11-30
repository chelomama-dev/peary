import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/push/firebase_push_messaging.dart';
import 'package:peary/core/push/push_messaging.dart';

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
        data: {'type': 'taskAssigned'},
        notification: RemoteNotification(title: 'Hola', body: 'Una tarea'),
      ),
    );

    expect(message.data, {'type': 'taskAssigned'});
    expect(message.title, 'Hola');
    expect(message.body, 'Una tarea');
  });
}
