import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/calendar/data/calendar_formatting.dart';
import 'package:peary/features/calendar/data/event_dtos.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';

EventItem _event({
  String startDate = '2026-12-03',
  String? startTime,
  String endDate = '2026-12-03',
  String? endTime,
  List<TaskUserRef> participants = const [],
}) =>
    EventItem(
      eventId: 'e',
      title: 'Cita',
      notes: null,
      location: null,
      startDate: startDate,
      startTime: startTime,
      endDate: endDate,
      endTime: endTime,
      participants: participants,
      reminderMinutesBefore: null,
      createdBy: const TaskUserRef(userId: 'u', name: 'Roberto'),
      createdAt: DateTime.utc(2026, 11, 29),
      updatedAt: DateTime.utc(2026, 11, 29),
    );

void main() {
  group('shift hours', () {
    test('a day shift shows its hours', () {
      expect(formatShiftHours('07:00', '15:00'), '07:00–15:00');
    });

    test('an overnight shift ends the next day', () {
      expect(formatShiftHours('23:00', '07:00'), '23:00–07:00 (+1)');
      expect(shiftEndsNextDay('23:00', '07:00'), isTrue);
    });

    test('an end equal to the start also ends the next day (24 h)', () {
      expect(formatShiftHours('08:00', '08:00'), '08:00–08:00 (+1)');
    });

    test('a type with no hours says so', () {
      expect(formatShiftHours(null, null), 'Sin horario');
    });

    test('the agenda line joins name and hours', () {
      const noche = ShiftType(
        shiftTypeId: 'n',
        name: 'Noche',
        code: 'N',
        color: '#264653',
        startTime: '23:00',
        endTime: '07:00',
      );
      const libre = ShiftType(
        shiftTypeId: 'l',
        name: 'Libre',
        code: 'L',
        color: '#CBCDD3',
        startTime: null,
        endTime: null,
      );
      expect(formatShiftTypeLine(noche), 'Noche 23:00–07:00 (+1)');
      expect(formatShiftTypeLine(libre), 'Libre');
    });
  });

  group('event times', () {
    test('a timed event on one day', () {
      final event = _event(startTime: '17:00', endTime: '17:45');
      expect(formatEventTimeOn(event, '2026-12-03'), '17:00–17:45');
    });

    test('a whole-day event', () {
      expect(formatEventTimeOn(_event(), '2026-12-03'), 'Todo el día');
    });

    test('a whole-day event of several days counts the days', () {
      final event = _event(startDate: '2026-12-14', endDate: '2026-12-16');
      expect(formatEventTimeOn(event, '2026-12-15'), 'Todo el día · 2 de 3');
    });

    test('a timed event over midnight', () {
      final event = _event(
        startDate: '2026-12-31',
        startTime: '22:00',
        endDate: '2027-01-01',
        endTime: '02:00',
      );
      expect(formatEventTimeOn(event, '2026-12-31'), 'Desde las 22:00');
      expect(formatEventTimeOn(event, '2027-01-01'), 'Hasta las 02:00');
    });

    test('participants, or the whole group', () {
      expect(formatParticipants(_event()), 'Todo el grupo');
      expect(
        formatParticipants(
          _event(
            participants: const [
              TaskUserRef(userId: 'a', name: 'Lucía'),
              TaskUserRef(userId: 'b', name: 'Pablo'),
            ],
          ),
        ),
        'Lucía, Pablo',
      );
    });

    test('reminder labels', () {
      expect(formatEventReminder(null), 'Sin recordatorio');
      expect(formatEventReminder(10), '10 min antes');
      expect(formatEventReminder(60), '1 hora antes');
      expect(formatEventReminder(1440), '1 día antes');
      expect(formatEventReminder(30), '30 min antes');
    });
  });
}
