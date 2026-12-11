import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../config.dart';
import 'authenticator.dart';

/// Tokens returned by an interactive sign-in or silent refresh.
class OidcTokenResult {
  const OidcTokenResult({
    required this.accessToken,
    this.refreshToken,
    this.idToken,
    this.accessTokenExpirationDateTime,
  });

  final String? accessToken;
  final String? refreshToken;
  final String? idToken;
  final DateTime? accessTokenExpirationDateTime;
}

/// Thin mockable seam around [FlutterAppAuth] so [EntraAuthenticator] can be
/// unit-tested without platform channels.
abstract interface class OidcClient {
  Future<OidcTokenResult> authorizeAndExchangeCode({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required List<String> scopes,
  });

  Future<OidcTokenResult> refreshToken({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required String refreshToken,
    required List<String> scopes,
  });

  Future<void> endSession({
    required String idTokenHint,
    required String postLogoutRedirectUrl,
    required String discoveryUrl,
  });

  Future<OidcTokenResult?> resumePendingAuthorization();
}

/// Production [OidcClient] backed by `flutter_appauth` (Chrome Custom Tabs on
/// Android, `ASWebAuthenticationSession` on iOS).
class FlutterAppAuthOidcClient implements OidcClient {
  const FlutterAppAuthOidcClient([
    this._appAuth = const FlutterAppAuth(),
  ]);

  final FlutterAppAuth _appAuth;

  @override
  Future<OidcTokenResult> authorizeAndExchangeCode({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required List<String> scopes,
  }) async {
    try {
      final response = await _appAuth.authorizeAndExchangeCode(
        AuthorizationTokenRequest(
          clientId,
          redirectUrl,
          discoveryUrl: discoveryUrl,
          scopes: scopes,
        ),
      );
      return OidcTokenResult(
        accessToken: response.accessToken,
        refreshToken: response.refreshToken,
        idToken: response.idToken,
        accessTokenExpirationDateTime: response.accessTokenExpirationDateTime,
      );
    } on FlutterAppAuthUserCancelledException {
      throw const AuthCancelledException();
    } on FlutterAppAuthPlatformException catch (error) {
      throw _mapPlatformError(error);
    } on PlatformException catch (error) {
      throw _mapGenericPlatformException(error);
    }
  }

  @override
  Future<OidcTokenResult> refreshToken({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required String refreshToken,
    required List<String> scopes,
  }) async {
    try {
      final response = await _appAuth.token(
        TokenRequest(
          clientId,
          redirectUrl,
          discoveryUrl: discoveryUrl,
          refreshToken: refreshToken,
          scopes: scopes,
        ),
      );
      return OidcTokenResult(
        accessToken: response.accessToken,
        refreshToken: response.refreshToken,
        idToken: response.idToken,
        accessTokenExpirationDateTime: response.accessTokenExpirationDateTime,
      );
    } on FlutterAppAuthPlatformException catch (error) {
      throw _mapPlatformError(error);
    } on PlatformException catch (error) {
      throw _mapGenericPlatformException(error);
    }
  }

  @override
  Future<void> endSession({
    required String idTokenHint,
    required String postLogoutRedirectUrl,
    required String discoveryUrl,
  }) async {
    try {
      await _appAuth.endSession(
        EndSessionRequest(
          idTokenHint: idTokenHint,
          postLogoutRedirectUrl: postLogoutRedirectUrl,
          discoveryUrl: discoveryUrl,
        ),
      );
    } on FlutterAppAuthUserCancelledException {
      throw const AuthCancelledException();
    } on FlutterAppAuthPlatformException catch (error) {
      throw _mapPlatformError(error);
    } on PlatformException catch (error) {
      throw _mapGenericPlatformException(error);
    }
  }

