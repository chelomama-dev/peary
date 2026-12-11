import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/config.dart';
import '../../../core/demo/demo_store.dart';
import '../../me/data/me_repository.dart';
import '../../errands/data/errands_providers.dart';
import 'group_dtos.dart';

abstract interface class GroupsRepository {
  Future<GroupDetail> getGroup(String groupId);

  Future<GroupDetail> createGroup(CreateGroupRequest request);

  Future<GroupDetail> updateGroup(String groupId, UpdateGroupRequest request);

  Future<GroupDetail> updateMemberRole(
    String groupId,
    String userId,
    UpdateMemberRoleRequest request,
  );

  Future<void> removeMember(String groupId, String userId);

  /// The caller's own settings in the group (`sharesShifts`,
  /// `sharesLocation`).
  Future<GroupDetail> updateMembership(
    String groupId,
    UpdateMembershipRequest request,
  );
}

class HttpGroupsRepository implements GroupsRepository {
  const HttpGroupsRepository(this._client);

  final ApiClient _client;

  @override
  Future<GroupDetail> getGroup(String groupId) async {
    final json = await _client.getJson('/api/groups/$groupId');
    return GroupDetail.fromJson(json);
  }

  @override
  Future<GroupDetail> createGroup(CreateGroupRequest request) async {
    final json = await _client.postJson('/api/groups', data: request.toJson());
    return GroupDetail.fromJson(json);
  }

  @override
  Future<GroupDetail> updateGroup(
    String groupId,
    UpdateGroupRequest request,
  ) async {
    final json = await _client.patchJson(
      '/api/groups/$groupId',
      data: request.toJson(),
    );
    return GroupDetail.fromJson(json);
  }

  @override
  Future<GroupDetail> updateMemberRole(
    String groupId,
    String userId,
    UpdateMemberRoleRequest request,
  ) async {
    final json = await _client.patchJson(
      '/api/groups/$groupId/members/$userId',
      data: request.toJson(),
    );
    return GroupDetail.fromJson(json);
  }

  @override
  Future<void> removeMember(String groupId, String userId) async {
    await _client.deleteNoContent('/api/groups/$groupId/members/$userId');
  }

  @override
  Future<GroupDetail> updateMembership(
    String groupId,
    UpdateMembershipRequest request,
  ) async {
    final json = await _client.patchJson(
      '/api/groups/$groupId/membership',
      data: request.toJson(),
    );
    return GroupDetail.fromJson(json);
  }
}

class DemoGroupsRepository implements GroupsRepository {
  const DemoGroupsRepository(this._store);

  final DemoStore _store;

  @override
  Future<GroupDetail> getGroup(String groupId) async =>
      _store.getGroup(groupId);

  @override
  Future<GroupDetail> createGroup(CreateGroupRequest request) async =>
      _store.createGroup(request);

  @override
  Future<GroupDetail> updateGroup(
    String groupId,
    UpdateGroupRequest request,
  ) async =>
      _store.updateGroup(groupId, request);

  @override
  Future<GroupDetail> updateMemberRole(
    String groupId,
    String userId,
    UpdateMemberRoleRequest request,
  ) async =>
      _store.updateMemberRole(groupId, userId, request);

  @override
  Future<void> removeMember(String groupId, String userId) async =>
      _store.removeMember(groupId, userId);

  @override
  Future<GroupDetail> updateMembership(
    String groupId,
    UpdateMembershipRequest request,
  ) async =>
      _store.updateMembership(groupId, request);
}

final groupsRepositoryProvider = Provider<GroupsRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.demoMode) {
    return DemoGroupsRepository(ref.watch(demoStoreProvider));
  }
  return HttpGroupsRepository(ref.watch(apiClientProvider));
});

class SelectedGroupIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? groupId) {
    state = groupId;
  }
}

final selectedGroupIdProvider =
    NotifierProvider<SelectedGroupIdNotifier, String?>(
  SelectedGroupIdNotifier.new,
);

/// Resolves the active group ID: uses the explicitly selected group if it
/// still belongs to `me.groups`, otherwise falls back to the first group.
final currentGroupIdProvider = Provider<String?>((ref) {
  final meAsync = ref.watch(meProvider);
  if (meAsync.isReloading) {
    return null;
  }
  final me = meAsync.value;
  if (me == null || me.groups.isEmpty) {
    return null;
  }
  final selected = ref.watch(selectedGroupIdProvider);
  if (selected != null && me.groups.any((g) => g.groupId == selected)) {
    return selected;
  }
  return me.groups.first.groupId;
});

