import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';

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

Map<String, dynamic> _sampleGroupJson({
  String groupId = '0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e',
  String name = 'Casa',
  String timeZone = 'Europe/Madrid',
  String myRole = 'admin',
}) {
  return {
    'groupId': groupId,
    'name': name,
    'timeZone': timeZone,
    'myRole': myRole,
    'members': [
      {
        'userId': '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c',
        'name': 'Roberto',
        'email': 'roberto@example.com',
        'role': 'admin',
        'joinedAt': '2026-11-25T17:46:00Z',
      },
      {
        'userId': '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d',
        'name': 'Lucía',
        'email': 'lucia@example.com',
        'role': 'member',
        'joinedAt': '2026-11-26T09:12:00Z',
      },
    ],
    'createdAt': '2026-11-25T17:46:00Z',
  };
}

HttpGroupsRepository _buildRepo(_FakeHttpAdapter adapter) {
  final dio = createDio(
    baseUrl: 'http://localhost:5080',
    authenticator: FakeAuthenticator(accessToken: 'token-123'),
    httpClientAdapter: adapter,
  );
  return HttpGroupsRepository(ApiClient(dio));
}

void main() {
  group('HttpGroupsRepository', () {
    const groupId = '0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e';
    const userId = '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d';

    test('getGroup sends GET /api/groups/{groupId} and parses response',
        () async {
      final adapter = _FakeHttpAdapter((_) => _jsonResponse(_sampleGroupJson()));
      final repo = _buildRepo(adapter);

      final group = await repo.getGroup(groupId);

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'GET');
      expect(adapter.requests.first.path, '/api/groups/$groupId');
      expect(group.groupId, groupId);
      expect(group.name, 'Casa');
      expect(group.members, hasLength(2));
    });

    test('getGroup parses a member with null name and null email', () async {
      final json = _sampleGroupJson();
      json['members'] = <Map<String, dynamic>>[
        ...(json['members'] as List<Map<String, dynamic>>),
        {
          'userId': '9d4e5f6a-7b8c-4d9e-8f0a-1b2c3d4e5f6a',
          'name': null,
          'email': null,
          'role': 'member',
          'joinedAt': '2026-11-27T11:00:00Z',
        },
      ];
      final adapter = _FakeHttpAdapter((_) => _jsonResponse(json));
      final repo = _buildRepo(adapter);

      final group = await repo.getGroup(groupId);

      expect(group.members, hasLength(3));
      expect(group.members.last.name, isNull);
      expect(group.members.last.email, isNull);
      expect(group.members.last.displayName, 'Sin nombre');
    });

    test('createGroup sends POST /api/groups with name and timeZone (201)',
        () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse(
          _sampleGroupJson(name: 'Familia', timeZone: 'America/Bogota'),
          statusCode: 201,
        ),
      );
      final repo = _buildRepo(adapter);

      final created = await repo.createGroup(
        const CreateGroupRequest(name: 'Familia', timeZone: 'America/Bogota'),
      );

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'POST');
      expect(adapter.requests.first.path, '/api/groups');
      expect(adapter.requests.first.data, {
        'name': 'Familia',
        'timeZone': 'America/Bogota',
      });
      expect(created.name, 'Familia');
      expect(created.timeZone, 'America/Bogota');
    });

    test('updateGroup sends PATCH /api/groups/{groupId} with changed fields only',
        () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse(_sampleGroupJson(name: 'Hogar')),
      );
      final repo = _buildRepo(adapter);

      final updated = await repo.updateGroup(
        groupId,
        const UpdateGroupRequest(name: 'Hogar'),
      );

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'PATCH');
      expect(adapter.requests.first.path, '/api/groups/$groupId');
      expect(adapter.requests.first.data, {'name': 'Hogar'});
      expect(updated.name, 'Hogar');
    });

    test('updateMemberRole sends PATCH /api/groups/{groupId}/members/{userId}',
        () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse(_sampleGroupJson()),
      );
      final repo = _buildRepo(adapter);

      await repo.updateMemberRole(
        groupId,
        userId,
        const UpdateMemberRoleRequest(role: GroupRole.admin),
      );

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'PATCH');
      expect(
        adapter.requests.first.path,
        '/api/groups/$groupId/members/$userId',
      );
      expect(adapter.requests.first.data, {'role': 'admin'});
    });

    test('removeMember sends DELETE and handles 204 No Content', () async {
      final adapter = _FakeHttpAdapter(
        (_) => ResponseBody.fromString('', 204),
      );
      final repo = _buildRepo(adapter);

      await repo.removeMember(groupId, userId);

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'DELETE');
      expect(
        adapter.requests.first.path,
        '/api/groups/$groupId/members/$userId',
      );
    });

    test('maps 404 and 409 ProblemDetails into ApiException', () async {
      final notFoundAdapter = _FakeHttpAdapter(
        (_) => _jsonResponse(
          {
            'title': 'Not Found',
            'status': 404,
            'detail': 'Group not found.',
          },
          statusCode: 404,
        ),
      );
      final notFoundRepo = _buildRepo(notFoundAdapter);

      await expectLater(
        notFoundRepo.getGroup(groupId),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.isNotFound, 'isNotFound', isTrue),
        ),
      );

      final conflictAdapter = _FakeHttpAdapter(
        (_) => _jsonResponse(
          {
            'title': 'Conflict',
            'status': 409,
            'detail': 'No puedes dejar el grupo sin administradores.',
          },
          statusCode: 409,
        ),
      );
      final conflictRepo = _buildRepo(conflictAdapter);

      await expectLater(
        conflictRepo.removeMember(groupId, userId),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 409)
              .having(
                (e) => e.detail,
                'detail',
                'No puedes dejar el grupo sin administradores.',
              ),
        ),
      );
    });
  });
}
