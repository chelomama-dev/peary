part of 'demo_store.dart';

/// The location half of the demo store (v0.4): my last position and the made-up
/// positions of the other members who share theirs.
///
/// Shaped after the examples in `docs/api.md`; the coordinates are invented.
mixin _DemoLocation {
  DateTime get _now;
  GroupDetail getGroup(String groupId);
  Map<String, GroupDetail> get _groups;

  /// What `PUT /api/me/location` stored, while I share with some group.
  MyLocationRequest? _myLocation;

  /// Other users' last positions, by user ID.
  final Map<String, MemberLocation> _otherLocations = {};

  void _seedLocations() {
    final nowUtc = _now.toUtc();
    _otherLocations[DemoStore.luciaUserId] = MemberLocation(
      userId: DemoStore.luciaUserId,
      name: 'Lucía',
      latitude: 40.4531,
      longitude: -3.6883,
      accuracy: 65,
      capturedAt: nowUtc.subtract(const Duration(minutes: 12)),
    );
    // Older than an hour: the map shows it greyed out.
    _otherLocations[DemoStore.pabloUserId] = MemberLocation(
      userId: DemoStore.pabloUserId,
      name: 'Pablo',
      latitude: 40.4005,
      longitude: -3.7105,
      accuracy: 30,
      capturedAt: nowUtc.subtract(const Duration(hours: 2, minutes: 5)),
    );
  }

  bool get _iShareLocationAnywhere => _groups.values.any(
        (group) => group.members.any(
          (m) => m.userId == DemoStore.currentUserId && m.sharesLocation,
        ),
      );

  bool putMyLocation(MyLocationRequest request) {
    if (!_iShareLocationAnywhere) {
      _myLocation = null;
      return false;
    }
    final stored = _myLocation;
    // A late fix never overwrites a newer one.
    if (stored == null || !request.capturedAt.isBefore(stored.capturedAt)) {
      _myLocation = request;
    }
    return true;
  }

  void deleteMyLocation() => _myLocation = null;

  /// Called whenever my memberships change: nothing is kept for somebody who
  /// shares with no group.
  void _forgetMyLocationIfNotShared() {
    if (!_iShareLocationAnywhere) _myLocation = null;
  }

  GroupLocations getGroupLocations(String groupId) {
    final group = getGroup(groupId);
    final cutoff = _now.toUtc().subtract(const Duration(hours: 24));
    final members = <MemberLocation>[];
    for (final member in group.members) {
      if (!member.sharesLocation) continue;
      final MemberLocation? location;
      if (member.userId == DemoStore.currentUserId) {
        final mine = _myLocation;
        location = mine == null
            ? null
            : MemberLocation(
                userId: member.userId,
                name: member.name,
                latitude: mine.latitude,
                longitude: mine.longitude,
                accuracy: mine.accuracy,
                capturedAt: mine.capturedAt.toUtc(),
              );
      } else {
        location = _otherLocations[member.userId];
      }
      if (location == null || location.capturedAt.isBefore(cutoff)) continue;
      members.add(location);
    }
    return GroupLocations(members: members);
  }

  /// Lucía's phone answers the push at once; Pablo's never does.
  void refreshGroupLocations(String groupId) {
    getGroup(groupId);
    final lucia = _otherLocations[DemoStore.luciaUserId];
    if (lucia == null) return;
    _otherLocations[DemoStore.luciaUserId] = MemberLocation(
      userId: lucia.userId,
      name: lucia.name,
      latitude: lucia.latitude,
      longitude: lucia.longitude,
      accuracy: lucia.accuracy,
      capturedAt: _now.toUtc(),
    );
  }
}
