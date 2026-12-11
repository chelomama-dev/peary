import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_client.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/location/data/location_dtos.dart';
import 'package:peary/features/location/data/location_repository.dart';
import 'package:peary/features/me/data/me_dtos.dart';

class _Request {
  _Request(this.options);
  final RequestOptions options;
  String get method => options.method;
  String get path => options.path;
  Object? get data => options.data;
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
    requests.add(_Request(options));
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

ApiClient _client(_Adapter adapter) => ApiClient(
  createDio(
    baseUrl: 'http://localhost:5080',
    authenticator: FakeAuthenticator(accessToken: 'token-123'),
    httpClientAdapter: adapter,
  ),
);

/// The examples of docs/api.md, "The group's locations (v0.4)".
const _locationsExample = {
  'members': [
    {
      'userId': '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c',
      'name': 'Roberto',
      'latitude': 40.4168,
      'longitude': -3.7038,
      'accuracy': 18.5,
      'capturedAt': '2026-12-11T17:46:00Z',
    },
    {
      'userId': '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d',
      'name': 'Lucía',
      'latitude': 40.4531,
      'longitude': -3.6883,
      'accuracy': 65,
      'capturedAt': '2026-12-11T17:21:00Z',
    },
  ],
};

void main() {
  group('location DTOs', () {
    test('read the group locations example, integer accuracy included', () {
      final locations = GroupLocations.fromJson(_locationsExample);
      expect(locations.members, hasLength(2));
      final lucia = locations.members[1];
      expect(lucia.userId, '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d');
      expect(lucia.displayName, 'Lucía');
      expect(lucia.latitude, 40.4531);
      expect(lucia.longitude, -3.6883);
      expect(lucia.accuracy, 65.0);
      expect(lucia.capturedAt, DateTime.utc(2026, 12, 11, 17, 21));
    });

    test('a member with no name shows "Sin nombre"', () {
      final member = MemberLocation.fromJson({
        ..._locationsExample['members']!.first,
        'name': null,
      });
      expect(member.displayName, 'Sin nombre');
    });

    test('the PUT body has the four fields, capturedAt in UTC', () {
      final request = MyLocationRequest(
        latitude: 40.4168,
        longitude: -3.7038,
        accuracy: 18.5,
        capturedAt: DateTime.utc(2026, 12, 11, 17, 46),
      );
      final json = request.toJson();
      expect(json.keys, {'latitude', 'longitude', 'accuracy', 'capturedAt'});
      expect(json['latitude'], 40.4168);
      expect(json['accuracy'], 18.5);
      expect(json['capturedAt'], endsWith('Z'));
      expect(
        DateTime.parse(json['capturedAt'] as String),
        DateTime.utc(2026, 12, 11, 17, 46),
      );
    });

    test('the attribution joins its copyrights', () {
      final attribution = MapAttribution.fromJson({
        'copyrights': ['© 2026 TomTom', '© 2026 Microsoft Corporation'],
      });
      expect(attribution.text, '© 2026 TomTom © 2026 Microsoft Corporation');
    });

    test('sharesLocation is read from /api/me groups, false when missing', () {
      final group = GroupSummary.fromJson({
        'groupId': '0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e',
        'name': 'Casa',
        'role': 'admin',
        'memberCount': 4,
        'sharesLocation': true,
      });
      expect(group.sharesLocation, isTrue);
      final older = GroupSummary.fromJson({
        'groupId': '0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e',
        'name': 'Casa',
        'role': 'admin',
        'memberCount': 4,
      });
      expect(older.sharesLocation, isFalse);
    });

    test('sharesLocation is read from the group members', () {
      final member = GroupMember.fromJson({
        'userId': '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d',
        'name': 'Lucía',
        'email': 'lucia@example.com',
        'role': 'member',
        'sharesShifts': true,
        'sharesLocation': true,
        'joinedAt': '2026-11-26T09:12:00Z',
      });
      expect(member.sharesLocation, isTrue);
      expect(member.copyWith(sharesShifts: false).sharesLocation, isTrue);
    });

    test('the membership PATCH sends only what changes', () {
      expect(const UpdateMembershipRequest(sharesLocation: true).toJson(), {
        'sharesLocation': true,
      });
      expect(const UpdateMembershipRequest(sharesShifts: false).toJson(), {
        'sharesShifts': false,
      });
      expect(
        const UpdateMembershipRequest(
          sharesShifts: true,
          sharesLocation: true,
        ).toJson(),
        {'sharesShifts': true, 'sharesLocation': true},
      );
    });
  });

  group('HttpLocationRepository', () {
    test('PUTs my location and reads sharing', () async {
      final adapter = _Adapter((_) => _json({'sharing': false}));
      final sharing = await HttpLocationRepository(_client(adapter))
          .sendMyLocation(
            MyLocationRequest(
              latitude: 40.4168,
              longitude: -3.7038,
              accuracy: 18.5,
              capturedAt: DateTime.utc(2026, 12, 11, 17, 46),
            ),
          );
      expect(sharing, isFalse);
      final request = adapter.requests.single;
      expect(request.method, 'PUT');
      expect(request.path, '/api/me/location');
      expect((request.data! as Map)['longitude'], -3.7038);
      expect(request.options.headers['Authorization'], 'Bearer token-123');
    });

    test('DELETEs my location', () async {
      final adapter = _Adapter((_) => ResponseBody.fromString('', 204));
      await HttpLocationRepository(_client(adapter)).deleteMyLocation();
      expect(adapter.requests.single.method, 'DELETE');
      expect(adapter.requests.single.path, '/api/me/location');
    });

    test('GETs the group locations and POSTs the refresh', () async {
      final adapter = _Adapter(
        (options) => options.method == 'POST'
            ? ResponseBody.fromString('', 202)
            : _json(_locationsExample),
      );
      final repository = HttpLocationRepository(_client(adapter));
      final locations = await repository.getGroupLocations('g1');
      await repository.requestFreshLocations('g1');
      expect(locations.members.first.displayName, 'Roberto');
      expect(adapter.requests.map((r) => '${r.method} ${r.path}'), [
        'GET /api/groups/g1/locations',
        'POST /api/groups/g1/locations/refresh',
      ]);
    });

    test('PATCHes sharesLocation in my membership', () async {
      final adapter = _Adapter(
        (_) => _json({
          'groupId': 'g1',
          'name': 'Casa',
          'timeZone': 'Europe/Madrid',
          'myRole': 'admin',
          'members': [
            {
              'userId': 'u1',
              'name': 'Roberto',
              'email': 'roberto@example.com',
              'role': 'admin',
              'sharesShifts': false,
              'sharesLocation': true,
              'joinedAt': '2026-11-25T17:46:00Z',
            },
          ],
          'createdAt': '2026-11-25T17:46:00Z',
        }),
      );
      final group = await HttpGroupsRepository(_client(adapter))
          .updateMembership(
            'g1',
            const UpdateMembershipRequest(sharesLocation: true),
          );
      expect(group.members.single.sharesLocation, isTrue);
      expect(adapter.requests.single.path, '/api/groups/g1/membership');
      expect(adapter.requests.single.data, {'sharesLocation': true});
    });
  });

  group('HttpMapsRepository', () {
    test(
      'gets tiles as bytes through the API client, with the token',
      () async {
        final adapter = _Adapter(
          (_) => ResponseBody.fromBytes(
            [1, 2, 3],
            200,
            headers: {
              Headers.contentTypeHeader: ['image/png'],
            },
          ),
        );
        final bytes = await HttpMapsRepository(_client(adapter))
            .getTile(12, 2005, 1544);
        expect(bytes, [1, 2, 3]);
        final request = adapter.requests.single;
        expect(request.path, '/api/maps/tiles/12/2005/1544');
        expect(request.options.headers['Authorization'], 'Bearer token-123');
      },
    );

    test('asks for the attribution with zoom and bounds', () async {
      final adapter = _Adapter(
        (_) => _json({
          'copyrights': ['© 2026 TomTom', '© 2026 Microsoft Corporation'],
        }),
      );
      final attribution = await HttpMapsRepository(_client(adapter))
          .getAttribution(
            zoom: 12,
            bounds: (west: -3.8, south: 40.35, east: -3.6, north: 40.5),
          );
      expect(attribution.copyrights, hasLength(2));
      final request = adapter.requests.single;
      expect(request.path, '/api/maps/attribution');
      expect(request.options.queryParameters, {
        'zoom': 12,
        'bounds': '-3.8000,40.3500,-3.6000,40.5000',
      });
    });
  });

  group('DemoLocationRepository', () {
    late DemoStore store;
    late DemoLocationRepository repository;
    final now = DateTime.utc(2026, 12, 11, 18);
    MyLocationRequest fix(DateTime at) => MyLocationRequest(
      latitude: 40.4168,
      longitude: -3.7038,
      accuracy: 18.5,
      capturedAt: at,
    );

    setUp(() {
      store = DemoStore(now: now);
      repository = DemoLocationRepository(store);
    });

    test('shows the members who share, in the group order', () async {
      final locations = await repository.getGroupLocations(
        DemoStore.casaGroupId,
      );
      expect(locations.members.map((m) => m.userId), [
        DemoStore.luciaUserId,
        DemoStore.pabloUserId,
      ]);
    });

    test('stores nothing while I share with no group', () async {
      expect(await repository.sendMyLocation(fix(now)), isFalse);
      final locations = await repository.getGroupLocations(
        DemoStore.casaGroupId,
      );
      expect(
        locations.members.map((m) => m.userId),
        isNot(contains(DemoStore.currentUserId)),
      );
    });

    test('stores my position once I share, never an older one', () async {
      store.updateMembership(
        DemoStore.casaGroupId,
        const UpdateMembershipRequest(sharesLocation: true),
      );
      expect(store.getMe().sharesLocationAnywhere, isTrue);
      expect(await repository.sendMyLocation(fix(now)), isTrue);
      expect(
        await repository.sendMyLocation(
          fix(now.subtract(const Duration(minutes: 5))),
        ),
        isTrue,
      );
      final mine = (await repository.getGroupLocations(DemoStore.casaGroupId))
          .members
          .firstWhere((m) => m.userId == DemoStore.currentUserId);
      expect(mine.capturedAt, now);
    });

    test('turning sharing off in the last group deletes my position', () async {
      store.updateMembership(
        DemoStore.casaGroupId,
        const UpdateMembershipRequest(sharesLocation: true),
      );
      await repository.sendMyLocation(fix(now));
      store.updateMembership(
        DemoStore.casaGroupId,
        const UpdateMembershipRequest(sharesLocation: false),
      );
      store.updateMembership(
        DemoStore.casaGroupId,
        const UpdateMembershipRequest(sharesLocation: true),
      );
      final ids = (await repository.getGroupLocations(DemoStore.casaGroupId))
          .members
          .map((m) => m.userId);
      expect(ids, isNot(contains(DemoStore.currentUserId)));
    });

    test('changing my shifts setting keeps my location setting', () async {
      store.updateMembership(
        DemoStore.casaGroupId,
        const UpdateMembershipRequest(sharesLocation: true),
      );
      store.updateMembership(
        DemoStore.casaGroupId,
        const UpdateMembershipRequest(sharesShifts: true),
      );
      expect(store.getMe().sharesLocationAnywhere, isTrue);
    });

    test('a refresh brings a fresh position for Lucía', () async {
      await repository.requestFreshLocations(DemoStore.casaGroupId);
      final lucia = (await repository.getGroupLocations(DemoStore.casaGroupId))
          .members
          .first;
      expect(lucia.capturedAt, now);
    });
  });
}