  @override
  Future<OidcTokenResult?> resumePendingAuthorization() async {
    try {
      final resumed = await _appAuth.resumePendingAuthorization();
      if (resumed is AuthorizationResumeResponseToken) {
        final response = resumed.response;
        return OidcTokenResult(
          accessToken: response.accessToken,
          refreshToken: response.refreshToken,
          idToken: response.idToken,
          accessTokenExpirationDateTime: response.accessTokenExpirationDateTime,
        );
      }
      return null;
    } on FlutterAppAuthUserCancelledException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  AuthException _mapPlatformError(FlutterAppAuthPlatformException error) {
    final oauthError = error.platformErrorDetails.error?.toLowerCase();
    final isExpiredGrant =
        oauthError == FlutterAppAuthOAuthError.invalidGrant ||
            oauthError == FlutterAppAuthOAuthError.unauthorizedClient ||
            oauthError == FlutterAppAuthOAuthError.invalidClient;

    if (isExpiredGrant) {
      return const AuthException(
        'Tu sesión ha caducado. Vuelve a iniciar sesión.',
        isSessionExpired: true,
      );
    }
    if (error.code == 'no_browser_available') {
      return const AuthException(
        'No se ha encontrado un navegador compatible para iniciar sesión.',
      );
    }
    if (error.code == 'discovery_failed') {
      return const AuthException(
        'No se ha podido conectar con el servicio de inicio de sesión. Comprueba tu conexión e inténtalo de nuevo.',
      );
    }
    return const AuthException(
      'No se ha podido completar el inicio de sesión. Inténtalo de nuevo.',
    );
  }

  AuthException _mapGenericPlatformException(PlatformException error) {
    if (error.code == 'no_browser_available') {
      return const AuthException(
        'No se ha encontrado un navegador compatible para iniciar sesión.',
      );
    }
    return const AuthException(
      'No se ha podido completar el inicio de sesión. Inténtalo de nuevo.',
    );
  }
}

/// Persisted OIDC token bundle.
class StoredAuthSession {
  const StoredAuthSession({
    required this.accessToken,
    this.refreshToken,
    this.idToken,
    this.expiresAtUtc,
    this.deletionPending = false,
  });

  factory StoredAuthSession.fromJson(Map<String, dynamic> json) {
    final accessToken = json['accessToken'];
    if (accessToken is! String || accessToken.isEmpty) {
      throw const FormatException('Missing accessToken in stored session.');
    }
    final rawExpiry = json['expiresAtUtc'];
    return StoredAuthSession(
      accessToken: accessToken,
      refreshToken: json['refreshToken'] as String?,
      idToken: json['idToken'] as String?,
      expiresAtUtc: rawExpiry is String ? DateTime.tryParse(rawExpiry)?.toUtc() : null,
      deletionPending: json['deletionPending'] == true,
    );
  }

  final String accessToken;
  final String? refreshToken;
  final String? idToken;
  final DateTime? expiresAtUtc;

  /// `DELETE /api/me` may have been sent with this session: it must not call
  /// the API again (docs/api.md, "Delete my account").
  final bool deletionPending;

  StoredAuthSession withDeletionPending(bool value) => StoredAuthSession(
        accessToken: accessToken,
        refreshToken: refreshToken,
        idToken: idToken,
        expiresAtUtc: expiresAtUtc,
        deletionPending: value,
      );

  bool get hasRefreshToken =>
      refreshToken != null && refreshToken!.isNotEmpty;

  bool isAccessTokenValid(DateTime nowUtc, Duration leeway) {
    final expiry = expiresAtUtc;
    if (expiry == null) return true;
    return nowUtc.add(leeway).isBefore(expiry);
  }

  Map<String, dynamic> toJson() => {
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'idToken': idToken,
        'expiresAtUtc': expiresAtUtc?.toUtc().toIso8601String(),
        if (deletionPending) 'deletionPending': true,
      };
}

/// Thin mockable seam around secure token persistence.
abstract interface class TokenStorage {
  /// The stored session, `null` if there is none. One that can't be read
  /// (corrupted, or the keystore key is gone) is cleared and reads as none.
  Future<StoredAuthSession?> read();

  /// The stored session, `null` if there is none. Never clears anything:
  /// throws if it can't be read, so a transient keystore error is not
  /// mistaken for signing out.
  Future<StoredAuthSession?> readOrThrow();

  Future<void> write(StoredAuthSession session);
  Future<void> clear();
}

/// Stores [StoredAuthSession] in platform-backed encrypted storage.
class SecureTokenStorage implements TokenStorage {
  const SecureTokenStorage([
    this._storage = const FlutterSecureStorage(),
  ]);

  static const String _sessionKey = 'peary_auth_session_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<StoredAuthSession?> read() async {
    try {
      return await readOrThrow();
    } on Object {
      // Corrupted JSON or invalidated keystore key: clear and treat as signed out.
      await clear();
      return null;
    }
  }

