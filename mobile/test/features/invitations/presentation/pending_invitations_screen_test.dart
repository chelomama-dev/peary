import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/app/app.dart';
import 'package:peary/core/api/api_exception.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/data/groups_repository.dart';
import 'package:peary/features/invitations/presentation/pending_invitations_screen.dart';
import 'package:peary/features/me/data/me_dtos.dart';
import 'package:peary/features/me/data/me_repository.dart';

class _ConfigurableMeRepository implements MeRepository {
  _ConfigurableMeRepository({required this.onGetMe});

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

Widget _wrapWithApp(Widget child) {
  return MaterialApp(
    locale: const Locale('es', 'ES'),
    supportedLocales: const [Locale('es', 'ES')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: child,
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting(kSpanishLocale);
  });

  testWidgets('shows loading, error with Reintentar, and empty states',
      (tester) async {
    final completer = Completer<MeResponse>();
    var calls = 0;

    final repo = _ConfigurableMeRepository(
      onGetMe: () async {
        calls++;
        if (calls == 1) {
          return completer.future;
        }
        return const MeResponse(
          userId: 'u1',
          name: 'Roberto',
          email: 'roberto@example.com',
          groups: [],
          invitations: [],
        );
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          meRepositoryProvider.overrideWithValue(repo),
        ],
        child: _wrapWithApp(const PendingInvitationsScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Cargando invitaciones…'), findsOneWidget);

    completer.completeError(
      const ApiException(
        statusCode: 500,
        message: 'Error al cargar invitaciones.',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Error al cargar invitaciones.'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('No tienes invitaciones pendientes'), findsOneWidget);
  });

  testWidgets('accepting invitation refreshes me and switches selected group',
      (tester) async {
    final store = DemoStore(now: DateTime(2026, 11, 25, 12, 0));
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
        child: _wrapWithApp(
          Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return const PendingInvitationsScreen();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Piso de la abuela'), findsOneWidget);
    expect(find.textContaining('Invitado por Lucía'), findsOneWidget);

    // Decline path verified separately; here we test accepting via notifier state.
    await tester.tap(find.widgetWithText(FilledButton, 'Aceptar'));
    await tester.pump();
    // Wait for async acceptInvitation to settle (note: no GoRouter in this bare MaterialApp,
    // so test the state transition via demo store + providers directly on a GoRouter-backed test).
    await tester.pumpAndSettle();

    expect(container.read(currentGroupIdProvider), DemoStore.abuelaGroupId);
    expect(store.getMe().invitations, isEmpty);
  });

  testWidgets('declining invitation removes it and shows empty state',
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
        ],
        child: _wrapWithApp(const PendingInvitationsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(OutlinedButton, 'Rechazar'));
    await tester.pumpAndSettle();

    expect(find.text('No tienes invitaciones pendientes'), findsOneWidget);
    expect(
      find.text('Invitación a "Piso de la abuela" rechazada.'),
      findsOneWidget,
    );
  });

  testWidgets('pending invitations screen is reachable from app bar and switches group on accept',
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
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Starts on Tasks screen with group "Casa" and a pending invitations button.
    expect(find.text('Casa'), findsOneWidget);
    await tester.tap(find.byTooltip('Invitaciones pendientes'));
    await tester.pumpAndSettle();

    expect(find.text('Invitaciones pendientes'), findsOneWidget);
    expect(find.text('Piso de la abuela'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Aceptar'));
    await tester.pumpAndSettle();

    // Pops back to Tasks screen switched to the newly joined group.
    expect(find.text('Piso de la abuela'), findsOneWidget);
  });
}
