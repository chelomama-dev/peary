import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'devices_repository.dart';
import 'push_messaging.dart';
import 'push_store.dart';

/// Keeps the API's registration of this phone in step with the session.
///
/// Nothing here ever fails: push is an extra, and what could not be done is
/// tried again on the next `/api/me` load or start.
///
/// There are two queues, each running one thing at a time:
/// - The push provider's. Unregistering and registering again gives the same
///   FID, so one must have really ended before the other starts. There are no
///   timeouts: if one never ends, push stays off until the next start.
/// - The API's, so an FID sent late can't arrive after the removal. It never
///   waits for the provider's.
class PushRegistration {
  PushRegistration({
    required this._messaging,
    required this._store,
    required this._repository,
    this._signOutTimeout = const Duration(seconds: 5),
  });

  final PushMessaging _messaging;
  final PushStore _store;
  final DevicesRepository Function() _repository;
  final Duration _signOutTimeout;

  Future<void> _provider = Future.value();
  Future<void> _api = Future.value();
  final _subscriptions = <StreamSubscription<String>>[];

  /// Replaced whenever a session ends: work queued for the old one is dropped.
  _PushSession _session = _PushSession();
  bool _signingOut = false;

  /// The user is signed in and loaded: asks for permission, registers with the
  /// provider and sends the FID once it arrives. Does nothing if that is done
  /// or under way; otherwise it can be called again to retry.
  Future<void> register() async {
    final session = _session;
    if (_messaging.platform == null ||
        _signingOut ||
        session.inFlight > 0 ||
        session.isRegistered) {
      return;
    }
    if (_subscriptions.isEmpty) {
      // Before registering: the FID could arrive at once.
      _subscriptions
        ..add(_messaging.onRegistered.listen(_onRegistered))
        ..add(_messaging.onUnregistered.listen(_onUnregistered));
    }
    session.inFlight++;
    try {
      await _askForPermission(session);
      await _onProvider(() => _registerWithProvider(session));
    } finally {
      session.inFlight--;
    }
  }

  Future<void> _askForPermission(_PushSession session) async {
    if (session.askedForPermission) return;
    session.askedForPermission = true;
    try {
      await _messaging.requestPermission();
    } on Object catch (error) {
      _log('permission', error);
    }
  }

  Future<void> _registerWithProvider(_PushSession session) async {
    if (session != _session) return;
    if (await _store.status() == PushStoreStatus.releasing) {
      await _unregisterFromProvider();
    }
    // Before registering: from here on there is something to undo.
    await _store.setStatus(PushStoreStatus.registered);
    if (session != _session) return;
    session.acceptsFid = true;
    await _messaging.register();
    session.withProvider = true;
  }

  /// Removes the registration while the session is still valid. Gives up after
  /// a few seconds, so signing out also works offline.
  Future<void> signOut() async {
    if (_messaging.platform == null) return;
    _signingOut = true;
    _endSession();
    var givenUp = false;
    await _onApi(() async {
      // Sent later it would have no session to go with.
      if (givenUp) return;
      await _repository().unregister(await _store.installationId());
    }).timeout(_signOutTimeout, onTimeout: () => givenUp = true);
  }

  /// Stops sending to the API without calling it again, and waits for what is
  /// already on its way, so it can't arrive after the account is deleted.
  /// [signOutFailed] undoes it.
  Future<void> suspend() async {
    if (_messaging.platform == null) return;
    _signingOut = true;
    _endSession();
    await _api.timeout(_signOutTimeout, onTimeout: () {});
  }

  /// The user is still signed in after all: the next [register] works again.
  void signOutFailed() => _signingOut = false;

  /// Nobody is signed in: the phone is unregistered from the push provider, so
  /// it stops receiving the previous user's notifications, and those in the
  /// tray are removed. The API is not called, there is no session for it.
  Future<void> release() async {
    if (_messaging.platform == null) return;
    _signingOut = false;
    _endSession();
    unawaited(clearNotifications());
    await _onProvider(() async {
      if (await _readStatusToRelease() == PushStoreStatus.none) return;
      await _unregisterFromProvider();
    });
  }

  Future<PushStoreStatus> _readStatusToRelease() async {
    try {
      return await _store.status();
    } on Object catch (error) {
      // Unregistering for nothing is harmless; not doing it is not.
      _log('status', error);
      return PushStoreStatus.registered;
    }
  }

  Future<void> _unregisterFromProvider() async {
    try {
      await _store.setStatus(PushStoreStatus.releasing);
    } on Object catch (error) {
      _log('status', error);
    }
    await _messaging.unregister();
    await _store.setStatus(PushStoreStatus.none);
  }

  Future<void> clearNotifications() async {
    try {
      await _messaging.clearNotifications();
    } on Object catch (error) {
      _log('tray', error);
    }
  }

  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
  }

  void _endSession() => _session = _PushSession();

  void _onRegistered(String fid) {
    final session = _session;
    // Otherwise it is the echo of an earlier session's registration.
    if (!session.acceptsFid) return;
    session.fid = fid;
    session.inFlight++;
    _onApi(() => _send(session)).whenComplete(() => session.inFlight--);
  }

  void _onUnregistered(String fid) {
    if (_session.sentFid == fid) _session.sentFid = null;
  }

  Future<void> _send(_PushSession session) async {
    final fid = session.fid;
    if (session != _session || fid == null || fid == session.sentFid) return;
    final installationId = await _store.installationId();
    if (session != _session) return;
    await _repository().register(
      installationId,
      platform: _messaging.platform!,
      pushToken: fid,
    );
    session.sentFid = fid;
  }

  Future<void> _onProvider(Future<void> Function() task) =>
      _provider = _after(_provider, 'provider', task);

  Future<void> _onApi(Future<void> Function() task) =>
      _api = _after(_api, 'API', task);

  Future<void> _after(
    Future<void> queue,
    String step,
    Future<void> Function() task,
  ) => queue.then((_) async {
    try {
      await task();
    } on Object catch (error) {
      _log(step, error);
    }
  });

  /// Only the kind of error: its text could carry the FID.
  void _log(String step, Object error) {
    debugPrint('Push $step failed: ${error.runtimeType}');
  }
}

/// How far the registration got in one session.
class _PushSession {
  bool askedForPermission = false;

  /// Registrations and calls to the API that have not ended yet.
  int inFlight = 0;

  /// Its registration with the provider has started: FIDs are for it.
  bool acceptsFid = false;

  /// The provider has registered the phone.
  bool withProvider = false;

  String? fid;

  /// The FID the API has.
  String? sentFid;

  bool get isRegistered => withProvider && fid != null && fid == sentFid;
}

final pushRegistrationProvider = Provider<PushRegistration>((ref) {
  final registration = PushRegistration(
    messaging: ref.watch(pushMessagingProvider),
    store: ref.watch(pushStoreProvider),
    repository: () => ref.read(devicesRepositoryProvider),
  );
  ref.onDispose(registration.dispose);
  return registration;
});