class CurrentGroupNotifier extends AsyncNotifier<GroupDetail?> {
  @override
  FutureOr<GroupDetail?> build() {
    final groupId = ref.watch(currentGroupIdProvider);
    if (groupId == null) return null;
    return _loadGroup(groupId);
  }

  Future<GroupDetail?> _loadGroup(String groupId) async {
    try {
      return await ref.watch(groupsRepositoryProvider).getGroup(groupId);
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
        if (!ref.mounted || ref.read(currentGroupIdProvider) != groupId) {
          return null;
        }
      }
      rethrow;
    }
  }

  /// Refreshes the active group, returning the error if the refresh failed.
  Future<Object?> refresh() async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      state = const AsyncData(null);
      return null;
    }
    if (state.hasError && !state.hasValue) {
      state = const AsyncLoading();
    }
    final next = await AsyncValue.guard(
      () => ref.read(groupsRepositoryProvider).getGroup(groupId),
    );
    if (!ref.mounted) return null;
    if (next.hasError &&
        next.error is ApiException &&
        (next.error as ApiException).isNotFound) {
      await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
      if (!ref.mounted || ref.read(currentGroupIdProvider) != groupId) {
        return null;
      }
    }
    state = next;
    return next.hasError ? next.error : null;
  }

  Future<void> _refreshMeOrThrow() async {
    final error = await ref.read(meProvider.notifier).refresh();
    if (error != null) {
      Error.throwWithStackTrace(
        error,
        ref.read(meProvider).stackTrace ?? StackTrace.current,
      );
    }
  }

  Future<GroupDetail> renameGroup(String name) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    final GroupDetail updated;
    try {
      updated = await ref
          .read(groupsRepositoryProvider)
          .updateGroup(groupId, UpdateGroupRequest(name: name.trim()));
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
      }
      rethrow;
    }
    // Pin the renamed group so alphabetical re-sorting in GET /api/me doesn't
    // switch the user to another group when selectedGroupIdProvider was null.
    ref.read(selectedGroupIdProvider.notifier).select(groupId);
    state = AsyncData(updated);
    await _refreshMeOrThrow();
    return updated;
  }

  Future<GroupDetail> changeMemberRole(String userId, GroupRole role) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    final GroupDetail updated;
    try {
      updated = await ref
          .read(groupsRepositoryProvider)
          .updateMemberRole(groupId, userId, UpdateMemberRoleRequest(role: role));
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
        if (ref.mounted && ref.read(currentGroupIdProvider) == groupId) {
          await refresh();
        }
      }
      rethrow;
    }
    state = AsyncData(updated);
    await _refreshMeOrThrow();
    return updated;
  }

  Future<void> removeMember(String userId) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    final GroupDetail updated;
    try {
      await ref.read(groupsRepositoryProvider).removeMember(groupId, userId);
      updated = await ref.read(groupsRepositoryProvider).getGroup(groupId);
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
        if (ref.mounted && ref.read(currentGroupIdProvider) == groupId) {
          await refresh();
        }
      }
      rethrow;
    }
    state = AsyncData(updated);
    ref.invalidate(errandsListProvider);
    await _refreshMeOrThrow();
  }

  /// Turns sharing my work shifts with the active group on or off.
  Future<GroupDetail> setSharesShifts(bool sharesShifts) =>
      _updateMembership(UpdateMembershipRequest(sharesShifts: sharesShifts));

  /// Turns sharing my location with the active group on or off. Turning it
  /// off in my last group deletes my position on the server.
  Future<GroupDetail> setSharesLocation(bool sharesLocation) =>
      _updateMembership(
        UpdateMembershipRequest(sharesLocation: sharesLocation),
      );

  Future<GroupDetail> _updateMembership(UpdateMembershipRequest request) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    final GroupDetail updated;
    try {
      updated = await ref
          .read(groupsRepositoryProvider)
          .updateMembership(groupId, request);
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
      }
      rethrow;
    }
    if (ref.mounted && ref.read(currentGroupIdProvider) == groupId) {
      state = AsyncData(updated);
    }
    return updated;
  }

  Future<void> leaveGroup() async {
    final groupId = ref.read(currentGroupIdProvider);
    final me = ref.read(meProvider).value;
    if (groupId == null || me == null) {
      throw StateError('No active group or user');
    }
    try {
      await ref.read(groupsRepositoryProvider).removeMember(groupId, me.userId);
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
      }
      rethrow;
    }
    if (ref.read(selectedGroupIdProvider) == groupId) {
      ref.read(selectedGroupIdProvider.notifier).select(null);
    }
    await _refreshMeOrThrow();
  }
}

final currentGroupProvider =
    AsyncNotifierProvider<CurrentGroupNotifier, GroupDetail?>(
  CurrentGroupNotifier.new,
);
