import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A push notification as the app sees it.
class PushMessage {
  const PushMessage({this.data = const {}, this.title, this.body});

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

  /// Turns messaging on and returns this installation's token.
  Future<String?> getToken();

  /// Turns messaging off and invalidates the token, so nothing sent to it
  /// arrives any more.
  Future<void> deleteToken();

  /// The tokens that replace the current one.
  Stream<String> get onTokenRefresh;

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
  Future<String?> getToken() async => null;

  @override
  Future<void> deleteToken() async {}

  @override
  Stream<String> get onTokenRefresh => const Stream.empty();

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
