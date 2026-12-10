import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/features/calendar/data/calendar_providers.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';
import 'package:peary/features/errands/data/errands_providers.dart';
import 'package:peary/features/errands/data/errands_repository.dart';
import 'package:peary/core/models/user_ref.dart';

class _ControllableMeRepository implements MeRepository {
  @override
  Future<void> deleteAccount() => throw UnimplementedError();

  _ControllableMeRepository(this.onGetMe);

  Future<MeResponse> Function() onGetMe;

  @override
  Future<MeResponse> getMe() => onGetMe();

  @override
  Future<GroupDetail> acceptInvitation(String invitationId) =>
      throw UnimplementedError();

  @override
  Future<void> declineInvitation(String invitationId) =>
      throw UnimplementedError();
}

typedef _List = Future<ErrandsPage> Function(String groupId, _Query query);

typedef _Query = ({
  ErrandStatusFilter status,
  String? assignee,
  ErrandCategory? category,
  String? cursor,
});

class _ControllableErrandsRepository implements ErrandsRepository {
  _ControllableErrandsRepository({
    required this.onList,
    this.onComplete,
    this.onReopen,
    this.onUpdate,
    this.onDelete,
  });

  final _List onList;
  Future<CompleteErrandResponse> Function(String errandId)? onComplete;
  Future<Errand> Function(String errandId)? onReopen;
  Future<Errand> Function(String errandId)? onUpdate;
  Future<void> Function(String errandId)? onDelete;

  @override
  Future<ErrandsPage> listErrands(
    String groupId, {
    ErrandStatusFilter status = ErrandStatusFilter.open,
    String? assignee,
    ErrandCategory? category,
    String? from,
    String? to,
    String? cursor,
    int limit = 50,
  }) => onList(groupId, (
    status: status,
    assignee: assignee,
    category: category,
    cursor: cursor,
  ));

  @override
  Future<CompleteErrandResponse> completeErrand(
    String groupId,
    String errandId,
  ) => onComplete!(errandId);

  @override
  Future<Errand> reopenErrand(String groupId, String errandId) =>
      onReopen!(errandId);

  @override
  Future<Errand> updateErrand(
    String groupId,
    String errandId,
    UpdateErrandRequest request,
  ) => onUpdate!(errandId);

  @override
  Future<void> deleteErrand(String groupId, String errandId) =>
      onDelete!(errandId);

  @override
  Future<Errand> getErrand(String groupId, String errandId) =>
      throw UnimplementedError();

  @override
  Future<Errand> createErrand(String groupId, CreateErrandRequest request) =>
      throw UnimplementedError();
}

Errand _errand(
  String id, {
  String date = '2026-11-25',
  ErrandRecurrence recurrence = ErrandRecurrence.none,
  ErrandStatus status = ErrandStatus.open,
  UserRef? assignee,
}) {
  final now = DateTime.utc(2026, 11, 25, 10);
  return Errand(
    errandId: id,
    title: id,
    category: ErrandCategory.other,
    notes: null,
    assignee: assignee,
    date: date,
    startTime: null,
    endTime: null,
    location: null,
    recurrence: recurrence,
    reminder: ErrandReminder.none,
    status: status,
    completedAt: status == ErrandStatus.done ? now : null,
    completedBy: null,
    createdBy: null,
    createdAt: now,
    updatedAt: now,
  );
}

ErrandsPage _page(List<Errand> items, [String? nextCursor]) =>
    ErrandsPage(items: items, nextCursor: nextCursor);

