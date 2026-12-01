import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A push notification as the app sees it.
class PushMessage {
  const PushMessage({this.id, this.data = const {}, this.title, this.body});

  /// The provider's id of the message; not personal data.
  final String? id;

  /// The payload that says which screen to open.
  final Map<String, dynamic> data;

  /// Already written in Spanish by the server.
  final String? title;
  final String? body;
}

/// Abstracts the push provider (Firebase Cloud Messaging) from the rest of the
/// app.
abstract interface class PushMessaging {
  /// The `platform` the API is told (docs/api.md), or `null` when push is off:
  /// demo mode, tests, no Firebase configuration or an unsupported platform.
  String? get platform;

  /// Asks the user to allow notifications. A "no" is not an error.
  Future<void> requestPermission();

  /// Registers this installation. Its Firebase Installation ID (FID) arrives
  /// through [onRegistered], also when it was registered already.
  Future<void> register();

  /// Undoes [register], so nothing sent to the FID arrives any more. The next
  /// [register] gets **the same** FID: an unregistration that finishes late
  /// undoes it. Never run both at the same time.
  Future<void> unregister();

  /// The FID, every time this installation is registered or the FID changes.
  Stream<String> get onRegistered;

  /// An FID that is not registered any more.
  Stream<String> get onUnregistered;

  /// Removes this app's notifications from the system tray.
  Future<void> clearNotifications();

  /// Notifications received while the app is on screen.
  Stream<PushMessage> get onForegroundMessage;

  /// Taps on a notification while the app is in the background.
  Stream<PushMessage> get onMessageOpened;

  /// The notification whose tap started the app, only the first time.
  Future<PushMessage?> takeInitialMessage();
}

/// Push turned off.
class NoopPushMessaging implements PushMessaging {
  const NoopPushMessaging();

  @override
  String? get platform => null;

  @override
  Future<void> requestPermission() async {}

  @override
  Future<void> register() async {}

  @override
  Future<void> unregister() async {}

  @override
  Stream<String> get onRegistered => const Stream.empty();

  @override
  Stream<String> get onUnregistered => const Stream.empty();

  @override
  Future<void> clearNotifications() async {}

  @override
  Stream<PushMessage> get onForegroundMessage => const Stream.empty();

  @override
  Stream<PushMessage> get onMessageOpened => const Stream.empty();

  @override
  Future<PushMessage?> takeInitialMessage() async => null;
}

/// Off unless `main` finds a working Firebase configuration.
final pushMessagingProvider = Provider<PushMessaging>(
  (ref) => const NoopPushMessaging(),
);
