import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';
import 'package:peary/features/tasks/data/tasks_repository.dart';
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

Map<String, dynamic> _sampleTaskJson({
  String taskId = '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d',
  String title = 'Dentista de Pablo',
  String? notes = 'Llevar la tarjeta sanitaria',
  Map<String, dynamic>? assignee = const {
    'userId': '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d',
    'name': 'Lucía',
  },
  String? dueDate = '2026-11-28',
  String? dueTime = '17:30',
  String recurrence = 'none',
  int? reminderMinutesBefore = 60,
  String status = 'open',
  String? completedAt,
  Map<String, dynamic>? completedBy,
}) {
  return {
    'taskId': taskId,
    'title': title,
    'notes': notes,
    'assignee': assignee,
    'dueDate': dueDate,
    'dueTime': dueTime,
    'recurrence': recurrence,
    'reminderMinutesBefore': reminderMinutesBefore,
    'status': status,
    'completedAt': completedAt,
    'completedBy': completedBy,
    'createdBy': {
      'userId': '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c',
      'name': 'Roberto',
    },
    'createdAt': '2026-11-25T18:10:00Z',
    'updatedAt': '2026-11-25T18:10:00Z',
  };
}

HttpTasksRepository _buildRepo(_FakeHttpAdapter adapter) {
  final dio = createDio(
    baseUrl: 'http://localhost:5080',
    authenticator: FakeAuthenticator(accessToken: 'token-123'),
    httpClientAdapter: adapter,
  );
  return HttpTasksRepository(ApiClient(dio));
}

