import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';
import 'package:peary/features/tasks/data/tasks_repository.dart';
import 'package:peary/features/tasks/presentation/tasks_screen.dart';
import 'package:peary/core/models/user_ref.dart';

class _StubMeRepository implements MeRepository {
  @override
  Future<void> deleteAccount() => throw UnimplementedError();

  @override
  Future<MeResponse> getMe() async => const MeResponse(
        userId: DemoStore.currentUserId,
        name: 'Roberto',
        email: 'roberto@example.com',
        groups: [
          GroupSummary(
            groupId: DemoStore.casaGroupId,
            name: 'Casa',
            role: GroupRole.admin,
            memberCount: 3,
          ),
        ],
        invitations: [],
      );

  @override
  Future<GroupDetail> acceptInvitation(String invitationId) =>
      throw UnimplementedError();

  @override
  Future<void> declineInvitation(String invitationId) =>
      throw UnimplementedError();
}

class _StubGroupsRepository implements GroupsRepository {

  @override
  Future<GroupDetail> updateMembership(
    String groupId,
    UpdateMembershipRequest request,
  ) =>
      throw UnimplementedError();
  _StubGroupsRepository(this._group);

  final GroupDetail _group;

  @override
  Future<GroupDetail> getGroup(String groupId) async => _group;

  @override
  Future<GroupDetail> createGroup(CreateGroupRequest request) =>
      throw UnimplementedError();

  @override
  Future<void> removeMember(String groupId, String userId) =>
      throw UnimplementedError();

  @override
  Future<GroupDetail> updateGroup(String groupId, UpdateGroupRequest request) =>
      throw UnimplementedError();

  @override
  Future<GroupDetail> updateMemberRole(
    String groupId,
    String userId,
    UpdateMemberRoleRequest request,
  ) =>
      throw UnimplementedError();
}

class _ConfigurableGroupsRepository implements GroupsRepository {

  @override
  Future<GroupDetail> updateMembership(
    String groupId,
    UpdateMembershipRequest request,
  ) =>
      throw UnimplementedError();
  _ConfigurableGroupsRepository(this.onGetGroup);

  Future<GroupDetail> Function(String groupId) onGetGroup;

  @override
  Future<GroupDetail> getGroup(String groupId) => onGetGroup(groupId);

  @override
  Future<GroupDetail> createGroup(CreateGroupRequest request) =>
      throw UnimplementedError();

  @override
  Future<void> removeMember(String groupId, String userId) =>
      throw UnimplementedError();

  @override
  Future<GroupDetail> updateGroup(String groupId, UpdateGroupRequest request) =>
      throw UnimplementedError();

  @override
  Future<GroupDetail> updateMemberRole(
    String groupId,
    String userId,
    UpdateMemberRoleRequest request,
  ) =>
      throw UnimplementedError();
}

class _ConfigurableTasksRepository implements TasksRepository {

  @override
  Future<TasksPage> listTasksInRange(
    String groupId, {
    required String from,
    required String to,
    String? cursor,
    int limit = 100,
  }) =>
      throw UnimplementedError();
  _ConfigurableTasksRepository({
    required this.onListTasks,
    this.onCompleteTask,
  });

  final Future<TasksPage> Function({
    required TaskStatus status,
    String? assignee,
    String? cursor,
  }) onListTasks;
  final Future<CompleteTaskResponse> Function(String taskId)? onCompleteTask;

  @override
  Future<TasksPage> listTasks(
    String groupId, {
    TaskStatus status = TaskStatus.open,
    String? assignee,
    String? cursor,
    int limit = 50,
  }) =>
      onListTasks(status: status, assignee: assignee, cursor: cursor);

  @override
  Future<CompleteTaskResponse> completeTask(String groupId, String taskId) =>
      onCompleteTask!(taskId);

  @override
  Future<TaskItem> createTask(String groupId, CreateTaskRequest request) =>
      throw UnimplementedError();

  @override
  Future<void> deleteTask(String groupId, String taskId) =>
      throw UnimplementedError();

  @override
  Future<TaskItem> getTask(String groupId, String taskId) =>
      throw UnimplementedError();

  @override
  Future<TaskItem> reopenTask(String groupId, String taskId) =>
      throw UnimplementedError();

  @override
  Future<TaskItem> updateTask(
    String groupId,
    String taskId,
    UpdateTaskRequest request,
  ) =>
      throw UnimplementedError();
}

