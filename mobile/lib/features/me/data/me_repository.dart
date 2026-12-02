import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/config.dart';
import '../../../core/demo/demo_store.dart';
import '../../../core/timezone/device_time_zone.dart';
import '../../groups/data/group_dtos.dart';
import '../../groups/data/groups_repository.dart';
import 'me_dtos.dart';

abstract interface class MeRepository {
  Future<MeResponse> getMe();
  Future<GroupDetail> acceptInvitation(String invitationId);
  Future<void> declineInvitation(String invitationId);

  /// Deletes the caller's account for good. An account that is already gone
  /// counts as deleted.
  Future<void> deleteAccount();
}

class HttpMeRepository implements MeRepository {
  const HttpMeRepository(this._client);

  final ApiClient _client;

  @override
  Future<MeResponse> getMe() async {
    final json = await _client.getJson('/api/me');
    return MeResponse.fromJson(json);
  }

  @override
  Future<GroupDetail> acceptInvitation(String invitationId) async {
    final json =
        await _client.postJson('/api/invitations/$invitationId/accept');
    return GroupDetail.fromJson(json);
  }

  @override
  Future<void> declineInvitation(String invitationId) async {
    await _client.postNoContent('/api/invitations/$invitationId/decline');
  }

  @override
  Future<void> deleteAccount() async {
    try {
      await _client.deleteNoContent('/api/me', endsAccount: true);
    } on ApiException catch (error) {
      if (!error.isNotFound) rethrow;
    }
  }
}

class DemoMeRepository implements MeRepository {
  const DemoMeRepository(this._store);

  final DemoStore _store;

  @override
  Future<MeResponse> getMe() async => _store.getMe();

  @override
  Future<GroupDetail> acceptInvitation(String invitationId) async =>
      _store.acceptInvitation(invitationId);

  @override
  Future<void> declineInvitation(String invitationId) async =>
      _store.declineInvitation(invitationId);

  @override
  Future<void> deleteAccount() async => _store.deleteAccount();
}

final meRepositoryProvider = Provider<MeRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.demoMode) {
    return DemoMeRepository(ref.watch(demoStoreProvider));
  }
  return HttpMeRepository(ref.watch(apiClientProvider));
});

class MeNotifier extends AsyncNotifier<MeResponse> {
  @override
  Future<MeResponse> build() {
    return ref.watch(meRepositoryProvider).getMe();
  }

  /// Clears cached user data without triggering a new request (used on sign-out).
  void reset() {
    state = const AsyncLoading();
  }

  /// Refreshes `/api/me`, keeping the previous value on error.
  ///
  /// Returns the error if the refresh failed, or `null` on success.
  Future<Object?> refresh() async {
    if (!state.hasValue) {
      state = const AsyncLoading();
    }
    final next = await AsyncValue.guard(
      () => ref.read(meRepositoryProvider).getMe(),
    );
    if (!ref.mounted) return null;
    state = next;
    return next.hasError ? next.error : null;
  }

  /// Refreshes `/api/me` after a group-scoped endpoint returns 404 (ADR 0002),
  /// clearing [selectedGroupIdProvider] when [groupId] is no longer present.
  Future<void> refreshAfterGroupNotFound(String groupId) async {
    await refresh();
    if (!ref.mounted) return;
    final me = state.value;
    if (me != null &&
        !me.groups.any((g) => g.groupId == groupId) &&
        ref.read(selectedGroupIdProvider) == groupId) {
      ref.read(selectedGroupIdProvider.notifier).select(null);
    }
  }

  Future<GroupDetail> createGroup({
    required String name,
    String? timeZone,
  }) async {
    final resolvedTimeZone = timeZone ??
        await ref.read(deviceTimeZoneReaderProvider).getLocalTimeZone();
    final created = await ref
        .read(groupsRepositoryProvider)
        .createGroup(CreateGroupRequest(name: name, timeZone: resolvedTimeZone));
    ref.read(selectedGroupIdProvider.notifier).select(created.groupId);
    final updatedMe = await ref.read(meRepositoryProvider).getMe();
    state = AsyncData(updatedMe);
    return created;
  }

  Future<GroupDetail> acceptInvitation(String invitationId) async {
    try {
      final joined =
          await ref.read(meRepositoryProvider).acceptInvitation(invitationId);
      ref.read(selectedGroupIdProvider.notifier).select(joined.groupId);
      final updatedMe = await ref.read(meRepositoryProvider).getMe();
      state = AsyncData(updatedMe);
      return joined;
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await refresh();
      }
      rethrow;
    }
  }

  Future<void> declineInvitation(String invitationId) async {
    try {
      await ref.read(meRepositoryProvider).declineInvitation(invitationId);
      final updatedMe = await ref.read(meRepositoryProvider).getMe();
      state = AsyncData(updatedMe);
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await refresh();
      }
      rethrow;
    }
  }
}

final meProvider = AsyncNotifierProvider<MeNotifier, MeResponse>(
  MeNotifier.new,
);
