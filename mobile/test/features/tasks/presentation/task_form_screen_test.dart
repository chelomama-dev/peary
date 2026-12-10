import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
import 'package:peary/features/tasks/presentation/task_form_screen.dart';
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

class _RecordingTasksRepository implements TasksRepository {

  @override
  Future<TasksPage> listTasksInRange(
    String groupId, {
    required String from,
    required String to,
    String? cursor,
    int limit = 100,
  }) =>
      throw UnimplementedError();
  _RecordingTasksRepository({
    this.existingTask,
    this.onUpdate,
    this.onReopen,
  });

  TaskItem? existingTask;
  Future<TaskItem> Function(String taskId, UpdateTaskRequest request)? onUpdate;
  Future<TaskItem> Function(String taskId)? onReopen;

  CreateTaskRequest? lastCreate;
  UpdateTaskRequest? lastPatch;

  @override
  Future<TasksPage> listTasks(
    String groupId, {
    TaskStatus status = TaskStatus.open,
    String? assignee,
    String? cursor,
    int limit = 50,
  }) async =>
      TasksPage(
        items: existingTask != null ? [existingTask!] : const [],
        nextCursor: null,
      );

  @override
  Future<TaskItem> getTask(String groupId, String taskId) async =>
      existingTask!;

  @override
  Future<TaskItem> createTask(
    String groupId,
    CreateTaskRequest request,
  ) async {
    lastCreate = request;
    final now = DateTime.utc(2026, 11, 25, 10, 0);
    return TaskItem(
      taskId: 'new-task',
      title: request.title,
      notes: request.notes,
      assignee: null,
      dueDate: request.dueDate,
      dueTime: request.dueTime,
      recurrence: request.recurrence,
      reminderMinutesBefore: request.reminderMinutesBefore,
      status: TaskStatus.open,
      completedAt: null,
      completedBy: null,
      createdBy: const UserRef(
        userId: DemoStore.currentUserId,
        name: 'Roberto',
      ),
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  Future<TaskItem> updateTask(
    String groupId,
    String taskId,
    UpdateTaskRequest request,
  ) async {
    lastPatch = request;
    if (onUpdate != null) return onUpdate!(taskId, request);
    return existingTask!;
  }

  @override
  Future<void> deleteTask(String groupId, String taskId) async {}

  @override
  Future<CompleteTaskResponse> completeTask(String groupId, String taskId) =>
      throw UnimplementedError();

  @override
  Future<TaskItem> reopenTask(String groupId, String taskId) async {
    // As the API does, a later read gets the reopened task.
    if (onReopen != null) return existingTask = await onReopen!(taskId);
    final task = existingTask!;
    return TaskItem(
      taskId: task.taskId,
      title: task.title,
      notes: task.notes,
      assignee: task.assignee,
      dueDate: task.dueDate,
      dueTime: task.dueTime,
      recurrence: task.recurrence,
      reminderMinutesBefore: task.reminderMinutesBefore,
      status: TaskStatus.open,
      completedAt: null,
      completedBy: null,
      createdBy: task.createdBy,
      createdAt: task.createdAt,
      updatedAt: task.updatedAt,
    );
  }
}

GroupDetail _groupWithVariedMembers() => GroupDetail(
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
          name: null,
          email: 'lucia@example.com',
          role: GroupRole.member,
          joinedAt: DateTime.utc(2026, 11, 2, 10, 0),
        ),
        GroupMember(
          userId: DemoStore.pabloUserId,
          name: null,
          email: null,
          role: GroupRole.member,
          joinedAt: DateTime.utc(2026, 11, 3, 10, 0),
        ),
      ],
    );

