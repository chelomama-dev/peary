import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/app/app.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/auth/authenticator.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/core/timezone/device_time_zone.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/groups/presentation/group_screen.dart';
import 'package:peary/features/invitations/data/invitation_dtos.dart';
import 'package:peary/features/invitations/data/invitations_repository.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';
import 'package:peary/features/errands/data/errands_repository.dart';

class _StubMeRepository implements MeRepository {
  @override
  Future<void> deleteAccount() => throw UnimplementedError();

  _StubMeRepository(this._me);

  final MeResponse _me;

  @override
  Future<MeResponse> getMe() async => _me;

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

class _StubInvitationsRepository implements InvitationsRepository {
  const _StubInvitationsRepository();

  @override
  Future<List<GroupInvitation>> listGroupInvitations(String groupId) async =>
      const [];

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

class _FakeTimeZoneReader implements DeviceTimeZoneReader {
  const _FakeTimeZoneReader(this.timeZone);

  final String timeZone;

  @override
  Future<String> getLocalTimeZone() async => timeZone;
}

Widget _buildDemoGroupScreen({
  required DemoStore store,
  String timeZone = 'Europe/Madrid',
}) {
  return ProviderScope(
    retry: (retryCount, error) => null,
    overrides: [
      appConfigProvider.overrideWithValue(
        const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: true),
      ),
      demoStoreProvider.overrideWithValue(store),
      deviceTimeZoneReaderProvider.overrideWithValue(
        _FakeTimeZoneReader(timeZone),
      ),
    ],
    child: const MaterialApp(
      locale: Locale('es', 'ES'),
      supportedLocales: [Locale('es', 'ES')],
      localizationsDelegates: [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: GroupScreen(),
    ),
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting(kSpanishLocale);
  });

