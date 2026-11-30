// The contract sends an "FCM registration token" (docs/api.md). Firebase is
// moving to installation-id registration and deprecates these members, but
// both are supported meanwhile. Moving over is a contract and backend change.
// ignore_for_file: deprecated_member_use

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../config.dart';
import 'push_messaging.dart';

/// Firebase Cloud Messaging, configured by `google-services.json` at build
/// time.
///
/// Auto-initialization is off in the manifest, so Firebase creates no token
/// until somebody is signed in.
class FirebasePushMessaging implements PushMessaging {
  FirebasePushMessaging({required this.platform, FirebaseMessaging? messaging})
    : _messaging = messaging ?? FirebaseMessaging.instance;

  final FirebaseMessaging _messaging;

  @override
  final String platform;

  @override
  Future<void> requestPermission() => _messaging.requestPermission();

  @override
  Future<String?> getToken() async {
    // Persisted by Firebase: token rotations are handled on later starts too.
    await _messaging.setAutoInitEnabled(true);
    return _messaging.getToken();
  }

  @override
  Future<void> deleteToken() async {
    // First, or Firebase would create the next token at once.
    await _messaging.setAutoInitEnabled(false);
    await _messaging.deleteToken();
  }

  @override
  Stream<String> get onTokenRefresh => _messaging.onTokenRefresh;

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
    await (initialize ?? Firebase.initializeApp)();
    return FirebasePushMessaging(platform: 'android');
  } on Object catch (error) {
    debugPrint('Push is off, Firebase is not set up: ${error.runtimeType}');
    return const NoopPushMessaging();
  }
}