  @override
  Future<StoredAuthSession?> readOrThrow() async {
    final raw = await _storage.read(key: _sessionKey);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('The stored session is not an object.');
    }
    return StoredAuthSession.fromJson(decoded);
  }

  @override
  Future<void> write(StoredAuthSession session) async {
    await _storage.write(
      key: _sessionKey,
      value: jsonEncode(session.toJson()),
    );
  }

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: _sessionKey);
    } on Object {
      // Ignore storage deletion errors during cleanup.
    }
  }
}

/// [Authenticator] backed by Microsoft Entra External ID via OpenID Connect
/// (`flutter_appauth`) and encrypted token storage (`flutter_secure_storage`).
///
/// **Two isolates share the stored session**: the app's and the background
/// location task's (ADR 0011). Each deduplicates its own refreshes, but they
/// can't lock each other out, and Entra may rotate the refresh token on every
/// use. So, to never sign the user out because the other isolate won a race:
/// - before refreshing, it re-reads the stored session and uses it if the
///   other isolate already refreshed;
/// - on `invalid_grant` it waits a moment, re-reads the storage and, if the
///   refresh token changed meanwhile, uses that session (refreshing once more
///   if needed) before giving up;
/// - a refresh writes its result only over the session it started from (a
///   compare-and-set on the refresh token): signed out, somebody else signed
///   in, or refreshed meanwhile, what is stored wins and the result is
///   dropped. `deletionPending` always comes from the store;
/// - the background one is built with [mayEndSession] `false`: it never clears
///   the session, it only gives up. Ending it is the app's decision.
class EntraAuthenticator implements Authenticator {
  EntraAuthenticator({
    required this._config,
    required this._oidcClient,
    required this._tokenStorage,
    DateTime Function()? now,
    this._expiryLeeway = const Duration(minutes: 2),
    this.mayEndSession = true,
    this._rotationGrace = const Duration(seconds: 2),
  }) : _now = now ?? (() => DateTime.now().toUtc());

  /// `false` in the background isolate: a refresh that fails gives up without
  /// clearing the stored session.
  final bool mayEndSession;

  /// How long to wait, after `invalid_grant`, for the other isolate to finish
  /// writing the session it may have just refreshed.
  final Duration _rotationGrace;

  static const _endSessionTimeout = Duration(seconds: 30);

  final EntraConfig _config;
  final OidcClient _oidcClient;
  final TokenStorage _tokenStorage;
  final DateTime Function() _now;
  final Duration _expiryLeeway;

  StoredAuthSession? _cachedSession;
  bool _loaded = false;
  int _sessionGeneration = 0;
  Future<String?>? _inFlightRefresh;

  /// What AppAuth has not answered yet. It does one thing at a time: asked for
  /// another, it fails the one under way and never answers the new one.
  Future<void>? _operation;

  @override
  Future<bool> isSignedIn() async {
    final session = await _loadSession();
    if (session != null) {
      if (session.hasRefreshToken ||
          session.isAccessTokenValid(_now(), _expiryLeeway)) {
        return true;
      }
      await clearLocalSession();
    }

    // Recover a browser sign-in result if Android recreated the activity while
    // the Custom Tab was in the foreground.
    final generation = _sessionGeneration;
    final resumed = await _oidcClient.resumePendingAuthorization();
    if (generation != _sessionGeneration) {
      return false;
    }
    if (resumed != null &&
        resumed.accessToken != null &&
        resumed.accessToken!.isNotEmpty) {
      final saved = await _saveTokenResult(
        resumed,
        expectedGeneration: generation,
      );
      return saved != null;
    }
    return false;
  }

  @override
  Future<void> signIn() async {
    final interrupted = _operation;
    final result = await Future.any([
      _run(
        () => _oidcClient.authorizeAndExchangeCode(
          clientId: _config.clientId,
          redirectUrl: _config.redirectUri,
          discoveryUrl: _config.discoveryUrl,
          scopes: _config.scopes,
        ),
      ),
      // It was still under way, so this sign-in will not be answered: if it
      // is after all, it is too late.
      if (interrupted != null)
        interrupted.then<OidcTokenResult>(
          (_) => throw const AuthException(
            'Aún se estaba cerrando la sesión anterior. Inténtalo de nuevo.',
          ),
        ),
    ]);
    await _saveTokenResult(result);
  }

  Future<T> _run<T>(Future<T> Function() operation) {
    final future = operation();
    final ended = future.then<void>((_) {}, onError: (_) {});
    _operation = ended;
    ended.whenComplete(() {
      if (identical(_operation, ended)) _operation = null;
    });
    return future;
  }

