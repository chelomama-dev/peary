import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/calendar/data/calendar_formatting.dart';
import 'package:peary/features/calendar/data/shift_dtos.dart';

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

}
