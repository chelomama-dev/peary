import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/config.dart';
import '../../../core/demo/demo_store.dart';
import '../../groups/data/groups_repository.dart';
import '../../me/data/me_repository.dart';
import 'invitation_dtos.dart';

abstract interface class InvitationsRepository {
  Future<List<GroupInvitation>> listGroupInvitations(String groupId);

  Future<CreateInvitationResult> createInvitation(
    String groupId,
    CreateInvitationRequest request,
  );

  Future<void> cancelInvitation(String groupId, String invitationId);
}

class HttpInvitationsRepository implements InvitationsRepository {
  const HttpInvitationsRepository(this._client);

  final ApiClient _client;

  @override
  Future<List<GroupInvitation>> listGroupInvitations(String groupId) async {
    final json = await _client.getJson('/api/groups/$groupId/invitations');
    return GroupInvitationsResponse.fromJson(json).items;
  }

  @override
  Future<CreateInvitationResult> createInvitation(
    String groupId,
    CreateInvitationRequest request,
  ) async {
    final response = await _client.postJsonWithResponse(
      '/api/groups/$groupId/invitations',
      data: request.toJson(),
    );
    return CreateInvitationResult(
      invitation: GroupInvitation.fromJson(response.data),
      isRenewed: response.statusCode == 200,
    );
  }

  @override
  Future<void> cancelInvitation(String groupId, String invitationId) async {
    await _client.deleteNoContent(
      '/api/groups/$groupId/invitations/$invitationId',
    );
  }
}

class DemoInvitationsRepository implements InvitationsRepository {
  const DemoInvitationsRepository(this._store);

  final DemoStore _store;

  @override
  Future<List<GroupInvitation>> listGroupInvitations(String groupId) async =>
      _store.listGroupInvitations(groupId);

  @override
  Future<CreateInvitationResult> createInvitation(
    String groupId,
    CreateInvitationRequest request,
  ) async =>
      _store.createInvitation(groupId, request);

  @override
  Future<void> cancelInvitation(String groupId, String invitationId) async =>
      _store.cancelInvitation(groupId, invitationId);
}

final invitationsRepositoryProvider = Provider<InvitationsRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.demoMode) {
    return DemoInvitationsRepository(ref.watch(demoStoreProvider));
  }
  return HttpInvitationsRepository(ref.watch(apiClientProvider));
});

/// Open invitations of the currently selected group (loaded only for admins).
class GroupInvitationsNotifier extends AsyncNotifier<List<GroupInvitation>> {
  @override
  FutureOr<List<GroupInvitation>> build() {
    final groupId = ref.watch(currentGroupIdProvider);
    if (groupId == null) {
      return const [];
    }
    return _loadInvitations();
  }

  Future<List<GroupInvitation>> _loadInvitations() async {
    final group = await ref.watch(currentGroupProvider.future);
    if (group == null || !group.isAdmin) {
      return const [];
    }
    try {
      return await ref
          .watch(invitationsRepositoryProvider)
          .listGroupInvitations(group.groupId);
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref
            .read(meProvider.notifier)
            .refreshAfterGroupNotFound(group.groupId);
        if (!ref.mounted ||
            ref.read(currentGroupIdProvider) != group.groupId) {
          return const [];
        }
      }
      rethrow;
    }
  }

  Future<Object?> refresh() async {
    final group = ref.read(currentGroupProvider).value;
    if (group == null || !group.isAdmin) {
      state = const AsyncData([]);
      return null;
    }
    if (state.hasError && !state.hasValue) {
      state = const AsyncLoading();
    }
    final next = await AsyncValue.guard(
      () => ref
          .read(invitationsRepositoryProvider)
          .listGroupInvitations(group.groupId),
    );
    if (!ref.mounted) return null;
    if (next.hasError &&
        next.error is ApiException &&
        (next.error as ApiException).isNotFound) {
      await ref
          .read(meProvider.notifier)
          .refreshAfterGroupNotFound(group.groupId);
      if (!ref.mounted || ref.read(currentGroupIdProvider) != group.groupId) {
        return null;
      }
    }
    state = next;
    return next.hasError ? next.error : null;
  }

  Future<CreateInvitationResult> invite(String email) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    final normalized = email.trim().toLowerCase();
    final CreateInvitationResult result;
    try {
      result = await ref
          .read(invitationsRepositoryProvider)
          .createInvitation(groupId, CreateInvitationRequest(email: normalized));
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
      }
      rethrow;
    }
    final refreshError = await refresh();
    if (refreshError != null) {
      Error.throwWithStackTrace(
        refreshError,
        state.stackTrace ?? StackTrace.current,
      );
    }
    return result;
  }

  Future<void> cancel(String invitationId) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    try {
      await ref
          .read(invitationsRepositoryProvider)
          .cancelInvitation(groupId, invitationId);
    } on ApiException catch (error) {
      if (error.isNotFound) {
        await ref.read(meProvider.notifier).refreshAfterGroupNotFound(groupId);
        if (ref.mounted && ref.read(currentGroupIdProvider) == groupId) {
          await refresh();
        }
      }
      rethrow;
    }
    final current = state.value;
    if (current != null) {
      state = AsyncData(
        current.where((inv) => inv.invitationId != invitationId).toList(),
      );
    } else {
      await refresh();
    }
  }
}

final groupInvitationsProvider =
    AsyncNotifierProvider<GroupInvitationsNotifier, List<GroupInvitation>>(
  GroupInvitationsNotifier.new,
);