void main() {
  DemoStore newStore() => DemoStore(now: DateTime(2026, 11, 25, 12));

  ProviderContainer newContainer(
    DemoStore store,
    ErrandsRepository errands, {
    MeRepository? me,
  }) {
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: true),
        ),
        demoStoreProvider.overrideWithValue(store),
        meRepositoryProvider.overrideWithValue(me ?? DemoMeRepository(store)),
        groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
        errandsRepositoryProvider.overrideWithValue(errands),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<ProviderContainer> loaded(
    DemoStore store,
    ErrandsRepository errands, {
    MeRepository? me,
  }) async {
    final container = newContainer(store, errands, me: me);
    await container.read(meProvider.future);
    await container.read(errandsListProvider.future);
    return container;
  }

  List<String> ids(ProviderContainer container) => [
    for (final e in container.read(errandsListProvider).value!.items)
      e.errandId,
  ];

  /// Casa is gone for the user: `/api/me` only has the beach house.
  (_ControllableMeRepository, void Function(bool)) removableFromCasa(
    DemoStore store,
  ) {
    final before = store.getMe();
    final after = MeResponse(
      userId: before.userId,
      name: before.name,
      email: before.email,
      groups: [
        before.groups.firstWhere((g) => g.groupId == DemoStore.playaGroupId),
      ],
      invitations: before.invitations,
    );
    var removed = false;
    return (
      _ControllableMeRepository(() async => removed ? after : before),
      (value) => removed = value,
    );
  }

  test('paginates, retries a failed page and drops repeated items', () async {
    var fail = true;
    final cursors = <String?>[];
    final container = await loaded(
      newStore(),
      _ControllableErrandsRepository(
        onList: (_, query) async {
          cursors.add(query.cursor);
          if (query.cursor == null) {
            return _page([_errand('a'), _errand('b')], 'two');
          }
          if (fail) {
            fail = false;
            throw const ApiException(statusCode: 500, message: 'Fallo.');
          }
          return _page([_errand('b'), _errand('c')]);
        },
      ),
    );
    final notifier = container.read(errandsListProvider.notifier);

    expect(await notifier.loadMore(), isA<ApiException>());
    expect(ids(container), ['a', 'b']);
    expect(
      container.read(errandsListProvider).value!.loadMoreError,
      isA<ApiException>(),
    );

    expect(await notifier.loadMore(), isNull);
    expect(ids(container), ['a', 'b', 'c']);
    expect(container.read(errandsListProvider).value!.hasMore, isFalse);
    expect(cursors, [null, 'two', 'two']);
  });

  test('the filters reach the repository', () async {
    final queries = <_Query>[];
    final container = await loaded(
      newStore(),
      _ControllableErrandsRepository(
        onList: (_, query) async {
          queries.add(query);
          return _page(const []);
        },
      ),
    );

    container.read(errandsStatusFilterProvider.notifier).set(ErrandStatus.done);
    await container.read(errandsListProvider.future);
    container.read(errandsMineFilterProvider.notifier).set(true);
    await container.read(errandsListProvider.future);
    container
        .read(errandsCategoryFilterProvider.notifier)
        .set(ErrandCategory.health);
    await container.read(errandsListProvider.future);

    expect(
      [
        for (final q in queries)
          '${q.status.name} ${q.assignee} ${q.category?.name}',
      ],
      ['open null null', 'done null null', 'done me null', 'done me health'],
    );
  });

  test('a 404 on the list refreshes /api/me and changes group', () async {
    final store = newStore();
    final (me, remove) = removableFromCasa(store);
    final container = newContainer(
      store,
      _ControllableErrandsRepository(
        onList: (groupId, _) async {
          if (groupId == DemoStore.casaGroupId) {
            remove(true);
            throw const ApiException(statusCode: 404, message: 'Not found');
          }
          return _page(const []);
        },
      ),
      me: me,
    );
    await container.read(meProvider.future);
    container.listen(errandsListProvider, (_, _) {});

    await pumpEventQueue();

    expect(container.read(currentGroupIdProvider), DemoStore.playaGroupId);
  });

  test('a 404 on a change refreshes /api/me and changes group', () async {
    final store = newStore();
    final (me, remove) = removableFromCasa(store);
    Future<T> gone<T>() async {
      remove(true);
      throw const ApiException(statusCode: 404, message: 'Not found');
    }

    final repo = _ControllableErrandsRepository(
      onList: (_, _) async => _page(const []),
      onUpdate: (_) => gone(),
      onComplete: (_) => gone(),
      onReopen: (_) => gone(),
      onDelete: (_) => gone(),
    );

    for (final action in <Future<void> Function(ErrandsListNotifier)>[
      (n) => n.updateErrand('a', const UpdateErrandRequest(title: 'Nuevo')),
      (n) => n.completeErrand('a'),
      (n) => n.reopenErrand('a'),
      (n) => n.deleteErrand('a'),
    ]) {
      remove(false);
      final container = await loaded(store, repo, me: me);

      await expectLater(
        action(container.read(errandsListProvider.notifier)),
        throwsA(isA<ApiException>()),
      );
      expect(container.read(currentGroupIdProvider), DemoStore.playaGroupId);
    }
  });

  test(
    'completing puts the next one in its place, once, and skips a done one',
    () async {
      final again = _errand('b', date: '2026-12-02');
      final container = await loaded(
        newStore(),
        _ControllableErrandsRepository(
          onList: (_, _) async => _page([_errand('a'), _errand('c'), again]),
          onComplete: (id) async => CompleteErrandResponse(
            completed: _errand(id, status: ErrandStatus.done),
            next: id == 'a'
                // Reused: it is in the list already.
                ? again
                // Reused, and done already.
                : _errand('d', status: ErrandStatus.done),
          ),
        ),
      );
      final notifier = container.read(errandsListProvider.notifier);

      await notifier.completeErrand('a');
      expect(ids(container), ['c', 'b']);

      await notifier.completeErrand('c');
      expect(ids(container), ['b']);
    },
  );

  test('under "Míos", a next one for everyone stays', () async {
    final container = await loaded(
      newStore(),
      _ControllableErrandsRepository(
        onList: (_, _) async => _page([_errand('a')]),
        onComplete: (_) async => CompleteErrandResponse(
          completed: _errand('a', status: ErrandStatus.done),
          next: _errand('b', date: '2026-11-26'),
        ),
      ),
    );
    container.read(errandsMineFilterProvider.notifier).set(true);
    await container.read(errandsListProvider.future);

    await container.read(errandsListProvider.notifier).completeErrand('a');

    expect(ids(container), ['b']);
  });

  test(
    'under "Míos" with no user yet, completing asks the API again',
    () async {
      const roberto = UserRef(userId: DemoStore.currentUserId, name: 'Roberto');
      final next = _errand('b', assignee: roberto);
      final me = Completer<MeResponse>();
      var lists = 0;
      final container = ProviderContainer(
        overrides: [
          meRepositoryProvider.overrideWithValue(
            _ControllableMeRepository(() => me.future),
          ),
          currentGroupIdProvider.overrideWithValue(DemoStore.casaGroupId),
          errandsRepositoryProvider.overrideWithValue(
            _ControllableErrandsRepository(
              onList: (_, _) async => _page([
                ++lists == 1 ? _errand('a', assignee: roberto) : next,
              ]),
              onComplete: (_) async => CompleteErrandResponse(
                completed: _errand('a', status: ErrandStatus.done),
                next: next,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(errandsMineFilterProvider.notifier).set(true);
      await container.read(errandsListProvider.future);

      await container.read(errandsListProvider.notifier).completeErrand('a');

      expect(lists, 2);
      expect(ids(container), ['b']);
    },
  );

  test(
    'a page asked for before a refresh is dropped, answer or error',
    () async {
      final oldPage = Completer<ErrandsPage>();
      final newPage = Completer<ErrandsPage>();
      final failing = Completer<ErrandsPage>();
      var firstPages = 0;
      final container = await loaded(
        newStore(),
        _ControllableErrandsRepository(
          onList: (_, query) {
            if (query.cursor == null) {
              final n = ++firstPages;
              return Future.value(_page([_errand('first-$n')], 'cursor-$n'));
            }
            return switch (query.cursor) {
              'cursor-1' => oldPage.future,
              'cursor-2' => newPage.future,
              _ => failing.future,
            };
          },
        ),
      );
      final notifier = container.read(errandsListProvider.notifier);

      final stale = notifier.loadMore();
      await notifier.refresh();
      final fresh = notifier.loadMore();
      oldPage.complete(_page([_errand('old')]));
      expect(await stale, isNull);
      expect(ids(container), ['first-2']);
      expect(container.read(errandsListProvider).value!.isLoadingMore, isTrue);

      newPage.complete(_page([_errand('new')], 'cursor-after'));
      expect(await fresh, isNull);
      expect(ids(container), ['first-2', 'new']);

      final failed = notifier.loadMore();
      await notifier.refresh();
      failing.completeError(const ApiException(statusCode: 500, message: 'No'));
      expect(await failed, isNull);
      expect(ids(container), ['first-3']);
      expect(container.read(errandsListProvider).value!.loadMoreError, isNull);
    },
  );

  test('a refresh that fails keeps the list, marked as old', () async {
    var firstPages = 0;
    var page2 = Completer<ErrandsPage>();
    final container = await loaded(
      newStore(),
      _ControllableErrandsRepository(
        onList: (_, query) async {
          if (query.cursor != null) return page2.future;
          if (++firstPages > 1) throw const ApiException(message: 'Sin red.');
          return _page([_errand('a')], 'cursor');
        },
      ),
    );
    final notifier = container.read(errandsListProvider.notifier);

    final dropped = notifier.loadMore();
    expect(await notifier.refresh(), isA<ApiException>());
    page2.complete(_page(const []));
    await dropped;
    page2 = Completer()..complete(_page([_errand('b')]));
    await notifier.loadMore();

    final list = container.read(errandsListProvider).value!;
    expect(ids(container), ['a', 'b']);
    expect(list.isLoadingMore, isFalse);
    expect(list.isStale, isTrue);
  });

  /// The calendar keeps its month while the user is on another tab, so every
  /// change to an errand must reach it.
  test('every change reaches the calendar', () async {
    final store = newStore();
    final container = await loaded(store, DemoErrandsRepository(store));
    final month = (groupId: DemoStore.casaGroupId, month: DateTime(2026, 12));
    container.listen(calendarMonthProvider(month), (_, _) {});
    Future<Map<String, bool>> on(String date) async {
      final data = await container.read(calendarMonthProvider(month).future);
      return {for (final e in data.errandsOn(date)) e.title: e.isDone};
    }

    final notifier = container.read(errandsListProvider.notifier);
    expect(await on('2026-12-10'), isNot(contains('Pagar la luz')));
    final created = await notifier.createErrand(
      const CreateErrandRequest(title: 'Pagar la luz', date: '2026-12-10'),
    );
    expect(await on('2026-12-10'), containsPair('Pagar la luz', false));

    await notifier.updateErrand(
      created.errandId,
      const UpdateErrandRequest(date: '2026-12-11'),
    );
    expect(await on('2026-12-10'), isNot(contains('Pagar la luz')));
    expect(await on('2026-12-11'), containsPair('Pagar la luz', false));

    await notifier.completeErrand(created.errandId);
    expect(await on('2026-12-11'), containsPair('Pagar la luz', true));
    await notifier.reopenErrand(created.errandId);
    expect(await on('2026-12-11'), containsPair('Pagar la luz', false));

    await notifier.deleteErrand(created.errandId);
    expect(await on('2026-12-11'), isNot(contains('Pagar la luz')));
  });
}
