import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config.dart';
import 'entra_authenticator.dart';

/// User-facing authentication error.
class AuthException implements Exception {
  const AuthException(
    this.message, {
    this.isSessionExpired = false,
  });

  /// Spanish message suitable for display in the UI.
  final String message;

  /// Whether the error indicates the refresh token/session is no longer valid.
  final bool isSessionExpired;

  @override
  String toString() => message;
}

/// Thrown when the user closes or cancels the browser sign-in flow.
class AuthCancelledException implements Exception {
  const AuthCancelledException();

  @override
  String toString() => 'Inicio de sesión cancelado.';
}

/// Thrown when Entra External ID `--dart-define` values are missing in a
/// non-demo build.
class AuthConfigurationException implements Exception {
  const AuthConfigurationException([
    this.message = defaultMessage,
  ]);

  static const String defaultMessage =
      'Falta la configuración de inicio de sesión (ENTRA_TENANT_ID, ENTRA_CLIENT_ID y ENTRA_API_SCOPE). Ejecuta la app con --dart-define-from-file=config/azure.json o en modo demo (--dart-define=DEMO=true).';

  final String message;

  @override
  String toString() => message;
}

/// Abstracts sign-in and access-token retrieval so the identity provider
/// (Microsoft Entra External ID) stays isolated from the rest of the app.
abstract interface class Authenticator {
  /// Returns an access token for the Peary API, refreshing silently when
  /// expired or when [forceRefresh] is `true`, unless [allowRefresh] is `false`.
  ///
  /// Returns `null` when no session is available (or in anonymous/demo setups
  /// that do not attach a bearer token).
  Future<String?> getAccessToken({
    bool forceRefresh = false,
    bool allowRefresh = true,
  });

  Future<bool> isSignedIn();

  Future<void> signIn();

  /// The stored ID token, without refreshing it.
  Future<String?> currentIdToken();

  /// Ends the session, also at the identity provider. [idTokenHint] tells it
  /// which one if it is not stored any more.
  Future<void> signOut({String? idTokenHint});

  /// Ends the session on this phone only. A pending account deletion goes
  /// with it.
  Future<void> clearLocalSession();

  /// Remembers, with the session and across restarts, that `DELETE /api/me`
  /// may have been sent with it, so it never calls the API again.
  Future<void> setAccountDeletionPending(bool pending);

  Future<bool> isAccountDeletionPending();
}

/// In-memory authenticator used in `DEMO=true` builds and tests (no network).
class FakeAuthenticator implements Authenticator {
  FakeAuthenticator({
    this.accessToken,
    this._signedIn = true,
  });

  final String? accessToken;
  bool _signedIn;

  @override
  Future<String?> getAccessToken({
    bool forceRefresh = false,
    bool allowRefresh = true,
  }) async =>
      _signedIn ? accessToken : null;

  @override
  Future<bool> isSignedIn() async => _signedIn;

  @override
  Future<void> signIn() async {
    _signedIn = true;
    _deletionPending = false;
  }

  @override
  Future<String?> currentIdToken() async => null;

  @override
  Future<void> signOut({String? idTokenHint}) async {
    _signedIn = false;
    _deletionPending = false;
  }

  @override
  Future<void> clearLocalSession() async {
    _signedIn = false;
    _deletionPending = false;
  }

  bool _deletionPending = false;

  @override
  Future<void> setAccountDeletionPending(bool pending) async =>
      _deletionPending = _signedIn && pending;

  @override
  Future<bool> isAccountDeletionPending() async => _deletionPending;
}

/// Fallback authenticator used when a non-demo build is launched without the
/// Entra External ID `--dart-define` values.
class UnconfiguredAuthenticator implements Authenticator {
  const UnconfiguredAuthenticator();

  @override
  Future<String?> getAccessToken({
    bool forceRefresh = false,
    bool allowRefresh = true,
  }) async => null;

  @override
  Future<bool> isSignedIn() async => false;

  @override
  Future<void> signIn() async => throw const AuthConfigurationException();

  @override
  Future<String?> currentIdToken() async => null;

  @override
  Future<void> signOut({String? idTokenHint}) async {}

  @override
  Future<void> clearLocalSession() async {}

  @override
  Future<void> setAccountDeletionPending(bool pending) async {}

  @override
  Future<bool> isAccountDeletionPending() async => false;
}

final authenticatorProvider = Provider<Authenticator>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.demoMode) {
    return FakeAuthenticator();
  }
  final entra = config.entra;
  if (entra == null) {
    return const UnconfiguredAuthenticator();
  }
  return EntraAuthenticator(
    config: entra,
    oidcClient: ref.watch(oidcClientProvider),
    tokenStorage: ref.watch(tokenStorageProvider),
  );
});
