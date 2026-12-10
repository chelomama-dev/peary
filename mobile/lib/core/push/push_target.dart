/// The errand a push notification opens, read from its `data` payload
/// (docs/api.md, "Push notifications"): `errandAssigned` and `errandReminder`.
final class PushTarget {
  const PushTarget({required this.groupId, required this.errandId});

  /// `null` for unknown types and malformed data, which are ignored.
  static PushTarget? fromData(Map<String, dynamic> data) {
    final groupId = _id(data['groupId']);
    if (groupId == null) return null;
    switch (data['type']) {
      case 'errandAssigned' || 'errandReminder':
        final errandId = _id(data['errandId']);
        return errandId == null
            ? null
            : PushTarget(groupId: groupId, errandId: errandId);
      default:
        return null;
    }
  }

  /// The errand route works on the selected group, so this one must be
  /// selected before opening [location].
  final String groupId;
  final String errandId;

  /// The app route that shows it.
  String get location => '/errands/$errandId';

  /// Ids are opaque, but they end up in a route and an API path: anything
  /// that could change either one is refused.
  static final _safeId = RegExp(r'^[A-Za-z0-9_-]+$');

  static String? _id(Object? value) {
    if (value is! String || value == 'new') return null;
    return _safeId.hasMatch(value) ? value : null;
  }

  @override
  bool operator ==(Object other) =>
      other is PushTarget &&
      other.groupId == groupId &&
      other.errandId == errandId;

  @override
  int get hashCode => Object.hash(groupId, errandId);

  @override
  String toString() => 'PushTarget($groupId, $errandId)';
}
