import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';
import 'package:peary/features/tasks/data/tasks_repository.dart';
import 'package:peary/core/models/user_ref.dart';
import 'package:peary/core/models/patch_field.dart';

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

class _ControllableTasksRepository implements TasksRepository {

  @override
  Future<TasksPage> listTasksInRange(
    String groupId, {
    required String from,
    required String to,
    String? cursor,
    int limit = 100,
  }) =>
      throw UnimplementedError();
  _ControllableTasksRepository({
    required this.onListTasks,
    this.onCompleteTask,
    this.onReopenTask,
    this.onUpdateTask,
    this.onDeleteTask,
  });

  Future<TasksPage> Function(
    String groupId, {
    TaskStatus status,
    String? assignee,
    String? cursor,
    int limit,
  }) onListTasks;

  Future<CompleteTaskResponse> Function(String groupId, String taskId)?
      onCompleteTask;
  Future<TaskItem> Function(String groupId, String taskId)? onReopenTask;
  Future<TaskItem> Function(
    String groupId,
    String taskId,
    UpdateTaskRequest request,
  )? onUpdateTask;
  Future<void> Function(String groupId, String taskId)? onDeleteTask;

  @override
  Future<TasksPage> listTasks(
    String groupId, {
    TaskStatus status = TaskStatus.open,
    String? assignee,
    String? cursor,
    int limit = 50,
  }) =>
      onListTasks(
        groupId,
        status: status,
        assignee: assignee,
        cursor: cursor,
        limit: limit,
      );

  @override
  Future<CompleteTaskResponse> completeTask(String groupId, String taskId) =>
      onCompleteTask!(groupId, taskId);

  @override
  Future<TaskItem> reopenTask(String groupId, String taskId) =>
      onReopenTask!(groupId, taskId);

  @override
  Future<TaskItem> updateTask(
    String groupId,
    String taskId,
    UpdateTaskRequest request,
  ) =>
      onUpdateTask!(groupId, taskId, request);

  @override
  Future<void> deleteTask(String groupId, String taskId) =>
      onDeleteTask!(groupId, taskId);

  @override
  Future<TaskItem> getTask(String groupId, String taskId) =>
      throw UnimplementedError();

  @override
  Future<TaskItem> createTask(String groupId, CreateTaskRequest request) =>
      throw UnimplementedError();
}

