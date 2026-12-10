import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/models/patch_field.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';
import 'package:peary/features/errands/data/errands_repository.dart';

const _group = DemoStore.casaGroupId;
const _bread = '22222222-2222-4222-8222-222222222222';
const _dentist = '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d';

void main() {
  late DateTime now;
  late DemoStore store;
  late DemoErrandsRepository repo;

  setUp(() {
    now = DateTime(2026, 11, 25, 12);
    store = DemoStore(clock: () => now);
    repo = DemoErrandsRepository(store);
  });

  Matcher rejects(int status, [String? field]) => throwsA(
    isA<ApiException>()
        .having((e) => e.statusCode, 'status', status)
        .having(
          (e) => e.validationErrors?.keys.toList(),
          'fields',
          field == null ? anything : contains(field),
        ),
  );

  test('has the dentist of the contract and one of the ITV', () async {
    final dentist = await repo.getErrand(_group, _dentist);
    expect(dentist.title, 'Dentista de Pablo');
    expect(dentist.category, ErrandCategory.health);
    expect(dentist.assignee?.name, 'Lucía');
    expect(dentist.startTime, '17:30');
    expect(dentist.endTime, '18:00');
    expect(dentist.location, 'Clínica Dental Sonrisas');
    expect(dentist.reminder, ErrandReminder.hour1);
    expect(dentist.attachmentCount, 2);

    final all = await repo.listErrands(_group);
    expect(all.items.map((e) => e.title), contains('Pasar la ITV'));
    expect(all.nextCursor, isNull);
  });

  test('every seeded errand follows the rules of the contract', () async {
    for (final group in [_group, DemoStore.playaGroupId]) {
      final all = await repo.listErrands(group, status: ErrandStatusFilter.all);
      for (final e in all.items) {
        expect(
          ErrandReminder.choices(wholeDay: e.isAllDay),
          contains(e.reminder),
          reason: e.title,
        );
        expect(e.endTime == null || e.startTime != null, isTrue);
      }
    }
  });

  test('"me" is mine or for everyone; "everyone" and a member too', () async {
    Future<Set<String?>> assignees(String filter) async => {
      for (final e in (await repo.listErrands(_group, assignee: filter)).items)
        e.assignee?.userId,
    };

    expect(await assignees('me'), {DemoStore.currentUserId, null});
    expect(await assignees('everyone'), {null});
    expect(await assignees(DemoStore.luciaUserId), {DemoStore.luciaUserId});
  });

  test('filters by category, status and dates', () async {
    final health = await repo.listErrands(
      _group,
      category: ErrandCategory.health,
    );
    expect(health.items, isNotEmpty);
    expect(
      health.items.every((e) => e.category == ErrandCategory.health),
      isTrue,
    );

    final done = await repo.listErrands(
      _group,
      status: ErrandStatusFilter.done,
    );
    expect(done.items, isNotEmpty);
    expect(done.items.every((e) => e.isDone), isTrue);

    final today = await repo.listErrands(
      _group,
      status: ErrandStatusFilter.all,
      from: '2026-11-25',
      to: '2026-11-25',
    );
    expect(today.items, isNotEmpty);
    expect(today.items.every((e) => e.date == '2026-11-25'), isTrue);

    await expectLater(
      repo.listErrands(_group, from: '2026-01-01', to: '2027-02-01'),
      rejects(400),
    );
  });

  test('pages through with the cursor, in the same order', () async {
    final all = await repo.listErrands(_group);
    final walked = <String>[];
    String? cursor;
    do {
      final page = await repo.listErrands(_group, cursor: cursor, limit: 2);
      walked.addAll(page.items.map((e) => e.errandId));
      cursor = page.nextCursor;
    } while (cursor != null);

    expect(walked, [for (final e in all.items) e.errandId]);
    await expectLater(
      repo.listErrands(_group, cursor: 'nonsense'),
      rejects(400),
    );
  });

  test('creates with the defaults, trimmed, and with the assignee', () async {
    final created = await repo.createErrand(
      _group,
      const CreateErrandRequest(
        title: '  Comprar pilas  ',
        date: '2026-11-30',
        notes: '   ',
        location: ' Ferretería ',
        assigneeId: DemoStore.pabloUserId,
      ),
    );

    expect(created.title, 'Comprar pilas');
    expect(created.category, ErrandCategory.other);
    expect(created.notes, isNull);
    expect(created.location, 'Ferretería');
    expect(created.assignee?.name, 'Pablo');
    expect(created.recurrence, ErrandRecurrence.none);
    expect(created.reminder, ErrandReminder.none);
    expect(created.createdBy?.userId, DemoStore.currentUserId);
    expect(
      (await repo.getErrand(_group, created.errandId)).title,
      created.title,
    );
  });

  test('rejects what the contract rejects, naming the field', () async {
    await expectLater(
      repo.createErrand(
        _group,
        const CreateErrandRequest(title: 'A', date: '1999-12-31'),
      ),
      rejects(400, 'date'),
    );
    await expectLater(
      repo.createErrand(
        _group,
        const CreateErrandRequest(
          title: 'A',
          date: '2026-11-30',
          reminder: ErrandReminder.hour1,
        ),
      ),
      rejects(400, 'reminder'),
    );
    await expectLater(
      repo.createErrand(
        _group,
        const CreateErrandRequest(
          title: 'A',
          date: '2026-11-30',
          assigneeId: 'stranger',
        ),
      ),
      rejects(400, 'assigneeId'),
    );
  });

  test(
    'a patch applies the rules to the result: nothing is cleared for you',
    () async {
      await expectLater(
        repo.updateErrand(
          _group,
          _dentist,
          const UpdateErrandRequest(startTime: PatchField.value(null)),
        ),
        rejects(400, 'endTime'),
      );
      await expectLater(
        repo.updateErrand(
          _group,
          _dentist,
          const UpdateErrandRequest(
            startTime: PatchField.value(null),
            endTime: PatchField.value(null),
          ),
        ),
        rejects(400, 'reminder'),
      );

      final wholeDay = await repo.updateErrand(
        _group,
        _dentist,
        const UpdateErrandRequest(
          startTime: PatchField.value(null),
          endTime: PatchField.value(null),
          reminder: ErrandReminder.dayBefore,
          assigneeId: PatchField.value(null),
        ),
      );
      expect(wholeDay.isAllDay, isTrue);
      expect(wholeDay.assignee, isNull);
      expect(wholeDay.title, 'Dentista de Pablo');
      expect(wholeDay.attachmentCount, 2);
    },
  );

  test('completing a done errand or reopening an open one is a 409', () async {
    await expectLater(repo.reopenErrand(_group, _dentist), rejects(409));
    await repo.completeErrand(_group, _dentist);
    await expectLater(repo.completeErrand(_group, _dentist), rejects(409));
    await expectLater(
      repo.updateErrand(
        _group,
        _dentist,
        const UpdateErrandRequest(title: 'A'),
      ),
      rejects(409),
    );
    final reopened = await repo.reopenErrand(_group, _dentist);
    expect(reopened.isDone, isFalse);
    expect(reopened.completedAt, isNull);
  });

  test('completing a repeating errand creates the next one once', () async {
    final first = await repo.completeErrand(_group, _bread);
    expect(first.completed.isDone, isTrue);
    expect(first.next?.date, '2026-11-26');
    expect(first.next?.category, ErrandCategory.shopping);
    expect(first.next?.createdBy?.userId, DemoStore.luciaUserId);
    expect(first.next?.attachmentCount, 0);

    await repo.reopenErrand(_group, _bread);
    final again = await repo.completeErrand(_group, _bread);
    expect(again.next?.errandId, first.next?.errandId);

    await repo.deleteErrand(_group, first.next!.errandId);
    await repo.reopenErrand(_group, _bread);
    expect((await repo.completeErrand(_group, _bread)).next, isNull);

    // Changing the series after a reopen starts a fresh one.
    await repo.reopenErrand(_group, _bread);
    await repo.updateErrand(
      _group,
      _bread,
      const UpdateErrandRequest(recurrence: ErrandRecurrence.weekly),
    );
    expect(
      (await repo.completeErrand(_group, _bread)).next?.date,
      '2026-12-02',
    );
  });

  test(
    'a monthly series keeps its day, and a late one is never overdue',
    () async {
      now = DateTime(2026, 1, 31, 10);
      final rent = await repo.createErrand(
        _group,
        const CreateErrandRequest(
          title: 'Alquiler',
          date: '2026-01-31',
          recurrence: ErrandRecurrence.monthly,
        ),
      );
      final february = await repo.completeErrand(_group, rent.errandId);
      expect(february.next?.date, '2026-02-28');
      now = DateTime(2026, 2, 28, 10);
      final march = await repo.completeErrand(_group, february.next!.errandId);
      expect(march.next?.date, '2026-03-31');

      now = DateTime(2026, 6, 10, 12);
      final late = await repo.completeErrand(_group, march.next!.errandId);
      expect(late.next?.date, '2026-06-30');
    },
  );

  test('errands of someone who leaves become for everyone', () async {
    store.removeMember(_group, DemoStore.luciaUserId);

    final all = await repo.listErrands(_group, status: ErrandStatusFilter.all);

    expect(
      all.items.any((e) => e.assignee?.userId == DemoStore.luciaUserId),
      isFalse,
    );
  });

  test('a deleted account leaves its errands without author', () async {
    store.deleteAccount();

    final left = store.debugPeekErrands(_group)!;

    expect(left, isNotEmpty);
    expect(
      left.any(
        (e) =>
            e.createdBy?.userId == DemoStore.currentUserId ||
            e.completedBy?.userId == DemoStore.currentUserId ||
            e.assignee?.userId == DemoStore.currentUserId,
      ),
      isFalse,
    );
  });

  test('a group that is not mine is a 404', () async {
    await expectLater(repo.listErrands('nope'), rejects(404));
    await expectLater(repo.getErrand(_group, 'nope'), rejects(404));
  });
}
