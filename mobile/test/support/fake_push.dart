import 'dart:async';

import 'package:peary/core/push/devices_repository.dart';
import 'package:peary/core/push/push_messaging.dart';
import 'package:peary/core/push/push_store.dart';

/// [PushMessaging] without Firebase: the test sends tokens and messages.
class FakePushMessaging implements PushMessaging {
  FakePushMessaging({this.platform = 'android', this.log});

  @override
  final String? platform;

  /// Shared with the other fakes to check the order of the calls.
  final List<String>? log;

  String? token = 'token-1';
  Object? permissionError;
  Object? tokenError;
  Object? deleteTokenError;
  int permissionRequests = 0;
  int tokenRequests = 0;
  int tokenDeletions = 0;
  PushMessage? initialMessage;

  final tokenRefreshes = StreamController<String>.broadcast(sync: true);
  final foreground = StreamController<PushMessage>.broadcast(sync: true);
  final opened = StreamController<PushMessage>.broadcast(sync: true);

  @override
  Future<void> requestPermission() async {
    permissionRequests++;
    log?.add('permission');
    if (permissionError case final error?) throw error;
  }

  @override
  Future<String?> getToken() async {
    tokenRequests++;
    if (tokenError case final error?) throw error;
    return token;
  }

  @override
  Future<void> deleteToken() async {
    log?.add('deleteToken');
    if (deleteTokenError case final error?) throw error;
    tokenDeletions++;
  }

  @override
  Stream<String> get onTokenRefresh => tokenRefreshes.stream;

  @override
  Stream<PushMessage> get onForegroundMessage => foreground.stream;

  @override
  Stream<PushMessage> get onMessageOpened => opened.stream;

  @override
  Future<PushMessage?> takeInitialMessage() async {
    final message = initialMessage;
    initialMessage = null;
    return message;
  }
}

class FakeDevicesRepository implements DevicesRepository {
  FakeDevicesRepository({this.log});

  final List<String>? log;

  /// `PUT <token>` and `DELETE`, in the order they were sent.
  final calls = <String>[];
  Object? registerError;
  Object? unregisterError;

  /// While set, the next calls wait for it before answering.
  Completer<void>? gate;

  @override
  Future<void> register(
    String installationId, {
    required String platform,
    required String pushToken,
  }) async {
    final call = 'PUT $installationId $platform $pushToken';
    calls.add(call);
    log?.add(call);
    await gate?.future;
    if (registerError case final error?) throw error;
  }

  @override
  Future<void> unregister(String installationId) async {
    final call = 'DELETE $installationId';
    calls.add(call);
    log?.add(call);
    await gate?.future;
    if (unregisterError case final error?) throw error;
  }
}

class InMemoryPushStore implements PushStore {
  bool registered = false;
  int reads = 0;

  @override
  Future<String> installationId() async {
    reads++;
    return 'install-1';
  }

  @override
  Future<bool> mayBeRegistered() async {
    reads++;
    return registered;
  }

  @override
  Future<void> setMayBeRegistered(bool value) async {
    registered = value;
  }
}
