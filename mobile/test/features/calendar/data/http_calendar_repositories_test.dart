import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/features/calendar/data/event_dtos.dart';
import 'package:peary/features/calendar/data/events_repository.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';
import 'package:peary/features/calendar/data/shifts_repository.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/tasks/data/tasks_repository.dart';

class _Request {
  _Request(this.method, this.path, this.query, this.data);
  final String method;
  final String path;
  final Map<String, dynamic> query;
  final Object? data;
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<_Request> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(
      _Request(
        options.method,
        options.path,
        Map<String, dynamic>.from(options.queryParameters),
        options.data,
      ),
    );
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, {int status = 200}) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

ResponseBody _noContent() => ResponseBody.fromString('', 204);

ApiClient _client(_Adapter adapter) => ApiClient(
      createDio(
        baseUrl: 'http://localhost:5080',
        authenticator: FakeAuthenticator(accessToken: 'token-123'),
        httpClientAdapter: adapter,
      ),
    );

const _shiftType = {
  'shiftTypeId': '2b3c4d5e-6f7a-4b8c-9d0e-1f2a3b4c5d6e',
  'name': 'Mañana',
  'code': 'M',
  'color': '#F4A261',
  'startTime': '07:00',
  'endTime': '15:00',
};

const _event = {
  'eventId': '5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a8b',
  'title': 'Tutoría de Pablo',
  'notes': null,
  'location': 'Colegio',
  'startDate': '2026-12-03',
  'startTime': '17:00',
  'endDate': '2026-12-03',
  'endTime': '17:45',
  'participants': <dynamic>[],
  'reminderMinutesBefore': null,
  'createdBy': {'userId': '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c', 'name': null},
  'createdAt': '2026-11-29T18:10:00Z',
  'updatedAt': '2026-11-29T18:10:00Z',
};

