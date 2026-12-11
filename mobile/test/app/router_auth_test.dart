import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/app/app.dart';
import 'package:peary/core/auth/auth_state.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/invitations/data/invitation_dtos.dart';
import 'package:peary/features/invitations/data/invitations_repository.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';
import 'package:peary/features/errands/data/errands_providers.dart';
import 'package:peary/features/errands/data/errands_repository.dart';
import 'package:peary/core/models/user_ref.dart';

class _ConfigurableAuthenticator implements Authenticator {
  @override
  Future<void> setAccountDeletionPending(bool pending) async {}

  @override
  Future<bool> isAccountDeletionPending() async => false;

  _ConfigurableAuthenticator({
    this._signedIn = false,
    this.onSignIn,
  });

  bool _signedIn;
  Future<void> Function()? onSignIn;
  int signInCalls = 0;
  int signOutCalls = 0;

  @override
  Future<String?> getAccessToken({
    bool forceRefresh = false,
    bool allowRefresh = true,
  }) async =>
      _signedIn ? 'token-1' : null;

  @override
  Future<bool> isSignedIn() async => _signedIn;

  @override
  Future<void> signIn() async {
    signInCalls++;
    if (onSignIn != null) {
      await onSignIn!();
    }
    _signedIn = true;
  }

  @override
  Future<String?> currentIdToken() async => null;

  @override
  Future<void> clearLocalSession() => signOut();

  @override
  Future<void> signOut({String? idTokenHint}) async {
    signOutCalls++;
    _signedIn = false;
  }
}

class _CountingMeRepository implements MeRepository {
  @override
  Future<void> deleteAccount() => throw UnimplementedError();

  _CountingMeRepository(this._inner);

  final MeRepository _inner;
  int getMeCalls = 0;

  @override
  Future<MeResponse> getMe() {
    getMeCalls++;
    return _inner.getMe();
  }

  @override
  Future<GroupDetail> acceptInvitation(String invitationId) =>
      _inner.acceptInvitation(invitationId);

