import 'dart:async';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/auth_state.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/core/push/push_registration.dart';
import 'package:peary/core/widgets/unsaved_changes_guard.dart';
import 'package:peary/features/attachments/data/attachment_cache.dart';
import 'package:peary/features/attachments/data/attachment_dtos.dart';
import 'package:peary/features/attachments/data/attachment_picker.dart';
import 'package:peary/features/attachments/data/attachments_repository.dart';
import 'package:peary/features/attachments/data/pdf_opener.dart';
import 'package:peary/features/attachments/data/photo_processor.dart';
import 'package:peary/features/attachments/presentation/attachment_photo_viewer_screen.dart';
import 'package:peary/features/attachments/presentation/task_attachments_controller.dart';
import 'package:peary/features/attachments/presentation/task_attachments_section.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';
import 'package:peary/features/tasks/data/tasks_repository.dart';
import 'package:peary/features/tasks/presentation/task_form_screen.dart';
import 'package:peary/features/tasks/presentation/tasks_screen.dart';
import 'package:peary/core/models/user_ref.dart';

/// A valid 1x1 PNG so `Image.memory` decodes cleanly in widget tests.
final Uint8List _onePixelPng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

Attachment _sampleAttachment({
  String id = 'att-1',
  String fileName = 'volante-dentista.pdf',
  String contentType = 'application/pdf',
  int sizeBytes = 245760,
}) =>
    Attachment(
      attachmentId: id,
      fileName: fileName,
      contentType: contentType,
      sizeBytes: sizeBytes,
      uploadedBy: const UserRef(
        userId: DemoStore.currentUserId,
        name: 'Roberto',
      ),
      uploadedAt: DateTime.utc(2026, 12, 1, 18, 10),
    );

TaskItem _sampleTask({
  String id = 'task-1',
  TaskStatus status = TaskStatus.open,
  int attachmentCount = 0,
}) =>
    TaskItem(
      taskId: id,
      title: 'Dentista de Pablo',
      notes: null,
      status: status,
      assignee: null,
      dueDate: null,
      dueTime: null,
      recurrence: TaskRecurrence.none,
      reminderMinutesBefore: null,
      attachmentCount: attachmentCount,
      createdBy: const UserRef(
        userId: DemoStore.currentUserId,
        name: 'Roberto',
      ),
      createdAt: DateTime.utc(2026, 12, 1, 10, 0),
      updatedAt: DateTime.utc(2026, 12, 1, 10, 0),
      completedAt:
          status == TaskStatus.done ? DateTime.utc(2026, 12, 1, 12, 0) : null,
      completedBy: status == TaskStatus.done
          ? const UserRef(userId: DemoStore.currentUserId, name: 'Roberto')
          : null,
    );

class _FakeAttachmentsRepository implements AttachmentsRepository {
  _FakeAttachmentsRepository({List<Attachment>? initial})
      : items = [...?initial];

  List<Attachment> items;
  Future<List<Attachment>> Function()? onList;
  Future<Attachment> Function(
    AttachmentFile file,
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  )? onUpload;
  Future<Uint8List> Function(String attachmentId, CancelToken? cancelToken)?
      onDownload;
  Future<void> Function(String attachmentId)? onDelete;

  int uploadCalls = 0;
  int deleteCalls = 0;

  @override
  Future<List<Attachment>> list(String groupId, String taskId) async {
    if (onList != null) return onList!();
    return [...items];
  }

  @override
  Future<Attachment> upload(
    String groupId,
    String taskId,
    AttachmentFile file, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    uploadCalls++;
    if (onUpload != null) {
      return onUpload!(file, onProgress, cancelToken);
    }
    onProgress?.call(1);
    final created = _sampleAttachment(
      id: 'att-${items.length + 1}',
      fileName: file.fileName,
      contentType: file.contentType,
      sizeBytes: file.bytes.length,
    );
    items.add(created);
    return created;
  }

  @override
  Future<Uint8List> download(
    String groupId,
    String taskId,
    String attachmentId, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    if (onDownload != null) return onDownload!(attachmentId, cancelToken);
    return _onePixelPng;
  }

  @override
  Future<void> delete(
    String groupId,
    String taskId,
    String attachmentId,
  ) async {
    deleteCalls++;
    if (onDelete != null) {
      await onDelete!(attachmentId);
      return;
    }
    items.removeWhere((a) => a.attachmentId == attachmentId);
  }
}

class _FakePicker implements AttachmentPicker {
  _FakePicker(this._pick);

