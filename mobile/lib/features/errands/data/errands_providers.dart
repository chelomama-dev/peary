import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../calendar/data/calendar_providers.dart';
import '../../groups/data/groups_repository.dart';
import '../../me/data/me_repository.dart';
import 'errand_dtos.dart';
import 'errand_grouping.dart';
import 'errands_repository.dart';

/// "Pendientes" or "Hechos".
class ErrandsStatusFilterNotifier extends Notifier<ErrandStatus> {
  @override
  ErrandStatus build() => ErrandStatus.open;

  void set(ErrandStatus status) => state = status;
}

final errandsStatusFilterProvider =
    NotifierProvider<ErrandsStatusFilterNotifier, ErrandStatus>(
      ErrandsStatusFilterNotifier.new,
    );

/// "Míos": assigned to me or to everyone.
class ErrandsMineFilterNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool mine) => state = mine;
}

final errandsMineFilterProvider =
    NotifierProvider<ErrandsMineFilterNotifier, bool>(
      ErrandsMineFilterNotifier.new,
    );

class ErrandsCategoryFilterNotifier extends Notifier<ErrandCategory?> {
  @override
  ErrandCategory? build() => null;

  void set(ErrandCategory? category) => state = category;
}

final errandsCategoryFilterProvider =
    NotifierProvider<ErrandsCategoryFilterNotifier, ErrandCategory?>(
      ErrandsCategoryFilterNotifier.new,
    );

typedef _Filters = ({ErrandStatus status, bool mine, ErrandCategory? category});

/// Paginated state of the errands list.
class ErrandsListState {
  const ErrandsListState({
    required this.items,
    required this.nextCursor,
    this.isLoadingMore = false,
    this.loadMoreError,
    this.isStale = false,
  });

  static const ErrandsListState empty = ErrandsListState(
    items: [],
    nextCursor: null,
  );

  final List<Errand> items;
  final String? nextCursor;
  final bool isLoadingMore;
  final Object? loadMoreError;

  /// The last refresh failed: what was saved before it may be missing.
  final bool isStale;

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;

  ErrandsListState copyWith({
    List<Errand>? items,
    bool? isLoadingMore,
    Object? Function()? loadMoreError,
    bool? isStale,
  }) => ErrandsListState(
    items: items ?? this.items,
    nextCursor: nextCursor,
    isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    loadMoreError: loadMoreError != null ? loadMoreError() : this.loadMoreError,
    isStale: isStale ?? this.isStale,
  );
}

class ErrandsListNotifier extends AsyncNotifier<ErrandsListState> {
  int _generation = 0;

  @override
  FutureOr<ErrandsListState> build() {
    ++_generation;
    final groupId = ref.watch(currentGroupIdProvider);
    final filters = (
      status: ref.watch(errandsStatusFilterProvider),
      mine: ref.watch(errandsMineFilterProvider),
      category: ref.watch(errandsCategoryFilterProvider),
    );
    if (groupId == null) return ErrandsListState.empty;
    return _loadFirstPage(groupId, filters);
  }

  _Filters get _filters => (
    status: ref.read(errandsStatusFilterProvider),
    mine: ref.read(errandsMineFilterProvider),
    category: ref.read(errandsCategoryFilterProvider),
  );

  Future<ErrandsPage> _page(
    String groupId,
    _Filters filters, {
    String? cursor,
  }) => ref
      .read(errandsRepositoryProvider)
      .listErrands(
        groupId,
        status: filters.status == ErrandStatus.done
            ? ErrandStatusFilter.done
            : ErrandStatusFilter.open,
        assignee: filters.mine ? 'me' : null,
        category: filters.category,
        cursor: cursor,
      );

