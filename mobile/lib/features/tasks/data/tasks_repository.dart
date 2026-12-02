import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/config.dart';
import '../../../core/demo/demo_store.dart';
import '../../calendar/data/calendar_providers.dart';
import '../../groups/data/group_dtos.dart';
import '../../groups/data/groups_repository.dart';
import '../../me/data/me_repository.dart';
import 'task_dtos.dart';
import 'task_grouping.dart';

abstract interface class TasksRepository {
  Future<TasksPage> listTasks(
    String groupId, {
    TaskStatus status = TaskStatus.open,
    String? assignee,
    String? cursor,
    int limit = 50,
  });

  /// Dated tasks between [from] and [to] (both included, `yyyy-MM-dd`), open
  /// and done (`status=all`), for the calendar. Follow `nextCursor` for more.
  Future<TasksPage> listTasksInRange(
    String groupId, {
    required String from,
    required String to,
    String? cursor,
    int limit = 100,
  });

  Future<TaskItem> getTask(String groupId, String taskId);

  Future<TaskItem> createTask(String groupId, CreateTaskRequest request);

  Future<TaskItem> updateTask(
    String groupId,
    String taskId,
    UpdateTaskRequest request,
  );

  Future<void> deleteTask(String groupId, String taskId);

  Future<CompleteTaskResponse> completeTask(String groupId, String taskId);

  Future<TaskItem> reopenTask(String groupId, String taskId);
}

class HttpTasksRepository implements TasksRepository {
  const HttpTasksRepository(this._client);

  final ApiClient _client;

  @override
  Future<TasksPage> listTasks(
    String groupId, {
    TaskStatus status = TaskStatus.open,
    String? assignee,
    String? cursor,
    int limit = 50,
  }) async {
    final query = <String, dynamic>{
      'status': status.apiValue,
      'limit': limit,
      if (assignee != null && assignee.isNotEmpty) 'assignee': assignee,
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final json = await _client.getJson(
      '/api/groups/$groupId/tasks',
      queryParameters: query,
    );
    return TasksPage.fromJson(json);
  }

  @override
  Future<TasksPage> listTasksInRange(
    String groupId, {
    required String from,
    required String to,
    String? cursor,
    int limit = 100,
  }) async {
    final json = await _client.getJson(
      '/api/groups/$groupId/tasks',
      queryParameters: <String, dynamic>{
        'status': 'all',
        'from': from,
        'to': to,
        'limit': limit,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return TasksPage.fromJson(json);
  }

  @override
  Future<TaskItem> getTask(String groupId, String taskId) async {
    final json = await _client.getJson('/api/groups/$groupId/tasks/$taskId');
    return TaskItem.fromJson(json);
  }

  @override
  Future<TaskItem> createTask(
    String groupId,
    CreateTaskRequest request,
  ) async {
    final json = await _client.postJson(
      '/api/groups/$groupId/tasks',
      data: request.toJson(),
    );
    return TaskItem.fromJson(json);
  }

  @override
  Future<TaskItem> updateTask(
    String groupId,
    String taskId,
    UpdateTaskRequest request,
  ) async {
    final json = await _client.patchJson(
      '/api/groups/$groupId/tasks/$taskId',
      data: request.toJson(),
    );
    return TaskItem.fromJson(json);
  }

  @override
  Future<void> deleteTask(String groupId, String taskId) async {
    await _client.deleteNoContent('/api/groups/$groupId/tasks/$taskId');
  }

  @override
  Future<CompleteTaskResponse> completeTask(
    String groupId,
    String taskId,
  ) async {
    final json = await _client.postJson(
      '/api/groups/$groupId/tasks/$taskId/complete',
    );
    return CompleteTaskResponse.fromJson(json);
  }

  @override
  Future<TaskItem> reopenTask(String groupId, String taskId) async {
    final json = await _client.postJson(
      '/api/groups/$groupId/tasks/$taskId/reopen',
    );
    return TaskItem.fromJson(json);
  }
}

class DemoTasksRepository implements TasksRepository {
  const DemoTasksRepository(this._store);

  final DemoStore _store;

  @override
  Future<TasksPage> listTasks(
    String groupId, {
    TaskStatus status = TaskStatus.open,
    String? assignee,
    String? cursor,
    int limit = 50,
  }) async {
    return _store.listTasks(
      groupId,
      status: status,
      assignee: assignee,
      cursor: cursor,
      limit: limit,
    );
  }

  @override
  Future<TasksPage> listTasksInRange(
    String groupId, {
    required String from,
    required String to,
    String? cursor,
    int limit = 100,
  }) async =>
      _store.listTasksInRange(
        groupId,
        from: from,
        to: to,
        cursor: cursor,
        limit: limit,
      );

  @override
  Future<TaskItem> getTask(String groupId, String taskId) async =>
      _store.getTask(groupId, taskId);

  @override
  Future<TaskItem> createTask(
    String groupId,
    CreateTaskRequest request,
  ) async =>
      _store.createTask(groupId, request);

  @override
  Future<TaskItem> updateTask(
    String groupId,
    String taskId,
    UpdateTaskRequest request,
  ) async =>
      _store.updateTask(groupId, taskId, request);

  @override
  Future<void> deleteTask(String groupId, String taskId) async =>
      _store.deleteTask(groupId, taskId);

  @override
  Future<CompleteTaskResponse> completeTask(
    String groupId,
    String taskId,
  ) async =>
      _store.completeTask(groupId, taskId);

  @override
  Future<TaskItem> reopenTask(String groupId, String taskId) async =>
      _store.reopenTask(groupId, taskId);
}

final tasksRepositoryProvider = Provider<TasksRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.demoMode) {
    return DemoTasksRepository(ref.watch(demoStoreProvider));
  }
  return HttpTasksRepository(ref.watch(apiClientProvider));
});

