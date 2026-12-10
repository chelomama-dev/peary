import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/features/attachments/data/attachments_repository.dart';

const _groupId = '0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e';
const _taskId = '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d';
const _attachmentId = '8c9d0e1f-2a3b-4c5d-8e6f-7a8b9c0d1e2f';
const _base = '/api/groups/$_groupId/errands/$_taskId/attachments';

class _Request {
  _Request(this.options, this.body);

  final RequestOptions options;
  final Uint8List body;

  String get bodyText => latin1.decode(body);
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this._handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) _handler;
  final List<_Request> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = BytesBuilder();
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        body.add(chunk);
      }
    }
    requests.add(_Request(options, body.takeBytes()));
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, {int statusCode = 200}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [
          statusCode < 400
              ? Headers.jsonContentType
              : 'application/problem+json',
        ],
      },
    );

Map<String, dynamic> _attachmentJson() => {
      'attachmentId': _attachmentId,
      'fileName': 'volante-dentista.pdf',
      'contentType': 'application/pdf',
      'sizeBytes': 245760,
      'uploadedBy': {'userId': 'u1', 'name': 'Roberto'},
      'uploadedAt': '2026-12-01T18:10:00Z',
    };

class _TokenAuthenticator extends FakeAuthenticator {
  _TokenAuthenticator() : super(accessToken: 'token-1');

  @override
  Future<String?> getAccessToken({
    bool forceRefresh = false,
    bool allowRefresh = true,
  }) async =>
      forceRefresh ? 'token-2' : 'token-1';
}

(HttpAttachmentsRepository, _Adapter) _repo(
  FutureOr<ResponseBody> Function(RequestOptions) handler, {
  Authenticator? authenticator,
}) {
  final adapter = _Adapter(handler);
  final dio = createDio(
    baseUrl: 'http://localhost:5080',
    authenticator: authenticator ?? _TokenAuthenticator(),
    httpClientAdapter: adapter,
  );
  return (HttpAttachmentsRepository(ApiClient(dio)), adapter);
}

AttachmentFile _file([int length = 3000]) => AttachmentFile(
      fileName: 'foto.jpg',
      contentType: 'image/jpeg',
      bytes: Uint8List.fromList(List.generate(length, (i) => i % 251)),
    );