Widget _buildRouterApp({
  required TasksRepository tasksRepository,
  required String initialLocation,
  GroupDetail? group,
}) {
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('Home')),
        routes: [
          GoRoute(
            path: 'new',
            builder: (_, _) => TaskFormScreen(
              now: DateTime(2026, 11, 25, 12, 0),
            ),
          ),
          GoRoute(
            path: 'edit/:taskId',
            builder: (_, state) => TaskFormScreen(
              taskId: state.pathParameters['taskId'],
              now: DateTime(2026, 11, 25, 12, 0),
            ),
          ),
        ],
      ),
    ],
  );
  router.push(initialLocation);

  return ProviderScope(
    retry: (retryCount, error) => null,
    overrides: [
      meRepositoryProvider.overrideWithValue(_StubMeRepository()),
      groupsRepositoryProvider.overrideWithValue(
        _StubGroupsRepository(group ?? _groupWithVariedMembers()),
      ),
      currentGroupIdProvider.overrideWithValue(DemoStore.casaGroupId),
      tasksRepositoryProvider.overrideWithValue(tasksRepository),
    ],
    child: MaterialApp.router(
      locale: const Locale('es', 'ES'),
      supportedLocales: const [Locale('es', 'ES')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
    ),
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting(kSpanishLocale);
  });

  group('TaskFormScreen', () {
    testWidgets('validates title and notes limits with Spanish messages',
        (tester) async {
      final repo = _RecordingTasksRepository();
      await tester.pumpWidget(
        _buildRouterApp(
          tasksRepository: repo,
          initialLocation: '/home/new',
        ),
      );
      await tester.pumpAndSettle();

      final formScrollable = find.byType(Scrollable).first;

      // Empty title fails validation.
      await tester.scrollUntilVisible(
        find.text('Crear tarea'),
        200,
        scrollable: formScrollable,
      );
      await tester.tap(find.text('Crear tarea'));
      await tester.pumpAndSettle();
      expect(find.text('Escribe un título para la tarea.'), findsOneWidget);
      expect(repo.lastCreate, isNull);

      // Title > 200 and notes > 2000 fail validation.
      await tester.scrollUntilVisible(
        find.text('Título'),
        -200,
        scrollable: formScrollable,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Título'),
        'a' * 201,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Notas (opcional)'),
        'b' * 2001,
      );
      await tester.scrollUntilVisible(
        find.text('Crear tarea'),
        200,
        scrollable: formScrollable,
      );
      await tester.tap(find.text('Crear tarea'));
      await tester.pumpAndSettle();

      expect(
        find.text('El título no puede superar los 200 caracteres.'),
        findsOneWidget,
      );
      expect(
        find.text('Las notas no pueden superar los 2000 caracteres.'),
        findsOneWidget,
      );
      expect(repo.lastCreate, isNull);
    });

    testWidgets(
        'assignee picker shows Cualquiera and current group members (name, email, Sin nombre)',
        (tester) async {
      final repo = _RecordingTasksRepository();
      await tester.pumpWidget(
        _buildRouterApp(
          tasksRepository: repo,
          initialLocation: '/home/new',
        ),
      );
      await tester.pumpAndSettle();

      // Shows group timeZone context.
      expect(find.text('Zona horaria del grupo: Europe/Madrid'), findsOneWidget);

      // Open assignee dropdown.
      await tester.tap(find.text('Cualquiera'));
      await tester.pumpAndSettle();

      expect(find.text('Cualquiera'), findsWidgets);
      expect(find.text('Roberto'), findsOneWidget);
      expect(find.text('lucia@example.com'), findsOneWidget);
      expect(find.text('Sin nombre'), findsOneWidget);

      // Pick member with email fallback and create task.
      await tester.tap(find.text('lucia@example.com'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Título'),
        'Comprar fruta',
      );
      await tester.scrollUntilVisible(
        find.text('Crear tarea'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Crear tarea'));
      await tester.pumpAndSettle();

      expect(repo.lastCreate, isNotNull);
      expect(repo.lastCreate!.title, 'Comprar fruta');
      expect(repo.lastCreate!.assigneeId, DemoStore.luciaUserId);
    });

    testWidgets(
        'PATCH sends only changed fields and explicit nulls when clearing date/notes',
        (tester) async {
      final created = DateTime.utc(2026, 11, 20, 10, 0);
      final task = TaskItem(
        taskId: 'task-1',
        title: 'Dentista de Pablo',
        notes: 'Llevar tarjeta',
        assignee: const UserRef(
          userId: DemoStore.currentUserId,
          name: 'Roberto',
        ),
        dueDate: '2026-11-28',
        dueTime: '17:30',
        recurrence: TaskRecurrence.weekly,
        reminderMinutesBefore: 60,
        status: TaskStatus.open,
        completedAt: null,
        completedBy: null,
        createdBy: const UserRef(
          userId: DemoStore.currentUserId,
          name: 'Roberto',
        ),
        createdAt: created,
        updatedAt: created,
      );
      final repo = _RecordingTasksRepository(existingTask: task);

      await tester.pumpWidget(
        _buildRouterApp(
          tasksRepository: repo,
          initialLocation: '/home/edit/task-1',
        ),
      );
      await tester.pumpAndSettle();

      // Clear notes and clear date (which also clears time, recurrence, reminder).
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Notas (opcional)'),
        '',
      );
      await tester.tap(find.byTooltip('Quitar fecha'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Guardar cambios'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();

      expect(repo.lastPatch, isNotNull);
      final json = repo.lastPatch!.toJson();
      // Unchanged fields are omitted.
      expect(json.containsKey('title'), isFalse);
      expect(json.containsKey('assigneeId'), isFalse);
      // Cleared fields are explicitly null (or 'none' for recurrence).
      expect(json.containsKey('notes'), isTrue);
      expect(json['notes'], isNull);
      expect(json.containsKey('dueDate'), isTrue);
      expect(json['dueDate'], isNull);
      expect(json.containsKey('dueTime'), isTrue);
      expect(json['dueTime'], isNull);
      expect(json['recurrence'], 'none');
      expect(json.containsKey('reminderMinutesBefore'), isTrue);
      expect(json['reminderMinutesBefore'], isNull);
    });

    testWidgets('shows API 409 Spanish detail when saving fails with conflict',
        (tester) async {
      final created = DateTime.utc(2026, 11, 20, 10, 0);
      final task = TaskItem(
        taskId: 'task-1',
        title: 'Dentista',
        notes: null,
        assignee: null,
        dueDate: null,
        dueTime: null,
        recurrence: TaskRecurrence.none,
        reminderMinutesBefore: null,
        status: TaskStatus.open,
        completedAt: null,
        completedBy: null,
        createdBy: const UserRef(
          userId: DemoStore.currentUserId,
          name: 'Roberto',
        ),
        createdAt: created,
        updatedAt: created,
      );
      final repo = _RecordingTasksRepository(
        existingTask: task,
        onUpdate: (_, _) async {
          throw const ApiException(
            statusCode: 409,
            detail: 'No se puede cambiar una tarea hecha. Vuelve a abrirla antes.',
            message: 'No se puede cambiar una tarea hecha. Vuelve a abrirla antes.',
          );
        },
      );

      await tester.pumpWidget(
        _buildRouterApp(
          tasksRepository: repo,
          initialLocation: '/home/edit/task-1',
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Título'),
        'Dentista actualizado',
      );
      await tester.scrollUntilVisible(
        find.text('Guardar cambios'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();

      expect(
        find.text('No se puede cambiar una tarea hecha. Vuelve a abrirla antes.'),
        findsOneWidget,
      );
    });

    testWidgets('done task is read-only until Reabrir tarea is tapped',
        (tester) async {
      final created = DateTime.utc(2026, 11, 20, 10, 0);
      final doneTask = TaskItem(
        taskId: 'task-done',
        title: 'Cambiar las sábanas',
        notes: null,
        assignee: null,
        dueDate: '2026-11-24',
        dueTime: null,
        recurrence: TaskRecurrence.weekly,
        reminderMinutesBefore: null,
        status: TaskStatus.done,
        completedAt: DateTime.utc(2026, 11, 24, 18, 0),
        completedBy: const UserRef(
          userId: DemoStore.luciaUserId,
          name: 'Lucía',
        ),
        createdBy: const UserRef(
          userId: DemoStore.currentUserId,
          name: 'Roberto',
        ),
        createdAt: created,
        updatedAt: created,
      );
      var reopenedCalled = false;
      final repo = _RecordingTasksRepository(
        existingTask: doneTask,
        onReopen: (_) async {
          reopenedCalled = true;
          return TaskItem(
            taskId: doneTask.taskId,
            // Somebody else had renamed it.
            title: 'Cambiar las toallas',
            notes: doneTask.notes,
            assignee: doneTask.assignee,
            dueDate: doneTask.dueDate,
            dueTime: doneTask.dueTime,
            recurrence: doneTask.recurrence,
            reminderMinutesBefore: doneTask.reminderMinutesBefore,
            status: TaskStatus.open,
            completedAt: null,
            completedBy: null,
            createdBy: doneTask.createdBy,
            createdAt: doneTask.createdAt,
            updatedAt: doneTask.updatedAt,
          );
        },
      );

      await tester.pumpWidget(
        _buildRouterApp(
          tasksRepository: repo,
          initialLocation: '/home/edit/task-done',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Esta tarea está marcada como hecha.'), findsOneWidget);
      expect(find.text('Guardar cambios'), findsNothing);

      await tester.tap(find.text('Reabrir tarea'));
      await tester.pumpAndSettle();

      expect(reopenedCalled, isTrue);
      expect(find.text('Tarea reabierta. Ya puedes editarla.'), findsOneWidget);
      expect(find.text('Cambiar las toallas'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Guardar cambios'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Guardar cambios'), findsOneWidget);
    });

    testWidgets('says "Cuenta eliminada" for authors who deleted their account',
        (tester) async {
      final created = DateTime.utc(2026, 11, 20, 10, 0);
      final repo = _RecordingTasksRepository(
        existingTask: TaskItem(
          taskId: 'task-orphan',
          title: 'Cambiar las sábanas',
          notes: null,
          assignee: null,
          dueDate: null,
          dueTime: null,
          recurrence: TaskRecurrence.none,
          reminderMinutesBefore: null,
          status: TaskStatus.done,
          completedAt: DateTime.utc(2026, 11, 24, 18, 0),
          completedBy: null,
          createdBy: null,
          createdAt: created,
          updatedAt: created,
        ),
      );

      await tester.pumpWidget(
        _buildRouterApp(
          tasksRepository: repo,
          initialLocation: '/home/edit/task-orphan',
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.textContaining('Completada por'),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      expect(
        find.textContaining('Creada por Cuenta eliminada el'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Completada por Cuenta eliminada el'),
        findsOneWidget,
      );
    });
  });
}