void main() {
  group('HttpShiftsRepository', () {
    test('lists, creates, changes and deletes shift types', () async {
      final adapter = _Adapter((options) {
        if (options.method == 'DELETE') return _noContent();
        if (options.method == 'GET') {
          return _json({
            'items': [_shiftType],
          });
        }
        return _json(_shiftType, status: options.method == 'POST' ? 201 : 200);
      });
      final repo = HttpShiftsRepository(_client(adapter));

      expect((await repo.listShiftTypes()).single.code, 'M');
      await repo.createShiftType(
        const CreateShiftTypeRequest(name: 'Mañana', code: 'M', color: '#F4A261'),
      );
      await repo.updateShiftType(
        'id-1',
        const UpdateShiftTypeRequest(name: 'Temprano'),
      );
      await repo.deleteShiftType('id-1');

      expect(
        adapter.requests.map((r) => '${r.method} ${r.path}'),
        [
          'GET /api/me/shift-types',
          'POST /api/me/shift-types',
          'PATCH /api/me/shift-types/id-1',
          'DELETE /api/me/shift-types/id-1',
        ],
      );
      expect(adapter.requests[2].data, {'name': 'Temprano'});
    });

    test('reads my shifts with from and to, paints with explicit null',
        () async {
      final adapter = _Adapter((options) {
        if (options.method == 'PUT') return _noContent();
        return _json({
          'items': [
            {'date': '2026-12-01', 'shiftTypeId': 'm'},
          ],
        });
      });
      final repo = HttpShiftsRepository(_client(adapter));

      final shifts =
          await repo.listMyShifts(from: '2026-11-30', to: '2027-01-10');
      expect(shifts.single.date, '2026-12-01');
      await repo.paintShifts(const [
        ShiftDay(date: '2026-12-03', shiftTypeId: 'm'),
        ShiftDay(date: '2026-12-04', shiftTypeId: null),
      ]);

      expect(adapter.requests.first.path, '/api/me/shifts');
      expect(adapter.requests.first.query,
          {'from': '2026-11-30', 'to': '2027-01-10'});
      expect(adapter.requests.last.method, 'PUT');
      expect(adapter.requests.last.data, {
        'days': [
          {'date': '2026-12-03', 'shiftTypeId': 'm'},
          {'date': '2026-12-04', 'shiftTypeId': null},
        ],
      });
    });

    test("reads the group's shifts", () async {
      final adapter = _Adapter((_) => _json({'members': <dynamic>[]}));
      final repo = HttpShiftsRepository(_client(adapter));
      final shifts = await repo.listGroupShifts(
        'g1',
        from: '2026-11-30',
        to: '2027-01-10',
      );
      expect(shifts.members, isEmpty);
      expect(adapter.requests.single.path, '/api/groups/g1/shifts');
    });

    test('surfaces the 409 on the 21st type with its Spanish detail', () async {
      const detail = 'Ya tienes 20 tipos de turno, el máximo.';
      final adapter = _Adapter(
        (_) => _json(
          {'title': 'Conflict', 'status': 409, 'detail': detail},
          status: 409,
        ),
      );
      final repo = HttpShiftsRepository(_client(adapter));
      await expectLater(
        repo.createShiftType(
          const CreateShiftTypeRequest(name: 'X', code: 'X', color: '#F4A261'),
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.detail, 'detail', detail),
        ),
      );
    });
  });

  group('HttpEventsRepository', () {
    test('lists, reads, creates, changes and deletes events', () async {
      final adapter = _Adapter((options) {
        if (options.method == 'DELETE') return _noContent();
        if (options.method == 'GET' && options.path.endsWith('/events')) {
          return _json({
            'items': [_event],
          });
        }
        return _json(_event);
      });
      final repo = HttpEventsRepository(_client(adapter));

      final events =
          await repo.listEvents('g1', from: '2026-11-30', to: '2027-01-10');
      expect(events.single.title, 'Tutoría de Pablo');
      await repo.getEvent('g1', 'e1');
      await repo.createEvent(
        'g1',
        const CreateEventRequest(
          title: 'Cena',
          startDate: '2026-12-24',
          endDate: '2026-12-24',
        ),
      );
      await repo.updateEvent(
        'g1',
        'e1',
        const UpdateEventRequest(title: 'Cena de Nochebuena'),
      );
      await repo.deleteEvent('g1', 'e1');

      expect(adapter.requests.map((r) => '${r.method} ${r.path}'), [
        'GET /api/groups/g1/events',
        'GET /api/groups/g1/events/e1',
        'POST /api/groups/g1/events',
        'PATCH /api/groups/g1/events/e1',
        'DELETE /api/groups/g1/events/e1',
      ]);
      expect(adapter.requests.first.query,
          {'from': '2026-11-30', 'to': '2027-01-10'});
      expect(adapter.requests[3].data, {'title': 'Cena de Nochebuena'});
    });
  });

  group('tasks in a range', () {
    test('asks for status=all with from, to and the cursor', () async {
      final adapter =
          _Adapter((_) => _json({'items': <dynamic>[], 'nextCursor': null}));
      final repo = HttpTasksRepository(_client(adapter));
      await repo.listTasksInRange(
        'g1',
        from: '2026-11-30',
        to: '2027-01-10',
        cursor: 'abc',
      );
      expect(adapter.requests.single.path, '/api/groups/g1/tasks');
      expect(adapter.requests.single.query, {
        'status': 'all',
        'from': '2026-11-30',
        'to': '2027-01-10',
        'limit': 100,
        'cursor': 'abc',
      });
    });
  });

  group('membership', () {
    test('patches my sharesShifts in the group', () async {
      final adapter = _Adapter(
        (_) => _json({
          'groupId': 'g1',
          'name': 'Casa',
          'timeZone': 'Europe/Madrid',
          'myRole': 'admin',
          'members': <dynamic>[],
          'createdAt': '2026-11-25T17:46:00Z',
        }),
      );
      final repo = HttpGroupsRepository(_client(adapter));
      await repo.updateMembership(
        'g1',
        const UpdateMembershipRequest(sharesShifts: true),
      );
      expect(adapter.requests.single.method, 'PATCH');
      expect(adapter.requests.single.path, '/api/groups/g1/membership');
      expect(adapter.requests.single.data, {'sharesShifts': true});
    });
  });
}
