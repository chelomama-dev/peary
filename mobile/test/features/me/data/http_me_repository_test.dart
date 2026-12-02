import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/features/me/data/me_repository.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.statusCode, {this.failure});

  final int statusCode;

  /// Thrown instead of answering, once the request has been sent.
  final DioExceptionType? failure;
  final requests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add('${options.method} ${options.path}');
    if (failure case final type?) {
      throw DioException(requestOptions: options, type: type);
    }
    return ResponseBody.fromString(
      statusCode == 204 ? '' : jsonEncode({'status': statusCode}),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  (HttpMeRepository, _Adapter) build(
    int statusCode, {
    DioExceptionType? failure,
  }) {
    final adapter = _Adapter(statusCode, failure: failure);
    final dio = createDio(
      baseUrl: 'http://api.test',
      authenticator: FakeAuthenticator(accessToken: 'token-1'),
      httpClientAdapter: adapter,
    );
    return (HttpMeRepository(ApiClient(dio)), adapter);
  }

  test('deleteAccount sends DELETE /api/me', () async {
    final (repository, adapter) = build(204);

    await repository.deleteAccount();

    expect(adapter.requests, ['DELETE /api/me']);
  });

  test('deleteAccount treats a 404 as already deleted', () async {
    final (repository, _) = build(404);

    await expectLater(repository.deleteAccount(), completes);
  });

  test('deleteAccount throws on any other error', () async {
    final (repository, _) = build(500);

    await expectLater(
      repository.deleteAccount(),
      throwsA(
        isA<ApiException>().having((e) => e.statusCode, 'statusCode', 500),
      ),
    );
  });

  test('deleteAccount knows a 5xx deleted nothing', () async {
    final (repository, _) = build(500);

    await expectLater(
      repository.deleteAccount(),
      throwsA(isNot(isA<ApiOutcomeUnknownException>())),
    );
  });

  for (final type in [
    DioExceptionType.connectionError,
    DioExceptionType.sendTimeout,
    DioExceptionType.receiveTimeout,
    DioExceptionType.cancel,
    DioExceptionType.unknown,
  ]) {
    test('deleteAccount does not know the outcome on $type', () async {
      final (repository, _) = build(204, failure: type);

      await expectLater(
        repository.deleteAccount(),
        throwsA(isA<ApiOutcomeUnknownException>()),
      );
    });
  }

  // A gateway may answer these after the API already committed the deletion
  for (final status in [408, 502, 504]) {
    test('deleteAccount does not know the outcome on a $status', () async {
      final (repository, _) = build(status);

      await expectLater(
        repository.deleteAccount(),
        throwsA(isA<ApiOutcomeUnknownException>()),
      );
    });
  }

  test('deleteAccount knows nothing was sent if it had no session', () async {
    final dio = createDio(
      baseUrl: 'http://api.test',
      authenticator: _NoSession(),
      httpClientAdapter: _Adapter(204),
    );
    final repository = HttpMeRepository(ApiClient(dio));

    await expectLater(
      repository.deleteAccount(),
      throwsA(
        allOf(isA<ApiException>(), isNot(isA<ApiOutcomeUnknownException>())),
      ),
    );
  });
}

class _NoSession extends FakeAuthenticator {
  @override
  Future<String?> getAccessToken({
    bool forceRefresh = false,
    bool allowRefresh = true,
  }) async => throw const AuthException('Inicia sesión de nuevo.');
}