GroupDetail _sampleGroup() => GroupDetail(
      groupId: DemoStore.casaGroupId,
      name: 'Casa',
      timeZone: 'Europe/Madrid',
      myRole: GroupRole.admin,
      createdAt: DateTime.utc(2026, 11, 1, 10, 0),
      members: [
        GroupMember(
          userId: DemoStore.currentUserId,
          name: 'Roberto',
          email: 'roberto@example.com',
          role: GroupRole.admin,
          joinedAt: DateTime.utc(2026, 11, 1, 10, 0),
        ),
        GroupMember(
          userId: DemoStore.luciaUserId,
          name: 'Lucía',
          email: 'lucia@example.com',
          role: GroupRole.member,
          joinedAt: DateTime.utc(2026, 11, 2, 10, 0),
        ),
        GroupMember(
          userId: DemoStore.pabloUserId,
          name: null,
          email: 'pablo@example.com',
          role: GroupRole.member,
          joinedAt: DateTime.utc(2026, 11, 3, 10, 0),
        ),
      ],
    );

TaskItem _sampleTask({
  required String id,
  required String title,
  String? dueDate,
  String? dueTime,
  TaskRecurrence recurrence = TaskRecurrence.none,
  TaskStatus status = TaskStatus.open,
  DateTime? completedAt,
}) {
  final created = DateTime.utc(2026, 11, 20, 10, 0);
  return TaskItem(
    taskId: id,
    title: title,
    notes: null,
    assignee: null,
    dueDate: dueDate,
    dueTime: dueTime,
    recurrence: recurrence,
    reminderMinutesBefore: null,
    status: status,
    completedAt: completedAt,
    completedBy: null,
    createdBy: const UserRef(
      userId: DemoStore.currentUserId,
      name: 'Roberto',
    ),
    createdAt: created,
    updatedAt: created,
  );
}

