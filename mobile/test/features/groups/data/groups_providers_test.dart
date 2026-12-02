import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/timezone/device_time_zone.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/invitations/data/invitation_dtos.dart';
import 'package:peary/features/invitations/data/invitations_repository.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';

class _FakeTimeZoneReader implements DeviceTimeZoneReader {
  const _FakeTimeZoneReader(this.timeZone);

  final String timeZone;

  @override
  Future<String> getLocalTimeZone() async => timeZone;
}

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

class _ControllableGroupsRepository implements GroupsRepository {

  @override
  Future<GroupDetail> updateMembership(
    String groupId,
    UpdateMembershipRequest request,
  ) =>
      throw UnimplementedError();
  _ControllableGroupsRepository({
    required this.onGetGroup,
    this.onUpdateGroup,
    this.onUpdateMemberRole,
    this.onRemoveMember,
  });

  Future<GroupDetail> Function(String groupId) onGetGroup;
  Future<GroupDetail> Function(String groupId, UpdateGroupRequest request)?
      onUpdateGroup;
  Future<GroupDetail> Function(
    String groupId,
    String userId,
    UpdateMemberRoleRequest request,
  )? onUpdateMemberRole;
  Future<void> Function(String groupId, String userId)? onRemoveMember;

  @override
  Future<GroupDetail> getGroup(String groupId) => onGetGroup(groupId);

  @override
  Future<GroupDetail> createGroup(CreateGroupRequest request) =>
      throw UnimplementedError();

  @override
  Future<GroupDetail> updateGroup(
    String groupId,
    UpdateGroupRequest request,
  ) =>
      onUpdateGroup!(groupId, request);

  @override
  Future<GroupDetail> updateMemberRole(
    String groupId,
    String userId,
    UpdateMemberRoleRequest request,
  ) =>
      onUpdateMemberRole!(groupId, userId, request);

  @override
  Future<void> removeMember(String groupId, String userId) =>
      onRemoveMember!(groupId, userId);
}

class _ControllableInvitationsRepository implements InvitationsRepository {
  _ControllableInvitationsRepository({
    required this.onList,
    this.onCreate,
    this.onCancel,
  });

  Future<List<GroupInvitation>> Function(String groupId) onList;
  Future<CreateInvitationResult> Function(
    String groupId,
    CreateInvitationRequest request,
  )? onCreate;
  Future<void> Function(String groupId, String invitationId)? onCancel;

  @override
  Future<List<GroupInvitation>> listGroupInvitations(String groupId) =>
      onList(groupId);

  @override
  Future<CreateInvitationResult> createInvitation(
    String groupId,
    CreateInvitationRequest request,
  ) =>
      onCreate!(groupId, request);

  @override
  Future<void> cancelInvitation(String groupId, String invitationId) =>
      onCancel!(groupId, invitationId);
}