void main() {
  group('HttpTasksRepository', () {
    const groupId = '0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e';
    const taskId = '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d';
    const userId = '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d';

    test('listTasks sends GET /api/groups/{groupId}/tasks with default query params',
        () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse({
          'items': [_sampleTaskJson()],
          'nextCursor': 'cursor-page-2',
        }),
      );
      final repo = _buildRepo(adapter);

      final page = await repo.listTasks(groupId);

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'GET');
      expect(adapter.requests.first.path, '/api/groups/$groupId/tasks');
      expect(adapter.requests.first.queryParameters, {
        'status': 'open',
        'limit': 50,
      });
      expect(page.items, hasLength(1));
      expect(page.items.first.taskId, taskId);
      expect(page.nextCursor, 'cursor-page-2');
    });

    test('listTasks forwards status, assignee (me / unassigned / userId), cursor and limit',
        () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse({'items': <Object>[], 'nextCursor': null}),
      );
      final repo = _buildRepo(adapter);

      await repo.listTasks(
        groupId,
        status: TaskStatus.done,
        assignee: 'me',
        cursor: 'opaque-1',
        limit: 25,
      );
      await repo.listTasks(groupId, assignee: 'unassigned');
      await repo.listTasks(groupId, assignee: userId);

      expect(adapter.requests, hasLength(3));
      expect(adapter.requests[0].queryParameters, {
        'status': 'done',
        'assignee': 'me',
        'cursor': 'opaque-1',
        'limit': 25,
      });
      expect(adapter.requests[1].queryParameters, {
        'status': 'open',
        'assignee': 'unassigned',
        'limit': 50,
      });
      expect(adapter.requests[2].queryParameters, {
        'status': 'open',
        'assignee': userId,
        'limit': 50,
      });
    });

    test('getTask sends GET /api/groups/{groupId}/tasks/{taskId}', () async {
      final adapter = _FakeHttpAdapter((_) => _jsonResponse(_sampleTaskJson()));
      final repo = _buildRepo(adapter);

      final task = await repo.getTask(groupId, taskId);

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'GET');
      expect(adapter.requests.first.path, '/api/groups/$groupId/tasks/$taskId');
      expect(task.title, 'Dentista de Pablo');
    });

    test('createTask sends POST /api/groups/{groupId}/tasks (201)', () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse(
          _sampleTaskJson(
            title: 'Recoger la secadora',
            notes: null,
            dueDate: '2026-11-26',
            dueTime: null,
            recurrence: 'weekly',
            reminderMinutesBefore: null,
          ),
          statusCode: 201,
        ),
      );
      final repo = _buildRepo(adapter);

      final created = await repo.createTask(
        groupId,
        const CreateTaskRequest(
          title: 'Recoger la secadora',
          notes: null,
          assigneeId: userId,
          dueDate: '2026-11-26',
          dueTime: null,
          recurrence: TaskRecurrence.weekly,
          reminderMinutesBefore: null,
        ),
      );

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'POST');
      expect(adapter.requests.first.path, '/api/groups/$groupId/tasks');
      expect(adapter.requests.first.data, {
        'title': 'Recoger la secadora',
        'notes': null,
        'assigneeId': userId,
        'dueDate': '2026-11-26',
        'dueTime': null,
        'recurrence': 'weekly',
        'reminderMinutesBefore': null,
      });
      expect(created.recurrence, TaskRecurrence.weekly);
    });

    test('updateTask sends PATCH with only changed fields and explicit nulls when clearing',
        () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse(
          _sampleTaskJson(
            title: 'Dentista',
            notes: null,
            assignee: null,
            dueDate: null,
            dueTime: null,
            recurrence: 'none',
            reminderMinutesBefore: null,
          ),
        ),
      );
      final repo = _buildRepo(adapter);

      final updated = await repo.updateTask(
        groupId,
        taskId,
        const UpdateTaskRequest(
          notes: PatchField.value(null),
          assigneeId: PatchField.value(null),
          dueDate: PatchField.value(null),
          dueTime: PatchField.value(null),
          recurrence: PatchField.value(TaskRecurrence.none),
          reminderMinutesBefore: PatchField.value(null),
        ),
      );

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'PATCH');
      expect(adapter.requests.first.path, '/api/groups/$groupId/tasks/$taskId');
      final body = adapter.requests.first.data as Map<String, dynamic>;
      expect(body.containsKey('title'), isFalse);
      expect(body.containsKey('notes'), isTrue);
      expect(body['notes'], isNull);
      expect(body.containsKey('assigneeId'), isTrue);
      expect(body['assigneeId'], isNull);
      expect(body.containsKey('dueDate'), isTrue);
      expect(body['dueDate'], isNull);
      expect(body.containsKey('dueTime'), isTrue);
      expect(body['dueTime'], isNull);
      expect(body['recurrence'], 'none');
      expect(body.containsKey('reminderMinutesBefore'), isTrue);
      expect(body['reminderMinutesBefore'], isNull);
      expect(updated.notes, isNull);
      expect(updated.assignee, isNull);
    });

    test('deleteTask sends DELETE /api/groups/{groupId}/tasks/{taskId} (204)',
        () async {
      final adapter = _FakeHttpAdapter(
        (_) => ResponseBody.fromString('', 204),
      );
      final repo = _buildRepo(adapter);

      await repo.deleteTask(groupId, taskId);

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'DELETE');
      expect(adapter.requests.first.path, '/api/groups/$groupId/tasks/$taskId');
    });

    test('completeTask sends POST /complete and parses completed + next task',
        () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse({
          'completed': _sampleTaskJson(
            recurrence: 'weekly',
            status: 'done',
            completedAt: '2026-11-28T18:00:00Z',
            completedBy: {
              'userId': '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c',
              'name': 'Roberto',
            },
          ),
          'next': _sampleTaskJson(
            taskId: '99999999-8e9f-4a0b-9c1d-2e3f4a5b6c7d',
            dueDate: '2026-12-05',
            recurrence: 'weekly',
            status: 'open',
          ),
        }),
      );
      final repo = _buildRepo(adapter);

      final result = await repo.completeTask(groupId, taskId);

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'POST');
      expect(
        adapter.requests.first.path,
        '/api/groups/$groupId/tasks/$taskId/complete',
      );
      expect(result.completed.isDone, isTrue);
      expect(result.completed.completedBy?.name, 'Roberto');
      expect(result.next, isNotNull);
      expect(result.next!.dueDate, '2026-12-05');
      expect(result.next!.isDone, isFalse);
    });

    test('reopenTask sends POST /reopen and parses reopened task', () async {
      final adapter = _FakeHttpAdapter(
        (_) => _jsonResponse(_sampleTaskJson(status: 'open')),
      );
      final repo = _buildRepo(adapter);

      final reopened = await repo.reopenTask(groupId, taskId);

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'POST');
      expect(
        adapter.requests.first.path,
        '/api/groups/$groupId/tasks/$taskId/reopen',
      );
      expect(reopened.isDone, isFalse);
    });

    test('maps 404 and 409 ProblemDetails (with Spanish detail) into ApiException',
        () async {
      final notFoundAdapter = _FakeHttpAdapter(
        (_) => _jsonResponse(
          {
            'title': 'Not Found',
            'status': 404,
            'detail': 'Task $taskId was not found.',
          },
          statusCode: 404,
        ),
      );
      final notFoundRepo = _buildRepo(notFoundAdapter);

      await expectLater(
        notFoundRepo.getTask(groupId, taskId),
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
            'detail': 'Esta tarea ya está hecha.',
          },
          statusCode: 409,
        ),
      );
      final conflictRepo = _buildRepo(conflictAdapter);

      await expectLater(
        conflictRepo.completeTask(groupId, taskId),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 409)
              .having((e) => e.isConflict, 'isConflict', isTrue)
              .having((e) => e.detail, 'detail', 'Esta tarea ya está hecha.')
              .having(
                (e) => userErrorMessage(e),
                'userErrorMessage',
                'Esta tarea ya está hecha.',
              ),
        ),
      );
    });
  });
}
