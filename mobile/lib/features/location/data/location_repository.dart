import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/config.dart';
import '../../../core/demo/demo_store.dart';
import 'location_dtos.dart';

/// My position and the group's (docs/api.md, "My location (v0.4)", "The
/// group's locations" and "Ask for fresh locations").
abstract interface class LocationRepository {
  /// `PUT /api/me/location`. Returns `sharing`: `false` means the user shares
  /// with no group and nothing was stored.
  Future<bool> sendMyLocation(MyLocationRequest request);

  /// `DELETE /api/me/location`, when signing out. It never refreshes the
  /// token: it is sent while the session is ending.
  Future<void> deleteMyLocation();

  Future<GroupLocations> getGroupLocations(String groupId);

  /// Asks the members' phones for a fresh position (`202`, no body).
  Future<void> requestFreshLocations(String groupId);
}

/// The base map through the API (docs/api.md, "Maps (v0.4)").
abstract interface class MapsRepository {
  /// `null` when there is no tile server (demo mode): the map has no
  /// background, only the members.
  bool get hasTiles;

  Future<Uint8List> getTile(int z, int x, int y);

  /// [bounds] is west, south, east, north.
  Future<MapAttribution> getAttribution({
    required int zoom,
    required ({double west, double south, double east, double north}) bounds,
  });
}

class HttpLocationRepository implements LocationRepository {
  const HttpLocationRepository(this._client);

  final ApiClient _client;

  @override
  Future<bool> sendMyLocation(MyLocationRequest request) async {
    final json = await _client.putJson(
      '/api/me/location',
      data: request.toJson(),
    );
    return MyLocationResponse.fromJson(json).sharing;
  }

  @override
  Future<void> deleteMyLocation() =>
      _client.deleteNoContent('/api/me/location', bestEffortAuth: true);

  @override
  Future<GroupLocations> getGroupLocations(String groupId) async {
    final json = await _client.getJson('/api/groups/$groupId/locations');
    return GroupLocations.fromJson(json);
  }

  @override
  Future<void> requestFreshLocations(String groupId) =>
      _client.postNoContent('/api/groups/$groupId/locations/refresh');
}

class HttpMapsRepository implements MapsRepository {
  const HttpMapsRepository(this._client);

  final ApiClient _client;

  @override
  bool get hasTiles => true;

  /// Through [ApiClient], so the token is added where every other request
  /// gets it.
  @override
  Future<Uint8List> getTile(int z, int x, int y) =>
      _client.getBytes('/api/maps/tiles/$z/$x/$y');

  @override
  Future<MapAttribution> getAttribution({
    required int zoom,
    required ({double west, double south, double east, double north}) bounds,
  }) async {
    String f(double value) => value.toStringAsFixed(4);
    final json = await _client.getJson(
      '/api/maps/attribution',
      queryParameters: {
        'zoom': zoom,
        'bounds': [bounds.west, bounds.south, bounds.east, bounds.north]
            .map(f)
            .join(','),
      },
    );
    return MapAttribution.fromJson(json);
  }
}

class DemoLocationRepository implements LocationRepository {
  const DemoLocationRepository(this._store);

  final DemoStore _store;

  @override
  Future<bool> sendMyLocation(MyLocationRequest request) async =>
      _store.putMyLocation(request);

  @override
  Future<void> deleteMyLocation() async => _store.deleteMyLocation();

  @override
  Future<GroupLocations> getGroupLocations(String groupId) async =>
      _store.getGroupLocations(groupId);

  @override
  Future<void> requestFreshLocations(String groupId) async =>
      _store.refreshGroupLocations(groupId);
}

/// Demo mode has no tile server: the members show over a plain background.
class DemoMapsRepository implements MapsRepository {
  const DemoMapsRepository();

  @override
  bool get hasTiles => false;

  @override
  Future<Uint8List> getTile(int z, int x, int y) =>
      throw UnsupportedError('No tiles in demo mode');

  @override
  Future<MapAttribution> getAttribution({
    required int zoom,
    required ({double west, double south, double east, double north}) bounds,
  }) async =>
      const MapAttribution(copyrights: []);
}

final locationRepositoryProvider = Provider<LocationRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.demoMode) {
    return DemoLocationRepository(ref.watch(demoStoreProvider));
  }
  return HttpLocationRepository(ref.watch(apiClientProvider));
});

final mapsRepositoryProvider = Provider<MapsRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.demoMode) return const DemoMapsRepository();
  return HttpMapsRepository(ref.watch(apiClientProvider));
});