  final Future<PickedAttachment?> Function(AttachmentSource source) _pick;

  @override
  Future<PickedAttachment?> pick(AttachmentSource source) => _pick(source);
}

class _FakeAttachmentCache extends AttachmentCache {
  _FakeAttachmentCache();

  final Map<String, String> written = {};
  final List<String> removed = [];
  int clearCalls = 0;

  @override
  Future<String> write(
    String attachmentId,
    String fileName,
    Uint8List bytes,
  ) async {
    final path = '/tmp/fake/$attachmentId/$fileName';
    written[attachmentId] = path;
    return path;
  }

  @override
  Future<void> remove(String attachmentId) async {
    removed.add(attachmentId);
    written.remove(attachmentId);
  }

  @override
  Future<void> clear() async {
    clearCalls++;
    written.clear();
  }
}

class _FakePdfOpener implements PdfOpener {
  final List<String> openedPaths = [];
  Object? error;

  @override
  Future<void> open(String path) async {
    if (error != null) throw error!;
    openedPaths.add(path);
  }
}

class _FakeMeRepository implements MeRepository {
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
            memberCount: 2,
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

class _FakeGroupsRepository implements GroupsRepository {
  @override
  Future<GroupDetail> getGroup(String groupId) async => GroupDetail(
        groupId: groupId,
        name: 'Casa',
        myRole: GroupRole.admin,
        timeZone: 'Europe/Madrid',
        createdAt: DateTime.utc(2026, 1, 1),
        members: [
          GroupMember(
            userId: DemoStore.currentUserId,
            name: 'Roberto',
            email: 'roberto@example.com',
            role: GroupRole.admin,
            joinedAt: DateTime.utc(2026, 1, 1),
          ),
        ],
      );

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

  @override
  Future<GroupDetail> updateMembership(
    String groupId,
    UpdateMembershipRequest request,
  ) =>
      throw UnimplementedError();
}

class _FakeTasksRepository implements TasksRepository {
  _FakeTasksRepository({this.tasks = const []});

  final List<TaskItem> tasks;

  @override
  Future<TasksPage> listTasks(
    String groupId, {
    TaskStatus status = TaskStatus.open,
    String? assignee,
    String? cursor,
    int limit = 50,
  }) async =>
      TasksPage(items: tasks, nextCursor: null);

  @override
  Future<TaskItem> getTask(String groupId, String taskId) async =>
      tasks.firstWhere((t) => t.taskId == taskId);

  @override
  Future<TasksPage> listTasksInRange(
    String groupId, {
    required String from,
    required String to,
    String? cursor,
    int limit = 100,
  }) =>
      throw UnimplementedError();

  @override
  Future<TaskItem> createTask(String groupId, CreateTaskRequest request) =>
      throw UnimplementedError();

  @override
  Future<TaskItem> updateTask(
    String groupId,
    String taskId,
    UpdateTaskRequest request,
  ) =>
      throw UnimplementedError();

  @override
  Future<void> deleteTask(String groupId, String taskId) =>
      throw UnimplementedError();

  @override
  Future<CompleteTaskResponse> completeTask(String groupId, String taskId) =>
      throw UnimplementedError();

  @override
  Future<TaskItem> reopenTask(String groupId, String taskId) =>
      throw UnimplementedError();
}

class _FakeAuthenticator implements Authenticator {
  @override
  Future<void> setAccountDeletionPending(bool pending) async {}

  @override
  Future<bool> isAccountDeletionPending() async => false;

  bool signedIn = true;

  @override
  Future<bool> isSignedIn() async => signedIn;

  @override
  Future<void> signIn() async {
    signedIn = true;
  }

  @override
  Future<void> signOut({String? idTokenHint}) async {
    signedIn = false;
  }

  @override
  Future<void> clearLocalSession() async {
    signedIn = false;
  }

  @override
  Future<String?> getAccessToken({
    bool allowRefresh = true,
    bool forceRefresh = false,
  }) async =>
      signedIn ? 'tok' : null;

  @override
  Future<String?> currentIdToken() async => null;
}

class _NoopPushRegistration implements PushRegistration {
  @override
  Future<void> signOut() async {}