TaskItem _makeTask({
  required String id,
  required String title,
  String? dueDate,
  TaskRecurrence recurrence = TaskRecurrence.none,
  TaskStatus status = TaskStatus.open,
  UserRef? assignee,
}) {
  final now = DateTime.utc(2026, 11, 25, 10, 0);
  return TaskItem(
    taskId: id,
    title: title,
    notes: null,
    assignee: assignee,
    dueDate: dueDate,
    dueTime: null,
    recurrence: recurrence,
    reminderMinutesBefore: null,
    status: status,
    completedAt: status == TaskStatus.done ? now : null,
    completedBy: status == TaskStatus.done
        ? const UserRef(userId: DemoStore.currentUserId, name: 'Roberto')
        : null,
    createdBy: const UserRef(
      userId: DemoStore.currentUserId,
      name: 'Roberto',
    ),
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('Tasks providers', () {
    test('paginates with loadMore, retries after loadMore error, and deduplicates items',
        () async {
      final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
      var failPage2Once = true;
      final cursorsReceived = <String?>[];

      final tasksRepo = _ControllableTasksRepository(
        onListTasks: (
          groupId, {
          status = TaskStatus.open,
          assignee,
          cursor,
          limit = 50,
        }) async {
          cursorsReceived.add(cursor);
          if (cursor == null) {
            return TasksPage(
              items: [
                _makeTask(id: 't1', title: 'Tarea 1', dueDate: '2026-11-25'),
                _makeTask(id: 't2', title: 'Tarea 2', dueDate: '2026-11-26'),
              ],
              nextCursor: 'cursor-2',
            );
          }
          if (failPage2Once) {
            failPage2Once = false;
            throw const ApiException(
              statusCode: 500,
              message: 'Fallo al cargar más.',
            );
          }
          return TasksPage(
            items: [
              // Include t2 again to verify deduplication.
              _makeTask(id: 't2', title: 'Tarea 2', dueDate: '2026-11-26'),
              _makeTask(id: 't3', title: 'Tarea 3', dueDate: '2026-11-27'),
            ],
            nextCursor: null,
          );
        },
      );

      final container = ProviderContainer(
        overrides: [
          meRepositoryProvider.overrideWithValue(DemoMeRepository(store)),
          groupsRepositoryProvider.overrideWithValue(
            DemoGroupsRepository(store),
          ),
          tasksRepositoryProvider.overrideWithValue(tasksRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(meProvider.future);
      final page1 = await container.read(tasksListProvider.future);
      expect(page1.items.map((t) => t.taskId), ['t1', 't2']);
      expect(page1.hasMore, isTrue);

      // First loadMore fails: keeps existing items and records loadMoreError.
      final firstError =
          await container.read(tasksListProvider.notifier).loadMore();
      expect(firstError, isA<ApiException>());
      final afterError = container.read(tasksListProvider).value!;
      expect(afterError.items.map((t) => t.taskId), ['t1', 't2']);
      expect(afterError.hasMore, isTrue);
      expect(afterError.loadMoreError, isA<ApiException>());

      // Retry succeeds: appends deduplicated page 2 and clears cursor.
      final retryError =
          await container.read(tasksListProvider.notifier).loadMore();
      expect(retryError, isNull);
      final afterPage2 = container.read(tasksListProvider).value!;
      expect(afterPage2.items.map((t) => t.taskId), ['t1', 't2', 't3']);
      expect(afterPage2.hasMore, isFalse);
      expect(afterPage2.loadMoreError, isNull);
      expect(cursorsReceived, [null, 'cursor-2', 'cursor-2']);
    });

    test('assignee filter forwards to repository and resets when switching groups',
        () async {
      final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
      final recordedAssignees = <String?>[];
      final tasksRepo = _ControllableTasksRepository(
        onListTasks: (
          groupId, {
          status = TaskStatus.open,
          assignee,
          cursor,
          limit = 50,
        }) async {
          recordedAssignees.add(assignee);
          return store.listTasks(
            groupId,
            status: status,
            assignee: assignee,
            cursor: cursor,
            limit: limit,
          );
        },
      );

      final container = ProviderContainer(
        overrides: [
          meRepositoryProvider.overrideWithValue(DemoMeRepository(store)),
          groupsRepositoryProvider.overrideWithValue(
            DemoGroupsRepository(store),
          ),
          tasksRepositoryProvider.overrideWithValue(tasksRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(meProvider.future);
      await container.read(tasksListProvider.future);

      container
          .read(tasksAssigneeFilterProvider.notifier)
          .setAssignee(DemoStore.pabloUserId);
      await container.read(tasksListProvider.future);
      expect(recordedAssignees, [null, DemoStore.pabloUserId]);

      // Switch group -> assignee filter resets to null.
      container
          .read(selectedGroupIdProvider.notifier)
          .select(DemoStore.playaGroupId);
      expect(container.read(tasksAssigneeFilterProvider), isNull);
      await container.read(tasksListProvider.future);
      expect(recordedAssignees.last, isNull);
    });

    test('404 on listTasks refreshes meProvider and switches to remaining group',
        () async {
      final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
      final staleMe = store.getMe();
      final updatedMe = MeResponse(
        userId: staleMe.userId,
        name: staleMe.name,
        email: staleMe.email,
        groups: [
          staleMe.groups.firstWhere((g) => g.groupId == DemoStore.playaGroupId),
        ],
        invitations: staleMe.invitations,
      );
      var meCalls = 0;

      final meRepo = _ControllableMeRepository(() async {
        meCalls++;
        return meCalls == 1 ? staleMe : updatedMe;
      });
      final tasksRepo = _ControllableTasksRepository(
        onListTasks: (
          groupId, {
          status = TaskStatus.open,
          assignee,
          cursor,
          limit = 50,
        }) async {
          if (groupId == DemoStore.casaGroupId) {
            throw const ApiException(statusCode: 404, message: 'Not found');
          }
          return store.listTasks(groupId, status: status, assignee: assignee);
        },
      );

      final container = ProviderContainer(
        overrides: [
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(
            DemoGroupsRepository(store),
          ),
          tasksRepositoryProvider.overrideWithValue(tasksRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(meProvider.future);
      expect(container.read(currentGroupIdProvider), DemoStore.casaGroupId);

      final sub = container.listen(tasksListProvider, (_, _) {});
      addTearDown(sub.close);

      final state = await container.read(tasksListProvider.future);
      expect(meCalls, 2);
      expect(container.read(currentGroupIdProvider), DemoStore.playaGroupId);
      expect(
        state.items.any((t) => t.title == 'Llamar al electricista'),
        isTrue,
      );
    });

    test('completeTask does not duplicate an existing next task and skips a done next task',
        () async {
      final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
      final task1 = _makeTask(
        id: 't1',
        title: 'Regar',
        dueDate: '2026-11-25',
        recurrence: TaskRecurrence.weekly,
      );
      final task2 = _makeTask(
        id: 't2',
        title: 'Regar',
        dueDate: '2026-12-02',
        recurrence: TaskRecurrence.weekly,
      );
      final task3 = _makeTask(
        id: 't3',
        title: 'Limpiar',
        dueDate: '2026-11-25',
        recurrence: TaskRecurrence.weekly,
      );
      final doneNext = _makeTask(
        id: 't4',
        title: 'Limpiar',
        dueDate: '2026-12-02',
        recurrence: TaskRecurrence.weekly,
        status: TaskStatus.done,
      );

      final tasksRepo = _ControllableTasksRepository(
        onListTasks: (
          groupId, {
          status = TaskStatus.open,
          assignee,
          cursor,
          limit = 50,
        }) async =>
            TasksPage(items: [task1, task3, task2], nextCursor: null),
        onCompleteTask: (groupId, taskId) async {
          if (taskId == 't1') {
            return CompleteTaskResponse(
              completed: _makeTask(
                id: 't1',
                title: 'Regar',
                dueDate: '2026-11-25',
                recurrence: TaskRecurrence.weekly,
                status: TaskStatus.done,
              ),
              // Reused next task that is already in the open list!
              next: task2,
            );
          }
          return CompleteTaskResponse(
            completed: _makeTask(
              id: 't3',
              title: 'Limpiar',
              dueDate: '2026-11-25',
              recurrence: TaskRecurrence.weekly,
              status: TaskStatus.done,
            ),
            // Previously created next task that was already completed!
            next: doneNext,
          );
        },
      );

      final container = ProviderContainer(
        overrides: [
          meRepositoryProvider.overrideWithValue(DemoMeRepository(store)),
          groupsRepositoryProvider.overrideWithValue(
            DemoGroupsRepository(store),
          ),
          tasksRepositoryProvider.overrideWithValue(tasksRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(meProvider.future);
      await container.read(tasksListProvider.future);

      await container.read(tasksListProvider.notifier).completeTask('t1');
      final afterFirst = container.read(tasksListProvider).value!.items;
      expect(afterFirst.map((t) => t.taskId).toList(), ['t3', 't2']);

      await container.read(tasksListProvider.notifier).completeTask('t3');
      final afterSecond = container.read(tasksListProvider).value!.items;
      expect(afterSecond.map((t) => t.taskId).toList(), ['t2']);
    });

    test('404 on task mutations refreshes /api/me and switches group when removed',
        () async {
      final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
      final staleMe = store.getMe();
      final updatedMe = MeResponse(
        userId: staleMe.userId,
        name: staleMe.name,
        email: staleMe.email,
        groups: [
          staleMe.groups.firstWhere((g) => g.groupId == DemoStore.playaGroupId),
        ],
        invitations: staleMe.invitations,
      );
      var removedFromCasa = false;

      final meRepo = _ControllableMeRepository(
        () async => removedFromCasa ? updatedMe : staleMe,
      );
      final tasksRepo = _ControllableTasksRepository(
        onListTasks: (
          groupId, {
          status = TaskStatus.open,
          assignee,
          cursor,
          limit = 50,
        }) async =>
            store.listTasks(groupId, status: status, assignee: assignee),
        onUpdateTask: (_, _, _) async {
          removedFromCasa = true;
          throw const ApiException(statusCode: 404, message: 'Not found');
        },
        onReopenTask: (_, _) async {
          removedFromCasa = true;
          throw const ApiException(statusCode: 404, message: 'Not found');
        },
        onDeleteTask: (_, _) async {
          removedFromCasa = true;
          throw const ApiException(statusCode: 404, message: 'Not found');
        },
      );

      for (final action in <Future<void> Function(ProviderContainer)>[
        (c) => c.read(tasksListProvider.notifier).updateTask(
              't1',
              const UpdateTaskRequest(title: PatchField.value('Nuevo')),
            ),
        (c) => c.read(tasksListProvider.notifier).reopenTask('t1'),
        (c) => c.read(tasksListProvider.notifier).deleteTask('t1'),
      ]) {
        removedFromCasa = false;
        final container = ProviderContainer(
          overrides: [
            meRepositoryProvider.overrideWithValue(meRepo),
            groupsRepositoryProvider.overrideWithValue(
              DemoGroupsRepository(store),
            ),
            tasksRepositoryProvider.overrideWithValue(tasksRepo),
          ],
        );
        addTearDown(container.dispose);

        await container.read(meProvider.future);
        await container.read(tasksListProvider.future);

        await expectLater(
          action(container),
          throwsA(
            isA<ApiException>().having((e) => e.isNotFound, '404', isTrue),
          ),
        );
        expect(
          container.read(currentGroupIdProvider),
          DemoStore.playaGroupId,
        );
      }
    });

    test(
        'drops stale loadMore result and error when refresh runs while loadMore is in flight',
        () async {
      final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
      final stalePage2Completer = Completer<TasksPage>();
      final freshPage2Completer = Completer<TasksPage>();
      final staleErrorCompleter = Completer<TasksPage>();
      var firstPageCall = 0;

      final tasksRepo = _ControllableTasksRepository(
        onListTasks: (
          groupId, {
          status = TaskStatus.open,
          assignee,
          cursor,
          limit = 50,
        }) {
          if (cursor == null) {
            firstPageCall++;
            if (firstPageCall == 1) {
              return Future.value(
                TasksPage(
                  items: [
                    _makeTask(id: 'old-1', title: 'Antigua 1', dueDate: '2026-11-25'),
                  ],
                  nextCursor: 'cursor-old',
                ),
              );
            }
            if (firstPageCall == 2) {
              return Future.value(
                TasksPage(
                  items: [
                    _makeTask(id: 'new-1', title: 'Nueva 1', dueDate: '2026-11-25'),
                  ],
                  nextCursor: 'cursor-new',
                ),
              );
            }
            return Future.value(
              TasksPage(
                items: [
                  _makeTask(id: 'latest-1', title: 'Última 1', dueDate: '2026-11-25'),
                ],
                nextCursor: 'cursor-latest',
              ),
            );
          }
          if (cursor == 'cursor-old') return stalePage2Completer.future;
          if (cursor == 'cursor-new') return freshPage2Completer.future;
          return staleErrorCompleter.future;
        },
      );

      final container = ProviderContainer(
        overrides: [
          meRepositoryProvider.overrideWithValue(DemoMeRepository(store)),
          groupsRepositoryProvider.overrideWithValue(
            DemoGroupsRepository(store),
          ),
          tasksRepositoryProvider.overrideWithValue(tasksRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(meProvider.future);
      final initial = await container.read(tasksListProvider.future);
      expect(initial.items.map((t) => t.taskId), ['old-1']);

      // Start loadMore on generation 1 and hold it open.
      final staleLoadMoreFuture =
          container.read(tasksListProvider.notifier).loadMore();
      expect(container.read(tasksListProvider).value!.isLoadingMore, isTrue);

      // Refresh starts generation 2 and replaces page 1 with a new cursor.
      await container.read(tasksListProvider.notifier).refresh();
      final afterRefresh = container.read(tasksListProvider).value!;
      expect(afterRefresh.items.map((t) => t.taskId), ['new-1']);
      expect(afterRefresh.nextCursor, 'cursor-new');
      expect(afterRefresh.isLoadingMore, isFalse);

      // Start a new loadMore on generation 2 while the stale one is still open.
      final freshLoadMoreFuture =
          container.read(tasksListProvider.notifier).loadMore();
      expect(container.read(tasksListProvider).value!.isLoadingMore, isTrue);

      // Complete the stale generation-1 loadMore: must be ignored completely.
      stalePage2Completer.complete(
        TasksPage(
          items: [
            _makeTask(id: 'old-2', title: 'Antigua 2', dueDate: '2026-11-26'),
          ],
          nextCursor: null,
        ),
      );
      expect(await staleLoadMoreFuture, isNull);

      final stillLoadingFresh = container.read(tasksListProvider).value!;
      expect(stillLoadingFresh.items.map((t) => t.taskId), ['new-1']);
      expect(stillLoadingFresh.nextCursor, 'cursor-new');
      expect(stillLoadingFresh.isLoadingMore, isTrue);

      // Complete the generation-2 loadMore: appends cleanly to the refreshed page.
      freshPage2Completer.complete(
        TasksPage(
          items: [
            _makeTask(id: 'new-2', title: 'Nueva 2', dueDate: '2026-11-26'),
          ],
          nextCursor: 'cursor-after-new-2',
        ),
      );
      expect(await freshLoadMoreFuture, isNull);

      final afterFresh = container.read(tasksListProvider).value!;
      expect(afterFresh.items.map((t) => t.taskId), ['new-1', 'new-2']);
      expect(afterFresh.nextCursor, 'cursor-after-new-2');
      expect(afterFresh.isLoadingMore, isFalse);

      // Stale loadMore error after a refresh must also be dropped.
      final failingLoadMore =
          container.read(tasksListProvider.notifier).loadMore();
      await container.read(tasksListProvider.notifier).refresh();
      staleErrorCompleter.completeError(
        const ApiException(statusCode: 500, message: 'Stale failure'),
      );
      expect(await failingLoadMore, isNull);

      final finalState = container.read(tasksListProvider).value!;
      expect(finalState.items.map((t) => t.taskId), ['latest-1']);
      expect(finalState.nextCursor, 'cursor-latest');
      expect(finalState.loadMoreError, isNull);
    });

    test('a refresh that fails during loadMore lets it be tried again, and the '
        'list stays stale', () async {
      final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
      var firstPages = 0;
      var page2 = Completer<TasksPage>();
      final tasksRepo = _ControllableTasksRepository(
        onListTasks: (
          groupId, {
          status = TaskStatus.open,
          assignee,
          cursor,
          limit = 50,
        }) async {
          if (cursor != null) return page2.future;
          if (++firstPages > 1) throw const ApiException(message: 'Sin red.');
          return TasksPage(
            items: [_makeTask(id: '1', title: 'Uno', dueDate: '2026-11-25')],
            nextCursor: 'cursor',
          );
        },
      );
      final container = ProviderContainer(
        overrides: [
          meRepositoryProvider.overrideWithValue(DemoMeRepository(store)),
          groupsRepositoryProvider.overrideWithValue(
            DemoGroupsRepository(store),
          ),
          tasksRepositoryProvider.overrideWithValue(tasksRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(meProvider.future);
      await container.read(tasksListProvider.future);
      final notifier = container.read(tasksListProvider.notifier);

      final dropped = notifier.loadMore();
      expect(await notifier.refresh(), isA<ApiException>());
      page2.complete(const TasksPage(items: [], nextCursor: null));
      await dropped;
      page2 = Completer()
        ..complete(
          TasksPage(
            items: [_makeTask(id: '2', title: 'Dos', dueDate: '2026-11-26')],
            nextCursor: null,
          ),
        );
      await notifier.loadMore();

      final list = container.read(tasksListProvider).value!;
      expect(list.items.map((t) => t.taskId), ['1', '2']);
      expect(list.isLoadingMore, isFalse);
      expect(list.isStale, isTrue);
    });

    test(
        'completeTask under me filter falls back to refresh when meProvider has not loaded',
        () async {
      final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
      final meCompleter = Completer<MeResponse>();
      var listCalls = 0;

      const roberto = UserRef(
        userId: DemoStore.currentUserId,
        name: 'Roberto',
      );
      final task1 = _makeTask(
        id: 't1',
        title: 'Regar plantas',
        dueDate: '2026-11-25',
        recurrence: TaskRecurrence.daily,
        assignee: roberto,
      );
      final nextTask = _makeTask(
        id: 't2',
        title: 'Regar plantas',
        dueDate: '2026-11-26',
        recurrence: TaskRecurrence.daily,
        assignee: roberto,
      );

      final tasksRepo = _ControllableTasksRepository(
        onListTasks: (
          groupId, {
          status = TaskStatus.open,
          assignee,
          cursor,
          limit = 50,
        }) async {
          listCalls++;
          if (listCalls == 1) {
            return TasksPage(items: [task1], nextCursor: null);
          }
          return TasksPage(items: [nextTask], nextCursor: null);
        },
        onCompleteTask: (groupId, taskId) async => CompleteTaskResponse(
          completed: _makeTask(
            id: 't1',
            title: 'Regar plantas',
            dueDate: '2026-11-25',
            recurrence: TaskRecurrence.daily,
            status: TaskStatus.done,
            assignee: roberto,
          ),
          next: nextTask,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          meRepositoryProvider.overrideWithValue(
            _ControllableMeRepository(() => meCompleter.future),
          ),
          currentGroupIdProvider.overrideWithValue(DemoStore.casaGroupId),
          groupsRepositoryProvider.overrideWithValue(
            DemoGroupsRepository(store),
          ),
          tasksRepositoryProvider.overrideWithValue(tasksRepo),
        ],
      );
      addTearDown(container.dispose);

      container.read(tasksAssigneeFilterProvider.notifier).setAssignee('me');
      final initial = await container.read(tasksListProvider.future);
      expect(initial.items.map((t) => t.taskId), ['t1']);
      expect(container.read(meProvider).value, isNull);

      await container.read(tasksListProvider.notifier).completeTask('t1');

      // Refreshed from the repository instead of silently dropping nextTask.
      expect(listCalls, 2);
      expect(
        container.read(tasksListProvider).value!.items.map((t) => t.taskId),
        ['t2'],
      );
    });

    test('resets member assignee filter to null when that member leaves the group',
        () async {
      final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
      final container = ProviderContainer(
        overrides: [
          meRepositoryProvider.overrideWithValue(DemoMeRepository(store)),
          groupsRepositoryProvider.overrideWithValue(
            DemoGroupsRepository(store),
          ),
          tasksRepositoryProvider.overrideWithValue(DemoTasksRepository(store)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(meProvider.future);
      await container.read(currentGroupProvider.future);

      final filterSub = container.listen(tasksAssigneeFilterProvider, (_, _) {});
      addTearDown(filterSub.close);

      container
          .read(tasksAssigneeFilterProvider.notifier)
          .setAssignee(DemoStore.pabloUserId);
      expect(
        container.read(tasksAssigneeFilterProvider),
        DemoStore.pabloUserId,
      );

      // Remove Pablo from the group -> filter resets to null ("Todas").
      await container
          .read(currentGroupProvider.notifier)
          .removeMember(DemoStore.pabloUserId);
      expect(container.read(tasksAssigneeFilterProvider), isNull);

      // Special filters ('me' and 'unassigned') are not reset when a member leaves.
      container.read(tasksAssigneeFilterProvider.notifier).setAssignee('me');
      await container
          .read(currentGroupProvider.notifier)
          .removeMember(DemoStore.luciaUserId);
      expect(container.read(tasksAssigneeFilterProvider), 'me');
    });
  });
}
