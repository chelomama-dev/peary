import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/features/groups/data/group_dtos.dart';

/// Deleting the account in demo mode follows `docs/api.md` ("Delete my
/// account").
void main() {
  const me = DemoStore.currentUserId;
  const casa = DemoStore.casaGroupId;
  const dentist = '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d';

  late DemoStore store;

  setUp(() => store = DemoStore(now: DateTime(2026, 12, 2, 12)));

  test('shared groups keep their errands, without me as author or assignee', () {
    final before = store.debugPeekErrands(casa)!.length;

    store.deleteAccount();

    final errands = store.debugPeekErrands(casa)!;
    expect(errands, hasLength(before));
    expect(errands.map((e) => e.createdBy?.userId), isNot(contains(me)));
    expect(errands.map((e) => e.completedBy?.userId), isNot(contains(me)));
    expect(errands.map((e) => e.assignee?.userId), isNot(contains(me)));
    // What others created keeps its author.
    expect(
      errands.map((e) => e.createdBy?.userId),
      contains(DemoStore.luciaUserId),
    );
  });

  test('attachments lose me as who uploaded them', () {
    store.deleteAccount();

    final attachments = store.debugPeekAttachments(dentist);
    expect(attachments, isNotEmpty);
    expect(attachments.map((a) => a.uploadedBy), everyElement(isNull));
  });

  test('as the last admin, the longest-standing member takes over', () {
    store.deleteAccount();

    final members = store.debugPeekGroup(casa)!.members;
    expect(members.map((m) => m.userId), isNot(contains(me)));
    expect(
      members.where((m) => m.role == GroupRole.admin).map((m) => m.userId),
      [DemoStore.luciaUserId],
    );
  });

  test('a group where I was alone goes with everything in it', () {
    final alone = store.createGroup(const CreateGroupRequest(
      name: 'Solo yo',
      timeZone: 'Europe/Madrid',
    ));

    store.deleteAccount();

    expect(store.debugPeekGroup(alone.groupId), isNull);
    expect(store.debugPeekErrands(alone.groupId), isNull);
  });

  test('my shifts, shift types and memberships are gone', () {
    store.deleteAccount();

    expect(store.listShiftTypes(), isEmpty);
    expect(store.listMyShifts('2026-12-01', '2026-12-31'), isEmpty);
    expect(store.getMe().groups, isEmpty);
    // Invitations sent to my email are the group's, and stay.
    expect(store.getMe().invitations, isNotEmpty);
  });

  test('deleting twice is not an error', () {
    store.deleteAccount();

    expect(store.deleteAccount, returnsNormally);
  });
}
