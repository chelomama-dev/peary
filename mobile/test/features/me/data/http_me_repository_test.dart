import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/features/me/data/me_repository.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.statusCode);

  final int statusCode;
  final requests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add('${options.method} ${options.path}');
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
  (HttpMeRepository, _Adapter) build(int statusCode) {
    final adapter = _Adapter(statusCode);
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
}
