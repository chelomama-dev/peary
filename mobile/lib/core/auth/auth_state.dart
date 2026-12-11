import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/attachments/data/attachment_session.dart';
import '../../features/calendar/data/calendar_providers.dart';
import '../../features/groups/data/groups_repository.dart';
import '../../features/invitations/data/invitations_repository.dart';
import '../../features/location/data/location_providers.dart';
import '../../features/location/data/location_task_scheduler.dart';
import '../../features/me/data/me_repository.dart';
import '../../features/errands/data/errands_providers.dart';
import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../push/push_registration.dart';
import 'authenticator.dart';

enum AuthStatus {
  /// Startup check in progress.
  checking,

  /// Non-demo build launched without Entra External ID `--dart-define` values.
  unconfigured,

  /// No active user session.
  signedOut,

  /// User is signed in (or running in demo mode).
  signedIn,
}

class AuthState {
  const AuthState({
    required this.status,
    this.sessionExpired = false,
    this.accountDeleted = false,
    this.accountDeletionUnconfirmed = false,
  });

  final AuthStatus status;
  final bool sessionExpired;

  /// Signed out because the account was just deleted.
  final bool accountDeleted;

  /// Signed out after deleting the account without knowing whether the server
  /// did: its answer never came.
  final bool accountDeletionUnconfirmed;

  bool get isSignedIn => status == AuthStatus.signedIn;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthState &&
          status == other.status &&
          sessionExpired == other.sessionExpired &&
          accountDeleted == other.accountDeleted &&
          accountDeletionUnconfirmed == other.accountDeletionUnconfirmed;

  @override
  int get hashCode => Object.hash(
    status,
    sessionExpired,
    accountDeleted,
    accountDeletionUnconfirmed,
  );
}

class AuthController extends AsyncNotifier<AuthState> {
  Future<void>? _signOutInFlight;
  Future<void>? _deletionInFlight;

  bool _deletionUnconfirmed = false;

  /// `DELETE /api/me` may have reached the server, but no answer came: the API
  /// stays closed until the user retries or gives up and signs out.
  bool get isDeletionUnconfirmed => _deletionUnconfirmed;

  @override
  Future<AuthState> build() async {
    final authenticator = ref.watch(authenticatorProvider);
    if (authenticator is UnconfiguredAuthenticator) {
      return const AuthState(status: AuthStatus.unconfigured);
    }
    if (await authenticator.isAccountDeletionPending()) {
      return _forgetUnconfirmedDeletion(authenticator);
    }
    final signedIn = await authenticator.isSignedIn();
    return AuthState(
      status: signedIn ? AuthStatus.signedIn : AuthStatus.signedOut,
    );
  }

  /// The app stopped after sending `DELETE /api/me` and before hearing back:
  /// the account may be gone, and any call with this session would create it
  /// again. It is forgotten without a call to the API.
  ///
  /// Entra's browser session is left alone: opening the browser on its own at
  /// start would only confuse, and either the account is gone or signing in
  /// again is what the user is asked to do.
  Future<AuthState> _forgetUnconfirmedDeletion(
    Authenticator authenticator,
  ) async {
    ref.read(apiGateProvider).close();
    await authenticator.clearLocalSession();
    unawaited(ref.read(pushRegistrationProvider).release());
    return const AuthState(
      status: AuthStatus.signedOut,
      accountDeletionUnconfirmed: true,
    );
  }

  /// Opens the interactive browser sign-in/sign-up flow.
  ///
  /// Returns `true` when sign-in completes, or `false` when the user cancels
  /// the browser tab. Other failures throw [AuthException] or
  /// [AuthConfigurationException].
  Future<bool> signIn() async {
    try {
      await ref.read(authenticatorProvider).signIn();
    } on AuthCancelledException {
      return false;
    }
    if (!ref.mounted) return false;
    // A browser still ending a deleted account's session is not this one's.
    _signOutInFlight = null;
    _deletionUnconfirmed = false;
    ref.read(apiGateProvider).open();
    ref.invalidate(meProvider, asReload: true);
    state = const AsyncData(AuthState(status: AuthStatus.signedIn));
    return true;
  }

  /// Signs the current user out and clears in-memory user/group state.
  Future<void> signOut() =>
      _signOutInFlight ?? _trackSignOut(_performSignOut());

  Future<void> _trackSignOut(Future<void> future) {
    _signOutInFlight = future;
    return future.whenComplete(() {
      if (identical(_signOutInFlight, future)) {
        _signOutInFlight = null;
      }
    });
  }

  Future<void> _performSignOut() async {
    final authenticator = ref.read(authenticatorProvider);
    // Capture the ID token before any network call: a concurrent 401 from
    // another in-flight request can clear the local session while the device
    // DELETE is running, which would otherwise skip Entra's browser endSession.
    final idTokenHint = await authenticator.currentIdToken();
    // First, while the token is still valid: stop this user's notifications
    // to this phone and cancel any in-flight attachment transfers. Best effort.
    ref.read(attachmentSessionProvider).end();
    // My position goes with the session, and the task that sends it stops.
    await ref.read(locationSignOutProvider).run();
    await ref.read(pushRegistrationProvider).signOut();
    try {
      await authenticator.signOut(idTokenHint: idTokenHint);
    } catch (_) {
      if (ref.mounted) {
        ref.read(pushRegistrationProvider).signOutFailed();
      }
      rethrow;
    }
    if (!ref.mounted) return;
    _clearUserSessionState(sessionExpired: false);
  }