void main() {
  test('list sends GET and reads the items in order', () async {
    final (repo, adapter) = _repo(
      (_) => _json({
        'items': [_attachmentJson()],
      }),
    );

    final items = await repo.list(_groupId, _taskId);

    expect(items.single.attachmentId, _attachmentId);
    expect(adapter.requests.single.options.method, 'GET');
    expect(adapter.requests.single.options.path, _base);
    expect(
      adapter.requests.single.options.headers['Authorization'],
      'Bearer token-1',
    );
  });

  test('upload sends one multipart file in the field "file"', () async {
    final (repo, adapter) =
        _repo((_) => _json(_attachmentJson(), statusCode: 201));
    final progress = <double>[];

    final created = await repo.upload(
      _groupId,
      _taskId,
      _file(),
      onProgress: progress.add,
    );

    expect(created.attachmentId, _attachmentId);
    final request = adapter.requests.single;
    expect(request.options.method, 'POST');
    expect(request.options.path, _base);
    expect(
      request.options.headers[Headers.contentTypeHeader],
      startsWith('multipart/form-data; boundary='),
    );
    expect(request.options.headers['Authorization'], 'Bearer token-1');
    expect(
      'content-disposition: form-data; name='.allMatches(
        request.bodyText.toLowerCase(),
      ),
      hasLength(1),
    );
    expect(request.bodyText, contains('name="file"; filename="foto.jpg"'));
    expect(request.bodyText.toLowerCase(), contains('content-type: image/jpeg'));
    expect(request.body.length, greaterThan(3000));
    expect(progress, isNotEmpty);
    expect(progress.last, 1.0);
    expect(progress, everyElement(inInclusiveRange(0.0, 1.0)));
  });

  test('upload allows a slow 10 MB body', () async {
    final (repo, adapter) =
        _repo((_) => _json(_attachmentJson(), statusCode: 201));

    await repo.upload(_groupId, _taskId, _file());

    final options = adapter.requests.single.options;
    expect(options.sendTimeout, greaterThanOrEqualTo(const Duration(minutes: 3)));
    expect(
      options.receiveTimeout,
      greaterThanOrEqualTo(const Duration(minutes: 1)),
    );
  });

  test('upload after a 401 sends the whole file again with the new token',
      () async {
    var calls = 0;
    final (repo, adapter) = _repo(
      (_) => ++calls == 1
          ? _json({'status': 401}, statusCode: 401)
          : _json(_attachmentJson(), statusCode: 201),
    );

    final created = await repo.upload(_groupId, _taskId, _file());

    expect(created.attachmentId, _attachmentId);
    expect(adapter.requests, hasLength(2));
    expect(adapter.requests[1].body, adapter.requests[0].body);
    expect(
      adapter.requests[1].options.headers['Authorization'],
      'Bearer token-2',
    );
  });

  test('upload errors keep the status and the Spanish detail', () async {
    for (final (status, detail) in [
      (400, null),
      (413, null),
      (409, 'El recado ya tiene 10 adjuntos.'),
    ]) {
      final (repo, _) = _repo(
        (_) => _json(
          {'status': status, 'detail': ?detail},
          statusCode: status,
        ),
      );

      await expectLater(
        repo.upload(_groupId, _taskId, _file()),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', status)
              .having((e) => e.detail, 'detail', detail),
        ),
      );
    }
  });

  test('a cancelled upload sends nothing', () async {
    final (repo, adapter) =
        _repo((_) => _json(_attachmentJson(), statusCode: 201));
    final token = CancelToken()..cancel();

    await expectLater(
      repo.upload(_groupId, _taskId, _file(), cancelToken: token),
      throwsA(isA<ApiException>()),
    );
    expect(adapter.requests, isEmpty);
  });

  test('cancelling while the token is being read sends nothing', () async {
    final token = CancelToken();
    final access = Completer<String?>();
    final (repo, adapter) = _repo(
      (_) => _json(_attachmentJson(), statusCode: 201),
      authenticator: _PendingAuthenticator(access),
    );

    final upload =
        repo.upload(_groupId, _taskId, _file(), cancelToken: token);
    final failed = expectLater(upload, throwsA(isA<ApiException>()));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    token.cancel();
    // Somebody else signs in before the token arrives.
    access.complete('token-of-another-user');
    await failed;
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(adapter.requests, isEmpty);
  });

  test('a 401 on a cancelled upload is not retried', () async {
    final token = CancelToken();
    final (repo, adapter) = _repo((_) {
      token.cancel();
      return _json({'status': 401}, statusCode: 401);
    });

    await expectLater(
      repo.upload(_groupId, _taskId, _file(), cancelToken: token),
      throwsA(isA<ApiException>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(adapter.requests, hasLength(1));
  });

  test('cancelling while a 401 refreshes the token does not send it again',
      () async {
    final token = CancelToken();
    final refreshed = Completer<String?>();
    final (repo, adapter) = _repo(
      (_) => _json({'status': 401}, statusCode: 401),
      authenticator: _SlowRefreshAuthenticator(refreshed),
    );

    final upload =
        repo.upload(_groupId, _taskId, _file(), cancelToken: token);
    final failed = expectLater(upload, throwsA(isA<ApiException>()));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    token.cancel();
    refreshed.complete('token-of-another-user');
    await failed;
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(adapter.requests, hasLength(1));
  });

  test('download returns the bytes of content, fetched with the token',
      () async {
    final bytes = Uint8List.fromList([37, 80, 68, 70, 0, 255]);
    final (repo, adapter) = _repo(
      (_) => ResponseBody.fromBytes(
        bytes,
        200,
        headers: {
          Headers.contentTypeHeader: ['application/pdf'],
          Headers.contentLengthHeader: ['${bytes.length}'],
        },
      ),
    );
    final progress = <double>[];

    final result = await repo.download(
      _groupId,
      _taskId,
      _attachmentId,
      onProgress: progress.add,
    );

    expect(result, bytes);
    final options = adapter.requests.single.options;
    expect(options.method, 'GET');
    expect(options.path, '$_base/$_attachmentId/content');
    expect(options.headers['Authorization'], 'Bearer token-1');
    expect(options.responseType, ResponseType.bytes);
    expect(
      options.receiveTimeout,
      greaterThanOrEqualTo(const Duration(seconds: 30)),
    );
    expect(progress.last, 1.0);
  });

  test('a download error still reads the ProblemDetails', () async {
    final (repo, _) = _repo(
      (_) => _json(
        {'status': 404, 'detail': 'Attachment was not found.'},
        statusCode: 404,
      ),
    );

    await expectLater(
      repo.download(_groupId, _taskId, _attachmentId),
      throwsA(
        isA<ApiException>()
            .having((e) => e.isNotFound, 'isNotFound', isTrue)
            .having((e) => e.detail, 'detail', 'Attachment was not found.'),
      ),
    );
  });

  test('delete sends DELETE for the attachment', () async {
    final (repo, adapter) =
        _repo((_) => ResponseBody.fromString('', 204));

    await repo.delete(_groupId, _taskId, _attachmentId);

    expect(adapter.requests.single.options.method, 'DELETE');
    expect(adapter.requests.single.options.path, '$_base/$_attachmentId');
  });
}

class _SlowRefreshAuthenticator extends FakeAuthenticator {
  _SlowRefreshAuthenticator(this._refreshed);

  final Completer<String?> _refreshed;

  @override
  Future<String?> getAccessToken({
    bool forceRefresh = false,
    bool allowRefresh = true,
  }) async =>
      forceRefresh ? _refreshed.future : 'token-1';
}

class _PendingAuthenticator extends FakeAuthenticator {
  _PendingAuthenticator(this._token);

  final Completer<String?> _token;

  @override
  Future<String?> getAccessToken({
    bool forceRefresh = false,
    bool allowRefresh = true,
  }) =>
      _token.future;
}
