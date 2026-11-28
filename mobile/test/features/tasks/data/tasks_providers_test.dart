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

class _ControllableMeRepository implements MeRepository {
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
  TaskUserRef? assignee,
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
        ? const TaskUserRef(userId: DemoStore.currentUserId, name: 'Roberto')
        : null,
    createdBy: const TaskUserRef(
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
  });
}