  /// Deletes the account and signs out. Throws if it could not be deleted: the
  /// user is then still signed in. If it is not known whether the server
  /// deleted it ([isDeletionUnconfirmed]), the API stays closed: retrying is
  /// safe (`DELETE /api/me` answers `204` or `404` once it is gone), and giving
  /// up is [signOutAfterAccountDeletion] with `confirmed: false`.
  Future<void> deleteAccount() {
    return _deletionInFlight ??= _performDeletion().whenComplete(
      () => _deletionInFlight = null,
    );
  }

  Future<void> _performDeletion() async {
    final gate = ref.read(apiGateProvider);
    final push = ref.read(pushRegistrationProvider);
    final authenticator = ref.read(authenticatorProvider);
    // Nothing else may be handled after the deletion, so nothing else is sent.
    gate.close();
    try {
      // Before it leaves: if the app dies before the answer, the next start
      // must not call the API with this session either.
      await authenticator.setAccountDeletionPending(true);
      ref.read(attachmentSessionProvider).end();
      await push.suspend();
      // What is already on its way must not be handled after the deletion.
      await gate.settle();
      await ref.read(meRepositoryProvider).deleteAccount();
    } catch (error) {
      // Any call now could create the user again if the server did delete it.
      if (error is ApiOutcomeUnknownException) _deletionUnconfirmed = true;
      if (!_deletionUnconfirmed) {
        gate.open();
        push.signOutFailed();
        await _forgetPendingDeletion(authenticator);
      }
      rethrow;
    }
    await signOutAfterAccountDeletion();
  }

  Future<void> _forgetPendingDeletion(Authenticator authenticator) async {
    try {
      await authenticator.setAccountDeletionPending(false);
    } on Object catch (error) {
      // At worst the next start signs out: safe, if annoying.
      debugPrint(
        'Forgetting the pending deletion failed: ${error.runtimeType}',
      );
    }
  }

  /// Signs out once the account is gone from the server, without a single call
  /// to the API: it would create the user again. Ends the Entra session and
  /// forgets everything on this phone, its push registration included.
  ///
  /// [confirmed] is `false` when the server may or may not have deleted it:
  /// the user is told to sign in again to find out.
  Future<void> signOutAfterAccountDeletion({bool confirmed = true}) {
    ref.read(apiGateProvider).close();
    return _trackSignOut(_performSignOutAfterDeletion(confirmed: confirmed));
  }

  Future<void> _performSignOutAfterDeletion({required bool confirmed}) async {
    final authenticator = ref.read(authenticatorProvider);
    final push = ref.read(pushRegistrationProvider);
    ref.read(attachmentSessionProvider).end();
    final idTokenHint = await authenticator.currentIdToken();
    // The token goes first: whatever asks from here on has nothing to send.
    await authenticator.clearLocalSession();
    if (!ref.mounted) return;
    _clearUserSessionState(sessionExpired: false);
    unawaited(push.release());
    try {
      await authenticator.signOut(idTokenHint: idTokenHint);
    } catch (error) {
      // Nothing to retry: the account is gone and the phone has forgotten it.
      debugPrint('End session failed: ${error.runtimeType}');
    }
    // Said once the browser is gone, unless somebody has signed in meanwhile.
    if (!ref.mounted || state.value?.status != AuthStatus.signedOut) return;
    state = AsyncData(
      AuthState(
        status: AuthStatus.signedOut,
        accountDeleted: confirmed,
        accountDeletionUnconfirmed: !confirmed,
      ),
    );
  }

  /// Transitions the app to signed-out after an unrecoverable HTTP 401.
  Future<void> handleSessionExpired() async {
    if (_signOutInFlight != null) return;
    final current = state.value;
    if (current != null && current.status != AuthStatus.signedIn) {
      return;
    }
    await ref.read(authenticatorProvider).clearLocalSession();
    if (!ref.mounted) return;
    _clearUserSessionState(sessionExpired: true);
  }

  void _clearUserSessionState({required bool sessionExpired}) {
    state = AsyncData(
      AuthState(
        status: AuthStatus.signedOut,
        sessionExpired: sessionExpired,
      ),
    );
    ref.read(attachmentSessionProvider).end();
    // Nobody to send a position for. Signing out deleted it already; an
    // expired session or a deleted account can't call the API.
    unawaited(ref.read(locationTaskSchedulerProvider).stop());
    ref.read(meProvider.notifier).reset();
    ref.invalidate(selectedGroupIdProvider);
    ref.invalidate(currentGroupIdProvider);
    ref.invalidate(currentGroupProvider, asReload: true);
    ref.invalidate(groupInvitationsProvider, asReload: true);
    ref.invalidate(errandsStatusFilterProvider);
    ref.invalidate(errandsMineFilterProvider);
    ref.invalidate(errandsCategoryFilterProvider);
    ref.invalidate(errandsListProvider, asReload: true);
    ref.invalidate(errandDetailProvider, asReload: true);
    ref.invalidate(myShiftTypesProvider, asReload: true);
    ref.invalidate(calendarMonthProvider);
    ref.invalidate(groupLocationsProvider, asReload: true);
  }
}

final authStateProvider = AsyncNotifierProvider<AuthController, AuthState>(
  AuthController.new,
);
