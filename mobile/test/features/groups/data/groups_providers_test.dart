import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/timezone/device_time_zone.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/invitations/data/invitations_repository.dart';
import 'package:peary/features/me/data/me_repository.dart';

class _FakeTimeZoneReader implements DeviceTimeZoneReader {
  const _FakeTimeZoneReader(this.timeZone);

  final String timeZone;

  @override
  Future<String> getLocalTimeZone() async => timeZone;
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
      expect(created.email, 'elena@example.com');
      expect(
        (await container.read(groupInvitationsProvider.future)),
        hasLength(2),
      );

      await container
          .read(groupInvitationsProvider.notifier)
          .cancel(created.invitationId);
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
  });
}
