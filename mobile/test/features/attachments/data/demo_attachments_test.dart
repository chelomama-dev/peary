import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/attachments/data/attachments_repository.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';
import 'package:peary/core/models/patch_field.dart';

const _group = DemoStore.casaGroupId;
const _dentist = '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d';
const _bread = '22222222-2222-4222-8222-222222222222';
const _boiler = '11111111-1111-4111-8111-111111111111';

AttachmentFile _pdf([String name = 'receta.pdf', int? length]) =>
    AttachmentFile(
      fileName: name,
      contentType: 'application/pdf',
      bytes: Uint8List(length ?? 20)..setAll(0, latin1.encode('%PDF-1.7')),
    );

Matcher _status(int status) => throwsA(
      isA<ApiException>().having((e) => e.statusCode, 'statusCode', status),
    );

void main() {
  late DemoStore store;
  late DemoAttachmentsRepository repo;

  setUpAll(() async {
    initializeAppTimeZones();
    await initializeDateFormatting(kSpanishLocale);
  });

  setUp(() {
    store = DemoStore(now: DateTime.utc(2026, 12, 2, 9));
    repo = DemoAttachmentsRepository(store);
  });

  test('the example task starts with the attachments of the contract',
      () async {
    final items = await repo.list(_group, _dentist);

    expect(items, hasLength(2));
    expect(items.first.attachmentId, '8c9d0e1f-2a3b-4c5d-8e6f-7a8b9c0d1e2f');
    expect(items.first.fileName, 'volante-dentista.pdf');
    expect(items.first.contentType, 'application/pdf');
    expect(items.first.sizeBytes, 245760);
    expect(items.first.uploadedBy?.displayName, 'Roberto');
    expect(items.first.uploadedAt, DateTime.utc(2026, 12, 1, 18, 10));
    expect(items.last.contentType, 'image/jpeg');
    expect(store.getTask(_group, _dentist).attachmentCount, 2);
    expect(store.getTask(_group, _bread).attachmentCount, 0);
  });

  test('the seeded content really is a photo and a PDF', () async {
    final items = await repo.list(_group, _dentist);

    final pdf = await repo.download(_group, _dentist, items.first.attachmentId);
    final photo =
        await repo.download(_group, _dentist, items.last.attachmentId);

    expect(latin1.decode(pdf), startsWith('%PDF-'));
    expect(latin1.decode(pdf).trimRight(), endsWith('%%EOF'));
    expect(img.decodeJpg(photo), isNotNull);
  });

  test('upload adds it last, with the detected type, and counts it', () async {
    final progress = <double>[];

    final created = await repo.upload(
      _group,
      _bread,
      AttachmentFile(
        fileName: 'ticket.pdf',
        // The type comes from the content, not from what is sent.
        contentType: 'image/png',
        bytes: _pdf().bytes,
      ),
      onProgress: progress.add,
    );

    expect(created.contentType, 'application/pdf');
    expect(created.sizeBytes, 20);
    expect(created.uploadedBy?.userId, DemoStore.currentUserId);
    expect(created.uploadedAt, DateTime.utc(2026, 12, 2, 9));
    expect(progress.last, 1.0);
    expect((await repo.list(_group, _bread)).single.fileName, 'ticket.pdf');
    expect(store.getTask(_group, _bread).attachmentCount, 1);
    expect(
      (await repo.download(_group, _bread, created.attachmentId)),
      _pdf().bytes,
    );
  });

  test('delete removes it and counts it', () async {
    final first = (await repo.list(_group, _dentist)).first;

    await repo.delete(_group, _dentist, first.attachmentId);

    expect(await repo.list(_group, _dentist), hasLength(1));
    expect(store.getTask(_group, _dentist).attachmentCount, 1);
    await expectLater(
      repo.delete(_group, _dentist, first.attachmentId),
      _status(404),
    );
  });

  test('the file name loses its folders', () async {
    final created =
        await repo.upload(_group, _bread, _pdf(r'C:\docs/otra\nota.pdf'));

    expect(created.fileName, 'nota.pdf');
  });

  test('rejects what the contract rejects', () async {
    await expectLater(
      repo.upload(
        _group,
        _bread,
        AttachmentFile(
          fileName: 'a.pdf',
          contentType: 'application/pdf',
          bytes: Uint8List.fromList([1, 2, 3, 4]),
        ),
      ),
      _status(400),
    );
    await expectLater(
      repo.upload(_group, _bread, _pdf('big.pdf', 10485761)),
      _status(413),
    );
    for (var i = 0; i < 10; i++) {
      await repo.upload(_group, _bread, _pdf());
    }
    await expectLater(
      repo.upload(_group, _bread, _pdf()),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 409)
            .having((e) => e.detail, 'detail', contains('10 adjuntos')),
      ),
    );
  });

  test('a task of another group or an unknown one is 404', () async {
    await expectLater(
      repo.list(DemoStore.playaGroupId, _dentist),
      _status(404),
    );
    await expectLater(repo.list('nope', _dentist), _status(404));
  });

  test('any member can add and delete on a done task', () async {
    store.completeTask(_group, _boiler);

    final created = await repo.upload(_group, _boiler, _pdf());
    await repo.delete(_group, _boiler, created.attachmentId);
  });

  test('changing, completing and reopening keep the count; the next task '
      'of a series starts with none', () async {
    await repo.upload(_group, _bread, _pdf());

    expect(
      store
          .updateTask(
            _group,
            _bread,
            const UpdateTaskRequest(title: PatchField.value('Pan')),
          )
          .attachmentCount,
      1,
    );
    final result = store.completeTask(_group, _bread);
    expect(result.completed.attachmentCount, 1);
    expect(result.next!.attachmentCount, 0);
    expect(store.reopenTask(_group, _bread).attachmentCount, 1);
  });

  test('deleting the task deletes its attachments', () async {
    store.deleteTask(_group, _dentist);

    expect(store.debugAttachmentCount, 0);
  });
}