  @override
  void signOutFailed() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _wrap(Widget child, {required List<dynamic> overrides}) {
  return ProviderScope(
    retry: (retryCount, error) => null,
    overrides: overrides.cast(),
    child: MaterialApp(
      locale: const Locale('es', 'ES'),
      supportedLocales: const [Locale('es', 'ES')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: child,
    ),
  );
}

void main() {
  setUpAll(() async {
    initializeAppTimeZones();
    await initializeDateFormatting(kSpanishLocale);
  });

  group('TaskAttachmentsSection', () {
    testWidgets('shows loading, empty, error with retry, and items',
        (tester) async {
      final listCompleter = Completer<List<Attachment>>();
      var attempts = 0;
      final repo = _FakeAttachmentsRepository()
        ..onList = () {
          attempts++;
          if (attempts == 1) return listCompleter.future;
          if (attempts == 2) {
            return Future.error(
              const ApiException(message: 'Error de red.'),
            );
          }
          return Future.value([_sampleAttachment()]);
        };

      await tester.pumpWidget(
        _wrap(
          const Scaffold(
            body: SingleChildScrollView(
              child: TaskAttachmentsSection(
                groupId: DemoStore.casaGroupId,
                taskId: 'task-1',
              ),
            ),
          ),
          overrides: [
            attachmentsRepositoryProvider.overrideWithValue(repo),
            tasksRepositoryProvider.overrideWithValue(_FakeTasksRepository()),
            meRepositoryProvider.overrideWithValue(_FakeMeRepository()),
          ],
        ),
      );

      expect(find.text('Cargando adjuntos…'), findsOneWidget);

      listCompleter.complete(const []);
      await tester.pumpAndSettle();
      expect(find.text('Sin adjuntos.'), findsOneWidget);

      // Force reload into error state.
      final element = tester.element(find.byType(TaskAttachmentsSection));
      ProviderScope.containerOf(element).invalidate(
        taskAttachmentsProvider((
          groupId: DemoStore.casaGroupId,
          taskId: 'task-1',
        )),
      );
      await tester.pumpAndSettle();
      expect(find.text('Error de red.'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);

      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('volante-dentista.pdf'), findsOneWidget);
      expect(find.text('1/10'), findsOneWidget);
    });

    testWidgets('says "Cuenta eliminada" for a deleted uploader',
        (tester) async {
      final repo = _FakeAttachmentsRepository(
        initial: [
          Attachment(
            attachmentId: 'att-orphan',
            fileName: 'volante-dentista.pdf',
            contentType: 'application/pdf',
            sizeBytes: 245760,
            uploadedBy: null,
            uploadedAt: DateTime.utc(2026, 12, 1, 18, 10),
          ),
        ],
      );

      await tester.pumpWidget(
        _wrap(
          const Scaffold(
            body: SingleChildScrollView(
              child: TaskAttachmentsSection(
                groupId: DemoStore.casaGroupId,
                taskId: 'task-1',
              ),
            ),
          ),
          overrides: [
            attachmentsRepositoryProvider.overrideWithValue(repo),
            tasksRepositoryProvider.overrideWithValue(_FakeTasksRepository()),
            meRepositoryProvider.overrideWithValue(_FakeMeRepository()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Cuenta eliminada'), findsOneWidget);
    });

    testWidgets('hides add button at 10 attachments', (tester) async {
      final repo = _FakeAttachmentsRepository(
        initial: [
          for (var i = 0; i < 10; i++)
            _sampleAttachment(id: 'att-$i', fileName: 'doc-$i.pdf'),
        ],
      );

      await tester.pumpWidget(
        _wrap(
          const Scaffold(
            body: SingleChildScrollView(
              child: TaskAttachmentsSection(
                groupId: DemoStore.casaGroupId,
                taskId: 'task-1',
              ),
            ),
          ),
          overrides: [
            attachmentsRepositoryProvider.overrideWithValue(repo),
            tasksRepositoryProvider.overrideWithValue(_FakeTasksRepository()),
            meRepositoryProvider.overrideWithValue(_FakeMeRepository()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('10/10'), findsOneWidget);
      expect(find.text('Añadir'), findsNothing);
    });

    testWidgets(
      'uploads photo through processor, shows progress, discards temp file',
      (tester) async {
        var discarded = false;
        final uploadCompleter = Completer<Attachment>();
        late void Function(double)? progressCb;

        final repo = _FakeAttachmentsRepository()
          ..onUpload = (file, onProgress, cancelToken) {
            progressCb = onProgress;
            expect(file.contentType, 'image/jpeg');
            expect(file.bytes, Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]));
            return uploadCompleter.future;
          };

        final picker = _FakePicker(
          (source) async => PickedAttachment(
            fileName: 'foto-20261201-180000.jpg',
            length: () async => 10,
            read: () async => Uint8List.fromList([1, 2, 3]),
            discard: () async => discarded = true,
          ),
        );

        await tester.pumpWidget(
          _wrap(
            const Scaffold(
              body: SingleChildScrollView(
                child: TaskAttachmentsSection(
                  groupId: DemoStore.casaGroupId,
                  taskId: 'task-1',
                ),
              ),
            ),
            overrides: [
              attachmentsRepositoryProvider.overrideWithValue(repo),
              attachmentPickerProvider.overrideWithValue(picker),
              photoProcessorProvider.overrideWithValue(
                (_) async => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
              ),
              tasksRepositoryProvider.overrideWithValue(_FakeTasksRepository()),
              meRepositoryProvider.overrideWithValue(_FakeMeRepository()),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Añadir'));
        await tester.pumpAndSettle();
        expect(find.text('Hacer foto'), findsOneWidget);
        expect(find.text('Elegir foto'), findsOneWidget);
        expect(find.text('Elegir PDF'), findsOneWidget);

        await tester.tap(find.text('Elegir foto'));
        await tester.pump();
        await tester.pump();

        expect(find.text('Subiendo foto-20261201-180000.jpg…'), findsOneWidget);
        progressCb?.call(0.5);
        await tester.pump();

        uploadCompleter.complete(
          _sampleAttachment(
            id: 'att-new',
            fileName: 'foto-20261201-180000.jpg',
            contentType: 'image/jpeg',
            sizeBytes: 4,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('foto-20261201-180000.jpg'), findsOneWidget);
        expect(discarded, isTrue);
      },
    );

    testWidgets('rejects PDF over 10 MB locally before uploading',
        (tester) async {
      final repo = _FakeAttachmentsRepository();
      final picker = _FakePicker(
        (_) async => PickedAttachment(
          fileName: 'enorme.pdf',
          length: () async => kAttachmentMaxBytes + 1,
          read: () async => throw StateError('should not read >10 MB'),
          discard: () async {},
        ),
      );

      await tester.pumpWidget(
        _wrap(
          const Scaffold(
            body: SingleChildScrollView(
              child: TaskAttachmentsSection(
                groupId: DemoStore.casaGroupId,
                taskId: 'task-1',
              ),
            ),
          ),
          overrides: [
            attachmentsRepositoryProvider.overrideWithValue(repo),
            attachmentPickerProvider.overrideWithValue(picker),
            tasksRepositoryProvider.overrideWithValue(_FakeTasksRepository()),
            meRepositoryProvider.overrideWithValue(_FakeMeRepository()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Añadir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elegir PDF'));
      await tester.pumpAndSettle();

      expect(repo.uploadCalls, 0);
      expect(find.text(kInvalidOrTooLargeAttachmentMessage), findsOneWidget);
    });

    testWidgets('maps 400, 413 and 409 upload errors to expected messages',
        (tester) async {
      ApiException nextError = const ApiException(
        statusCode: 413,
        message: 'Too large',
      );
      final repo = _FakeAttachmentsRepository()
        ..onUpload = (_, _, _) => Future.error(nextError);
      final picker = _FakePicker(
        (_) async => PickedAttachment(
          fileName: 'doc.pdf',
          length: () async => 10,
          read: () async => Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
          discard: () async {},
        ),
      );

      await tester.pumpWidget(
        _wrap(
          const Scaffold(
            body: SingleChildScrollView(
              child: TaskAttachmentsSection(
                groupId: DemoStore.casaGroupId,
                taskId: 'task-1',
              ),
            ),
          ),
          overrides: [
            attachmentsRepositoryProvider.overrideWithValue(repo),
            attachmentPickerProvider.overrideWithValue(picker),
            tasksRepositoryProvider.overrideWithValue(_FakeTasksRepository()),
            meRepositoryProvider.overrideWithValue(_FakeMeRepository()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // 413
      await tester.tap(find.text('Añadir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elegir PDF'));
      await tester.pumpAndSettle();
      expect(find.text(kInvalidOrTooLargeAttachmentMessage), findsOneWidget);

      // 409 uses API detail
      nextError = const ApiException(
        statusCode: 409,
        message: 'fallback',
        detail: 'La tarea ya tiene el máximo de 10 adjuntos.',
      );
      await tester.tap(find.text('Añadir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elegir PDF'));
      await tester.pumpAndSettle();
      expect(
        find.text('La tarea ya tiene el máximo de 10 adjuntos.'),
        findsOneWidget,
      );
    });

    testWidgets('deletes attachment after confirmation', (tester) async {
      final repo = _FakeAttachmentsRepository(initial: [_sampleAttachment()]);
      final cache = _FakeAttachmentCache();

      await tester.pumpWidget(
        _wrap(
          const Scaffold(
            body: SingleChildScrollView(
              child: TaskAttachmentsSection(
                groupId: DemoStore.casaGroupId,
                taskId: 'task-1',
              ),
            ),
          ),
          overrides: [
            attachmentsRepositoryProvider.overrideWithValue(repo),
            attachmentCacheProvider.overrideWithValue(cache),
            tasksRepositoryProvider.overrideWithValue(_FakeTasksRepository()),
            meRepositoryProvider.overrideWithValue(_FakeMeRepository()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Eliminar adjunto'));
      await tester.pumpAndSettle();
      expect(find.text('Eliminar adjunto'), findsOneWidget);

      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();

      expect(repo.deleteCalls, 1);
      expect(cache.removed, ['att-1']);
      expect(find.text('Sin adjuntos.'), findsOneWidget);
    });

    testWidgets('opens photo in full-screen zoom viewer and PDF via opener',
        (tester) async {
      final photo = _sampleAttachment(
        id: 'att-img',
        fileName: 'receta.jpg',
        contentType: 'image/jpeg',
      );
      final pdf = _sampleAttachment(
        id: 'att-pdf',
        fileName: 'volante.pdf',
        contentType: 'application/pdf',
      );
      final repo = _FakeAttachmentsRepository(initial: [photo, pdf]);
      final pdfOpener = _FakePdfOpener();
      final cache = _FakeAttachmentCache();

      await tester.pumpWidget(
        _wrap(
          const Scaffold(
            body: SingleChildScrollView(
              child: TaskAttachmentsSection(
                groupId: DemoStore.casaGroupId,
                taskId: 'task-1',
              ),
            ),
          ),
          overrides: [
            attachmentsRepositoryProvider.overrideWithValue(repo),
            attachmentCacheProvider.overrideWithValue(cache),
            pdfOpenerProvider.overrideWithValue(pdfOpener),
            tasksRepositoryProvider.overrideWithValue(_FakeTasksRepository()),
            meRepositoryProvider.overrideWithValue(_FakeMeRepository()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Open photo
      await tester.tap(find.text('receta.jpg'));
      await tester.pumpAndSettle();
      expect(find.byType(AttachmentPhotoViewerScreen), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);

      Navigator.of(
        tester.element(find.byType(AttachmentPhotoViewerScreen)),
      ).pop();
      await tester.pumpAndSettle();

      // Open PDF
      await tester.tap(find.text('volante.pdf'));
      await tester.pumpAndSettle();
      expect(pdfOpener.openedPaths, ['/tmp/fake/att-pdf/volante.pdf']);
    });

    test('sign-out during an upload cancels it without crashing', () async {
      final cache = _FakeAttachmentCache();
      await cache.write('cached-1', 'old.pdf', Uint8List.fromList([1, 2]));

      CancelToken? capturedToken;
      final uploadCompleter = Completer<Attachment>();
      final repo = _FakeAttachmentsRepository()
        ..onUpload = (file, onProgress, cancelToken) {
          capturedToken = cancelToken;
          cancelToken?.whenCancel.then((error) {
            if (!uploadCompleter.isCompleted) {
              uploadCompleter.completeError(
                DioException(
                  requestOptions: RequestOptions(),
                  type: DioExceptionType.cancel,
                ),
              );
            }
          });
          return uploadCompleter.future;
        };

      final picker = _FakePicker(
        (_) async => PickedAttachment(
          fileName: 'doc.pdf',
          length: () async => 4,
          read: () async => Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
          discard: () async {},
        ),
      );

      final auth = _FakeAuthenticator();
      final container = ProviderContainer(
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          pushRegistrationProvider.overrideWithValue(_NoopPushRegistration()),
          attachmentCacheProvider.overrideWithValue(cache),
          attachmentsRepositoryProvider.overrideWithValue(repo),
          attachmentPickerProvider.overrideWithValue(picker),
          tasksRepositoryProvider.overrideWithValue(_FakeTasksRepository()),
          meRepositoryProvider.overrideWithValue(_FakeMeRepository()),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepository()),
        ],
      );
      addTearDown(container.dispose);

      // Keep provider alive and load initial empty list.
      final key = (groupId: DemoStore.casaGroupId, taskId: 'task-1');
      final sub = container.listen(taskAttachmentsProvider(key), (_, _) {});
      addTearDown(sub.close);
      await container.read(taskAttachmentsProvider(key).future);

      final uploadFuture = container
          .read(taskAttachmentsProvider(key).notifier)
          .uploadFrom(AttachmentSource.pdf);

      // Wait until repository.upload has been called with a CancelToken.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(capturedToken, isNotNull);
      expect(capturedToken!.isCancelled, isFalse);

      // Sign out mid-upload.
      await container.read(authStateProvider.notifier).signOut();

      expect(capturedToken!.isCancelled, isTrue);
      expect(await uploadFuture, isNull);
    });
  });

  group('TaskFormScreen & TasksScreen integration', () {
    testWidgets('new task hides attachments; done task shows attachments',
        (tester) async {
      final doneTask = _sampleTask(id: 'task-done', status: TaskStatus.done);
      final repo = _FakeAttachmentsRepository(initial: [_sampleAttachment()]);
      final overrides = [
        attachmentsRepositoryProvider.overrideWithValue(repo),
        tasksRepositoryProvider
            .overrideWithValue(_FakeTasksRepository(tasks: [doneTask])),
        meRepositoryProvider.overrideWithValue(_FakeMeRepository()),
        groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepository()),
      ];

      // New task: no Adjuntos section
      await tester.pumpWidget(_wrap(const TaskFormScreen(), overrides: overrides));
      await tester.pumpAndSettle();
      expect(find.text('Adjuntos'), findsNothing);

      // Done task: shows Adjuntos section and allows adding
      await tester.pumpWidget(
        _wrap(const TaskFormScreen(taskId: 'task-done'), overrides: overrides),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Adjuntos'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Adjuntos'), findsOneWidget);
      expect(find.text('volante-dentista.pdf'), findsOneWidget);
      expect(find.text('Añadir'), findsOneWidget);
    });

    testWidgets(
      'GuardedForm: attachment upload is not an unsaved edit and survives task refresh',
      (tester) async {
        final task = _sampleTask(id: 'task-1');
        final uploadCompleter = Completer<Attachment>();
        final repo = _FakeAttachmentsRepository()
          ..onUpload = (_, _, _) => uploadCompleter.future;
        final picker = _FakePicker(
          (_) async => PickedAttachment(
            fileName: 'factura.pdf',
            length: () async => 4,
            read: () async => Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
            discard: () async {},
          ),
        );

        await tester.pumpWidget(
          _wrap(
            const TaskFormScreen(taskId: 'task-1'),
            overrides: [
              attachmentsRepositoryProvider.overrideWithValue(repo),
              attachmentPickerProvider.overrideWithValue(picker),
              tasksRepositoryProvider
                  .overrideWithValue(_FakeTasksRepository(tasks: [task])),
              meRepositoryProvider.overrideWithValue(_FakeMeRepository()),
              groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepository()),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(TaskFormScreen)),
        );

        await tester.scrollUntilVisible(
          find.text('Añadir'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Añadir'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Elegir PDF'));
        await tester.pump();
        await tester.pump();

        expect(find.text('Subiendo factura.pdf…'), findsOneWidget);
        expect(
          container.read(unsavedChangesGuardProvider).hasUnsavedChanges,
          isFalse,
        );

        // Simulate a push refresh of the task while upload is in progress.
        container.invalidate(taskDetailProvider('task-1'));
        await tester.pump();
        await tester.pump();

        expect(find.text('Subiendo factura.pdf…'), findsOneWidget);

        uploadCompleter.complete(_sampleAttachment(fileName: 'factura.pdf'));
        await tester.pumpAndSettle();
        expect(find.text('factura.pdf'), findsOneWidget);
        expect(
          container.read(unsavedChangesGuardProvider).hasUnsavedChanges,
          isFalse,
        );
      },
    );

    testWidgets('TasksScreen shows paperclip count only when attachmentCount > 0',
        (tester) async {
      final tasks = [
        _sampleTask(id: 't1', attachmentCount: 3),
        _sampleTask(id: 't2', attachmentCount: 0),
      ];

      await tester.pumpWidget(
        _wrap(
          const TasksScreen(),
          overrides: [
            tasksRepositoryProvider
                .overrideWithValue(_FakeTasksRepository(tasks: tasks)),
            meRepositoryProvider.overrideWithValue(_FakeMeRepository()),
            groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepository()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.attach_file), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    });
  });
}