  @override
  Future<void> declineInvitation(String invitationId) =>
      _inner.declineInvitation(invitationId);
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting(kSpanishLocale);
  });

  testWidgets('redirects to SignInScreen when signed out without calling /api/me',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    final meRepo = _CountingMeRepository(DemoMeRepository(store));
    final auth = _ConfigurableAuthenticator(signedIn: false);

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          errandsRepositoryProvider.overrideWithValue(
            DemoErrandsRepository(store),
          ),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Peary'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.text('Crear cuenta'), findsOneWidget);
    expect(meRepo.getMeCalls, 0);

    // Resuming the app while signed out must not call /api/me either.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(meRepo.getMeCalls, 0);
  });

  testWidgets('Iniciar sesión and Crear cuenta open the same flow and enter the app',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    final meRepo = _CountingMeRepository(DemoMeRepository(store));
    final auth = _ConfigurableAuthenticator(signedIn: false);

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          errandsRepositoryProvider.overrideWithValue(
            DemoErrandsRepository(store),
          ),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Crear cuenta'));
    await tester.pumpAndSettle();

    expect(auth.signInCalls, 1);
    expect(meRepo.getMeCalls, 1);
    expect(find.text('Nuevo recado'), findsOneWidget);
  });

  testWidgets('cancelling the browser flow stays gracefully on SignInScreen without error',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    final meRepo = _CountingMeRepository(DemoMeRepository(store));
    final auth = _ConfigurableAuthenticator(
      signedIn: false,
      onSignIn: () async => throw const AuthCancelledException(),
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          errandsRepositoryProvider.overrideWithValue(
            DemoErrandsRepository(store),
          ),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();

    expect(auth.signInCalls, 1);
    expect(meRepo.getMeCalls, 0);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.text('No se pudo iniciar sesión'), findsNothing);
  });

  testWidgets('shows Spanish error and Reintentar when sign-in fails',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    var attempts = 0;
    final auth = _ConfigurableAuthenticator(
      signedIn: false,
      onSignIn: () async {
        attempts++;
        if (attempts == 1) {
          throw const AuthException(
            'No se ha podido conectar con el servicio de inicio de sesión.',
          );
        }
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(DemoMeRepository(store)),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          errandsRepositoryProvider.overrideWithValue(
            DemoErrandsRepository(store),
          ),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();

    expect(find.text('No se pudo iniciar sesión'), findsOneWidget);
    expect(
      find.text('No se ha podido conectar con el servicio de inicio de sesión.'),
      findsOneWidget,
    );
    expect(find.text('Reintentar'), findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('Nuevo recado'), findsOneWidget);
  });

  testWidgets('shows clear Spanish error when Entra defines are missing in non-demo run',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    final meRepo = _CountingMeRepository(DemoMeRepository(store));

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'http://10.0.2.2:5080', demoMode: false),
          ),
          meRepositoryProvider.overrideWithValue(meRepo),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Configuración incompleta'), findsOneWidget);
    expect(find.textContaining('ENTRA_TENANT_ID'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsNothing);
    expect(meRepo.getMeCalls, 0);
  });

  testWidgets('Cerrar sesión in GroupScreen signs out and redirects to SignInScreen',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    final meRepo = _CountingMeRepository(DemoMeRepository(store));
    final auth = _ConfigurableAuthenticator(signedIn: true);

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          errandsRepositoryProvider.overrideWithValue(
            DemoErrandsRepository(store),
          ),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(meRepo.getMeCalls, 1);

    await tester.tap(find.text('Grupo'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cerrar sesión'));
    await tester.pumpAndSettle();

    // Confirm sign-out dialog.
    expect(
      find.text('¿Seguro que quieres cerrar sesión en este dispositivo?'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
    await tester.pumpAndSettle();

    expect(auth.signOutCalls, 1);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(meRepo.getMeCalls, 1);
  });

  testWidgets('session expiration redirects signed-in user to SignInScreen with Spanish notice',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));
    final auth = _ConfigurableAuthenticator(signedIn: true);
    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(DemoMeRepository(store)),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          errandsRepositoryProvider.overrideWithValue(
            DemoErrandsRepository(store),
          ),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const PearyApp();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nuevo recado'), findsOneWidget);

    await container.read(authStateProvider.notifier).handleSessionExpired();
    await tester.pumpAndSettle();

    expect(find.text('Sesión caducada'), findsOneWidget);
    expect(
      find.text('Tu sesión ha caducado. Vuelve a iniciar sesión.'),
      findsOneWidget,
    );
    expect(find.text('Iniciar sesión'), findsOneWidget);
  });

  testWidgets('DEMO=true starts signed in without Entra config or network',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 28, 12, 0));

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'http://10.0.2.2:5080', demoMode: true),
          ),
          demoStoreProvider.overrideWithValue(store),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nuevo recado'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsNothing);
    expect(find.text('Configuración incompleta'), findsNothing);

    // Calendario and Mapa sit between Recados and Grupo.
    final labels = tester
        .widgetList<NavigationDestination>(find.byType(NavigationDestination))
        .map((d) => d.label)
        .toList();
    expect(labels, ['Recados', 'Calendario', 'Mapa', 'Grupo']);
    await tester.tap(find.text('Calendario'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo recado'), findsOneWidget);
    expect(find.byIcon(Icons.calendar_month), findsOneWidget);
  });

  testWidgets(
      'signOut invalidates every user-scoped provider so the next user never sees stale data',
      (tester) async {
    final now = DateTime.utc(2026, 11, 28, 12, 0);
    final auth = _ConfigurableAuthenticator(signedIn: true);

    var meLoader = () async => MeResponse(
          userId: 'user-a',
          name: 'Ana',
          email: 'ana@example.com',
          groups: const [
            GroupSummary(
              groupId: 'grp-a',
              name: 'Familia Ana',
              role: GroupRole.admin,
              memberCount: 1,
            ),
          ],
          invitations: const [],
        );
    var groupLoader = (String groupId) async => GroupDetail(
          groupId: groupId,
          name: 'Familia Ana',
          timeZone: 'Europe/Madrid',
          myRole: GroupRole.admin,
          members: [
            GroupMember(
              userId: 'user-a',
              name: 'Ana',
              email: 'ana@example.com',
              role: GroupRole.admin,
              joinedAt: now,
            ),
          ],
          createdAt: now,
        );
    var errandsLoader = (String groupId, ErrandStatusFilter status) async =>
        ErrandsPage(
          items: [
            Errand(
              errandId: 'errand-a',
              title: 'Recado privado de Ana',
              category: ErrandCategory.other,
              notes: null,
              assignee: null,
              date: '2026-11-30',
              startTime: null,
              endTime: null,
              location: null,
              recurrence: ErrandRecurrence.none,
              reminder: ErrandReminder.none,
              attachmentCount: 0,
              status: ErrandStatus.open,
              completedAt: null,
              completedBy: null,
              createdBy: const UserRef(userId: 'user-a', name: 'Ana'),
              createdAt: now,
              updatedAt: now,
            ),
          ],
          nextCursor: null,
        );
    var invitationsLoader = (String groupId) async => [
          GroupInvitation(
            invitationId: 'inv-a',
            email: 'secreto-ana@example.com',
            invitedBy: 'Ana',
            createdAt: now,
            expiresAt: now.add(const Duration(days: 7)),
          ),
        ];

    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          meRepositoryProvider.overrideWithValue(
            _CallbackMeRepository(onGetMe: () => meLoader()),
          ),
          groupsRepositoryProvider.overrideWithValue(
            _CallbackGroupsRepository(onGetGroup: (id) => groupLoader(id)),
          ),
          errandsRepositoryProvider.overrideWithValue(
            _CallbackErrandsRepository(
              onListErrands: (id, status) => errandsLoader(id, status),
              onGetErrand: (id, errandId) async =>
                  (await errandsLoader(id, ErrandStatusFilter.open))
                      .items
                      .first,
            ),
          ),
          invitationsRepositoryProvider.overrideWithValue(
            _CallbackInvitationsRepository(
              onListGroupInvitations: (id) => invitationsLoader(id),
            ),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const PearyApp();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Populate errands, errand detail, filter, group, and invitations for User A.
    expect(find.text('Recado privado de Ana'), findsOneWidget);
    final detailA = await container.read(errandDetailProvider('errand-a').future);
    expect(detailA.title, 'Recado privado de Ana');
    container.read(selectedGroupIdProvider.notifier).select('grp-a');
    container
        .read(errandsStatusFilterProvider.notifier)
        .set(ErrandStatus.done);
    container.read(errandsMineFilterProvider.notifier).set(true);
    container
        .read(errandsCategoryFilterProvider.notifier)
        .set(ErrandCategory.other);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Grupo'));
    await tester.pumpAndSettle();
    expect(find.text('Familia Ana'), findsWidgets);
    expect(find.text('secreto-ana@example.com'), findsOneWidget);

    // Sign out User A.
    await container.read(authStateProvider.notifier).signOut();
    await tester.pumpAndSettle();

    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(container.read(meProvider).isLoading, isTrue);
    expect(container.read(selectedGroupIdProvider), isNull);
    expect(container.read(currentGroupIdProvider), isNull);
    expect(container.read(currentGroupProvider).value, isNull);
    expect(container.read(groupInvitationsProvider).value ?? const [], isEmpty);
    expect(container.read(errandsStatusFilterProvider), ErrandStatus.open);
    expect(container.read(errandsMineFilterProvider), isFalse);
    expect(container.read(errandsCategoryFilterProvider), isNull);
    expect(
      container.read(errandsListProvider).value?.items ?? const [],
      isEmpty,
    );

    // Switch backend to User B with delayed responses to catch any stale-frame leak.
    final userBMeCompleter = Completer<MeResponse>();
    final userBGroupCompleter = Completer<GroupDetail>();
    final userBErrandsCompleter = Completer<ErrandsPage>();
    final userBInvitationsCompleter = Completer<List<GroupInvitation>>();

    meLoader = () => userBMeCompleter.future;
    groupLoader = (_) => userBGroupCompleter.future;
    errandsLoader = (_, _) => userBErrandsCompleter.future;
    invitationsLoader = (_) => userBInvitationsCompleter.future;

    await tester.tap(find.text('Iniciar sesión'));
    // While User B's /api/me is loading, router must stay on /loading and never flash User A.
    await tester.pump();
    await tester.pump();

    expect(find.text('Cargando tu espacio…'), findsOneWidget);
    expect(find.text('Recado privado de Ana'), findsNothing);
    expect(find.text('Familia Ana'), findsNothing);
    expect(find.text('secreto-ana@example.com'), findsNothing);

    userBMeCompleter.complete(
      const MeResponse(
        userId: 'user-b',
        name: 'Bruno',
        email: 'bruno@example.com',
        groups: [
          GroupSummary(
            groupId: 'grp-b',
            name: 'Casa Bruno',
            role: GroupRole.admin,
            memberCount: 1,
          ),
        ],
        invitations: [],
      ),
    );
    // Pump frames while User B's errands and group are still loading.
    await tester.pump();
    await tester.pump();

    expect(find.text('Recado privado de Ana'), findsNothing);
    expect(find.text('Familia Ana'), findsNothing);
    expect(find.text('secreto-ana@example.com'), findsNothing);

    userBGroupCompleter.complete(
      GroupDetail(
        groupId: 'grp-b',
        name: 'Casa Bruno',
        timeZone: 'Europe/Madrid',
        myRole: GroupRole.admin,
        members: [
          GroupMember(
            userId: 'user-b',
            name: 'Bruno',
            email: 'bruno@example.com',
            role: GroupRole.admin,
            joinedAt: now,
          ),
        ],
        createdAt: now,
      ),
    );
    userBErrandsCompleter.complete(
      ErrandsPage(
        items: [
          Errand(
              errandId: 'errand-b',
              title: 'Recado de Bruno',
              category: ErrandCategory.other,
              notes: null,
              assignee: null,
              date: '2026-11-30',
              startTime: null,
              endTime: null,
              location: null,
              recurrence: ErrandRecurrence.none,
              reminder: ErrandReminder.none,
              attachmentCount: 0,
              status: ErrandStatus.open,
              completedAt: null,
              completedBy: null,
              createdBy: const UserRef(userId: 'user-b', name: 'Bruno'),
              createdAt: now,
              updatedAt: now,
            ),
        ],
        nextCursor: null,
      ),
    );
    userBInvitationsCompleter.complete(const []);

    await tester.pumpAndSettle();

    expect(find.text('Recado de Bruno'), findsOneWidget);
    expect(find.text('Recado privado de Ana'), findsNothing);
    expect(
      (await container.read(errandDetailProvider('errand-a').future)).title,
      'Recado de Bruno',
    );
  });
}

