import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:peary/core/auth/entra_authenticator.dart';
import 'package:peary/core/config.dart';
import 'package:peary/features/attachments/data/attachment_cache.dart';

const casaId = '0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e';
const _userId = '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c';

/// The API, over HTTP, for one user alone in "Casa". It records every request
/// that reaches it, which is what account deletion is about.
class AccountApi implements HttpClientAdapter {
  /// `METHOD /path`, as they arrive.
  final requests = <String>[];

  /// What `DELETE /api/me` answers.
  int deleteStatus = 204;

  /// `DELETE /api/me` reaches the server, but its answer is lost on the way.
  bool loseDeleteAnswer = false;

  /// While set, the next matching requests wait for it before being answered.
  Completer<void>? deleteGate;
  Completer<void>? deviceGate;
  Completer<void>? meGate;

  /// The next `GET /api/me` answers 401, once.
  bool expireNextMe = false;

  /// Requests the app gave up on: the real adapter aborts them.
  int aborted = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    requests.add('${options.method} $path');
    unawaited(cancelFuture?.then((_) => aborted++));
    if (options.method == 'DELETE' && path == '/api/me') {
      await deleteGate?.future;
      if (loseDeleteAnswer) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'Connection reset by peer',
        );
      }
      return _answer(deleteStatus, deleteStatus < 300 ? null : {});
    }
    if (path.startsWith('/api/me/devices/')) {
      await deviceGate?.future;
      return _answer(204, null);
    }
    if (path == '/api/me') {
      final expired = expireNextMe;
      expireNextMe = false;
      await meGate?.future;
      return expired ? _answer(401, {}) : _answer(200, _me);
    }
    if (path == '/api/groups/$casaId') return _answer(200, _casa);
    if (path.endsWith('/tasks')) {
      return _answer(200, {'items': <Object>[], 'nextCursor': null});
    }
    return _answer(200, {'items': <Object>[]});
  }

  ResponseBody _answer(int status, Map<String, dynamic>? body) =>
      ResponseBody.fromString(
        body == null ? '' : jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  static const _me = <String, dynamic>{
    'userId': _userId,
    'name': 'Roberto',
    'email': 'roberto@example.com',
    'groups': [
      {'groupId': casaId, 'name': 'Casa', 'role': 'admin', 'memberCount': 1},
    ],
    'invitations': <Object>[],
  };

  static const _casa = <String, dynamic>{
    'groupId': casaId,
    'name': 'Casa',
    'timeZone': 'Europe/Madrid',
    'myRole': 'admin',
    'createdAt': '2026-11-01T10:00:00Z',
    'members': [
      {
        'userId': _userId,
        'name': 'Roberto',
        'email': 'roberto@example.com',
        'role': 'admin',
        'sharesShifts': false,
        'joinedAt': '2026-11-01T10:00:00Z',
      },
    ],
  };

  @override
  void close({bool force = false}) {}
}

/// There is no cache directory in tests.
class NoAttachmentCache extends AttachmentCache {
  const NoAttachmentCache();

  @override
  Future<void> clear() async {}
}

class MemoryTokenStorage implements TokenStorage {
  MemoryTokenStorage([this.session]);

  StoredAuthSession? session;

  @override
  Future<StoredAuthSession?> read() async => session;

  @override
  Future<StoredAuthSession?> readOrThrow() async => session;

  @override
  Future<void> write(StoredAuthSession value) async => session = value;

  @override
  Future<void> clear() async => session = null;
}

/// Entra's browser side.
class AccountOidc implements OidcClient {
  final endedSessions = <String>[];
  Object? endSessionError;

  /// While set, the browser has not come back from ending the session.
  Completer<void>? endSessionGate;

  @override
  Future<void> endSession({
    required String idTokenHint,
    required String postLogoutRedirectUrl,
    required String discoveryUrl,
  }) async {
    endedSessions.add(idTokenHint);
    await endSessionGate?.future;
    if (endSessionError case final error?) throw error;
  }

  @override
  Future<OidcTokenResult> refreshToken({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required String refreshToken,
    required List<String> scopes,
  }) async => const OidcTokenResult(accessToken: 'access-2');

  @override
  Future<OidcTokenResult> authorizeAndExchangeCode({
    required String clientId,
    required String redirectUrl,
    required String discoveryUrl,
    required List<String> scopes,
  }) async => const OidcTokenResult(
    accessToken: 'access-b',
    refreshToken: 'refresh-b',
    idToken: 'id-b',
  );

  @override
  Future<OidcTokenResult?> resumePendingAuthorization() async => null;
}

/// A signed-in Entra session backed by [storage] and [oidc].
EntraAuthenticator signedInAuthenticator(
  MemoryTokenStorage storage,
  AccountOidc oidc,
) {
  storage.session ??= StoredAuthSession(
    accessToken: 'access-1',
    refreshToken: 'refresh-1',
    idToken: 'id-1',
    expiresAtUtc: DateTime.utc(2100),
  );
  return EntraAuthenticator(
    config: EntraConfig(
      tenantId: 'tenant',
      clientId: 'client',
      apiScope: 'scope',
      redirectUri: 'dev.test://auth',
    ),
    oidcClient: oidc,
    tokenStorage: storage,
  );
}