class TasksStatusFilterNotifier extends Notifier<TaskStatus> {
  @override
  TaskStatus build() => TaskStatus.open;

  void setStatus(TaskStatus status) {
    state = status;
  }
}

final tasksStatusFilterProvider =
    NotifierProvider<TasksStatusFilterNotifier, TaskStatus>(
  TasksStatusFilterNotifier.new,
);

/// Active `assignee` filter for `GET /api/groups/{groupId}/tasks`:
/// `null` (all), `'me'`, `'unassigned'`, or a member's `userId`.
///
/// Resets automatically whenever [currentGroupIdProvider] changes so a
/// member-specific filter never leaks into another group, and resets to `null`
/// ("Todas") if the selected member is no longer in `group.members`.
class TasksAssigneeFilterNotifier extends Notifier<String?> {
  @override
  String? build() {
    final groupId = ref.watch(currentGroupIdProvider);
    if (groupId != null) {
      ref.listen<AsyncValue<GroupDetail?>>(currentGroupProvider, (_, next) {
        final group = next.value;
        if (group == null || group.groupId != groupId) return;
        _resetIfRemovedMember(group);
      });
    }
    return null;
  }

  void setAssignee(String? assignee) {
    state = (assignee == null || assignee.isEmpty) ? null : assignee;
  }

  void _resetIfRemovedMember(GroupDetail group) {
    final current = state;
    if (current == null || current == 'me' || current == 'unassigned') return;
    if (!group.members.any((member) => member.userId == current)) {
      state = null;
    }
  }
}

final tasksAssigneeFilterProvider =
    NotifierProvider<TasksAssigneeFilterNotifier, String?>(
  TasksAssigneeFilterNotifier.new,
);

/// Paginated state for the tasks list.
class TasksListState {
  const TasksListState({
    required this.items,
    required this.nextCursor,
    this.isLoadingMore = false,
    this.loadMoreError,
    this.isStale = false,
  });

  static const TasksListState empty = TasksListState(
    items: [],
    nextCursor: null,
  );

  final List<TaskItem> items;
  final String? nextCursor;
  final bool isLoadingMore;
  final Object? loadMoreError;

  /// The last refresh failed: what was saved before it may be missing.
  final bool isStale;

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;

  TasksListState copyWith({
    List<TaskItem>? items,
    String? Function()? nextCursor,
    bool? isLoadingMore,
    Object? Function()? loadMoreError,
    bool? isStale,
  }) {
    return TasksListState(
      items: items ?? this.items,
      nextCursor: nextCursor != null ? nextCursor() : this.nextCursor,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      loadMoreError:
          loadMoreError != null ? loadMoreError() : this.loadMoreError,
      isStale: isStale ?? this.isStale,
    );
  }
}

class TasksListNotifier extends AsyncNotifier<TasksListState> {
  int _generation = 0;

  @override
  FutureOr<TasksListState> build() {
    ++_generation;
    final groupId = ref.watch(currentGroupIdProvider);
    final status = ref.watch(tasksStatusFilterProvider);
    final assignee = ref.watch(tasksAssigneeFilterProvider);
    if (groupId == null) return TasksListState.empty;
    return _loadFirstPage(groupId, status: status, assignee: assignee);
  }

