import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';
import 'package:peary/features/errands/data/errand_validation.dart';

void main() {
  Map<String, String> check({
    String title = 'Pasar la ITV',
    String? notes,
    String? location,
    String? date = '2026-12-15',
    String? startTime,
    String? endTime,
    ErrandReminder reminder = ErrandReminder.none,
    String? assigneeId,
    Set<String>? memberIds,
  }) => validateErrand(
    title: title,
    notes: notes,
    location: location,
    date: date,
    startTime: startTime,
    endTime: endTime,
    reminder: reminder,
    assigneeId: assigneeId,
    memberIds: memberIds,
  );

  test('a minimal errand is fine', () {
    expect(check(), isEmpty);
  });

  test('the title takes 1 to 200 characters', () {
    expect(check(title: '  ')['title'], 'Escribe un título para el recado.');
    expect(check(title: 'a' * 200), isEmpty);
    expect(
      check(title: 'a' * 201)['title'],
      'El título no puede pasar de 200 caracteres.',
    );
  });

  test('notes and place have their limits', () {
    expect(check(notes: 'a' * 2000, location: 'a' * 200), isEmpty);
    expect(
      check(notes: 'a' * 2001)['notes'],
      'Las notas no pueden pasar de 2000 caracteres.',
    );
    expect(
      check(location: 'a' * 201)['location'],
      'El lugar no puede pasar de 200 caracteres.',
    );
  });

  test('the date is required, between 2000 and 2100', () {
    expect(check(date: null)['date'], 'Elige un día.');
    expect(check(date: '2026-02-30')['date'], 'Elige un día.');
    expect(
      check(date: '1999-12-31')['date'],
      'La fecha tiene que estar entre el año 2000 y el 2100.',
    );
    expect(check(date: '2101-01-01')['date'], isNotNull);
    expect(check(date: '2000-01-01'), isEmpty);
    expect(check(date: '2100-12-31'), isEmpty);
  });

  test('an end needs a start and comes after it', () {
    expect(
      check(endTime: '10:00')['endTime'],
      'Para indicar cuándo termina, elige antes cuándo empieza.',
    );
    expect(
      check(startTime: '10:00', endTime: '10:00')['endTime'],
      'Tiene que terminar después de empezar.',
    );
    expect(check(startTime: '10:00', endTime: '09:00')['endTime'], isNotNull);
    expect(check(startTime: '10:00', endTime: '10:01'), isEmpty);
    expect(check(startTime: '25:00')['startTime'], isNotNull);
  });

  test('a whole-day errand only takes none or 1 day before', () {
    expect(check(reminder: ErrandReminder.dayBefore), isEmpty);
    for (final reminder in const [
      ErrandReminder.atStart,
      ErrandReminder.minutes30,
      ErrandReminder.hour1,
      ErrandReminder.hours2,
    ]) {
      expect(
        check(reminder: reminder)['reminder'],
        'Para ese recordatorio hace falta una hora de inicio.',
      );
      expect(check(startTime: '10:00', reminder: reminder), isEmpty);
    }
  });

  test('the assignee is a member of the group', () {
    expect(check(assigneeId: 'a', memberIds: {'a'}), isEmpty);
    expect(
      check(assigneeId: 'b', memberIds: {'a'})['assigneeId'],
      'Esa persona ya no está en el grupo.',
    );
  });

  test('every field the API can reject has a Spanish message', () {
    for (final field in const [
      'title',
      'category',
      'notes',
      'assigneeId',
      'date',
      'startTime',
      'endTime',
      'location',
      'recurrence',
      'reminder',
    ]) {
      expect(
        errandFieldErrorEs(field),
        isNot(errandFieldErrorEs('otra cosa')),
      );
    }
  });
}