class _CallbackMeRepository implements MeRepository {
  @override
  Future<void> deleteAccount() => throw UnimplementedError();

  _CallbackMeRepository({required this.onGetMe});

  final Future<MeResponse> Function() onGetMe;

  @override
  Future<MeResponse> getMe() => onGetMe();

  @override
  Future<GroupDetail> acceptInvitation(String invitationId) =>
      throw UnimplementedError();

  @override
  Future<void> declineInvitation(String invitationId) =>
      throw UnimplementedError();
}

class _CallbackGroupsRepository implements GroupsRepository {

  @override
  Future<GroupDetail> updateMembership(
    String groupId,
    UpdateMembershipRequest request,
  ) =>
      throw UnimplementedError();
  _CallbackGroupsRepository({required this.onGetGroup});

  final Future<GroupDetail> Function(String groupId) onGetGroup;

  @override
  Future<GroupDetail> getGroup(String groupId) => onGetGroup(groupId);

  @override
  Future<GroupDetail> createGroup(CreateGroupRequest request) =>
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
  Future<void> removeMember(String groupId, String userId) =>
      throw UnimplementedError();
}

class _CallbackErrandsRepository implements ErrandsRepository {
  _CallbackErrandsRepository({
    required this.onListErrands,
    required this.onGetErrand,
  });