  Future<TasksListState> _loadFirstPage(
    String groupId, {
    required TaskStatus status,
    required String? assignee,
  }) async {
    try {
      final page = await ref.watch(tasksRepositoryProvider).listTasks(
            groupId,
            status: status,
            assignee: assignee,
          );
      return TasksListState(
        items: page.items,
        nextCursor: page.nextCursor,
      );
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
        if (!ref.mounted || ref.read(currentGroupIdProvider) != groupId) {
          return TasksListState.empty;
        }
      }
      rethrow;
    }
  }

  Future<Object?> refresh() async {
    final generation = ++_generation;
    final groupId = ref.read(currentGroupIdProvider);
    final status = ref.read(tasksStatusFilterProvider);
    final assignee = ref.read(tasksAssigneeFilterProvider);
    if (groupId == null) {
      state = const AsyncData(TasksListState.empty);
      return null;
    }
    if (state.hasError && !state.hasValue) {
      state = const AsyncLoading();
    }
    final next = await AsyncValue.guard(() async {
      final page = await ref.read(tasksRepositoryProvider).listTasks(
            groupId,
            status: status,
            assignee: assignee,
          );
      return TasksListState(
        items: page.items,
        nextCursor: page.nextCursor,
      );
    });
    if (!ref.mounted || _generation != generation) return null;
    if (ref.read(currentGroupIdProvider) != groupId ||
        ref.read(tasksStatusFilterProvider) != status ||
        ref.read(tasksAssigneeFilterProvider) != assignee) {
      return null;
    }
    if (next.hasError &&
        next.error is ApiException &&
        (next.error as ApiException).isNotFound) {
      await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
      if (!ref.mounted ||
          _generation != generation ||
          ref.read(currentGroupIdProvider) != groupId) {
        return null;
      }
    }
    // The list stays, saying that it is an old one.
    final current = state.value;
    if (next.hasError && current != null) {
      state = AsyncData(current.copyWith(isLoadingMore: false, isStale: true));
      return next.error;
    }
    state = next;
    return next.hasError ? next.error : null;
  }

  /// Loads the next page using [TasksListState.nextCursor], keeping already
  /// loaded items intact if the request fails.
  Future<Object?> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.isLoadingMore) {
      return null;
    }

    final generation = _generation;
    final groupId = ref.read(currentGroupIdProvider);
    final status = ref.read(tasksStatusFilterProvider);
    final assignee = ref.read(tasksAssigneeFilterProvider);
    if (groupId == null) return null;

    final cursor = current.nextCursor!;
    state = AsyncData(
      current.copyWith(
        isLoadingMore: true,
        loadMoreError: () => null,
      ),
    );

    bool isStale() =>
        !ref.mounted ||
        _generation != generation ||
        ref.read(currentGroupIdProvider) != groupId ||
        ref.read(tasksStatusFilterProvider) != status ||
        ref.read(tasksAssigneeFilterProvider) != assignee;

    try {
      final page = await ref.read(tasksRepositoryProvider).listTasks(
            groupId,
            status: status,
            assignee: assignee,
            cursor: cursor,
          );
      if (isStale()) return null;

      final latest = state.value ?? current;
      final existingIds = latest.items.map((t) => t.taskId).toSet();
      final merged = <TaskItem>[
        ...latest.items,
        for (final item in page.items)
          if (existingIds.add(item.taskId)) item,
      ];
      state = AsyncData(
        TasksListState(
          items: merged,
          nextCursor: page.nextCursor,
          isStale: latest.isStale,
        ),
      );
      return null;
    } on ApiException catch (error) {
      if (isStale()) return null;
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
        if (isStale()) return null;
      }
      final latest = state.value ?? current;
      state = AsyncData(
        latest.copyWith(
          isLoadingMore: false,
          loadMoreError: () => error,
        ),
      );
      return error;
    } catch (error) {
      if (isStale()) return null;
      final latest = state.value ?? current;
      state = AsyncData(
        latest.copyWith(
          isLoadingMore: false,
          loadMoreError: () => error,
        ),
      );
      return error;
    }
  }

  Future<CompleteTaskResponse> completeTask(String taskId) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    final CompleteTaskResponse response;
    try {
      response =
          await ref.read(tasksRepositoryProvider).completeTask(groupId, taskId);
    } on ApiException catch (error) {
      await _handleMutationError(groupId, error, refreshOnTaskConflict: true);
      rethrow;
    }
    _calendarChanged();

    final current = state.value;
    if (current != null &&
        ref.read(tasksStatusFilterProvider) == TaskStatus.open) {
      final assigneeFilter = ref.read(tasksAssigneeFilterProvider);
      final nextTask = response.next;
      final matchesNext = (nextTask != null && !nextTask.isDone)
          ? _matchesAssigneeFilter(nextTask, assigneeFilter)
          : false;
      if (matchesNext == null) {
        // Cannot evaluate the "Mías" filter while meProvider has no loaded
        // user yet; refresh from the server instead of silently dropping next.
        await refresh();
        return response;
      }
      final updated = current.items.where((t) => t.taskId != taskId).toList();
      if (nextTask != null && !nextTask.isDone && matchesNext) {
        final existingIndex =
            updated.indexWhere((t) => t.taskId == nextTask.taskId);
        if (existingIndex != -1) {
          // Reopened and completed again: reuse existing entry in place.
          updated[existingIndex] = nextTask;
        } else if (!current.hasMore ||
            updated.isEmpty ||
            compareOpenTasks(nextTask, updated.last) <= 0) {
          final insertIndex = updated.indexWhere(
            (existing) => compareOpenTasks(nextTask, existing) < 0,
          );
          if (insertIndex == -1) {
            updated.add(nextTask);
          } else {
            updated.insert(insertIndex, nextTask);
          }
        }
      }
      state = AsyncData(current.copyWith(items: updated));
    } else {
      await refresh();
    }
    return response;
  }

  Future<TaskItem> reopenTask(String taskId) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    final TaskItem reopened;
    try {
      reopened =
          await ref.read(tasksRepositoryProvider).reopenTask(groupId, taskId);
    } on ApiException catch (error) {
      await _handleMutationError(groupId, error, refreshOnTaskConflict: true);
      rethrow;
    }
    _calendarChanged();

    final current = state.value;
    if (current != null &&
        ref.read(tasksStatusFilterProvider) == TaskStatus.done) {
      final updated = current.items.where((t) => t.taskId != taskId).toList();
      state = AsyncData(current.copyWith(items: updated));
    } else {
      await refresh();
    }
    return reopened;
  }

  Future<TaskItem> createTask(CreateTaskRequest request) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    final TaskItem created;
    try {
      created =
          await ref.read(tasksRepositoryProvider).createTask(groupId, request);
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
      }
      rethrow;
    }
    _calendarChanged();
    await refresh();
    return created;
  }

  Future<TaskItem> updateTask(String taskId, UpdateTaskRequest request) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    final TaskItem updated;
    try {
      updated = await ref
          .read(tasksRepositoryProvider)
          .updateTask(groupId, taskId, request);
    } on ApiException catch (error) {
      await _handleMutationError(groupId, error, refreshOnTaskConflict: true);
      rethrow;
    }
    _calendarChanged();
    await refresh();
    return updated;
  }

  Future<void> deleteTask(String taskId) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    try {
      await ref.read(tasksRepositoryProvider).deleteTask(groupId, taskId);
    } on ApiException catch (error) {
      await _handleMutationError(groupId, error, refreshOnTaskConflict: false);
      rethrow;
    }
    _calendarChanged();
    await refresh();
  }

  /// The calendar shows dated tasks, and keeps its month while the user is
  /// on another tab: it loads again the next time it is shown.
  void _calendarChanged() => ref.invalidate(calendarMonthProvider);

  Future<void> _handleMutationError(
    String groupId,
    ApiException error, {
    required bool refreshOnTaskConflict,
  }) async {
    if (error.isNotFound) {
      await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
      if (ref.mounted && ref.read(currentGroupIdProvider) == groupId) {
        await refresh();
      }
    } else if (refreshOnTaskConflict && error.isConflict) {
      if (ref.mounted && ref.read(currentGroupIdProvider) == groupId) {
        await refresh();
      }
    }
  }

  /// Returns `null` when [assigneeFilter] is `'me'` and `meProvider` has not
  /// loaded yet so callers can fall back to refreshing from the API.
  bool? _matchesAssigneeFilter(TaskItem task, String? assigneeFilter) {
    if (assigneeFilter == null || assigneeFilter.isEmpty) return true;
    if (assigneeFilter == 'unassigned') return task.assignee == null;
    if (assigneeFilter == 'me') {
      final meUserId = ref.read(meProvider).value?.userId;
      if (meUserId == null) return null;
      return task.assignee?.userId == meUserId;
    }
    return task.assignee?.userId == assigneeFilter;
  }
}

final tasksListProvider =
    AsyncNotifierProvider<TasksListNotifier, TasksListState>(
  TasksListNotifier.new,
);

final taskDetailProvider =
    FutureProvider.autoDispose.family<TaskItem, String>((ref, taskId) async {
  final groupId = ref.watch(currentGroupIdProvider);
  if (groupId == null) {
    throw StateError('No active group');
  }
  try {
    return await ref.watch(tasksRepositoryProvider).getTask(groupId, taskId);
  } on ApiException catch (error) {
    if (error.isNotFound) {
      await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
    }
    rethrow;
  }
});