  Future<ErrandsListState> _loadFirstPage(
    String groupId,
    _Filters filters,
  ) async {
    // Rebuild when the repository changes.
    ref.watch(errandsRepositoryProvider);
    try {
      final page = await _page(groupId, filters);
      return ErrandsListState(items: page.items, nextCursor: page.nextCursor);
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
        if (!ref.mounted || ref.read(currentGroupIdProvider) != groupId) {
          return ErrandsListState.empty;
        }
      }
      rethrow;
    }
  }

  /// Reloads the first page. Returns the error, if any.
  Future<Object?> refresh() async {
    final generation = ++_generation;
    final groupId = ref.read(currentGroupIdProvider);
    final filters = _filters;
    if (groupId == null) {
      state = const AsyncData(ErrandsListState.empty);
      return null;
    }
    if (state.hasError && !state.hasValue) state = const AsyncLoading();
    final next = await AsyncValue.guard(() async {
      final page = await _page(groupId, filters);
      return ErrandsListState(items: page.items, nextCursor: page.nextCursor);
    });
    bool outdated() =>
        !ref.mounted ||
        _generation != generation ||
        ref.read(currentGroupIdProvider) != groupId ||
        _filters != filters;
    if (outdated()) return null;
    if (next.error case final ApiException error when error.isNotFound) {
      await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
      if (outdated()) return null;
    }
    // The list stays, saying that it is an old one.
    final current = state.value;
    if (next.hasError && current != null) {
      state = AsyncData(current.copyWith(isLoadingMore: false, isStale: true));
      return next.error;
    }
    state = next;
    return next.error;
  }

  /// Loads the next page, keeping what is loaded if it fails.
  Future<Object?> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.isLoadingMore) {
      return null;
    }
    final generation = _generation;
    final groupId = ref.read(currentGroupIdProvider);
    final filters = _filters;
    if (groupId == null) return null;

    state = AsyncData(
      current.copyWith(isLoadingMore: true, loadMoreError: () => null),
    );
    bool outdated() =>
        !ref.mounted ||
        _generation != generation ||
        ref.read(currentGroupIdProvider) != groupId ||
        _filters != filters;

    try {
      final page = await _page(groupId, filters, cursor: current.nextCursor);
      if (outdated()) return null;
      final latest = state.value ?? current;
      final ids = {for (final e in latest.items) e.errandId};
      state = AsyncData(
        ErrandsListState(
          items: [
            ...latest.items,
            for (final item in page.items)
              if (ids.add(item.errandId)) item,
          ],
          nextCursor: page.nextCursor,
          isStale: latest.isStale,
        ),
      );
      return null;
    } catch (error) {
      if (outdated()) return null;
      if (error is ApiException && error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
        if (outdated()) return null;
      }
      final latest = state.value ?? current;
      state = AsyncData(
        latest.copyWith(isLoadingMore: false, loadMoreError: () => error),
      );
      return error;
    }
  }

  Future<Errand> createErrand(CreateErrandRequest request) async {
    final groupId = _requireGroupId();
    final Errand created;
    try {
      created = await ref
          .read(errandsRepositoryProvider)
          .createErrand(groupId, request);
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

  Future<Errand> updateErrand(
    String errandId,
    UpdateErrandRequest request,
  ) async {
    final updated = await _change(
      (repo, groupId) => repo.updateErrand(groupId, errandId, request),
    );
    await refresh();
    return updated;
  }

  Future<void> deleteErrand(String errandId) async {
    await _change(
      (repo, groupId) => repo.deleteErrand(groupId, errandId),
      refreshOnConflict: false,
    );
    await refresh();
  }

  Future<CompleteErrandResponse> completeErrand(String errandId) async {
    final response = await _change(
      (repo, groupId) => repo.completeErrand(groupId, errandId),
    );
    final current = state.value;
    final next = response.next;
    final filters = _filters;
    final meId = ref.read(meProvider).value?.userId;
    // Another list on screen, or "Míos" cannot be told without the user yet:
    // the API says what is in it.
    final unknown = next?.assignee != null && filters.mine && meId == null;
    if (current == null || filters.status != ErrandStatus.open || unknown) {
      await refresh();
      return response;
    }

    final items = [
      for (final e in current.items)
        if (e.errandId != errandId) e,
    ];
    if (next != null &&
        !next.isDone &&
        (!filters.mine ||
            next.assignee == null ||
            next.assignee!.userId == meId) &&
        (filters.category == null || next.category == filters.category)) {
      final index = items.indexWhere((e) => e.errandId == next.errandId);
      if (index != -1) {
        // Completed again after a reopen: it is here already.
        items[index] = next;
      } else {
        final at = items.indexWhere((e) => compareOpenErrands(next, e) < 0);
        if (at != -1) {
          items.insert(at, next);
        } else if (!current.hasMore || items.isEmpty) {
          // With more pages, one after the last loaded comes with them.
          items.add(next);
        }
      }
    }
    state = AsyncData(current.copyWith(items: items));
    return response;
  }

  Future<Errand> reopenErrand(String errandId) async {
    final reopened = await _change(
      (repo, groupId) => repo.reopenErrand(groupId, errandId),
    );
    final current = state.value;
    if (current != null && _filters.status == ErrandStatus.done) {
      state = AsyncData(
        current.copyWith(
          items: [
            for (final e in current.items)
              if (e.errandId != errandId) e,
          ],
        ),
      );
    } else {
      await refresh();
    }
    return reopened;
  }

  String _requireGroupId() =>
      ref.read(currentGroupIdProvider) ?? (throw StateError('No active group'));

  /// A change to one errand: the calendar loads again after it, and what the
  /// API says is gone or already changed is read again.
  Future<T> _change<T>(
    Future<T> Function(ErrandsRepository repo, String groupId) change, {
    bool refreshOnConflict = true,
  }) async {
    final groupId = _requireGroupId();
    try {
      final result = await change(ref.read(errandsRepositoryProvider), groupId);
      _calendarChanged();
      return result;
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
      }
      if ((error.isNotFound || (refreshOnConflict && error.isConflict)) &&
          ref.mounted &&
          ref.read(currentGroupIdProvider) == groupId) {
        await refresh();
      }
      rethrow;
    }
  }

  /// The calendar keeps its month while the user is on another tab: it loads
  /// again the next time it is shown.
  void _calendarChanged() => ref.invalidate(calendarMonthProvider);
}

final errandsListProvider =
    AsyncNotifierProvider<ErrandsListNotifier, ErrandsListState>(
      ErrandsListNotifier.new,
    );

final errandDetailProvider = FutureProvider.autoDispose.family<Errand, String>((
  ref,
  errandId,
) async {
  final groupId = ref.watch(currentGroupIdProvider);
  if (groupId == null) throw StateError('No active group');
  try {
    return await ref
        .watch(errandsRepositoryProvider)
        .getErrand(groupId, errandId);
  } on ApiException catch (error) {
    if (error.isNotFound) {
      await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
    }
    rethrow;
  }
});
