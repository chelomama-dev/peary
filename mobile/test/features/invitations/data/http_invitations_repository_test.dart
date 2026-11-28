import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/features/invitations/data/invitation_dtos.dart';
import 'package:peary/features/invitations/data/invitations_repository.dart';

class _RecordedRequest {
  const _RecordedRequest({
    required this.method,
    required this.path,
    required this.data,
  });

  final String method;
  final String path;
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

Map<String, dynamic> _sampleInvitationJson({
  String invitationId = '9e8d7c6b-5a4f-4e3d-2c1b-0a9f8e7d6c5b',
  String email = 'lucia@example.com',
  String? invitedBy = 'Roberto',
}) {
  return {
    'invitationId': invitationId,
    'email': email,
    'invitedBy': invitedBy,
    'createdAt': '2026-11-25T18:00:00Z',
    'expiresAt': '2026-12-02T18:00:00Z',
  };
}

HttpInvitationsRepository _buildRepo(_FakeHttpAdapter adapter) {
  final dio = createDio(
    baseUrl: 'http://localhost:5080',
    authenticator: FakeAuthenticator(accessToken: 'token-123'),
    httpClientAdapter: adapter,
  );
  return HttpInvitationsRepository(ApiClient(dio));
}

void main() {
  group('HttpInvitationsRepository', () {
    const groupId = '0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e';
    const invitationId = '9e8d7c6b-5a4f-4e3d-2c1b-0a9f8e7d6c5b';

    test('listGroupInvitations sends GET /api/groups/{groupId}/invitations',
        () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse({
          'items': [
            _sampleInvitationJson(),
            _sampleInvitationJson(
              invitationId: 'inv-2',
              email: 'ana@example.com',
              invitedBy: null,
            ),
          ],
        }),
      );
      final repo = _buildRepo(adapter);

      final items = await repo.listGroupInvitations(groupId);

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'GET');
      expect(adapter.requests.first.path, '/api/groups/$groupId/invitations');
      expect(items, hasLength(2));
      expect(items.first.email, 'lucia@example.com');
      expect(items.last.inviterDisplayName, 'Alguien');
    });

    test('createInvitation returns isRenewed=false on 201 Created', () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse(_sampleInvitationJson(), statusCode: 201),
      );
      final repo = _buildRepo(adapter);

      final result = await repo.createInvitation(
        groupId,
        const CreateInvitationRequest(email: 'lucia@example.com'),
      );

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'POST');
      expect(adapter.requests.first.path, '/api/groups/$groupId/invitations');
      expect(adapter.requests.first.data, {'email': 'lucia@example.com'});
      expect(result.isRenewed, isFalse);
      expect(result.invitation.invitationId, invitationId);
      expect(result.invitation.email, 'lucia@example.com');
    });

    test('createInvitation returns isRenewed=true on 200 OK', () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse(_sampleInvitationJson(), statusCode: 200),
      );
      final repo = _buildRepo(adapter);

      final result = await repo.createInvitation(
        groupId,
        const CreateInvitationRequest(email: 'lucia@example.com'),
      );

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'POST');
      expect(adapter.requests.first.path, '/api/groups/$groupId/invitations');
      expect(adapter.requests.first.data, {'email': 'lucia@example.com'});
      expect(result.isRenewed, isTrue);
      expect(result.invitation.email, 'lucia@example.com');
    });

    test('cancelInvitation sends DELETE and handles 204 No Content', () async {
      final adapter = _FakeHttpAdapter(
        (_) => ResponseBody.fromString('', 204),
      );
      final repo = _buildRepo(adapter);

      await repo.cancelInvitation(groupId, invitationId);

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'DELETE');
      expect(
        adapter.requests.first.path,
        '/api/groups/$groupId/invitations/$invitationId',
      );
    });

    test('maps 409 Conflict ProblemDetails into ApiException', () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse(
          {
            'title': 'Conflict',
            'status': 409,
            'detail': 'Esa persona ya es miembro del grupo.',
          },
          statusCode: 409,
        ),
      );
      final repo = _buildRepo(adapter);

      await expectLater(
        repo.createInvitation(
          groupId,
          const CreateInvitationRequest(email: 'lucia@example.com'),
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 409)
              .having(
                (e) => e.detail,
                'detail',
                'Esa persona ya es miembro del grupo.',
              ),
        ),
      );
    });
  });
}