  testWidgets('shows Alguien in GroupScreen for pending invitation with null invitedBy',
      (tester) async {
    final me = MeResponse(
      userId: 'user-1',
      name: 'Roberto',
      email: 'roberto@example.com',
      groups: const [
        GroupSummary(
          groupId: 'grp-casa',
          name: 'Casa',
          role: GroupRole.admin,
          memberCount: 1,
        ),
      ],
      invitations: [
        PendingInvitation(
          invitationId: 'inv-null',
          group: const InvitationGroup(
            groupId: 'grp-abuela',
            name: 'Piso de la abuela',
          ),
          invitedBy: null,
          expiresAt: DateTime.utc(2026, 12, 2, 10, 0),
        ),
      ],
    );

    final group = GroupDetail(
      groupId: 'grp-casa',
      name: 'Casa',
      timeZone: 'Europe/Madrid',
      myRole: GroupRole.admin,
      createdAt: DateTime.utc(2026, 11, 25, 10, 0),
      members: [
        GroupMember(
          userId: 'user-1',
          name: 'Roberto',
          email: 'roberto@example.com',
          role: GroupRole.admin,
          joinedAt: DateTime.utc(2026, 11, 25, 10, 0),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          meRepositoryProvider.overrideWithValue(_StubMeRepository(me)),
          groupsRepositoryProvider
              .overrideWithValue(_StubGroupsRepository(group)),
          invitationsRepositoryProvider
              .overrideWithValue(const _StubInvitationsRepository()),
        ],
        child: const MaterialApp(
          locale: Locale('es', 'ES'),
          supportedLocales: [Locale('es', 'ES')],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: GroupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Piso de la abuela'), 300);
    expect(find.text('Piso de la abuela'), findsOneWidget);
    expect(find.textContaining('Invitado por Alguien'), findsOneWidget);
  });

  testWidgets(
      'shows Sin nombre and omits null email subtitles for members with nullable name/email',
      (tester) async {
    const me = MeResponse(
      userId: 'user-1',
      name: 'Roberto',
      email: null,
      groups: [
        GroupSummary(
          groupId: 'grp-casa',
          name: 'Casa',
          role: GroupRole.admin,
          memberCount: 3,
        ),
      ],
      invitations: [],
    );

    final group = GroupDetail(
      groupId: 'grp-casa',
      name: 'Casa',
      timeZone: 'Europe/Madrid',
      myRole: GroupRole.admin,
      createdAt: DateTime.utc(2026, 11, 25, 10, 0),
      members: [
        GroupMember(
          userId: 'user-1',
          name: 'Roberto',
          email: null,
          role: GroupRole.admin,
          joinedAt: DateTime.utc(2026, 11, 25, 10, 0),
        ),
        GroupMember(
          userId: 'user-2',
          name: null,
          email: 'lucia@example.com',
          role: GroupRole.member,
          joinedAt: DateTime.utc(2026, 11, 26, 10, 0),
        ),
        GroupMember(
          userId: 'user-3',
          name: null,
          email: null,
          role: GroupRole.member,
          joinedAt: DateTime.utc(2026, 11, 27, 10, 0),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          meRepositoryProvider.overrideWithValue(_StubMeRepository(me)),
          groupsRepositoryProvider
              .overrideWithValue(_StubGroupsRepository(group)),
          invitationsRepositoryProvider
              .overrideWithValue(const _StubInvitationsRepository()),
        ],
        child: const MaterialApp(
          locale: Locale('es', 'ES'),
          supportedLocales: [Locale('es', 'ES')],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: GroupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Roberto (tú)'), findsOneWidget);
    expect(find.text('lucia@example.com'), findsOneWidget);
    expect(find.text('Sin nombre'), findsOneWidget);
    expect(find.textContaining('null'), findsNothing);
  });

  testWidgets('admin can rename group via dialog', (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));

    await tester.pumpWidget(_buildDemoGroupScreen(store: store));
    await tester.pumpAndSettle();

    expect(find.text('Casa'), findsAtLeastNWidgets(1));

    await tester.tap(find.byTooltip('Renombrar grupo'));
    await tester.pumpAndSettle();

    expect(find.text('Renombrar grupo'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'Hogar familiar');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(find.text('Hogar familiar'), findsAtLeastNWidgets(1));
    expect(find.text('Grupo renombrado a "Hogar familiar".'), findsOneWidget);
  });

  testWidgets('admin sees 409 Spanish detail when trying to leave as last admin',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));

    await tester.pumpWidget(_buildDemoGroupScreen(store: store));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Salir del grupo'), 300);
    await tester.tap(find.text('Salir del grupo'));
    await tester.pumpAndSettle();

    // Cancel first to verify confirmation dialog aborts cleanly.
    expect(find.text('Cancelar'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(store.getMe().groups, hasLength(2));

    // Confirm leaving as last admin -> shows 409 detail from API/DemoStore.
    await tester.tap(find.text('Salir del grupo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salir'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Eres el último administrador. Haz administrador a otro miembro antes de salir.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('leaving last group redirects user to onboarding via router',
      (tester) async {
    final store = DemoStore(
      now: DateTime(2026, 11, 25, 12, 0),
      startWithoutGroups: true,
    );
    store.createGroup(
      const CreateGroupRequest(name: 'Solo yo', timeZone: 'Europe/Madrid'),
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: true),
          ),
          demoStoreProvider.overrideWithValue(store),
          deviceTimeZoneReaderProvider.overrideWithValue(
            const _FakeTimeZoneReader('Europe/Madrid'),
          ),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to the Grupo tab.
    await tester.tap(find.text('Grupo'));
    await tester.pumpAndSettle();
    expect(find.text('Solo yo'), findsAtLeastNWidgets(1));

    await tester.scrollUntilVisible(find.text('Salir del grupo'), 300);
    await tester.tap(find.text('Salir del grupo'));
    await tester.pumpAndSettle();

    // Last-member warning appears.
    expect(find.textContaining('eliminarán de forma permanente'), findsOneWidget);

    await tester.tap(find.text('Salir'));
    await tester.pumpAndSettle();

    // Router sends user back to OnboardingScreen.
    expect(find.text('Bienvenido a Peary'), findsOneWidget);
    expect(find.text('Crea tu primer grupo'), findsOneWidget);
  });

  testWidgets('admin validates email when inviting and can cancel open invitations',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));

    await tester.pumpWidget(_buildDemoGroupScreen(store: store));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Invitaciones del grupo'), 300);
    expect(find.text('marta@example.com'), findsOneWidget);

    // Open invite dialog.
    await tester.tap(find.text('Invitar'));
    await tester.pumpAndSettle();

    final dialogInviteButton = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, 'Invitar'),
    );

    // Empty submission shows validation error.
    await tester.tap(dialogInviteButton);
    await tester.pumpAndSettle();
    expect(find.text('Introduce un correo electrónico.'), findsOneWidget);

    // Malformed email shows validation error.
    await tester.enterText(find.byType(TextFormField), 'correo-invalido');
    await tester.tap(dialogInviteButton);
    await tester.pumpAndSettle();
    expect(find.text('Introduce un correo electrónico válido.'), findsOneWidget);

    // Valid email creates invitation.
    await tester.enterText(find.byType(TextFormField), 'Sofia@Example.com');
    await tester.tap(dialogInviteButton);
    await tester.pumpAndSettle();

    expect(find.text('sofia@example.com'), findsOneWidget);
    expect(find.text('Invitación enviada a sofia@example.com.'), findsOneWidget);

    // Re-inviting an already-invited email renews it with the renewed message.
    await tester.tap(find.text('Invitar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'marta@example.com');
    await tester.tap(dialogInviteButton);
    await tester.pumpAndSettle();

    expect(
      find.text('Invitación renovada para marta@example.com.'),
      findsOneWidget,
    );

    // Cancel Marta's invitation.
    final martaTile = find.ancestor(
      of: find.text('marta@example.com'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(
        of: martaTile,
        matching: find.byTooltip('Cancelar invitación'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Cancelar invitación'));
    await tester.pumpAndSettle();

    expect(find.text('marta@example.com'), findsNothing);
    expect(find.text('sofia@example.com'), findsOneWidget);
  });

  testWidgets('creating a group from switcher uses phone IANA time zone',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));

    await tester.pumpWidget(
      _buildDemoGroupScreen(
        store: store,
        timeZone: 'America/Mexico_City',
      ),
    );
    await tester.pumpAndSettle();

    // Open group switcher sheet from AppBar title.
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Crear nuevo grupo'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'Vacaciones');
    await tester.tap(find.widgetWithText(FilledButton, 'Crear'));
    await tester.pumpAndSettle();

    expect(find.text('Vacaciones'), findsAtLeastNWidgets(1));
    expect(find.text('Zona horaria: America/Mexico_City'), findsOneWidget);
  });

  testWidgets('accepting pending invitation from GroupScreen switches to that group',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));

    await tester.pumpWidget(_buildDemoGroupScreen(store: store));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Piso de la abuela'), 300);
    expect(find.text('Piso de la abuela'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Aceptar'));
    await tester.pumpAndSettle();

    // Switched to Piso de la abuela (where Roberto is a member, not admin).
    expect(find.text('Piso de la abuela'), findsAtLeastNWidgets(1));
    expect(find.byTooltip('Renombrar grupo'), findsNothing);
    expect(find.text('Invitaciones del grupo'), findsNothing);
  });

  testWidgets('admin can promote a member and remove a member with confirmation',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));

    await tester.pumpWidget(_buildDemoGroupScreen(store: store));
    await tester.pumpAndSettle();

    // Open menu on Lucía (member) and promote her to admin.
    final luciaTile = find.ancestor(
      of: find.text('Lucía'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(
        of: luciaTile,
        matching: find.byTooltip('Opciones del miembro'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Hacer administrador'));
    await tester.pumpAndSettle();

    expect(find.text('Lucía ahora es administrador.'), findsOneWidget);

    // Open menu on Pablo and remove him after confirming.
    final pabloTile = find.ancestor(
      of: find.text('Pablo'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(
        of: pabloTile,
        matching: find.byTooltip('Opciones del miembro'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Quitar del grupo'));
    await tester.pumpAndSettle();

    expect(find.text('Quitar miembro'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Quitar'));
    await tester.pumpAndSettle();

    expect(find.text('Pablo'), findsNothing);
    expect(find.text('Has quitado a Pablo del grupo.'), findsOneWidget);
  });

  testWidgets('non-admin member does not see admin controls', (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: true),
          ),
          demoStoreProvider.overrideWithValue(store),
          selectedGroupIdProvider.overrideWith(
            () => _PresetSelectedGroupIdNotifier(DemoStore.playaGroupId),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('es', 'ES'),
          supportedLocales: [Locale('es', 'ES')],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: GroupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Casa de la playa'), findsAtLeastNWidgets(1));
    expect(find.text('Lucía'), findsOneWidget);
    expect(find.text('Roberto (tú)'), findsOneWidget);
    expect(find.byTooltip('Renombrar grupo'), findsNothing);
    expect(find.byTooltip('Opciones del miembro'), findsNothing);
    expect(find.text('Invitaciones del grupo'), findsNothing);
    expect(find.text('Invitar'), findsNothing);
    await tester.scrollUntilVisible(find.text('Salir del grupo'), 300);
    expect(find.text('Salir del grupo'), findsOneWidget);
  });

  testWidgets('leaving a non-last group keeps user in shell on another group',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: true),
          ),
          demoStoreProvider.overrideWithValue(store),
          selectedGroupIdProvider.overrideWith(
            () => _PresetSelectedGroupIdNotifier(DemoStore.playaGroupId),
          ),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Grupo'));
    await tester.pumpAndSettle();
    expect(find.text('Casa de la playa'), findsAtLeastNWidgets(1));

    await tester.scrollUntilVisible(find.text('Salir del grupo'), 300);
    // Clear of the navigation bar, now that the location card is above it.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salir del grupo'));
    await tester.pumpAndSettle();

    // Not the last member -> does not show permanent deletion warning.
    expect(find.textContaining('eliminarán de forma permanente'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Salir'));
    await tester.pumpAndSettle();

    // Still inside the shell (NavigationBar visible) and switched to Casa.
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Bienvenido a Peary'), findsNothing);
    expect(find.text('Casa'), findsAtLeastNWidgets(1));
  });

  testWidgets('empty state when group is null supports pull to refresh',
      (tester) async {
    const emptyMe = MeResponse(
      userId: 'u1',
      name: 'Roberto',
      email: 'roberto@example.com',
      groups: [],
      invitations: [],
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          meRepositoryProvider.overrideWithValue(_StubMeRepository(emptyMe)),
        ],
        child: const MaterialApp(
          locale: Locale('es', 'ES'),
          supportedLocales: [Locale('es', 'ES')],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: GroupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Aún no hay ningún grupo abierto'), findsOneWidget);
    expect(find.byType(RefreshIndicator), findsOneWidget);
  });

  testWidgets('failed GET /api/me refresh after rename keeps group and shows SnackBar',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
    var failMe = false;

    final meRepo = _CustomMeRepository(
      onGetMe: () async {
        if (failMe) {
          throw const ApiException(
            statusCode: 500,
            message: 'Error temporal al actualizar.',
          );
        }
        return store.getMe();
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const MaterialApp(
          locale: Locale('es', 'ES'),
          supportedLocales: [Locale('es', 'ES')],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: GroupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    failMe = true;
    await tester.tap(find.byTooltip('Renombrar grupo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Hogar');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    // Still showing the renamed group (not lost to empty/loading) + SnackBar.
    expect(find.text('Hogar'), findsAtLeastNWidgets(1));
    expect(find.text('Error temporal al actualizar.'), findsOneWidget);
  });

  testWidgets('404 on accept or decline invitation from GroupScreen refreshes me and shows unavailable message',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
    final secondInvitation = PendingInvitation(
      invitationId: 'inv-second',
      group: const InvitationGroup(
        groupId: 'grp-second',
        name: 'Casa del pueblo',
      ),
      invitedBy: 'Pablo',
      expiresAt: DateTime.utc(2026, 12, 3, 10, 0),
    );
    final pending = [...store.getMe().invitations, secondInvitation];

    final meRepo = _CustomMeRepository(
      onGetMe: () async {
        final base = store.getMe();
        return MeResponse(
          userId: base.userId,
          name: base.name,
          email: base.email,
          groups: base.groups,
          invitations: List.of(pending),
        );
      },
      onAcceptInvitation: (id) async {
        pending.removeWhere((i) => i.invitationId == id);
        throw const ApiException(
          statusCode: 404,
          detail: 'Invitation not found.',
          message: 'Invitation not found.',
        );
      },
      onDeclineInvitation: (id) async {
        pending.removeWhere((i) => i.invitationId == id);
        throw const ApiException(
          statusCode: 404,
          detail: 'Invitation cancelled.',
          message: 'Invitation cancelled.',
        );
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(DemoGroupsRepository(store)),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const MaterialApp(
          locale: Locale('es', 'ES'),
          supportedLocales: [Locale('es', 'ES')],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: GroupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Piso de la abuela'), 300);
    await tester.tap(find.widgetWithText(FilledButton, 'Aceptar').first);
    await tester.pumpAndSettle();

    expect(
      find.text('Esta invitación ya no está disponible.'),
      findsOneWidget,
    );
    expect(find.text('Piso de la abuela'), findsNothing);

    await tester.scrollUntilVisible(find.text('Casa del pueblo'), 300);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Rechazar').first);
    await tester.pumpAndSettle();

    expect(
      find.text('Esta invitación ya no está disponible.'),
      findsOneWidget,
    );
    expect(find.text('Casa del pueblo'), findsNothing);
  });

  testWidgets('404 on getGroup when last group is gone redirects to onboarding',
      (tester) async {
    final store = DemoStore(
      now: DateTime(2026, 11, 25, 12, 0),
      startWithoutGroups: true,
    );
    final created = store.createGroup(
      const CreateGroupRequest(name: 'Solo yo', timeZone: 'Europe/Madrid'),
    );
    final initialMe = store.getMe();
    final emptyMe = MeResponse(
      userId: initialMe.userId,
      name: initialMe.name,
      email: initialMe.email,
      groups: const [],
      invitations: const [],
    );
    var meCalls = 0;

    final meRepo = _CustomMeRepository(
      onGetMe: () async {
        meCalls++;
        return meCalls == 1 ? initialMe : emptyMe;
      },
    );
    final groupsRepo = _CustomGroupsRepository(
      onGetGroup: (groupId) async {
        if (groupId == created.groupId) {
          throw const ApiException(statusCode: 404, message: 'Not found');
        }
        return store.getGroup(groupId);
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(FakeAuthenticator()),
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(groupsRepo),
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

    // ErrandsScreen watches currentGroupProvider on startup (for the time
    // zone), so the 404 on getGroup refreshes /api/me and
    // redirects directly to onboarding.
    expect(find.text('Bienvenido a Peary'), findsOneWidget);
    expect(find.text('Crea tu primer grupo'), findsOneWidget);
  });

  testWidgets('Reintentar on GroupScreen error refreshes me and avoids stale group loop',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
    final initialMe = store.getMe();
    final updatedMe = MeResponse(
      userId: initialMe.userId,
      name: initialMe.name,
      email: initialMe.email,
      groups: [
        initialMe.groups.firstWhere((g) => g.groupId == DemoStore.playaGroupId),
      ],
      invitations: const [],
    );
    var meCalls = 0;
    final requestedGroupIds = <String>[];

    final meRepo = _CustomMeRepository(
      onGetMe: () async {
        meCalls++;
        if (meCalls == 1) return initialMe;
        if (meCalls == 2) {
          // Automatic refresh on first 404 fails transiently.
          throw const ApiException(statusCode: 500, message: 'Sin conexión.');
        }
        return updatedMe;
      },
    );
    final groupsRepo = _CustomGroupsRepository(
      onGetGroup: (groupId) async {
        requestedGroupIds.add(groupId);
        if (groupId == DemoStore.casaGroupId) {
          throw const ApiException(statusCode: 404, message: 'Not found');
        }
        return store.getGroup(groupId);
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          meRepositoryProvider.overrideWithValue(meRepo),
          groupsRepositoryProvider.overrideWithValue(groupsRepo),
          invitationsRepositoryProvider
              .overrideWithValue(DemoInvitationsRepository(store)),
        ],
        child: const MaterialApp(
          locale: Locale('es', 'ES'),
          supportedLocales: [Locale('es', 'ES')],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: GroupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Reintentar'), findsOneWidget);
    expect(requestedGroupIds, [DemoStore.casaGroupId]);

    // Tapping Reintentar refreshes /api/me first and switches to Casa de la playa
    // without calling getGroup again with the stale Casa ID.
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(requestedGroupIds, [DemoStore.casaGroupId, DemoStore.playaGroupId]);
    expect(find.text('Casa de la playa'), findsAtLeastNWidgets(1));
  });

  testWidgets('returning to foreground refreshes /api/me via AppLifecycleListener',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
    var meCalls = 0;
    var failNextMe = false;

    final meRepo = _CustomMeRepository(
      onGetMe: () async {
        meCalls++;
        if (failNextMe) {
          throw const ApiException(
            statusCode: 500,
            message: 'No se pudo actualizar al volver.',
          );
        }
        return store.getMe();
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          authenticatorProvider.overrideWithValue(FakeAuthenticator()),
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
    expect(meCalls, 1);

    // Background then foreground -> refreshes /api/me.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(meCalls, 2);

    // Failed foreground refresh keeps current group and shows SnackBar.
    failNextMe = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(meCalls, 3);
    expect(find.text('Casa'), findsOneWidget);
    expect(find.text('No se pudo actualizar al volver.'), findsOneWidget);
  });
}

class _PresetSelectedGroupIdNotifier extends SelectedGroupIdNotifier {
  _PresetSelectedGroupIdNotifier(this._initial);

  final String _initial;

  @override
  String? build() => _initial;
}

class _CustomMeRepository implements MeRepository {
  @override
  Future<void> deleteAccount() => throw UnimplementedError();

  _CustomMeRepository({
    required this.onGetMe,
    this.onAcceptInvitation,
    this.onDeclineInvitation,
  });

  final Future<MeResponse> Function() onGetMe;
  final Future<GroupDetail> Function(String invitationId)? onAcceptInvitation;
  final Future<void> Function(String invitationId)? onDeclineInvitation;

  @override
  Future<MeResponse> getMe() => onGetMe();

  @override
  Future<GroupDetail> acceptInvitation(String invitationId) =>
      onAcceptInvitation!(invitationId);

  @override
  Future<void> declineInvitation(String invitationId) =>
      onDeclineInvitation!(invitationId);
}

class _CustomGroupsRepository implements GroupsRepository {

  @override
  Future<GroupDetail> updateMembership(
    String groupId,
    UpdateMembershipRequest request,
  ) =>
      throw UnimplementedError();
  _CustomGroupsRepository({required this.onGetGroup});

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
