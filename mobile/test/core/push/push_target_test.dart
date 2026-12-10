import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/push/push_target.dart';

void main() {
  group('PushTarget.fromData (docs/api.md, "Push notifications")', () {
    test('an assigned errand and an errand reminder open the errand', () {
      for (final type in ['errandAssigned', 'errandReminder']) {
        expect(
          PushTarget.fromData({
            'type': type,
            'groupId': 'g-1',
            'errandId': 'e-1',
          }),
          const PushTarget(groupId: 'g-1', errandId: 'e-1'),
        );
      }
    });

    test('a target points at the errand route', () {
      expect(
        const PushTarget(groupId: 'g-1', errandId: 'e-1').location,
        '/errands/e-1',
      );
    });

    test('unknown types and malformed data are ignored', () {
      final ignored = <Map<String, dynamic>>[
        {},
        {'type': 'somethingNew', 'groupId': 'g', 'errandId': 'e'},
        // The types of before errands.
        {'type': 'taskAssigned', 'groupId': 'g', 'taskId': 't'},
        {'type': 'taskReminder', 'groupId': 'g', 'taskId': 't'},
        {'type': 'eventReminder', 'groupId': 'g', 'eventId': 'e'},
        {'type': 'errandAssigned', 'errandId': 'e'},
        {'type': 'errandAssigned', 'groupId': 'g'},
        {'type': 'errandAssigned', 'groupId': '', 'errandId': 'e'},
        {'type': 'errandAssigned', 'groupId': 'g', 'errandId': 7},
        {'type': 42, 'groupId': 'g', 'errandId': 'e'},
        // An id never changes which route or API path is opened.
        {'type': 'errandAssigned', 'groupId': 'g', 'errandId': 'new'},
        {'type': 'errandAssigned', 'groupId': 'g', 'errandId': '../x'},
        {'type': 'errandReminder', 'groupId': 'g/h', 'errandId': 'e'},
        {'type': 'errandReminder', 'groupId': 'g', 'errandId': 'e?x=1'},
      ];

      for (final data in ignored) {
        expect(PushTarget.fromData(data), isNull, reason: '$data');
      }
    });
  });
}