Widget _buildTestApp({
  required TasksRepository tasksRepository,
  GroupDetail? group,
  GroupsRepository? groupsRepository,
  DateTime? now,
  DateTime Function()? clock,
}) {
  return ProviderScope(
    retry: (retryCount, error) => null,
    overrides: [
      meRepositoryProvider.overrideWithValue(_StubMeRepository()),
      groupsRepositoryProvider.overrideWithValue(
        groupsRepository ?? _StubGroupsRepository(group ?? _sampleGroup()),
      ),
      currentGroupIdProvider.overrideWithValue(DemoStore.casaGroupId),
      tasksRepositoryProvider.overrideWithValue(tasksRepository),
    ],
    child: MaterialApp(
      locale: const Locale('es', 'ES'),
      supportedLocales: const [Locale('es', 'ES')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: TasksScreen(now: now, clock: clock),
    ),
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting(kSpanishLocale);
  });

  testWidgets('shows loading state while tasks are loading', (tester) async {
    final completer = Completer<TasksPage>();
    final repo = _ConfigurableTasksRepository(
      onListTasks: ({required status, assignee, cursor}) => completer.future,
    );

    await tester.pumpWidget(_buildTestApp(tasksRepository: repo));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Cargando tareas…'), findsOneWidget);
  });

  testWidgets('says who did a task was "Cuenta eliminada" once deleted', (
    tester,
  ) async {
    final repo = _ConfigurableTasksRepository(
      onListTasks: ({required status, assignee, cursor}) async => TasksPage(
        items: [
          _sampleTask(
            id: 'done-1',
            title: 'Cambiar las sábanas',
            status: TaskStatus.done,
            completedAt: DateTime.utc(2026, 11, 24, 18, 0),
          ),
        ],
        nextCursor: null,
      ),
    );

    await tester.pumpWidget(_buildTestApp(tasksRepository: repo));
    await tester.pumpAndSettle();

    expect(find.textContaining('Hecha por Cuenta eliminada'), findsOneWidget);
  });

  testWidgets('shows empty state when there are no open tasks', (tester) async {
    final repo = _ConfigurableTasksRepository(
      onListTasks: ({required status, assignee, cursor}) async =>
          const TasksPage(items: [], nextCursor: null),
    );

    await tester.pumpWidget(_buildTestApp(tasksRepository: repo));
    await tester.pumpAndSettle();

    expect(find.text('Nada pendiente. ¡Qué tranquilidad!'), findsOneWidget);
    expect(find.text('Nueva tarea'), findsOneWidget);
  });

  testWidgets('shows error state with Reintentar button and retries on tap',
      (tester) async {
    var attempts = 0;
    final repo = _ConfigurableTasksRepository(
      onListTasks: ({required status, assignee, cursor}) async {
        attempts++;
        if (attempts == 1) {
          throw const ApiException(
            statusCode: 500,
            message: 'No se han podido cargar las tareas.',
          );
        }
        return const TasksPage(items: [], nextCursor: null);
      },
    );

    await tester.pumpWidget(_buildTestApp(tasksRepository: repo));
    await tester.pumpAndSettle();

    expect(find.text('No se han podido cargar las tareas.'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('Nada pendiente. ¡Qué tranquilidad!'), findsOneWidget);
  });

  testWidgets(
      'shows grouped open tasks, completes repeating task with Siguiente SnackBar, and filters Hechas & assignees',
      (tester) async {
    final fixedNow = DateTime(2026, 11, 25, 12, 0);
    final demoStore = DemoStore(now: fixedNow);
    final demoRepo = DemoTasksRepository(demoStore);

    await tester.pumpWidget(
      _buildTestApp(tasksRepository: demoRepo, now: fixedNow),
    );
    await tester.pumpAndSettle();

    expect(find.text('Atrasadas'), findsOneWidget);
    expect(find.text('Hoy'), findsAtLeastNWidgets(1));
    expect(find.text('Próximamente'), findsOneWidget);
    expect(find.text('Revisar la presión de la caldera'), findsOneWidget);
    expect(find.text('Comprar pan y leche'), findsOneWidget);

    // Filter by "Mías" -> shows Roberto's tasks and hides Lucía's.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Mías'));
    await tester.pumpAndSettle();
    expect(find.text('Revisar la presión de la caldera'), findsOneWidget);
    expect(find.text('Dentista de Pablo'), findsNothing);

    // Filter by "Sin asignar" -> shows unassigned tasks.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Sin asignar'));
    await tester.pumpAndSettle();
    expect(find.text('Comprar pan y leche'), findsOneWidget);
    expect(find.text('Ordenar el trastero'), findsOneWidget);
    expect(find.text('Revisar la presión de la caldera'), findsNothing);

    // Filter by member without name falls back to email ("pablo@example.com").
    await tester.tap(find.widgetWithText(ChoiceChip, 'pablo@example.com'));
    await tester.pumpAndSettle();
    expect(find.text('No hay tareas con este filtro'), findsOneWidget);
    await tester.tap(find.text('Ver todas'));
    await tester.pumpAndSettle();

    // Switch to "Hechas" filter and verify done tasks appear.
    await tester.tap(find.text('Hechas'));
    await tester.pumpAndSettle();
    expect(find.text('Cambiar las sábanas'), findsOneWidget);

    // Switch back to "Pendientes" and complete a repeating task ("Comprar pan y leche").
    await tester.tap(find.text('Pendientes'));
    await tester.pumpAndSettle();

    final buyingTile = find.ancestor(
      of: find.text('Comprar pan y leche'),
      matching: find.byType(Card),
    );
    final checkbox = find.descendant(
      of: buyingTile,
      matching: find.byType(Checkbox),
    );
    await tester.tap(checkbox);
    await tester.pumpAndSettle();

    // SnackBar shows the next occurrence date and the new task appears in the list.
    expect(find.text('Tarea completada. Siguiente: Mañana'), findsOneWidget);
    expect(find.text('Comprar pan y leche'), findsOneWidget);
    expect(find.text('Mañana'), findsOneWidget);
  });

  testWidgets('paginates with Cargar más and retries on load-more error',
      (tester) async {
    final fixedNow = DateTime(2026, 11, 25, 12, 0);
    var failNextPage = true;
    final repo = _ConfigurableTasksRepository(
      onListTasks: ({required status, assignee, cursor}) async {
        if (cursor == null) {
          return TasksPage(
            items: [
              _sampleTask(id: 't1', title: 'Primera página', dueDate: '2026-11-25'),
            ],
            nextCursor: 'cursor-2',
          );
        }
        if (failNextPage) {
          failNextPage = false;
          throw const ApiException(
            statusCode: 500,
            message: 'Error al cargar más tareas.',
          );
        }
        return TasksPage(
          items: [
            _sampleTask(id: 't2', title: 'Segunda página', dueDate: '2026-11-26'),
          ],
          nextCursor: null,
        );
      },
    );

    await tester.pumpWidget(_buildTestApp(tasksRepository: repo, now: fixedNow));
    await tester.pumpAndSettle();

    expect(find.text('Primera página'), findsOneWidget);
    expect(find.text('Cargar más'), findsOneWidget);

    await tester.tap(find.text('Cargar más'));
    await tester.pumpAndSettle();

    // Keeps page 1 items and shows inline retry button.
    expect(find.text('Primera página'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(find.text('Primera página'), findsOneWidget);
    expect(find.text('Segunda página'), findsOneWidget);
    expect(find.text('Cargar más'), findsNothing);
  });

  testWidgets('displays API Spanish 409 detail in SnackBar on conflict',
      (tester) async {
    final fixedNow = DateTime(2026, 11, 25, 12, 0);
    final repo = _ConfigurableTasksRepository(
      onListTasks: ({required status, assignee, cursor}) async => TasksPage(
        items: [
          _sampleTask(id: 't1', title: 'Tarea en conflicto', dueDate: '2026-11-25'),
        ],
        nextCursor: null,
      ),
      onCompleteTask: (_) async {
        throw const ApiException(
          statusCode: 409,
          detail: 'Esta tarea ya está hecha.',
          message: 'Esta tarea ya está hecha.',
        );
      },
    );

    await tester.pumpWidget(_buildTestApp(tasksRepository: repo, now: fixedNow));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();

    expect(find.text('Esta tarea ya está hecha.'), findsOneWidget);
  });

  testWidgets(
      'shows Siguiente SnackBar formatted in group timeZone after completing a repeating task',
      (tester) async {
    // 2026-11-29T02:00:00Z is Nov 28 in America/Los_Angeles (UTC-8),
    // so next due date 2026-11-29 formats as "Mañana · 19:00".
    final utcInstant = DateTime.utc(2026, 11, 29, 2, 0);
    final laGroup = GroupDetail(
      groupId: DemoStore.casaGroupId,
      name: 'Casa',
      timeZone: 'America/Los_Angeles',
      myRole: GroupRole.admin,
      createdAt: DateTime.utc(2026, 11, 1, 10, 0),
      members: _sampleGroup().members,
    );
    final task = _sampleTask(
      id: 't-repeat',
      title: 'Sacar la basura',
      dueDate: '2026-11-28',
      dueTime: '19:00',
      recurrence: TaskRecurrence.daily,
    );
    final nextTask = _sampleTask(
      id: 't-repeat-next',
      title: 'Sacar la basura',
      dueDate: '2026-11-29',
      dueTime: '19:00',
      recurrence: TaskRecurrence.daily,
    );
    final repo = _ConfigurableTasksRepository(
      onListTasks: ({required status, assignee, cursor}) async =>
          TasksPage(items: [task], nextCursor: null),
      onCompleteTask: (_) async => CompleteTaskResponse(
        completed: _sampleTask(
          id: 't-repeat',
          title: 'Sacar la basura',
          dueDate: '2026-11-28',
          dueTime: '19:00',
          recurrence: TaskRecurrence.daily,
          status: TaskStatus.done,
          completedAt: utcInstant,
        ),
        next: nextTask,
      ),
    );

    await tester.pumpWidget(
      _buildTestApp(
        tasksRepository: repo,
        group: laGroup,
        now: utcInstant,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();

    expect(
      find.text('Tarea completada. Siguiente: Mañana · 19:00'),
      findsOneWidget,
    );
  });

  testWidgets(
      'shows loading state while group timeZone is loading instead of grouping with device zone',
      (tester) async {
    final utcInstant = DateTime.utc(2026, 11, 29, 2, 0);
    final groupCompleter = Completer<GroupDetail>();
    final groupsRepo = _ConfigurableGroupsRepository(
      (_) => groupCompleter.future,
    );
    final tasksRepo = _ConfigurableTasksRepository(
      onListTasks: ({required status, assignee, cursor}) async => TasksPage(
        items: [
          _sampleTask(id: 'd28', title: 'Tarea del 28', dueDate: '2026-11-28'),
        ],
        nextCursor: null,
      ),
    );

    await tester.pumpWidget(
      _buildTestApp(
        tasksRepository: tasksRepo,
        groupsRepository: groupsRepo,
        now: utcInstant,
      ),
    );
    await tester.pump();
    await tester.pump();

    // Tasks loaded, but group timeZone is still loading: keep loading view.
    expect(find.text('Cargando tareas…'), findsOneWidget);
    expect(find.text('Tarea del 28'), findsNothing);
    expect(find.text('Atrasadas'), findsNothing);
    expect(find.text('Hoy'), findsNothing);

    // Resolve group in America/Los_Angeles (where 2026-11-29T02:00Z is Nov 28).
    groupCompleter.complete(
      GroupDetail(
        groupId: DemoStore.casaGroupId,
        name: 'Casa',
        timeZone: 'America/Los_Angeles',
        myRole: GroupRole.admin,
        createdAt: DateTime.utc(2026, 11, 1, 10, 0),
        members: _sampleGroup().members,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tarea del 28'), findsOneWidget);
    expect(find.text('Hoy'), findsAtLeastNWidgets(1));
    expect(find.text('Atrasadas'), findsNothing);
  });

  testWidgets('recomputes today at group midnight and when the app resumes',
      (tester) async {
    // 2026-11-25 23:59 CET in Europe/Madrid (UTC+1) = 2026-11-25T22:59:00Z.
    var currentUtc = DateTime.utc(2026, 11, 25, 22, 59);
    final tasksRepo = _ConfigurableTasksRepository(
      onListTasks: ({required status, assignee, cursor}) async => TasksPage(
        items: [
          _sampleTask(id: 'd25', title: 'Tarea del 25', dueDate: '2026-11-25'),
          _sampleTask(id: 'd26', title: 'Tarea del 26', dueDate: '2026-11-26'),
        ],
        nextCursor: null,
      ),
    );

    await tester.pumpWidget(
      _buildTestApp(
        tasksRepository: tasksRepo,
        clock: () => currentUtc,
      ),
    );
    await tester.pumpAndSettle();

    // Before midnight in Europe/Madrid: Nov 25 is Hoy, Nov 26 is Próximamente.
    expect(find.text('Atrasadas'), findsNothing);
    expect(find.text('Hoy'), findsAtLeastNWidgets(1));
    expect(find.text('Próximamente'), findsOneWidget);

    // Cross midnight in Europe/Madrid (1 minute later -> 2026-11-26 00:00 CET).
    currentUtc = DateTime.utc(2026, 11, 25, 23, 0);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();

    expect(find.text('Atrasadas'), findsOneWidget);
    expect(find.text('Hoy'), findsAtLeastNWidgets(1));
    expect(find.text('Próximamente'), findsNothing);

    // Simulate device sleep past the next day and resuming the app.
    currentUtc = DateTime.utc(2026, 11, 27, 10, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(find.text('Atrasadas'), findsOneWidget);
    expect(find.text('Hoy'), findsNothing);
    expect(find.text('Próximamente'), findsNothing);
  });

  testWidgets('resets selected member chip to Todas when member leaves group',
      (tester) async {
    final fixedNow = DateTime(2026, 11, 25, 12, 0);
    var group = _sampleGroup();
    final groupsRepo = _ConfigurableGroupsRepository((_) async => group);
    final tasksRepo = _ConfigurableTasksRepository(
      onListTasks: ({required status, assignee, cursor}) async => TasksPage(
        items: [
          _sampleTask(id: 't1', title: 'Tarea visible', dueDate: '2026-11-25'),
        ],
        nextCursor: null,
      ),
    );

    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          meRepositoryProvider.overrideWithValue(_StubMeRepository()),
          groupsRepositoryProvider.overrideWithValue(groupsRepo),
          currentGroupIdProvider.overrideWithValue(DemoStore.casaGroupId),
          tasksRepositoryProvider.overrideWithValue(tasksRepo),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              locale: const Locale('es', 'ES'),
              supportedLocales: const [Locale('es', 'ES')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: TasksScreen(now: fixedNow),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'pablo@example.com'));
    await tester.pumpAndSettle();
    expect(container.read(tasksAssigneeFilterProvider), DemoStore.pabloUserId);

    // Pablo leaves the group and currentGroupProvider refreshes.
    group = GroupDetail(
      groupId: group.groupId,
      name: group.name,
      timeZone: group.timeZone,
      myRole: group.myRole,
      createdAt: group.createdAt,
      members: group.members
          .where((m) => m.userId != DemoStore.pabloUserId)
          .toList(),
    );
    await container.read(currentGroupProvider.notifier).refresh();
    await tester.pumpAndSettle();

    expect(container.read(tasksAssigneeFilterProvider), isNull);
    expect(find.widgetWithText(ChoiceChip, 'pablo@example.com'), findsNothing);
    final todasChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Todas'),
    );
    expect(todasChip.selected, isTrue);
  });
}
