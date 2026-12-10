import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/invitations/data/invitation_dtos.dart';
import 'package:peary/features/invitations/data/invitations_repository.dart';
import 'package:peary/features/me/data/me_repository.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';
import 'package:peary/features/tasks/data/tasks_repository.dart';
import 'package:peary/core/models/patch_field.dart';

void main() {
  late DemoStore store;
  late DemoMeRepository meRepo;
  late DemoGroupsRepository groupsRepo;
  late DemoInvitationsRepository invitationsRepo;
  late DemoTasksRepository tasksRepo;

  setUp(() {
    store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
    meRepo = DemoMeRepository(store);
    groupsRepo = DemoGroupsRepository(store);
    invitationsRepo = DemoInvitationsRepository(store);
    tasksRepo = DemoTasksRepository(store);
  });

  group('DemoMeRepository & DemoGroupsRepository', () {
    test('returns seeded groups ordered by name and pending invitations', () async {
      final me = await meRepo.getMe();

      expect(me.userId, DemoStore.currentUserId);
      expect(me.groups.map((g) => g.name), ['Casa', 'Casa de la playa']);
      expect(me.invitations, hasLength(1));
      expect(me.invitations.first.group.name, 'Piso de la abuela');
    });

    test('creates a new group with caller as admin', () async {
      final created = await groupsRepo.createGroup(
        const CreateGroupRequest(name: 'Familia', timeZone: 'Europe/Madrid'),
      );

      expect(created.name, 'Familia');
      expect(created.myRole, GroupRole.admin);
      expect(created.members, hasLength(1));

      final me = await meRepo.getMe();
      expect(me.groups.any((g) => g.groupId == created.groupId), isTrue);
    });

    test('accepts and declines pending invitations', () async {
      final joined =
          await meRepo.acceptInvitation(DemoStore.abuelaInvitationId);
      expect(joined.name, 'Piso de la abuela');
      expect(joined.myRole, GroupRole.member);

      final me = await meRepo.getMe();
      expect(me.invitations, isEmpty);
      expect(me.groups.any((g) => g.groupId == joined.groupId), isTrue);

      final freshStore = DemoStore(
        now: DateTime(2026, 11, 25, 12, 0),
        startWithoutGroups: true,
      );
      final freshMeRepo = DemoMeRepository(freshStore);
      await freshMeRepo.declineInvitation(DemoStore.abuelaInvitationId);
      expect((await freshMeRepo.getMe()).invitations, isEmpty);
    });

    test('throws 404 ApiException for unknown group', () async {
      await expectLater(
        groupsRepo.getGroup('non-existent-group'),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
      );
    });

    test('renames group as admin and rejects non-admin rename with 403', () async {
      final renamed = await groupsRepo.updateGroup(
        DemoStore.casaGroupId,
        const UpdateGroupRequest(name: 'Nuestra casa'),
      );
      expect(renamed.name, 'Nuestra casa');

      final me = await meRepo.getMe();
      expect(
        me.groups.firstWhere((g) => g.groupId == DemoStore.casaGroupId).name,
        'Nuestra casa',
      );

      await expectLater(
        groupsRepo.updateGroup(
          DemoStore.playaGroupId,
          const UpdateGroupRequest(name: 'No permitido'),
        ),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 403)),
      );
    });

    test('changes member roles and blocks demoting the last admin with 409', () async {
      // Cannot demote the only admin.
      await expectLater(
        groupsRepo.updateMemberRole(
          DemoStore.casaGroupId,
          DemoStore.currentUserId,
          const UpdateMemberRoleRequest(role: GroupRole.member),
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.detail, 'detail', isNotEmpty),
        ),
      );

      // Promote Lucía to admin, then Roberto can be demoted to member.
      final promoted = await groupsRepo.updateMemberRole(
        DemoStore.casaGroupId,
        DemoStore.luciaUserId,
        const UpdateMemberRoleRequest(role: GroupRole.admin),
      );
      expect(
        promoted.members
            .firstWhere((m) => m.userId == DemoStore.luciaUserId)
            .role,
        GroupRole.admin,
      );

      final demoted = await groupsRepo.updateMemberRole(
        DemoStore.casaGroupId,
        DemoStore.currentUserId,
        const UpdateMemberRoleRequest(role: GroupRole.member),
      );
      expect(demoted.myRole, GroupRole.member);
    });

    test('removes a member and unassigns their tasks', () async {
      await groupsRepo.removeMember(
        DemoStore.casaGroupId,
        DemoStore.luciaUserId,
      );

      final group = await groupsRepo.getGroup(DemoStore.casaGroupId);
      expect(
        group.members.any((m) => m.userId == DemoStore.luciaUserId),
        isFalse,
      );

      final openTasks = await tasksRepo.listTasks(DemoStore.casaGroupId);
      expect(
        openTasks.items
            .any((t) => t.assignee?.userId == DemoStore.luciaUserId),
        isFalse,
      );
    });

    test('blocks last admin from leaving while other members remain, allows last member to leave and deletes group',
        () async {
      // Roberto is the only admin in Casa while Lucía and Pablo remain -> 409.
      await expectLater(
        groupsRepo.removeMember(
          DemoStore.casaGroupId,
          DemoStore.currentUserId,
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.detail, 'detail', isNotEmpty),
        ),
      );

      // Regular member can leave Casa de la playa: only Roberto is removed,
      // his tasks become unassigned, and the group stays alive for Lucía.
      await groupsRepo.removeMember(
        DemoStore.playaGroupId,
        DemoStore.currentUserId,
      );
      await expectLater(
        groupsRepo.getGroup(DemoStore.playaGroupId),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
      );
      final remainingPlaya = store.debugPeekGroup(DemoStore.playaGroupId);
      expect(remainingPlaya, isNotNull);
      expect(remainingPlaya!.members.map((m) => m.userId), [DemoStore.luciaUserId]);
      final remainingPlayaTasks = store.debugPeekTasks(DemoStore.playaGroupId);
      expect(remainingPlayaTasks, isNotEmpty);
      expect(
        remainingPlayaTasks!
            .any((t) => t.assignee?.userId == DemoStore.currentUserId),
        isFalse,
      );

      // Solo admin can leave a single-member group (group is deleted).
      final solo = await groupsRepo.createGroup(
        const CreateGroupRequest(name: 'Solo', timeZone: 'Europe/Madrid'),
      );
      await groupsRepo.removeMember(solo.groupId, DemoStore.currentUserId);
      await expectLater(
        groupsRepo.getGroup(solo.groupId),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
      );
      expect(store.debugPeekGroup(solo.groupId), isNull);
    });
  });

  group('DemoInvitationsRepository', () {
    test('lists open invitations for admin and rejects non-admin with 403', () async {
      final list = await invitationsRepo.listGroupInvitations(
        DemoStore.casaGroupId,
      );
      expect(list, hasLength(1));
      expect(list.first.email, 'marta@example.com');
      expect(list.first.invitedBy, 'Roberto');

      await expectLater(
        invitationsRepo.listGroupInvitations(DemoStore.playaGroupId),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 403)),
      );
    });

    test('creates, trims/lowercases, renews existing open invitation, blocks existing member with 409, and cancels',
        () async {
      // Existing member -> 409.
      await expectLater(
        invitationsRepo.createInvitation(
          DemoStore.casaGroupId,
          const CreateInvitationRequest(email: 'Lucia@Example.com'),
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.detail, 'detail', isNotEmpty),
        ),
      );

      // New invitation trimmed and lowercased.
      final created = await invitationsRepo.createInvitation(
        DemoStore.casaGroupId,
        const CreateInvitationRequest(email: '  Carlos@Example.COM  '),
      );
      expect(created.isRenewed, isFalse);
      expect(created.invitation.email, 'carlos@example.com');
      expect(created.invitation.invitedBy, 'Roberto');

      // Re-inviting an already-invited email renews the same invitation.
      final renewed = await invitationsRepo.createInvitation(
        DemoStore.casaGroupId,
        const CreateInvitationRequest(email: 'carlos@example.com'),
      );
      expect(renewed.isRenewed, isTrue);
      expect(renewed.invitation.invitationId, created.invitation.invitationId);

      final list = await invitationsRepo.listGroupInvitations(
        DemoStore.casaGroupId,
      );
      expect(list, hasLength(2));
      expect(list.first.invitationId, created.invitation.invitationId);

      // Cancel invitation.
      await invitationsRepo.cancelInvitation(
        DemoStore.casaGroupId,
        created.invitation.invitationId,
      );
      final afterCancel = await invitationsRepo.listGroupInvitations(
        DemoStore.casaGroupId,
      );
      expect(afterCancel, hasLength(1));
      expect(afterCancel.first.invitationId, DemoStore.martaInvitationId);
    });
  });

  group('DemoTasksRepository', () {
    test('creates, updates, completes repeating task, reopens and deletes', () async {
      final created = await tasksRepo.createTask(
        DemoStore.casaGroupId,
        const CreateTaskRequest(
          title: 'Regar las plantas',
          notes: 'Terraza y salón',
          assigneeId: DemoStore.luciaUserId,
          dueDate: '2026-11-25',
          dueTime: '20:00',
          recurrence: TaskRecurrence.weekly,
          reminderMinutesBefore: 30,
        ),
      );
      expect(created.title, 'Regar las plantas');
      expect(created.assignee?.name, 'Lucía');

      final updated = await tasksRepo.updateTask(
        DemoStore.casaGroupId,
        created.taskId,
        const UpdateTaskRequest(
          notes: PatchField.value(null),
          title: PatchField.value('Regar todas las plantas'),
        ),
      );
      expect(updated.title, 'Regar todas las plantas');
      expect(updated.notes, isNull);

      final completion =
          await tasksRepo.completeTask(DemoStore.casaGroupId, created.taskId);
      expect(completion.completed.isDone, isTrue);
      expect(completion.next, isNotNull);
      expect(completion.next!.dueDate, '2026-12-02');
      expect(completion.next!.isDone, isFalse);
      expect(completion.next!.createdBy?.userId, created.createdBy?.userId);

      // Completing an already done task returns 409 with Spanish detail.
      await expectLater(
        tasksRepo.completeTask(DemoStore.casaGroupId, created.taskId),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.detail, 'detail', isNotEmpty),
        ),
      );

      // Editing a done task returns 409 with Spanish detail.
      await expectLater(
        tasksRepo.updateTask(
          DemoStore.casaGroupId,
          created.taskId,
          const UpdateTaskRequest(title: PatchField.value('Otro')),
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.detail, 'detail', isNotEmpty),
        ),
      );

      final reopened =
          await tasksRepo.reopenTask(DemoStore.casaGroupId, created.taskId);
      expect(reopened.isDone, isFalse);

      // Reopening an already open task returns 409 with Spanish detail.
      await expectLater(
        tasksRepo.reopenTask(DemoStore.casaGroupId, created.taskId),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.detail, 'detail', isNotEmpty),
        ),
      );

      await tasksRepo.deleteTask(DemoStore.casaGroupId, created.taskId);
      await expectLater(
        tasksRepo.getTask(DemoStore.casaGroupId, created.taskId),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
      );
    });

    test('paginates with nextCursor and filters by assignee and status',
        () async {
      final allOpen = await tasksRepo.listTasks(DemoStore.casaGroupId);
      expect(allOpen.items.length, greaterThan(4));
      expect(allOpen.nextCursor, isNull);

      // Walk all open tasks with limit=2 using nextCursor.
      final collectedIds = <String>[];
      String? cursor;
      var pageCount = 0;
      do {
        final page = await tasksRepo.listTasks(
          DemoStore.casaGroupId,
          cursor: cursor,
          limit: 2,
        );
        collectedIds.addAll(page.items.map((t) => t.taskId));
        cursor = page.nextCursor;
        pageCount++;
      } while (cursor != null);

      expect(pageCount, greaterThan(2));
      expect(collectedIds, allOpen.items.map((t) => t.taskId).toList());

      final mine = await tasksRepo.listTasks(
        DemoStore.casaGroupId,
        assignee: 'me',
      );
      expect(
        mine.items.every((t) => t.assignee?.userId == DemoStore.currentUserId),
        isTrue,
      );

      final unassigned = await tasksRepo.listTasks(
        DemoStore.casaGroupId,
        assignee: 'unassigned',
      );
      expect(unassigned.items.every((t) => t.assignee == null), isTrue);

      final luciaTasks = await tasksRepo.listTasks(
        DemoStore.casaGroupId,
        assignee: DemoStore.luciaUserId,
      );
      expect(
        luciaTasks.items
            .every((t) => t.assignee?.userId == DemoStore.luciaUserId),
        isTrue,
      );
    });

    test('implements monthly anchor day, late completion skip, and reopen/recomplete reuse',
        () async {
      var currentTime = DateTime.utc(2026, 1, 31, 10, 0);
      final clockStore = DemoStore(clock: () => currentTime);
      final repo = DemoTasksRepository(clockStore);

      // 1. Month-end anchor day: Jan 31 -> Feb 28 -> Mar 31.
      final janTask = await repo.createTask(
        DemoStore.casaGroupId,
        const CreateTaskRequest(
          title: 'Alquiler',
          dueDate: '2026-01-31',
          recurrence: TaskRecurrence.monthly,
        ),
      );
      final febCompletion =
          await repo.completeTask(DemoStore.casaGroupId, janTask.taskId);
      expect(febCompletion.next!.dueDate, '2026-02-28');

      currentTime = DateTime.utc(2026, 2, 28, 10, 0);
      final marCompletion = await repo.completeTask(
        DemoStore.casaGroupId,
        febCompletion.next!.taskId,
      );
      expect(marCompletion.next!.dueDate, '2026-03-31');

      // 2. Late completion skips past dates so next task is not overdue.
      final lateWeekly = await repo.createTask(
        DemoStore.casaGroupId,
        const CreateTaskRequest(
          title: 'Basura orgánica',
          dueDate: '2026-01-04',
          recurrence: TaskRecurrence.weekly,
        ),
      );
      currentTime = DateTime.utc(2026, 3, 10, 12, 0);
      final lateCompletion =
          await repo.completeTask(DemoStore.casaGroupId, lateWeekly.taskId);
      // Weekly series from Jan 4 (Sunday): Mar 8 < Mar 10 -> Mar 15 (Sunday).
      expect(lateCompletion.next!.dueDate, '2026-03-15');

      // 3. Preserves original createdBy on next task (seeded task created by Lucía).
      final luciaCreated = await repo.completeTask(
        DemoStore.casaGroupId,
        '22222222-2222-4222-8222-222222222222',
      );
      expect(luciaCreated.next!.createdBy?.userId, DemoStore.luciaUserId);

      // 4. Reopen + complete again reuses the first next task (no duplicate).
      final firstNextId = lateCompletion.next!.taskId;
      await repo.reopenTask(DemoStore.casaGroupId, lateWeekly.taskId);
      final secondCompletion =
          await repo.completeTask(DemoStore.casaGroupId, lateWeekly.taskId);
      expect(secondCompletion.next?.taskId, firstNextId);

      // 5. If the first next task was deleted, completing again returns next: null
      // without creating another task.
      await repo.deleteTask(DemoStore.casaGroupId, firstNextId);
      await repo.reopenTask(DemoStore.casaGroupId, lateWeekly.taskId);
      final afterDeleteCompletion =
          await repo.completeTask(DemoStore.casaGroupId, lateWeekly.taskId);
      expect(afterDeleteCompletion.next, isNull);

      // 6. Changing dueDate or recurrence after reopen starts a fresh series.
      await repo.reopenTask(DemoStore.casaGroupId, lateWeekly.taskId);
      await repo.updateTask(
        DemoStore.casaGroupId,
        lateWeekly.taskId,
        const UpdateTaskRequest(
          dueDate: PatchField.value('2026-03-10'),
          recurrence: PatchField.value(TaskRecurrence.daily),
        ),
      );
      final freshSeriesCompletion =
          await repo.completeTask(DemoStore.casaGroupId, lateWeekly.taskId);
      expect(freshSeriesCompletion.next, isNotNull);
      expect(freshSeriesCompletion.next!.taskId, isNot(firstNextId));
      expect(freshSeriesCompletion.next!.dueDate, '2026-03-11');
      expect(freshSeriesCompletion.next!.recurrence, TaskRecurrence.daily);
    });

    test('validates dueDate range, notes length, and PATCH clearing rules',
        () async {
      await expectLater(
        tasksRepo.createTask(
          DemoStore.casaGroupId,
          const CreateTaskRequest(title: 'Muy antigua', dueDate: '1999-12-31'),
        ),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
      );
      await expectLater(
        tasksRepo.createTask(
          DemoStore.casaGroupId,
          const CreateTaskRequest(title: 'Muy futura', dueDate: '2101-01-01'),
        ),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
      );
      await expectLater(
        tasksRepo.createTask(
          DemoStore.casaGroupId,
          CreateTaskRequest(title: 'Notas largas', notes: 'a' * 2001),
        ),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
      );

      // Clearing dueDate while keeping dueTime fails with 400 (nothing auto-cleared).
      final timed = await tasksRepo.createTask(
        DemoStore.casaGroupId,
        const CreateTaskRequest(
          title: 'Cita',
          dueDate: '2026-11-28',
          dueTime: '17:30',
        ),
      );
      await expectLater(
        tasksRepo.updateTask(
          DemoStore.casaGroupId,
          timed.taskId,
          const UpdateTaskRequest(dueDate: PatchField.value(null)),
        ),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
      );
    });
  });
}
