import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../config.dart';
import 'push_messaging.dart';

/// Firebase Cloud Messaging, configured by `google-services.json` at build
/// time.
///
/// Auto-initialization is off in the manifest, so Firebase registers
/// nothing until somebody is signed in.
class FirebasePushMessaging implements PushMessaging {
  FirebasePushMessaging({required this.platform, FirebaseMessaging? messaging})
    : _messaging = messaging ?? FirebaseMessaging.instance;

  /// Handled by `MainActivity.kt`.
  static const _notifications = MethodChannel(
    'dev.chelomama.peary/notifications',
  );

  final FirebaseMessaging _messaging;

  @override
  final String platform;

  @override
  Future<void> requestPermission() => _messaging.requestPermission();

  @override
  Future<void> register() async {
    await _messaging.register();
    // After it, or Firebase would start a registration of its own, which
    // nobody could wait for. Persisted: it keeps the registration fresh.
    await _messaging.setAutoInitEnabled(true);
  }

  @override
  Future<void> unregister() async {
    // Before it, or Firebase would register again.
    await _messaging.setAutoInitEnabled(false);
    await _messaging.unregister();
  }

  @override
  Stream<String> get onRegistered => _messaging.onRegistered;

  @override
  Stream<String> get onUnregistered => _messaging.onUnregistered;

  @override
  Future<void> clearNotifications() =>
      _notifications.invokeMethod<void>('cancelAll');

  @override
  Stream<PushMessage> get onForegroundMessage =>
      FirebaseMessaging.onMessage.map(toPushMessage);

  @override
  Stream<PushMessage> get onMessageOpened =>
      FirebaseMessaging.onMessageOpenedApp.map(toPushMessage);

  @override
  Future<PushMessage?> takeInitialMessage() async {
    final message = await _messaging.getInitialMessage();
    return message == null ? null : toPushMessage(message);
  }
}

@visibleForTesting
PushMessage toPushMessage(RemoteMessage message) => PushMessage(
  id: message.messageId,
  data: message.data,
  title: message.notification?.title,
  body: message.notification?.body,
);

/// Firebase when this build has it configured; otherwise push is simply off,
/// as in demo mode. Never throws.
Future<PushMessaging> createPushMessaging(
  AppConfig config, {
  Future<void> Function()? initialize,
  TargetPlatform? platform,
}) async {
  // Only Android: docs/api.md describes no other `platform` value yet.
  if (config.demoMode ||
      (platform ?? defaultTargetPlatform) != TargetPlatform.android) {
    return const NoopPushMessaging();
  }
  try {
    // It delays the first frame: it must not do so for long.
    await (initialize ?? Firebase.initializeApp)().timeout(
      const Duration(seconds: 5),
    );
    return FirebasePushMessaging(platform: 'android');
  } on Object catch (error) {
    debugPrint('Push is off, Firebase is not set up: ${error.runtimeType}');
    return const NoopPushMessaging();
  }
}
