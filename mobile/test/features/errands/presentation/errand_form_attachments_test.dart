import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/attachments/data/attachment_dtos.dart';
import 'package:peary/features/attachments/data/attachment_picker.dart';
import 'package:peary/features/attachments/data/attachment_preparer.dart';
import 'package:peary/features/attachments/data/attachments_repository.dart';
import 'package:peary/features/attachments/data/photo_processor.dart';

import 'errand_test_app.dart';

/// The demo attachments, recording each upload and able to fail some.
class _RecordingAttachments extends DemoAttachmentsRepository {
  _RecordingAttachments(super.store);

  final List<({String errandId, String fileName, String contentType})> uploads =
      [];
  bool Function(AttachmentFile file) failIf = (_) => false;

  @override
  Future<Attachment> upload(
    String groupId,
    String errandId,
    AttachmentFile file, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    if (failIf(file)) {
      throw const ApiException(message: 'Error', statusCode: 500);
    }
    uploads.add((
      errandId: errandId,
      fileName: file.fileName,
      contentType: file.contentType,
    ));
    return super.upload(groupId, errandId, file);
  }
}

class _FakePicker implements AttachmentPicker {
  /// What the next pick returns, by source.
  final Map<AttachmentSource, PickedAttachment> next = {};
  int discarded = 0;

  @override
  Future<PickedAttachment?> pick(AttachmentSource source) async => next[source];

  void willPick(AttachmentSource source, String fileName, int length) {
    next[source] = PickedAttachment(
      fileName: fileName,
      length: () async => length,
      read: () async => _bytes(fileName, length),
      discard: () async => discarded++,
    );
  }
}

/// [length] bytes that start as a PDF or a JPEG, so the demo takes them.
Uint8List _bytes(String fileName, int length) {
  final header = fileName.endsWith('.pdf')
      ? '%PDF-1.7'.codeUnits
      : const [0xFF, 0xD8, 0xFF, 0xE0];
  return Uint8List(length)..setRange(0, header.length, header);
}

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  late DemoStore store;
  late RecordingErrandsRepository errands;
  late _RecordingAttachments attachments;
  late _FakePicker picker;

  setUp(() {
    store = DemoStore(now: kTestNow);
    errands = RecordingErrandsRepository(store);
    attachments = _RecordingAttachments(store);
    picker = _FakePicker()
      ..willPick(AttachmentSource.pdf, 'volante.pdf', 2048)
      ..willPick(AttachmentSource.gallery, 'foto-20261129-100000.jpg', 4096);
  });

  Future<Uint8List> Function(Uint8List) processPhoto = (bytes) async => bytes;

  Future<void> open(WidgetTester tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      buildErrandsTestApp(
        store: store,
        errands: errands,
        location: '/errands/new',
        overrides: [
          attachmentsRepositoryProvider.overrideWithValue(attachments),
          attachmentPickerProvider.overrideWithValue(picker),
          photoProcessorProvider.overrideWithValue(
            (bytes) => processPhoto(bytes),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Título'),
      'Dentista',
    );
  }

  Future<void> add(WidgetTester tester, String choice) async {
    await scrollAndTap(tester, find.text('Añadir'));
    await tester.tap(find.text(choice));
    await tester.pumpAndSettle();
  }

  Future<void> create(WidgetTester tester) async {
    await scrollAndTap(tester, find.text('Crear recado'));
    await tester.pumpAndSettle();
  }

  testWidgets('uploads the chosen files once the errand is created', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Fotos o PDF. Se suben al guardar.'), findsOneWidget);

    await add(tester, 'Elegir PDF');
    await add(tester, 'Elegir foto');

    expect(find.text('volante.pdf'), findsOneWidget);
    expect(find.text('foto-20261129-100000.jpg'), findsOneWidget);
    expect(find.text('2/10'), findsOneWidget);
    expect(attachments.uploads, isEmpty);
    expect(picker.discarded, 2);

    await create(tester);

    expect(errands.created, hasLength(1));
    expect(attachments.uploads.map((u) => (u.fileName, u.contentType)), [
      ('volante.pdf', 'application/pdf'),
      ('foto-20261129-100000.jpg', 'image/jpeg'),
    ]);
    // Both to the errand just created, which the list shows with them.
    expect(attachments.uploads.map((u) => u.errandId).toSet(), hasLength(1));
    expect(
      await attachments.list(
        DemoStore.casaGroupId,
        attachments.uploads.first.errandId,
      ),
      hasLength(2),
    );
    expect(find.text('Recado guardado.'), findsOneWidget);
  });

  testWidgets('a file taken out before saving is not uploaded', (tester) async {
    await open(tester);
    await add(tester, 'Elegir PDF');
    await add(tester, 'Elegir foto');

    await scrollAndTap(tester, find.byTooltip('Quitar adjunto').first);
    await tester.pumpAndSettle();
    expect(find.text('volante.pdf'), findsNothing);

    await create(tester);

    expect(attachments.uploads.map((u) => u.fileName), [
      'foto-20261129-100000.jpg',
    ]);
  });

  testWidgets('a PDF over 10 MB is refused when chosen', (tester) async {
    picker.willPick(
      AttachmentSource.pdf,
      'enorme.pdf',
      kAttachmentMaxBytes + 1,
    );
    await open(tester);

    await add(tester, 'Elegir PDF');

    expect(find.text(kInvalidOrTooLargeAttachmentMessage), findsOneWidget);
    expect(find.text('enorme.pdf'), findsNothing);
    expect(picker.discarded, 1);
  });

  testWidgets('keeps the errand when an upload fails, and says so', (
    tester,
  ) async {
    attachments.failIf = (file) => file.fileName == 'volante.pdf';
    await open(tester);
    await add(tester, 'Elegir PDF');
    await add(tester, 'Elegir foto');

    await create(tester);

    expect(errands.created, hasLength(1));
    expect(attachments.uploads.map((u) => u.fileName), [
      'foto-20261129-100000.jpg',
    ]);
    expect(
      find.text(
        'Recado guardado, pero un adjunto no se ha podido subir. '
        'Ábrelo para volver a añadirlo.',
      ),
      findsOneWidget,
    );
    // Back on the list.
    expect(find.text('Crear recado'), findsNothing);
  });

  testWidgets('stops offering more at ten', (tester) async {
    await open(tester);
    for (var i = 0; i < kAttachmentMaxPerErrand; i++) {
      await add(tester, 'Elegir PDF');
    }

    expect(find.text('10/10'), findsOneWidget);
    expect(find.text('Añadir'), findsNothing);
  });

  testWidgets("can't be created while a photo is being prepared", (
    tester,
  ) async {
    final ready = Completer<Uint8List>();
    processPhoto = (_) => ready.future;
    await open(tester);

    await scrollAndTap(tester, find.text('Añadir'));
    await tester.tap(find.text('Elegir foto'));
    await tester.pump();
    await tester.pump();

    final button = find.widgetWithText(FilledButton, 'Crear recado');
    await tester.ensureVisible(button);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    ready.complete(_bytes('foto.jpg', 4096));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    expect(find.text('foto-20261129-100000.jpg'), findsOneWidget);
  });
}