  final Future<ErrandsPage> Function(
    String groupId,
    ErrandStatusFilter status,
  ) onListErrands;
  final Future<Errand> Function(String groupId, String errandId) onGetErrand;

  @override
  Future<ErrandsPage> listErrands(
    String groupId, {
    ErrandStatusFilter status = ErrandStatusFilter.open,
    String? assignee,
    ErrandCategory? category,
    String? from,
    String? to,
    String? cursor,
    int limit = 50,
  }) =>
      onListErrands(groupId, status);

  @override
  Future<Errand> getErrand(String groupId, String errandId) =>
      onGetErrand(groupId, errandId);

  @override
  Future<Errand> createErrand(String groupId, CreateErrandRequest request) =>
      throw UnimplementedError();

  @override
  Future<Errand> updateErrand(
    String groupId,
    String errandId,
    UpdateErrandRequest request,
  ) =>
      throw UnimplementedError();

  @override
  Future<void> deleteErrand(String groupId, String errandId) =>
      throw UnimplementedError();

  @override
  Future<CompleteErrandResponse> completeErrand(
    String groupId,
    String errandId,
  ) =>
      throw UnimplementedError();

  @override
  Future<Errand> reopenErrand(String groupId, String errandId) =>
      throw UnimplementedError();
}

class _CallbackInvitationsRepository implements InvitationsRepository {
  _CallbackInvitationsRepository({required this.onListGroupInvitations});

  final Future<List<GroupInvitation>> Function(String groupId)
      onListGroupInvitations;

  @override
  Future<List<GroupInvitation>> listGroupInvitations(String groupId) =>
      onListGroupInvitations(groupId);

  @override
  Future<CreateInvitationResult> createInvitation(
    String groupId,
    CreateInvitationRequest request,
  ) =>
      throw UnimplementedError();

  @override
  Future<void> cancelInvitation(String groupId, String invitationId) =>
      throw UnimplementedError();
}
