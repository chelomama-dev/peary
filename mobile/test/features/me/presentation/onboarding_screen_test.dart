import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/app/app.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/core/timezone/device_time_zone.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';
import 'package:peary/features/me/presentation/onboarding_screen.dart';

class _FakeTimeZoneReader implements DeviceTimeZoneReader {
  const _FakeTimeZoneReader(this.timeZone);

  final String timeZone;

  @override
  Future<String> getLocalTimeZone() async => timeZone;
}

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

void main() {
  setUpAll(() async {
    await initializeDateFormatting(kSpanishLocale);
  });

  testWidgets('shows Alguien when a pending invitation has null invitedBy',
      (tester) async {
    final me = MeResponse(
      userId: 'user-1',
      name: 'Roberto',
      email: 'roberto@example.com',
      groups: const [],
      invitations: [
        PendingInvitation(
          invitationId: 'inv-null',
          group: const InvitationGroup(
            groupId: 'grp-1',
            name: 'Piso de la abuela',
          ),
          invitedBy: null,
          expiresAt: DateTime.utc(2026, 12, 2, 10, 0),
        ),
        PendingInvitation(
          invitationId: 'inv-named',
          group: const InvitationGroup(
            groupId: 'grp-2',
            name: 'Casa de la playa',
          ),
          invitedBy: 'Lucía',
          expiresAt: DateTime.utc(2026, 12, 3, 10, 0),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          meRepositoryProvider.overrideWithValue(_StubMeRepository(me)),
        ],
        child: const MaterialApp(
          locale: Locale('es', 'ES'),
          supportedLocales: [Locale('es', 'ES')],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: OnboardingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final verticalScrollable = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );

    await tester.scrollUntilVisible(
      find.text('Piso de la abuela'),
      300,
      scrollable: verticalScrollable,
    );
    expect(find.text('Piso de la abuela'), findsOneWidget);
    expect(find.textContaining('Invitado por Alguien'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Casa de la playa'),
      300,
      scrollable: verticalScrollable,
    );
    expect(find.text('Casa de la playa'), findsOneWidget);
    expect(find.textContaining('Invitado por Lucía'), findsOneWidget);
  });

  testWidgets('renders greeting cleanly when user name and email are null',
      (tester) async {
    const me = MeResponse(
      userId: 'user-1',
      name: null,
      email: null,
      groups: [],
      invitations: [],
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          meRepositoryProvider.overrideWithValue(_StubMeRepository(me)),
        ],
        child: const MaterialApp(
          locale: Locale('es', 'ES'),
          supportedLocales: [Locale('es', 'ES')],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: OnboardingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Hola'), findsOneWidget);
    expect(find.textContaining('null'), findsNothing);
  });

  testWidgets('creating a group from onboarding sends phone IANA time zone and enters app',
      (tester) async {
    final store = DemoStore(
      now: DateTime(2026, 11, 25, 12, 0),
      startWithoutGroups: true,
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
            const _FakeTimeZoneReader('Atlantic/Canary'),
          ),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bienvenido a Peary'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'Mi familia');
    await tester.tap(find.text('Crear grupo'));
    await tester.pumpAndSettle();

    final me = store.getMe();
    expect(me.groups, hasLength(1));
    final created = store.getGroup(me.groups.first.groupId);
    expect(created.name, 'Mi familia');
    expect(created.timeZone, 'Atlantic/Canary');

    // Router navigated from onboarding to the errands screen.
    expect(find.text('Nuevo recado'), findsOneWidget);
  });

  testWidgets('accepting invitation from onboarding refreshes me and enters joined group',
      (tester) async {
    final store = DemoStore(
      now: DateTime(2026, 11, 25, 12, 0),
      startWithoutGroups: true,
    );
    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: true),
          ),
          demoStoreProvider.overrideWithValue(store),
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

    final verticalScrollable = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    await tester.scrollUntilVisible(
      find.text('Piso de la abuela'),
      300,
      scrollable: verticalScrollable,
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Aceptar'));
    await tester.pumpAndSettle();

    expect(container.read(currentGroupIdProvider), DemoStore.abuelaGroupId);
    expect(find.text('Piso de la abuela'), findsOneWidget);
    expect(find.text('Nuevo recado'), findsOneWidget);
  });

  testWidgets('404 on accept or decline invitation in onboarding refreshes me and shows unavailable message',
      (tester) async {
    final invitations = <PendingInvitation>[
      PendingInvitation(
        invitationId: 'inv-expired',
        group: const InvitationGroup(
          groupId: 'grp-expired',
          name: 'Grupo caducado',
        ),
        invitedBy: 'Lucía',
        expiresAt: DateTime.utc(2026, 12, 2, 10, 0),
      ),
    ];

    final repo = _CustomOnboardingMeRepository(
      onGetMe: () async => MeResponse(
        userId: 'user-1',
        name: 'Roberto',
        email: 'roberto@example.com',
        groups: const [],
        invitations: List.of(invitations),
      ),
      onAccept: (id) async {
        invitations.removeWhere((i) => i.invitationId == id);
        throw const ApiException(
          statusCode: 404,
          detail: 'Invitation not found.',
          message: 'Invitation not found.',
        );
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          meRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(
          locale: Locale('es', 'ES'),
          supportedLocales: [Locale('es', 'ES')],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: OnboardingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final verticalScrollable = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    await tester.scrollUntilVisible(
      find.text('Grupo caducado'),
      300,
      scrollable: verticalScrollable,
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Aceptar'));
    await tester.pumpAndSettle();

    expect(
      find.text('Esta invitación ya no está disponible.'),
      findsOneWidget,
    );
    expect(find.text('Grupo caducado'), findsNothing);
  });
}

class _CustomOnboardingMeRepository implements MeRepository {
  @override
  Future<void> deleteAccount() => throw UnimplementedError();

  _CustomOnboardingMeRepository({
    required this.onGetMe,
    required this.onAccept,
  });

  final Future<MeResponse> Function() onGetMe;
  final Future<GroupDetail> Function(String invitationId) onAccept;

  @override
  Future<MeResponse> getMe() => onGetMe();

  @override
  Future<GroupDetail> acceptInvitation(String invitationId) =>
      onAccept(invitationId);

  @override
  Future<void> declineInvitation(String invitationId) =>
      throw UnimplementedError();
}
