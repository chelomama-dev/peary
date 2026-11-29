import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/features/calendar/data/event_validation.dart';
import 'package:peary/features/calendar/data/form_errors.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';
import 'package:peary/features/calendar/data/shift_validation.dart';

const _manana = ShiftType(
  shiftTypeId: 'm',
  name: 'Mañana',
  code: 'M',
  color: '#F4A261',
  startTime: '07:00',
  endTime: '15:00',
);

EventDraft _draft({
  String title = 'Tutoría de Pablo',
  String startDate = '2026-12-03',
  String? startTime = '17:00',
  String endDate = '2026-12-03',
  String? endTime = '17:45',
  List<String> participantIds = const [],
  int? reminder,
  String? location,
}) =>
    EventDraft(
      title: title,
      startDate: startDate,
      startTime: startTime,
      endDate: endDate,
      endTime: endTime,
      participantIds: participantIds,
      reminderMinutesBefore: reminder,
      location: location,
    );

void main() {
  group('shift types', () {
    test('name is 1 to 30 characters', () {
      expect(validateShiftTypeName('  '), isNotNull);
      expect(validateShiftTypeName('a' * 31), isNotNull);
      expect(validateShiftTypeName('a' * 30), isNull);
    });

    test('name is unique ignoring case, except the one being edited', () {
      expect(validateShiftTypeName('mañana', mine: [_manana]), isNotNull);
      expect(
        validateShiftTypeName('MAÑANA', mine: [_manana], editingId: 'm'),
        isNull,
      );
    });

    test('code is 1 to 3 characters', () {
      expect(validateShiftTypeCode(''), isNotNull);
      expect(validateShiftTypeCode('ABCD'), isNotNull);
      expect(validateShiftTypeCode('N2'), isNull);
    });

    test('colour is #RRGGBB', () {
      expect(validateShiftTypeColor('#F4A261'), isNull);
      expect(validateShiftTypeColor('F4A261'), isNotNull);
      expect(validateShiftTypeColor(null), isNotNull);
    });

    test('times are both or neither', () {
      expect(validateShiftTypeTimes(null, null), isNull);
      expect(validateShiftTypeTimes('23:00', '07:00'), isNull);
      expect(validateShiftTypeTimes('07:00', null), isNotNull);
      expect(validateShiftTypeTimes('25:00', '07:00'), isNotNull);
    });
  });

  group('paint days', () {
    test('1 to 366 days, each once, in range', () {
      expect(validatePaintDays(const []), isNotNull);
      expect(
        validatePaintDays(const [
          ShiftDay(date: '2026-12-01', shiftTypeId: 'm'),
          ShiftDay(date: '2026-12-01', shiftTypeId: null),
        ]),
        isNotNull,
      );
      expect(
        validatePaintDays(const [ShiftDay(date: '1999-12-31', shiftTypeId: 'm')]),
        isNotNull,
      );
      expect(
        validatePaintDays([
          for (var i = 0; i < 367; i++)
            ShiftDay(
              date: '2026-${(1 + i ~/ 28).toString().padLeft(2, '0')}-01',
              shiftTypeId: null,
            ),
        ]),
        isNotNull,
      );
      expect(
        validatePaintDays(const [ShiftDay(date: '2026-12-01', shiftTypeId: null)]),
        isNull,
      );
    });

    test('ranges are at most 366 days, from before to', () {
      expect(validateDateRange('2026-12-01', '2026-12-31'), isNull);
      expect(validateDateRange('2026-12-31', '2026-12-01'), isNotNull);
      expect(validateDateRange('2026-01-01', '2027-01-02'), isNull);
      expect(validateDateRange('2026-01-01', '2027-01-03'), isNotNull);
    });
  });

  group('events', () {
    test('the example is valid', () {
      expect(validateEventDraft(_draft(reminder: 60)), isEmpty);
    });

    test('title is 1 to 200 characters', () {
      expect(validateEventDraft(_draft(title: ' ')), contains('title'));
      expect(validateEventDraft(_draft(title: 'a' * 201)), contains('title'));
    });

    test('location is up to 200 characters', () {
      expect(
        validateEventDraft(_draft(location: 'a' * 201)),
        contains('location'),
      );
    });

    test('start date between 2000 and 2100', () {
      expect(
        validateEventDraft(
          _draft(startDate: '2101-01-01', endDate: '2101-01-01'),
        ),
        contains('startDate'),
      );
    });

    test('end date is the start date or later, at most 366 days after', () {
      expect(
        validateEventDraft(_draft(endDate: '2026-12-02')),
        contains('endDate'),
      );
      expect(
        validateEventDraft(
          _draft(startTime: null, endTime: null, endDate: '2027-12-05'),
        ),
        contains('endDate'),
      );
      expect(
        validateEventDraft(
          _draft(startTime: null, endTime: null, endDate: '2026-12-05'),
        ),
        isEmpty,
      );
    });

    test('times are both or neither, on the missing one', () {
      expect(
        validateEventDraft(_draft(endTime: null)).keys,
        contains('endTime'),
      );
      expect(
        validateEventDraft(_draft(startTime: null)).keys,
        contains('startTime'),
      );
    });

    test('a timed event ends after it starts, also across midnight', () {
      expect(
        validateEventDraft(_draft(startTime: '18:00', endTime: '18:00')),
        contains('endTime'),
      );
      expect(
        validateEventDraft(
          _draft(startTime: '22:00', endTime: '02:00', endDate: '2026-12-04'),
        ),
        isEmpty,
      );
    });

    test('participants are members, once each, at most 20', () {
      expect(
        validateEventDraft(_draft(participantIds: ['a', 'a'])),
        contains('participantIds'),
      );
      expect(
        validateEventDraft(
          _draft(participantIds: [for (var i = 0; i < 21; i++) 'u$i']),
        ),
        contains('participantIds'),
      );
      expect(
        validateEventDraft(_draft(participantIds: ['x']), memberIds: {'a'}),
        contains('participantIds'),
      );
    });

    test('a reminder needs a start time and is up to a week', () {
      expect(
        validateEventDraft(
          _draft(startTime: null, endTime: null, reminder: 10),
        ),
        contains('reminderMinutesBefore'),
      );
      expect(
        validateEventDraft(_draft(reminder: 10081)),
        contains('reminderMinutesBefore'),
      );
      expect(kEventReminderOptions, [null, 10, 60, 1440]);
    });
  });

  group('form errors', () {
    test('a 400 names the field in Spanish', () {
      const error = ApiException(
        statusCode: 400,
        message: 'Los datos enviados no son válidos.',
        validationErrors: {
          'name': ['You already have a shift type with that name.'],
        },
      );
      expect(
        formErrorMessage(error, shiftTypeFieldErrorEs),
        startsWith('Revisa el nombre'),
      );
      expect(
        formErrorMessage(
          const ApiException(
            statusCode: 400,
            message: 'x',
            validationErrors: {
              'EndTime': ['The event must end after it starts.'],
            },
          ),
          eventFieldErrorEs,
        ),
        'Revisa la hora de fin.',
      );
    });

    test('a 409 shows the API detail', () {
      const detail = 'Ya tienes 20 tipos de turno, el máximo.';
      const error = ApiException(
        statusCode: 409,
        message: detail,
        detail: detail,
      );
      expect(formErrorMessage(error, shiftTypeFieldErrorEs), detail);
    });
  });
}
