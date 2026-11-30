/// The screen a push notification opens, read from its `data` payload
/// (docs/api.md, "Push notifications").
sealed class PushTarget {
  const PushTarget({required this.groupId});

  /// `null` for unknown types and malformed data, which are ignored.
  static PushTarget? fromData(Map<String, dynamic> data) {
    final groupId = _id(data['groupId']);
    if (groupId == null) return null;
    switch (data['type']) {
      case 'taskAssigned' || 'taskReminder':
        final taskId = _id(data['taskId']);
        return taskId == null
            ? null
            : TaskPushTarget(groupId: groupId, taskId: taskId);
      case 'eventReminder':
        final eventId = _id(data['eventId']);
        return eventId == null
            ? null
            : EventPushTarget(groupId: groupId, eventId: eventId);
      default:
        return null;
    }
  }

  final String groupId;

  /// The app route that shows it.
  String get location;

  /// Ids are opaque, but they end up in a route and an API path: anything
  /// that could change either one is refused.
  static final _safeId = RegExp(r'^[A-Za-z0-9_-]+$');

  static String? _id(Object? value) {
    if (value is! String || value == 'new') return null;
    return _safeId.hasMatch(value) ? value : null;
  }
}

/// `taskAssigned` and `taskReminder`. The task route works on the selected
/// group, so [groupId] must be selected before opening [location].
final class TaskPushTarget extends PushTarget {
  const TaskPushTarget({required super.groupId, required this.taskId});

  final String taskId;

  @override
  String get location => '/tasks/$taskId';

  @override
  bool operator ==(Object other) =>
      other is TaskPushTarget &&
      other.groupId == groupId &&
      other.taskId == taskId;

  @override
  int get hashCode => Object.hash(groupId, taskId);

  @override
  String toString() => 'TaskPushTarget($groupId, $taskId)';
}

/// `eventReminder`.
final class EventPushTarget extends PushTarget {
  const EventPushTarget({required super.groupId, required this.eventId});

  final String eventId;

  @override
  String get location => '/groups/$groupId/events/$eventId';

  @override
  bool operator ==(Object other) =>
      other is EventPushTarget &&
      other.groupId == groupId &&
      other.eventId == eventId;

  @override
  int get hashCode => Object.hash(groupId, eventId);

  @override
  String toString() => 'EventPushTarget($groupId, $eventId)';
}
