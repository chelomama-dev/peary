import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/app/app.dart';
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

class _StubMeRepository implements MeRepository {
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
  Future<GroupInvitation> createInvitation(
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
    expect(find.text('Pablo ha salido del grupo.'), findsOneWidget);
  });
}