  @override
  Future<String?> getAccessToken({
    bool forceRefresh = false,
    bool allowRefresh = true,
  }) async {
    final session = await _loadSession();
    if (session == null) return null;

    if (!forceRefresh && session.isAccessTokenValid(_now(), _expiryLeeway)) {
      return session.accessToken;
    }

    if (!allowRefresh) {
      return null;
    }

    if (!session.hasRefreshToken) {
      if (mayEndSession) await clearLocalSession();
      return null;
    }

    final existingRefresh = _inFlightRefresh;
    if (existingRefresh != null) {
      return existingRefresh;
    }

    final generation = _sessionGeneration;
    final refreshFuture = _refreshShared(session, generation);
    _inFlightRefresh = refreshFuture;
    try {
      return await refreshFuture;
    } finally {
      if (identical(_inFlightRefresh, refreshFuture)) {
        _inFlightRefresh = null;
      }
    }
  }

  @override
  Future<String?> currentIdToken() async => (await _loadSession())?.idToken;

  @override
  Future<void> signOut({String? idTokenHint}) async {
    final session = await _loadSession();
    final idToken = session?.idToken ?? idTokenHint;
    await clearLocalSession();

    if (idToken != null && idToken.isNotEmpty) {
      try {
        await _run(
          () => _oidcClient.endSession(
            idTokenHint: idToken,
            postLogoutRedirectUrl: _config.redirectUri,
            discoveryUrl: _config.discoveryUrl,
          ),
        ).timeout(_endSessionTimeout);
      } on AuthCancelledException {
        // Local tokens are already cleared; ignore if the user dismissed the tab.
      } on TimeoutException {
        // Local tokens are already cleared; the browser never came back.
      } on AuthException {
        // Local tokens are already cleared; ignore network/logout endpoint errors.
      }
    }
  }

  @override
  Future<bool> isAccountDeletionPending() async =>
      (await _loadSession())?.deletionPending ?? false;

  @override
  Future<void> setAccountDeletionPending(bool pending) async {
    final session = await _loadSession();
    if (session == null || session.deletionPending == pending) return;
    final generation = _sessionGeneration;
    final updated = session.withDeletionPending(pending);
    await _tokenStorage.write(updated);
    if (generation != _sessionGeneration) {
      // Signed out meanwhile: what was just written belongs to nobody.
      if (_cachedSession == null) await _tokenStorage.clear();
      return;
    }
    _cachedSession = updated;
  }

  @override
  Future<void> clearLocalSession() async {
    _sessionGeneration++;
    _inFlightRefresh = null;
    _cachedSession = null;
    _loaded = true;
    await _tokenStorage.clear();
  }

  Future<StoredAuthSession?> _loadSession() async {
    if (_loaded) return _cachedSession;
    _cachedSession = mayEndSession
        ? await _tokenStorage.read()
        : await _readWithoutEnding();
    _loaded = true;
    return _cachedSession;
  }

  /// The background can't end the session, not even an unreadable one: the
  /// app deals with that when it opens. Unreadable is no session for now.
  Future<StoredAuthSession?> _readWithoutEnding() async {
    try {
      return await _tokenStorage.readOrThrow();
    } on Object {
      return null;
    }
  }

  /// What the other isolate may have stored since this one read it. Never
  /// clears it: unreadable for a moment, it is taken as unchanged, so the
  /// cached session goes on.
  Future<StoredAuthSession?> _readShared() async {
    try {
      return await _tokenStorage.readOrThrow();
    } on Object {
      return _cachedSession;
    }
  }

  static bool _sameSession(StoredAuthSession a, StoredAuthSession b) =>
      a.accessToken == b.accessToken && a.refreshToken == b.refreshToken;

  Future<String?> _refreshShared(
    StoredAuthSession cached,
    int generation,
  ) async {
    var current = cached;
    final stored = await _readShared();
    if (generation != _sessionGeneration) return null;
    if (stored == null) {
      // Cleared from the app: there is nothing left to refresh with.
      _cachedSession = null;
      return null;
    }
    if (!_sameSession(stored, cached)) {
      // The other isolate refreshed: its token is the newest there is, even
      // when the cached one was just refused.
      _cachedSession = stored;
      if (stored.isAccessTokenValid(_now(), _expiryLeeway)) {
        return stored.accessToken;
      }
      if (!stored.hasRefreshToken) return null;
      current = stored;
    }

    try {
      return await _refreshSession(current, generation);
    } on AuthException catch (error) {
      // Signed out or in again meanwhile: whatever it was, it is not this
      // session's any more.
      if (generation != _sessionGeneration) return null;
      if (!error.isSessionExpired) rethrow;
      final recovered = await _recoverRotated(current, generation);
      if (recovered != null || generation != _sessionGeneration) {
        return recovered;
      }
      if (mayEndSession) await clearLocalSession();
      return null;
    }
  }

