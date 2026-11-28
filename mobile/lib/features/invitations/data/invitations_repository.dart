import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/config.dart';
import '../../../core/demo/demo_store.dart';
import '../../groups/data/groups_repository.dart';
import 'invitation_dtos.dart';

abstract interface class InvitationsRepository {
  Future<List<GroupInvitation>> listGroupInvitations(String groupId);

  Future<GroupInvitation> createInvitation(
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
  Future<GroupInvitation> createInvitation(
    String groupId,
    CreateInvitationRequest request,
  ) async {
    final json = await _client.postJson(
      '/api/groups/$groupId/invitations',
      data: request.toJson(),
    );
    return GroupInvitation.fromJson(json);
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
  Future<GroupInvitation> createInvitation(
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
  Future<List<GroupInvitation>> build() async {
    final group = await ref.watch(currentGroupProvider.future);
    if (group == null || !group.isAdmin) {
      return const [];
    }
    return ref
        .watch(invitationsRepositoryProvider)
        .listGroupInvitations(group.groupId);
  }

  Future<void> refresh() async {
    final group = ref.read(currentGroupProvider).asData?.value;
    if (group == null || !group.isAdmin) {
      state = const AsyncData([]);
      return;
    }
    if (state.hasError) {
      state = const AsyncLoading();
    }
    state = await AsyncValue.guard(
      () => ref
          .read(invitationsRepositoryProvider)
          .listGroupInvitations(group.groupId),
    );
  }

  Future<GroupInvitation> invite(String email) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    final normalized = email.trim().toLowerCase();
    final created = await ref
        .read(invitationsRepositoryProvider)
        .createInvitation(groupId, CreateInvitationRequest(email: normalized));
    await refresh();
    return created;
  }

  Future<void> cancel(String invitationId) async {
    final groupId = ref.read(currentGroupIdProvider);
    if (groupId == null) {
      throw StateError('No active group');
    }
    await ref
        .read(invitationsRepositoryProvider)
        .cancelInvitation(groupId, invitationId);
    final current = state.asData?.value;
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
