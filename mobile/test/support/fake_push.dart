import 'dart:async';

import 'package:peary/core/push/devices_repository.dart';
import 'package:peary/core/push/push_messaging.dart';
import 'package:peary/core/push/push_store.dart';

/// [PushMessaging] without Firebase: the test sends FIDs and messages.
class FakePushMessaging implements PushMessaging {
  FakePushMessaging({this.platform = 'android', this.log});

  @override
  final String? platform;

  /// Shared with the other fakes to check the order of the calls.
  final List<String>? log;

  /// `register` and `unregister`, as they reach the provider.
  final native = <String>[];

  /// The FID that [register] announces, or `null` if it never arrives.
  String? fid = 'fid-1';
  Object? permissionError;
  Object? registerError;
  Object? unregisterError;
  int permissionRequests = 0;
  int notificationClears = 0;

  /// Notifications waiting in the system tray.
  final tray = <String>[];
  Object? clearError;

  /// While set, the next calls wait for it before finishing.
  Completer<void>? registerGate;
  Completer<void>? unregisterGate;

  PushMessage? initialMessage;

  /// While set, [takeInitialMessage] waits for it.
  Completer<void>? initialMessageGate;

  final registered = StreamController<String>.broadcast(sync: true);
  final unregistered = StreamController<String>.broadcast(sync: true);
  final foreground = StreamController<PushMessage>.broadcast(sync: true);
  final opened = StreamController<PushMessage>.broadcast(sync: true);

  /// Unregistrations that were completed.
  int unregistrations = 0;

  int get registrations => native.where((call) => call == 'register').length;

  @override
  Future<void> requestPermission() async {
    permissionRequests++;
    log?.add('permission');
    if (permissionError case final error?) throw error;
  }

  @override
  Future<void> register() async {
    native.add('register');
    await registerGate?.future;
    if (registerError case final error?) throw error;
    if (fid case final fid?) registered.add(fid);
  }

  @override
  Future<void> unregister() async {
    native.add('unregister');
    log?.add('unregister');
    await unregisterGate?.future;
    if (unregisterError case final error?) throw error;
    unregistrations++;
  }

  @override
  Future<void> clearNotifications() async {
    notificationClears++;
    tray.clear();
    if (clearError case final error?) throw error;
  }

  @override
  Stream<String> get onRegistered => registered.stream;

  @override
  Stream<String> get onUnregistered => unregistered.stream;

  @override
  Stream<PushMessage> get onForegroundMessage => foreground.stream;

  @override
  Stream<PushMessage> get onMessageOpened => opened.stream;

  @override
  Future<PushMessage?> takeInitialMessage() async {
    await initialMessageGate?.future;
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
  PushStoreStatus current = PushStoreStatus.none;
  Object? readError;
  int reads = 0;

  @override
  Future<String> installationId() async {
    reads++;
    return 'install-1';
  }

  @override
  Future<PushStoreStatus> status() async {
    reads++;
    if (readError case final error?) throw error;
    return current;
  }

  @override
  Future<void> setStatus(PushStoreStatus value) async {
    current = value;
  }

  String? initialTap;
  String? lastTap;
  Object? tapError;

  @override
  Future<bool> claimInitialTap(String messageId) async {
    if (tapError case final error?) throw error;
    if (messageId == initialTap || messageId == lastTap) return false;
    initialTap = messageId;
    return true;
  }

  @override
  Future<void> rememberTap(String messageId) async {
    if (tapError case final error?) throw error;
    lastTap = messageId;
  }
}
