import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/push/push_target.dart';

void main() {
  group('PushTarget.fromData (docs/api.md, "Push notifications")', () {
    test('an assigned task and a task reminder open the task', () {
      for (final type in ['taskAssigned', 'taskReminder']) {
        expect(
          PushTarget.fromData({'type': type, 'groupId': 'g-1', 'taskId': 't-1'}),
          const TaskPushTarget(groupId: 'g-1', taskId: 't-1'),
        );
      }
    });

    test('an event reminder opens the event', () {
      final target = PushTarget.fromData({
        'type': 'eventReminder',
        'groupId': 'g-1',
        'eventId': 'e-1',
      });

      expect(target, const EventPushTarget(groupId: 'g-1', eventId: 'e-1'));
      expect(target!.location, '/groups/g-1/events/e-1');
    });

    test('a task target points at the task route', () {
      expect(
        const TaskPushTarget(groupId: 'g-1', taskId: 't-1').location,
        '/tasks/t-1',
      );
    });

    test('unknown types and malformed data are ignored', () {
      final ignored = <Map<String, dynamic>>[
        {},
        {'type': 'somethingNew', 'groupId': 'g', 'taskId': 't'},
        {'type': 'taskAssigned', 'taskId': 't'},
        {'type': 'taskAssigned', 'groupId': 'g'},
        {'type': 'taskAssigned', 'groupId': '', 'taskId': 't'},
        {'type': 'taskAssigned', 'groupId': 'g', 'taskId': 7},
        {'type': 'eventReminder', 'groupId': 'g', 'taskId': 't'},
        {'type': 42, 'groupId': 'g', 'taskId': 't'},
        // An id never changes which route or API path is opened.
        {'type': 'taskAssigned', 'groupId': 'g', 'taskId': 'new'},
        {'type': 'taskAssigned', 'groupId': 'g', 'taskId': '../x'},
        {'type': 'eventReminder', 'groupId': 'g/h', 'eventId': 'e'},
        {'type': 'eventReminder', 'groupId': 'g', 'eventId': 'e?x=1'},
        {'type': 'eventReminder', 'groupId': 'g', 'eventId': 'new'},
      ];

      for (final data in ignored) {
        expect(PushTarget.fromData(data), isNull, reason: '$data');
      }
    });
  });
}
