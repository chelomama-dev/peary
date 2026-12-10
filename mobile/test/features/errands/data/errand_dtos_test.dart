import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/models/patch_field.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';

/// The example of `docs/api.md` (The errand object).
final errandExample = <String, dynamic>{
  'errandId': '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d',
  'title': 'Dentista de Pablo',
  'category': 'health',
  'notes': 'Llevar la tarjeta sanitaria',
  'assignee': {
    'userId': '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d',
    'name': 'Lucía',
  },
  'date': '2026-11-28',
  'startTime': '17:30',
  'endTime': '18:00',
  'location': 'Clínica Dental Sonrisas',
  'recurrence': 'none',
  'reminder': 'hour1',
  'attachmentCount': 2,
  'status': 'open',
  'completedAt': null,
  'completedBy': null,
  'createdBy': {
    'userId': '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c',
    'name': 'Roberto',
  },
  'createdAt': '2026-11-25T18:10:00Z',
  'updatedAt': '2026-11-25T18:10:00Z',
};

void main() {
  test('parses the errand example of the contract', () {
    final errand = Errand.fromJson(errandExample);

    expect(errand.errandId, '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d');
    expect(errand.title, 'Dentista de Pablo');
    expect(errand.category, ErrandCategory.health);
    expect(errand.notes, 'Llevar la tarjeta sanitaria');
    expect(errand.assignee?.name, 'Lucía');
    expect(errand.date, '2026-11-28');
    expect(errand.startTime, '17:30');
    expect(errand.endTime, '18:00');
    expect(errand.isAllDay, isFalse);
    expect(errand.location, 'Clínica Dental Sonrisas');
    expect(errand.recurrence, ErrandRecurrence.none);
    expect(errand.reminder, ErrandReminder.hour1);
    expect(errand.attachmentCount, 2);
    expect(errand.status, ErrandStatus.open);
    expect(errand.isDone, isFalse);
    expect(errand.createdBy?.name, 'Roberto');
    expect(errand.createdAt, DateTime.utc(2026, 11, 25, 18, 10));
  });

  test('every nullable field can be null', () {
    final errand = Errand.fromJson({
      ...errandExample,
      'notes': null,
      'assignee': null,
      'startTime': null,
      'endTime': null,
      'location': null,
      'status': 'done',
      'completedAt': '2026-11-28T18:00:00Z',
      'completedBy': null,
      'createdBy': null,
    });

    expect(errand.assignee, isNull);
    expect(errand.isAllDay, isTrue);
    expect(errand.isDone, isTrue);
    expect(errand.completedBy, isNull);
    expect(errand.createdBy, isNull);
  });

  test('the categories have the codes, emojis and names of the contract', () {
    expect(
      [
        for (final c in ErrandCategory.values)
          '${c.apiValue} ${c.emoji} ${c.labelEs}',
      ],
      [
        'shopping 🛒 Compra',
        'health 🩺 Salud',
        'vehicle 🚗 Vehículo',
        'home 🏠 Hogar',
        'paperwork 📋 Gestión',
        'event 🎉 Evento',
        'pickup 📦 Recogida / Entrega',
        'other 🎯 Otros',
      ],
    );
  });

  test('repeats and reminders have their codes and Spanish names', () {
    expect(
      [for (final r in ErrandRecurrence.values) '${r.apiValue} ${r.labelEs}'],
      [
        'none Nunca',
        'daily Cada día',
        'weekly Cada semana',
        'monthly Cada mes',
        'yearly Cada año',
      ],
    );
    expect(
      [for (final r in ErrandReminder.values) '${r.apiValue} ${r.labelEs}'],
      [
        'none Sin recordatorio',
        'atStart A la hora',
        'minutes30 30 minutos antes',
        'hour1 1 hora antes',
        'hours2 2 horas antes',
        'dayBefore 1 día antes',
      ],
    );
    expect(ErrandReminder.choices(wholeDay: true), [
      ErrandReminder.none,
      ErrandReminder.dayBefore,
    ]);
    expect(ErrandReminder.choices(wholeDay: false), ErrandReminder.values);
    expect(
      ErrandReminder.dayBefore.label(wholeDay: true),
      '1 día antes (a las 20:00)',
    );
    expect(ErrandReminder.dayBefore.label(wholeDay: false), '1 día antes');
  });

  test('a category the app does not know yet shows as "Otros"', () {
    final errand = Errand.fromJson({...errandExample, 'category': 'pets'});
    expect(errand.category, ErrandCategory.other);
  });

  test('a repeat or reminder the app does not know yet reads as none', () {
    final errand = Errand.fromJson(
        {...errandExample, 'recurrence': 'hourly', 'reminder': 'minutes15'});

    expect(errand.recurrence, ErrandRecurrence.none);
    expect(errand.reminder, ErrandReminder.none);
  });

  test('parses a page and the answer to complete', () {
    final page = ErrandsPage.fromJson({
      'items': [errandExample],
      'nextCursor': null,
    });
    expect(page.items.single.title, 'Dentista de Pablo');
    expect(page.nextCursor, isNull);

    final response = CompleteErrandResponse.fromJson({
      'completed': errandExample,
      'next': null,
    });
    expect(response.completed.errandId, errandExample['errandId']);
    expect(response.next, isNull);
  });

  test('writes the create example of the contract', () {
    const request = CreateErrandRequest(
      title: 'Pasar la ITV',
      category: ErrandCategory.vehicle,
      assigneeId: '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d',
      date: '2026-12-15',
      startTime: '09:00',
      location: 'ITV Getafe',
      reminder: ErrandReminder.dayBefore,
    );

    expect(request.toJson(), {
      'title': 'Pasar la ITV',
      'category': 'vehicle',
      'notes': null,
      'assigneeId': '7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d',
      'date': '2026-12-15',
      'startTime': '09:00',
      'endTime': null,
      'location': 'ITV Getafe',
      'recurrence': 'none',
      'reminder': 'dayBefore',
    });
  });

  test('a patch sends only what changed, with null to clear', () {
    const request = UpdateErrandRequest(
      category: ErrandCategory.home,
      assigneeId: PatchField.value(null),
      startTime: PatchField.value(null),
      endTime: PatchField.value(null),
      reminder: ErrandReminder.none,
    );

    expect(request.toJson(), {
      'category': 'home',
      'assigneeId': null,
      'startTime': null,
      'endTime': null,
      'reminder': 'none',
    });
    expect(request.isEmpty, isFalse);
    expect(const UpdateErrandRequest().isEmpty, isTrue);
    expect(
      const UpdateErrandRequest(
        title: 'A',
        date: '2026-12-01',
        recurrence: ErrandRecurrence.yearly,
        notes: PatchField.value('n'),
        location: PatchField.value('l'),
      ).toJson(),
      {
        'title': 'A',
        'date': '2026-12-01',
        'recurrence': 'yearly',
        'notes': 'n',
        'location': 'l',
      },
    );
  });
}
