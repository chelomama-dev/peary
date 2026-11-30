import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/calendar/data/calendar_providers.dart';
import '../../features/groups/data/groups_repository.dart';
import '../../features/invitations/data/invitations_repository.dart';
import '../../features/me/data/me_repository.dart';
import '../../features/tasks/data/tasks_repository.dart';
import '../push/push_registration.dart';
import 'authenticator.dart';
import 'entra_authenticator.dart';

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
  });

  final AuthStatus status;
  final bool sessionExpired;

  bool get isSignedIn => status == AuthStatus.signedIn;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthState &&
          status == other.status &&
          sessionExpired == other.sessionExpired;

  @override
  int get hashCode => Object.hash(status, sessionExpired);
}

class AuthController extends AsyncNotifier<AuthState> {
  @override
  Future<AuthState> build() async {
    final authenticator = ref.watch(authenticatorProvider);
    if (authenticator is UnconfiguredAuthenticator) {
      return const AuthState(status: AuthStatus.unconfigured);
    }
    final signedIn = await authenticator.isSignedIn();
    return AuthState(
      status: signedIn ? AuthStatus.signedIn : AuthStatus.signedOut,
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
    ref.invalidate(meProvider, asReload: true);
    state = const AsyncData(AuthState(status: AuthStatus.signedIn));
    return true;
  }

  /// Signs the current user out and clears in-memory user/group state.
  Future<void> signOut() async {
    final authenticator = ref.read(authenticatorProvider);
    // First, while the token is still valid: stop this user's notifications
    // to this phone. Best effort, it never keeps the user signed in.
    await ref.read(pushRegistrationProvider).signOut();
    await authenticator.signOut();
    if (!ref.mounted) return;
    _clearUserSessionState(sessionExpired: false);
  }

  /// Transitions the app to signed-out after an unrecoverable HTTP 401.
  Future<void> handleSessionExpired() async {
    final current = state.value;
    if (current != null && current.status != AuthStatus.signedIn) {
      return;
    }
    final authenticator = ref.read(authenticatorProvider);
    if (authenticator is EntraAuthenticator) {
      await authenticator.clearLocalSession();
    } else {
      await authenticator.signOut();
    }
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
    ref.read(meProvider.notifier).reset();
    ref.invalidate(selectedGroupIdProvider);
    ref.invalidate(currentGroupIdProvider);
    ref.invalidate(currentGroupProvider, asReload: true);
    ref.invalidate(groupInvitationsProvider, asReload: true);
    ref.invalidate(tasksStatusFilterProvider);
    ref.invalidate(tasksAssigneeFilterProvider);
    ref.invalidate(tasksListProvider, asReload: true);
    ref.invalidate(taskDetailProvider, asReload: true);
    ref.invalidate(myShiftTypesProvider, asReload: true);
    ref.invalidate(calendarMonthProvider);
    ref.invalidate(eventDetailProvider);
  }
}

final authStateProvider = AsyncNotifierProvider<AuthController, AuthState>(
  AuthController.new,
);
