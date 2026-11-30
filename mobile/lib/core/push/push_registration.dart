import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'devices_repository.dart';
import 'push_messaging.dart';
import 'push_store.dart';

/// Keeps the API's registration of this phone in step with the session.
///
/// Nothing here ever fails: push is an extra, and what could not be done is
/// tried again on a later start. Registration changes run one at a time, so a
/// token sent late can't arrive after the removal.
class PushRegistration {
  PushRegistration({
    required this._messaging,
    required this._store,
    required this._repository,
    this._signOutTimeout = const Duration(seconds: 5),
  });

  static const _messagingTimeout = Duration(seconds: 30);

  final PushMessaging _messaging;
  final PushStore _store;
  final DevicesRepository Function() _repository;
  final Duration _signOutTimeout;

  Future<void> _queue = Future.value();
  StreamSubscription<String>? _refreshes;

  /// Changes whenever a session ends: work queued for it is dropped.
  int _session = 0;
  bool _registering = false;
  bool _signingOut = false;
  String? _sentToken;

  /// The user is signed in and loaded: asks for permission and sends the
  /// token. Only the first call of a session does something.
  Future<void> register() async {
    if (_messaging.platform == null || _signingOut || _registering) return;
    _registering = true;
    final session = _session;
    _refreshes ??= _messaging.onTokenRefresh.listen(_onTokenRefresh);
    try {
      await _messaging.requestPermission();
    } on Object catch (error) {
      _log('permission', error);
    }
    await _enqueue(() async {
      if (session != _session) return;
      // Before the token exists: from here on there is something to undo.
      await _store.setMayBeRegistered(true);
      final token = await _messaging.getToken().timeout(_messagingTimeout);
      if (token != null) await _send(token, session);
    });
  }

  /// Removes the registration while the session is still valid. Gives up after
  /// a few seconds, so signing out also works offline.
  Future<void> signOut() async {
    if (_messaging.platform == null) return;
    _signingOut = true;
    _endSession();
    var givenUp = false;
    await _enqueue(() async {
      // Sent later it would have no token to go with.
      if (givenUp) return;
      await _repository().unregister(await _store.installationId());
    }).timeout(_signOutTimeout, onTimeout: () => givenUp = true);
  }

  /// Nobody is signed in: the push token is deleted, so this phone stops
  /// receiving the previous user's notifications. The API is not called, there
  /// is no session for it.
  Future<void> release() {
    if (_messaging.platform == null) return Future.value();
    _signingOut = false;
    _endSession();
    return _enqueue(() async {
      if (!await _store.mayBeRegistered()) return;
      await _messaging.deleteToken().timeout(_messagingTimeout);
      await _store.setMayBeRegistered(false);
    });
  }

  void dispose() {
    _refreshes?.cancel();
  }

  void _endSession() {
    _session++;
    _registering = false;
    _sentToken = null;
  }

  void _onTokenRefresh(String token) {
    if (!_registering) return;
    final session = _session;
    _enqueue(() => _send(token, session));
  }

  Future<void> _send(String token, int session) async {
    if (session != _session || token == _sentToken) return;
    final installationId = await _store.installationId();
    if (session != _session) return;
    await _repository().register(
      installationId,
      platform: _messaging.platform!,
      pushToken: token,
    );
    if (session == _session) _sentToken = token;
  }

  Future<void> _enqueue(Future<void> Function() task) =>
      _queue = _queue.then((_) async {
        try {
          await task();
        } on Object catch (error) {
          _log('registration', error);
        }
      });

  /// Only the kind of error: its text could carry the push token.
  void _log(String step, Object error) {
    debugPrint('Push $step failed: ${error.runtimeType}');
  }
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
