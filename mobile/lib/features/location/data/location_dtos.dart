import 'package:json_annotation/json_annotation.dart';

part 'location_dtos.g.dart';

/// One reading of where the phone is, as `PUT /api/me/location` takes it
/// (docs/api.md, "My location (v0.4)").
class MyLocationRequest {
  const MyLocationRequest({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.capturedAt,
  });

  final double latitude;
  final double longitude;

  /// Metres: the radius the phone reports.
  final double accuracy;

  /// When the phone got the fix.
  final DateTime capturedAt;

  Map<String, dynamic> toJson() => {
        'latitude': latitude,
        'longitude': longitude,
        'accuracy': accuracy,
        'capturedAt': capturedAt.toUtc().toIso8601String(),
      };
}

/// The answer to `PUT /api/me/location`.
@JsonSerializable()
class MyLocationResponse {
  const MyLocationResponse({required this.sharing});

  factory MyLocationResponse.fromJson(Map<String, dynamic> json) =>
      _$MyLocationResponseFromJson(json);

  /// `false`: the user shares with no group, nothing was stored, and the
  /// background task must stop.
  final bool sharing;

  Map<String, dynamic> toJson() => _$MyLocationResponseToJson(this);
}

/// A member's last position in `GET /api/groups/{groupId}/locations`.
@JsonSerializable()
class MemberLocation {
  const MemberLocation({
    required this.userId,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.capturedAt,
  });

  factory MemberLocation.fromJson(Map<String, dynamic> json) =>
      _$MemberLocationFromJson(json);

  final String userId;
  final String? name;
  final double latitude;
  final double longitude;
  final double accuracy;
  final DateTime capturedAt;

  String get displayName {
    final trimmed = name?.trim();
    return trimmed == null || trimmed.isEmpty ? 'Sin nombre' : trimmed;
  }

  Map<String, dynamic> toJson() => _$MemberLocationToJson(this);
}

@JsonSerializable()
class GroupLocations {
  const GroupLocations({required this.members});

  factory GroupLocations.fromJson(Map<String, dynamic> json) =>
      _$GroupLocationsFromJson(json);

  /// In the order of the group object.
  final List<MemberLocation> members;

  Map<String, dynamic> toJson() => _$GroupLocationsToJson(this);
}

/// `GET /api/maps/attribution`: what the map must show in a corner.
@JsonSerializable()
class MapAttribution {
  const MapAttribution({required this.copyrights});

  factory MapAttribution.fromJson(Map<String, dynamic> json) =>
      _$MapAttributionFromJson(json);

  final List<String> copyrights;

  /// Joined, as the contract asks.
  String get text => copyrights.join(' ');

  Map<String, dynamic> toJson() => _$MapAttributionToJson(this);
}