  /// `invalid_grant`: the other isolate may have used, and rotated, the same
  /// refresh token a moment ago. Its session is used if it shows up; at most
  /// one more refresh.
  Future<String?> _recoverRotated(
    StoredAuthSession refused,
    int generation,
  ) async {
    await Future<void>.delayed(_rotationGrace);
    if (generation != _sessionGeneration) return null;
    final stored = await _readShared();
    if (generation != _sessionGeneration) return null;
    if (stored == null ||
        !stored.hasRefreshToken ||
        stored.refreshToken == refused.refreshToken) {
      return null;
    }
    _cachedSession = stored;
    if (stored.isAccessTokenValid(_now(), _expiryLeeway)) {
      return stored.accessToken;
    }
    try {
      return await _refreshSession(stored, generation);
    } on AuthException catch (error) {
      if (generation != _sessionGeneration || error.isSessionExpired) {
        return null;
      }
      rethrow;
    }
  }

  /// One refresh with [current]'s refresh token. Throws [AuthException] as
  /// the identity provider does; the caller decides what ends the session.
  Future<String?> _refreshSession(
    StoredAuthSession current,
    int generation,
  ) async {
    final result = await _run(
      () => _oidcClient.refreshToken(
        clientId: _config.clientId,
        redirectUrl: _config.redirectUri,
        discoveryUrl: _config.discoveryUrl,
        refreshToken: current.refreshToken!,
        scopes: _config.scopes,
      ),
    );
    if (generation != _sessionGeneration) {
      return null;
    }
    // A compare-and-set: written only over the session this refresh started
    // from. The other isolate may have signed out, signed somebody else in
    // or refreshed meanwhile; then what is stored wins and this is dropped.
    final stored = await _readShared();
    if (generation != _sessionGeneration) {
      return null;
    }
    if (stored == null) {
      // Signed out in the app while this was under way: not written back.
      _cachedSession = null;
      return null;
    }
    if (stored.refreshToken != current.refreshToken) {
      _cachedSession = stored;
      return stored.isAccessTokenValid(_now(), _expiryLeeway)
          ? stored.accessToken
          : null;
    }
    final updated = await _saveTokenResult(
      result,
      previous: current,
      // Marked meanwhile (deleting the account) or not, the store knows.
      deletionPending: stored.deletionPending,
      expectedGeneration: generation,
    );
    return updated?.accessToken;
  }

  Future<StoredAuthSession?> _saveTokenResult(
    OidcTokenResult result, {
    StoredAuthSession? previous,
    bool? deletionPending,
    int? expectedGeneration,
  }) async {
    if (expectedGeneration != null &&
        expectedGeneration != _sessionGeneration) {
      return null;
    }
    final accessToken = result.accessToken;
    if (accessToken == null || accessToken.isEmpty) {
      throw const AuthException(
        'No se ha recibido un token de acceso válido. Inténtalo de nuevo.',
      );
    }

    final session = StoredAuthSession(
      accessToken: accessToken,
      refreshToken: (result.refreshToken != null &&
              result.refreshToken!.isNotEmpty)
          ? result.refreshToken
          : previous?.refreshToken,
      idToken: (result.idToken != null && result.idToken!.isNotEmpty)
          ? result.idToken
          : previous?.idToken,
      expiresAtUtc: result.accessTokenExpirationDateTime?.toUtc(),
      deletionPending: deletionPending ?? previous?.deletionPending ?? false,
    );
    if (expectedGeneration == null) {
      _sessionGeneration++;
    }
    final writeGeneration = _sessionGeneration;
    await _tokenStorage.write(session);
    if ((expectedGeneration != null &&
            expectedGeneration != _sessionGeneration) ||
        writeGeneration != _sessionGeneration) {
      if (_cachedSession == null) {
        await _tokenStorage.clear();
      }
      return null;
    }
    _cachedSession = session;
    _loaded = true;
    return session;
  }
}

final oidcClientProvider = Provider<OidcClient>((ref) {
  return const FlutterAppAuthOidcClient();
});

final tokenStorageProvider = Provider<TokenStorage>((ref) {
  return const SecureTokenStorage();
});