void main() {
  ProviderContainer createContainer({
    DemoStore? store,
    String timeZone = 'America/Bogota',
  }) {
    final demoStore = store ?? DemoStore(now: DateTime(2026, 11, 25, 12, 0));
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: true),
        ),
        demoStoreProvider.overrideWithValue(demoStore),
        deviceTimeZoneReaderProvider.overrideWithValue(
          _FakeTimeZoneReader(timeZone),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('Group & invitation providers', () {
    test('MeNotifier.createGroup sends the device IANA time zone and selects the group',
        () async {
      final container = createContainer(timeZone: 'America/Argentina/Buenos_Aires');
      await container.read(meProvider.future);

      final created = await container
          .read(meProvider.notifier)
          .createGroup(name: 'Viaje');

      expect(created.name, 'Viaje');
      expect(created.timeZone, 'America/Argentina/Buenos_Aires');
      expect(container.read(currentGroupIdProvider), created.groupId);
    });

    test('CurrentGroupNotifier renames group and refreshes meProvider', () async {
      final container = createContainer();
      await container.read(meProvider.future);
      await container.read(currentGroupProvider.future);

      await container.read(currentGroupProvider.notifier).renameGroup('Hogar');

      final group = await container.read(currentGroupProvider.future);
      final me = await container.read(meProvider.future);
      expect(group?.name, 'Hogar');
      expect(
        me.groups.firstWhere((g) => g.groupId == DemoStore.casaGroupId).name,
        'Hogar',
      );
    });

    test('CurrentGroupNotifier changes member role and removes member', () async {
      final container = createContainer();
      await container.read(meProvider.future);
      await container.read(currentGroupProvider.future);

      await container
          .read(currentGroupProvider.notifier)
          .changeMemberRole(DemoStore.luciaUserId, GroupRole.admin);

      final afterPromote = await container.read(currentGroupProvider.future);
      expect(
        afterPromote!.members
            .firstWhere((m) => m.userId == DemoStore.luciaUserId)
            .role,
        GroupRole.admin,
      );

      await container
          .read(currentGroupProvider.notifier)
          .removeMember(DemoStore.pabloUserId);

      final afterRemove = await container.read(currentGroupProvider.future);
      expect(
        afterRemove!.members.any((m) => m.userId == DemoStore.pabloUserId),
        isFalse,
      );
    });

    test('CurrentGroupNotifier.leaveGroup refreshes meProvider and switches group',
        () async {
      final container = createContainer();
      await container.read(meProvider.future);
      // Select Casa de la playa (where Roberto is a member and can leave).
      container
          .read(selectedGroupIdProvider.notifier)
          .select(DemoStore.playaGroupId);
      await container.read(currentGroupProvider.future);

      await container.read(currentGroupProvider.notifier).leaveGroup();

      final me = await container.read(meProvider.future);
      expect(
        me.groups.any((g) => g.groupId == DemoStore.playaGroupId),
        isFalse,
      );
      expect(container.read(currentGroupIdProvider), DemoStore.casaGroupId);
    });

    test('GroupInvitationsNotifier loads for admin, invites, cancels, and returns empty for non-admin',
        () async {
      final container = createContainer();
      await container.read(meProvider.future);

      final initial = await container.read(groupInvitationsProvider.future);
      expect(initial, hasLength(1));

      final created = await container
          .read(groupInvitationsProvider.notifier)
          .invite('  Elena@Example.com ');
      expect(created.isRenewed, isFalse);
      expect(created.invitation.email, 'elena@example.com');
      expect(
        (await container.read(groupInvitationsProvider.future)),
        hasLength(2),
      );

      final renewed = await container
          .read(groupInvitationsProvider.notifier)
          .invite('elena@example.com');
      expect(renewed.isRenewed, isTrue);
      expect(renewed.invitation.invitationId, created.invitation.invitationId);

      await container
          .read(groupInvitationsProvider.notifier)
          .cancel(created.invitation.invitationId);
      expect(
        (await container.read(groupInvitationsProvider.future)),
        hasLength(1),
      );

      // Switching to a group where caller is member returns empty without error.
      container
          .read(selectedGroupIdProvider.notifier)
          .select(DemoStore.playaGroupId);
      final memberView = await container.read(groupInvitationsProvider.future);
      expect(memberView, isEmpty);
    });

    test('failed GET /api/me refresh preserves currentGroupId and allows leaveGroup',
        () async {
      final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
      var failMe = false;

      final meRepo = _ControllableMeRepository(() async {
        if (failMe) {
          throw const ApiException(
            statusCode: 500,
            message: 'Error temporal del servidor.',
          );
        }
        return store.getMe();
      });

      final container = ProviderContainer(
        overrides: [
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(meProvider.future);
      container
          .read(selectedGroupIdProvider.notifier)
          .select(DemoStore.playaGroupId);
      await container.read(currentGroupProvider.future);

      failMe = true;
      final refreshError = await container.read(meProvider.notifier).refresh();
      expect(refreshError, isA<ApiException>());
      expect(container.read(meProvider).hasError, isTrue);
      expect(container.read(meProvider).value, isNotNull);
      expect(container.read(currentGroupIdProvider), DemoStore.playaGroupId);

      // leaveGroup still resolves meProvider.value (does not throw StateError),
      // removes the member, and surfaces the failed /api/me refresh error.
      await expectLater(
        container.read(currentGroupProvider.notifier).leaveGroup(),
        throwsA(isA<ApiException>()),
      );
      expect(
        store
            .debugPeekGroup(DemoStore.playaGroupId)!
            .members
            .any((m) => m.userId == DemoStore.currentUserId),
        isFalse,
      );
    });

    test('renameGroup keeps updated group and surfaces failed /api/me refresh',
        () async {
      final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
      var failMe = false;

      final meRepo = _ControllableMeRepository(() async {
        if (failMe) {
          throw const ApiException(
            statusCode: 500,
            message: 'Error al refrescar perfil.',
          );
        }
        return store.getMe();
      });

      final container = ProviderContainer(
        overrides: [
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(meProvider.future);
      await container.read(currentGroupProvider.future);

      failMe = true;
      await expectLater(
        container.read(currentGroupProvider.notifier).renameGroup('Hogar'),
        throwsA(isA<ApiException>()),
      );

      expect(container.read(currentGroupIdProvider), DemoStore.casaGroupId);
      expect(container.read(currentGroupProvider).value?.name, 'Hogar');
    });

    test('404 on getGroup refreshes meProvider and switches to remaining group',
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
      final groupsRepo = _ControllableGroupsRepository(
        onGetGroup: (groupId) async {
          if (groupId == DemoStore.casaGroupId) {
            throw const ApiException(statusCode: 404, message: 'Not found');
          }
          return store.getGroup(groupId);
        },
      );

      final container = ProviderContainer(
        overrides: [
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(groupsRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(meProvider.future);
      expect(container.read(currentGroupIdProvider), DemoStore.casaGroupId);

      // Keep currentGroupProvider mounted (as a widget watch does) so Riverpod
      // automatically rebuilds it when currentGroupIdProvider switches on 404.
      final sub = container.listen(currentGroupProvider, (_, _) {});
      addTearDown(sub.close);

      // Reading currentGroupProvider hits 404 for Casa, refreshes /api/me,
      // and switches currentGroupIdProvider to Casa de la playa.
      final switchedGroup = await container.read(currentGroupProvider.future);
      expect(meCalls, 2);
      expect(container.read(currentGroupIdProvider), DemoStore.playaGroupId);
      expect(switchedGroup?.groupId, DemoStore.playaGroupId);
    });

    test('404 on member and invitation actions refreshes meProvider and switches group',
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
      final groupsRepo = _ControllableGroupsRepository(
        onGetGroup: (groupId) async => store.getGroup(groupId),
        onUpdateGroup: (groupId, request) async {
          removedFromCasa = true;
          throw const ApiException(statusCode: 404, message: 'Not found');
        },
        onUpdateMemberRole: (groupId, userId, request) async {
          removedFromCasa = true;
          throw const ApiException(statusCode: 404, message: 'Not found');
        },
        onRemoveMember: (groupId, userId) async {
          removedFromCasa = true;
          throw const ApiException(statusCode: 404, message: 'Not found');
        },
      );

      for (final action in <Future<void> Function(ProviderContainer)>[
        (c) => c.read(currentGroupProvider.notifier).renameGroup('Nuevo'),
        (c) => c
            .read(currentGroupProvider.notifier)
            .changeMemberRole(DemoStore.luciaUserId, GroupRole.admin),
        (c) => c
            .read(currentGroupProvider.notifier)
            .removeMember(DemoStore.pabloUserId),
      ]) {
        removedFromCasa = false;
        final memberContainer = ProviderContainer(
          overrides: [
            meRepositoryProvider.overrideWithValue(meRepo),
            groupsRepositoryProvider.overrideWithValue(groupsRepo),
          ],
        );
        addTearDown(memberContainer.dispose);

        await memberContainer.read(meProvider.future);
        await memberContainer.read(currentGroupProvider.future);

        await expectLater(
          action(memberContainer),
          throwsA(
            isA<ApiException>().having((e) => e.isNotFound, '404', isTrue),
          ),
        );
        expect(
          memberContainer.read(currentGroupIdProvider),
          DemoStore.playaGroupId,
        );
      }

      // Now verify invitation actions (invite and cancel) 404 also refresh meProvider.
      final invRepo = _ControllableInvitationsRepository(
        onList: (groupId) async => store.listGroupInvitations(groupId),
        onCreate: (groupId, request) async {
          removedFromCasa = true;
          throw const ApiException(statusCode: 404, message: 'Not found');
        },
        onCancel: (groupId, invitationId) async {
          removedFromCasa = true;
          throw const ApiException(statusCode: 404, message: 'Not found');
        },
      );

      for (final action in <Future<void> Function(ProviderContainer)>[
        (c) => c
            .read(groupInvitationsProvider.notifier)
            .invite('alguien@example.com'),
        (c) => c
            .read(groupInvitationsProvider.notifier)
            .cancel(DemoStore.martaInvitationId),
      ]) {
        removedFromCasa = false;
        final invContainer = ProviderContainer(
          overrides: [
            meRepositoryProvider.overrideWithValue(meRepo),
            groupsRepositoryProvider
                .overrideWithValue(DemoGroupsRepository(store)),
            invitationsRepositoryProvider.overrideWithValue(invRepo),
          ],
        );
        addTearDown(invContainer.dispose);

        await invContainer.read(meProvider.future);
        await invContainer.read(groupInvitationsProvider.future);

        await expectLater(
          action(invContainer),
          throwsA(
            isA<ApiException>().having((e) => e.isNotFound, '404', isTrue),
          ),
        );
        expect(
          invContainer.read(currentGroupIdProvider),
          DemoStore.playaGroupId,
        );
      }
    });
  });
}
