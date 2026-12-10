import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';
import 'package:peary/features/errands/data/errands_repository.dart';
import 'package:peary/core/models/patch_field.dart';

class _RecordedRequest {
  const _RecordedRequest({
    required this.method,
    required this.path,
    required this.queryParameters,
    required this.data,
  });

  final String method;
  final String path;
  final Map<String, dynamic> queryParameters;
  final Object? data;
}

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this._handler);

  final ResponseBody Function(RequestOptions options) _handler;
  final List<_RecordedRequest> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(
      _RecordedRequest(
        method: options.method,
        path: options.path,
        queryParameters: Map<String, dynamic>.from(options.queryParameters),
        data: options.data,
      ),
    );
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Map<String, dynamic> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

Map<String, dynamic> _errandJson({
  String errandId = _errandId,
  String status = 'open',
  String date = '2026-11-28',
}) => {
  'errandId': errandId,
  'title': 'Dentista de Pablo',
  'category': 'health',
  'notes': null,
  'assignee': null,
  'date': date,
  'startTime': '17:30',
  'endTime': null,
  'location': null,
  'recurrence': 'weekly',
  'reminder': 'hour1',
  'attachmentCount': 0,
  'status': status,
  'completedAt': status == 'done' ? '2026-11-28T18:00:00Z' : null,
  'completedBy': null,
  'createdBy': null,
  'createdAt': '2026-11-25T18:10:00Z',
  'updatedAt': '2026-11-25T18:10:00Z',
};

const _groupId = '0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e';
const _errandId = '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d';
const _errandsPath = '/api/groups/$_groupId/errands';

HttpErrandsRepository _buildRepo(_FakeHttpAdapter adapter) {
  final dio = createDio(
    baseUrl: 'http://localhost:5080',
    authenticator: FakeAuthenticator(accessToken: 'token-123'),
    httpClientAdapter: adapter,
  );
  return HttpErrandsRepository(ApiClient(dio));
}

void main() {
  _FakeHttpAdapter empty() => _FakeHttpAdapter(
    (_) => _jsonResponse({'items': <Object>[], 'nextCursor': null}),
  );

  test('lists the open errands by default', () async {
    final adapter = _FakeHttpAdapter(
      (_) => _jsonResponse({
        'items': [_errandJson()],
        'nextCursor': 'page-2',
      }),
    );

    final page = await _buildRepo(adapter).listErrands(_groupId);

    final request = adapter.requests.single;
    expect(request.method, 'GET');
    expect(request.path, _errandsPath);
    expect(request.queryParameters, {'status': 'open', 'limit': 50});
    expect(page.items.single.errandId, _errandId);
    expect(page.nextCursor, 'page-2');
  });

  test('forwards every filter of the contract', () async {
    final adapter = empty();

    await _buildRepo(adapter).listErrands(
      _groupId,
      status: ErrandStatusFilter.all,
      assignee: 'me',
      category: ErrandCategory.vehicle,
      from: '2026-11-01',
      to: '2026-11-30',
      cursor: 'opaque',
      limit: 100,
    );

    expect(adapter.requests.single.queryParameters, {
      'status': 'all',
      'assignee': 'me',
      'category': 'vehicle',
      'from': '2026-11-01',
      'to': '2026-11-30',
      'cursor': 'opaque',
      'limit': 100,
    });
  });

  test('gets one errand', () async {
    final adapter = _FakeHttpAdapter((_) => _jsonResponse(_errandJson()));

    final errand = await _buildRepo(adapter).getErrand(_groupId, _errandId);

    expect(adapter.requests.single.path, '$_errandsPath/$_errandId');
    expect(errand.title, 'Dentista de Pablo');
  });

  test('creates with a POST of every field', () async {
    final adapter = _FakeHttpAdapter(
      (_) => _jsonResponse(_errandJson(), statusCode: 201),
    );
    const request = CreateErrandRequest(
      title: 'Dentista de Pablo',
      category: ErrandCategory.health,
      date: '2026-11-28',
    );

    await _buildRepo(adapter).createErrand(_groupId, request);

    expect(adapter.requests.single.method, 'POST');
    expect(adapter.requests.single.path, _errandsPath);
    expect(adapter.requests.single.data, request.toJson());
  });

  test('changes with a PATCH of what changed', () async {
    final adapter = _FakeHttpAdapter((_) => _jsonResponse(_errandJson()));

    await _buildRepo(adapter).updateErrand(
      _groupId,
      _errandId,
      const UpdateErrandRequest(location: PatchField.value(null)),
    );

    expect(adapter.requests.single.method, 'PATCH');
    expect(adapter.requests.single.path, '$_errandsPath/$_errandId');
    expect(adapter.requests.single.data, {'location': null});
  });

  test('deletes, completes and reopens', () async {
    final adapter = _FakeHttpAdapter((options) {
      if (options.method == 'DELETE') return ResponseBody.fromString('', 204);
      if (options.path.endsWith('/complete')) {
        return _jsonResponse({
          'completed': _errandJson(status: 'done'),
          'next': _errandJson(errandId: 'next', date: '2026-12-05'),
        });
      }
      return _jsonResponse(_errandJson());
    });
    final repo = _buildRepo(adapter);

    await repo.deleteErrand(_groupId, _errandId);
    final completed = await repo.completeErrand(_groupId, _errandId);
    final reopened = await repo.reopenErrand(_groupId, _errandId);

    expect(
      [for (final r in adapter.requests) '${r.method} ${r.path}'],
      [
        'DELETE $_errandsPath/$_errandId',
        'POST $_errandsPath/$_errandId/complete',
        'POST $_errandsPath/$_errandId/reopen',
      ],
    );
    expect(completed.completed.isDone, isTrue);
    expect(completed.next?.date, '2026-12-05');
    expect(reopened.isDone, isFalse);
  });

  test('keeps the Spanish detail of a 409', () async {
    final adapter = _FakeHttpAdapter(
      (_) => _jsonResponse({
        'status': 409,
        'detail': 'Este recado ya está hecho.',
      }, statusCode: 409),
    );

    await expectLater(
      _buildRepo(adapter).completeErrand(_groupId, _errandId),
      throwsA(
        isA<ApiException>()
            .having((e) => e.isConflict, 'isConflict', isTrue)
            .having(
              userErrorMessage,
              'message',
              'Este recado ya está hecho.',
            ),
      ),
    );
  });
}
