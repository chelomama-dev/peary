import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';
import 'package:peary/features/groups/data/group_dtos.dart';

import 'errand_test_app.dart';

/// Accepts a time in the open time picker, without driving its dial.
Future<void> _pickTime(
  WidgetTester tester,
  String row,
  int hour,
  int minute,
) async {
  await scrollAndTap(tester, find.byKey(ValueKey(row)));
  Navigator.of(tester.element(find.byType(TimePickerDialog)))
      .pop(TimeOfDay(hour: hour, minute: minute));
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String current, String choice) async {
  await scrollAndTap(tester, find.text(current));
  await tester.tap(find.text(choice).last);
  await tester.pumpAndSettle();
}

Finder _inRow(String row, String text) =>
    find.descendant(of: find.byKey(ValueKey(row)), matching: find.text(text));

Future<void> _title(WidgetTester tester, String title) =>
    tester.enterText(find.widgetWithText(TextFormField, 'Título'), title);

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  late DemoStore store;
  late RecordingErrandsRepository errands;
  setUp(() {
    store = DemoStore(now: kTestNow);
    errands = RecordingErrandsRepository(store);
  });

  Future<void> open(WidgetTester tester, String location) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      buildErrandsTestApp(store: store, errands: errands, location: location),
    );
    await tester.pumpAndSettle();
  }

  group('new', () {
    testWidgets('starts today, for everyone, the whole day, as "Otros"', (
      tester,
    ) async {
      await open(tester, '/errands/new');

      expect(find.text('Nuevo recado'), findsOneWidget);
      expect(find.text('dom, 29 nov 2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('errand-start')), findsNothing);
      await _title(tester, 'Comprar pilas');
      await scrollAndTap(tester, find.text('Crear recado'));

      expect(errands.created.single, {
        'title': 'Comprar pilas',
        'category': 'other',
        'notes': null,
        'assigneeId': null,
        'date': '2026-11-29',
        'startTime': null,
        'endTime': null,
        'location': null,
        'recurrence': 'none',
        'reminder': 'none',
      });
      // Back on the list.
      expect(find.text('Comprar pilas'), findsOneWidget);
    });

    testWidgets('sends every field, as in the example of the contract', (
      tester,
    ) async {
      await open(tester, '/errands/new?date=2026-12-15');

      await _title(tester, 'Pasar la ITV');
      await scrollAndTap(
        tester,
        find.widgetWithText(ChoiceChip, '🚗 Vehículo'),
      );
      await _choose(tester, 'Todos', 'Lucía');
      await scrollAndTap(tester, find.text('Todo el día'));
      await _pickTime(tester, 'errand-start', 9, 0);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Lugar (opcional)'),
        'ITV Getafe',
      );
      await _choose(tester, 'Nunca', 'Cada año');
      await _choose(tester, 'Sin recordatorio', '1 día antes');
      await scrollAndTap(tester, find.text('Crear recado'));

      expect(errands.created.single, {
        'title': 'Pasar la ITV',
        'category': 'vehicle',
        'notes': null,
        'assigneeId': DemoStore.luciaUserId,
        'date': '2026-12-15',
        'startTime': '09:00',
        'endTime': null,
        'location': 'ITV Getafe',
        'recurrence': 'yearly',
        'reminder': 'dayBefore',
      });
    });

    testWidgets('offers the eight categories', (tester) async {
      await open(tester, '/errands/new');

      for (final category in ErrandCategory.values) {
        expect(
          find.widgetWithText(
            ChoiceChip,
            '${category.emoji} ${category.labelEs}',
          ),
          findsOneWidget,
        );
      }
    });

    testWidgets('a whole day only offers the day before, at 20:00', (
      tester,
    ) async {
      await open(tester, '/errands/new');

      await scrollAndTap(tester, find.text('Sin recordatorio'));
      expect(find.text('1 día antes (a las 20:00)'), findsOneWidget);
      expect(find.text('1 hora antes'), findsNothing);
      await tester.tap(find.text('1 día antes (a las 20:00)'));
      await tester.pumpAndSettle();

      await _title(tester, 'Cumpleaños');
      await scrollAndTap(tester, find.text('Crear recado'));
      expect(errands.created.single['reminder'], 'dayBefore');
    });

    testWidgets('back to the whole day, a timed reminder is not sent', (
      tester,
    ) async {
      await open(tester, '/errands/new');
      await scrollAndTap(tester, find.text('Todo el día'));
      await _pickTime(tester, 'errand-start', 10, 0);
      await _choose(tester, 'Sin recordatorio', '2 horas antes');

      await scrollAndTap(tester, find.text('Todo el día'));
      expect(find.text('2 horas antes'), findsNothing);
      await _title(tester, 'A');
      await scrollAndTap(tester, find.text('Crear recado'));

      expect(errands.created.single['startTime'], isNull);
      expect(errands.created.single['reminder'], 'none');
    });

    testWidgets('validates as the contract says, in Spanish', (tester) async {
      await open(tester, '/errands/new');

      await scrollAndTap(tester, find.text('Crear recado'));
      expect(find.text('Escribe un título para el recado.'), findsOneWidget);

      await _title(tester, 'a' * 201);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Notas (opcional)'),
        'b' * 2001,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Lugar (opcional)'),
        'c' * 201,
      );
      await scrollAndTap(tester, find.text('Todo el día'));
      await _pickTime(tester, 'errand-end', 10, 0);
      await scrollAndTap(tester, find.text('Crear recado'));

      for (final message in const [
        'El título no puede pasar de 200 caracteres.',
        'Las notas no pueden pasar de 2000 caracteres.',
        'El lugar no puede pasar de 200 caracteres.',
        'Para indicar cuándo termina, elige antes cuándo empieza.',
      ]) {
        expect(find.text(message), findsOneWidget);
      }

      await _pickTime(tester, 'errand-start', 11, 0);
      await scrollAndTap(tester, find.text('Crear recado'));
      expect(
        find.text('Tiene que terminar después de empezar.'),
        findsOneWidget,
      );
      expect(errands.created, isEmpty);
    });

    testWidgets('moving the start keeps how long it lasts', (tester) async {
      await open(tester, '/errands/new');
      await scrollAndTap(tester, find.text('Todo el día'));
      await _pickTime(tester, 'errand-start', 10, 0);
      await _pickTime(tester, 'errand-end', 11, 30);

      await _pickTime(tester, 'errand-start', 17, 0);
      expect(_inRow('errand-end', '18:30'), findsOneWidget);

      // It does not fit before midnight: the end goes.
      await _pickTime(tester, 'errand-start', 23, 30);
      expect(_inRow('errand-end', 'Sin hora'), findsOneWidget);
    });

    testWidgets('offers "Todos" and the members, by name or email', (
      tester,
    ) async {
      await open(tester, '/errands/new');

      await scrollAndTap(tester, find.text('Todos'));

      expect(find.text('Roberto'), findsOneWidget);
      expect(find.text('Lucía'), findsOneWidget);
      expect(find.text('Pablo'), findsOneWidget);
      expect(
        find.text('Zona horaria del grupo: Europe/Madrid'),
        findsOneWidget,
      );
    });

    testWidgets('names the field the API rejects', (tester) async {
      errands.failSaveWith = const ApiException(
        statusCode: 400,
        message: 'Los datos enviados no son válidos.',
        validationErrors: {
          'endTime': ['The errand must end after it starts.'],
        },
      );
      await open(tester, '/errands/new');
      await _title(tester, 'A');

      await scrollAndTap(tester, find.text('Crear recado'));

      expect(find.text('Revisa la hora de fin.'), findsOneWidget);
    });

    testWidgets("starts on the group's today", (tester) async {
      store.updateGroup(
        DemoStore.casaGroupId,
        const UpdateGroupRequest(timeZone: 'Pacific/Kiritimati'),
      );
      await open(tester, '/errands/new');

      // Noon of the 29th here is already the 30th there.
      expect(find.text('lun, 30 nov 2026'), findsOneWidget);
    });
  });

  group('existing', () {
    const location = '/errands/$dentistId';

    testWidgets('shows it with its attachments and author', (tester) async {
      await open(tester, location);

      expect(find.text('Dentista de Pablo'), findsOneWidget);
      expect(find.text('Clínica Dental Sonrisas'), findsOneWidget);
      expect(_inRow('errand-start', '17:30'), findsOneWidget);
      expect(_inRow('errand-end', '18:00'), findsOneWidget);
      expect(find.text('1 hora antes'), findsOneWidget);
      await tester.ensureVisible(find.textContaining('Creado por Roberto el'));
      expect(find.textContaining('Creado por Roberto el'), findsOneWidget);
    });

    testWidgets('saves only what changed', (tester) async {
      await open(tester, location);

      await _title(tester, 'Dentista de Ana');
      await scrollAndTap(tester, find.text('Guardar cambios'));

      expect(errands.updated.single, {'title': 'Dentista de Ana'});
    });

    testWidgets('to the whole day clears the times and the reminder', (
      tester,
    ) async {
      await open(tester, location);

      await scrollAndTap(tester, find.text('Todo el día'));
      await scrollAndTap(tester, find.text('Guardar cambios'));

      expect(errands.updated.single, {
        'startTime': null,
        'endTime': null,
        'reminder': 'none',
      });
    });

    testWidgets('clears the optional fields with null', (tester) async {
      await open(tester, location);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Notas (opcional)'),
        ' ',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Lugar (opcional)'),
        '',
      );
      await _choose(tester, 'Lucía', 'Todos');
      await scrollAndTap(tester, find.byTooltip('Quitar la hora de fin'));
      await scrollAndTap(tester, find.text('Guardar cambios'));

      expect(errands.updated.single, {
        'notes': null,
        'location': null,
        'assigneeId': null,
        'endTime': null,
      });
    });

    testWidgets('marks it as done and goes back', (tester) async {
      await open(tester, location);

      await scrollAndTap(tester, find.text('Marcar como hecho'));

      expect(errands.calls, ['complete']);
      expect(find.text('Recado hecho.'), findsOneWidget);
      expect(find.text('Nuevo recado'), findsOneWidget);
    });

    testWidgets('saves what was typed before marking it as done', (
      tester,
    ) async {
      await open(tester, location);
      await _title(tester, 'Dentista de Ana');

      await scrollAndTap(tester, find.text('Marcar como hecho'));

      expect(errands.calls, ['update', 'complete']);
    });

    testWidgets('a done one is read only until reopened', (tester) async {
      store.completeErrand(DemoStore.casaGroupId, dentistId);
      await open(tester, location);

      expect(find.text('Este recado está hecho.'), findsOneWidget);
      expect(find.text('Guardar cambios'), findsNothing);
      expect(find.text('Marcar como hecho'), findsNothing);

      await scrollAndTap(tester, find.text('Reabrir recado'));

      expect(
        find.text('Recado reabierto. Ya puedes editarlo.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Guardar cambios'));
      expect(find.text('Guardar cambios'), findsOneWidget);
    });

    testWidgets('says "Cuenta eliminada" for authors who left', (tester) async {
      errands.onGet = (e) => Errand.fromJson({
        ...e.toJson(),
        'assignee': null,
        'status': 'done',
        'completedAt': '2026-11-28T18:00:00Z',
        'completedBy': null,
        'createdBy': null,
      });
      await open(tester, location);

      await tester.ensureVisible(find.textContaining('Completado por'));
      expect(
        find.textContaining('Creado por Cuenta eliminada el'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Completado por Cuenta eliminada el'),
        findsOneWidget,
      );
    });

    testWidgets('shows the API detail on a conflict', (tester) async {
      errands.failSaveWith = const ApiException(
        statusCode: 409,
        detail: 'No se puede cambiar un recado hecho.',
        message: 'No se puede cambiar un recado hecho.',
      );
      await open(tester, location);
      await _title(tester, 'Otro');

      await scrollAndTap(tester, find.text('Guardar cambios'));

      expect(find.text('No se puede cambiar un recado hecho.'), findsOneWidget);
    });

    testWidgets('asks before deleting', (tester) async {
      await open(tester, location);

      await tester.tap(find.byTooltip('Eliminar recado'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(errands.calls, isEmpty);

      await tester.tap(find.byTooltip('Eliminar recado'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();
      expect(errands.calls, ['delete']);
      expect(find.text('Has eliminado «Dentista de Pablo».'), findsOneWidget);
    });

    testWidgets('one that is gone says so', (tester) async {
      await open(tester, '/errands/nope');

      expect(find.text('No se ha encontrado el recado.'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
    });
  });
}
