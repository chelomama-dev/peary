import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/core/formatting/date_formatting.dart';
import 'package:peary/features/groups/data/group_dtos.dart';
import 'package:peary/features/groups/presentation/group_screen.dart';
import 'package:peary/features/groups/presentation/role_badge.dart';

import '../../calendar/presentation/calendar_test_app.dart';

bool _iShareInCasa(DemoStore store) => store
    .getGroup(DemoStore.casaGroupId)
    .members
    .firstWhere((m) => m.userId == DemoStore.currentUserId)
    .sharesShifts;

void main() {
  setUpAll(() => initializeDateFormatting(kSpanishLocale));

  testWidgets('the switch shares my shifts with this group only', (
    tester,
  ) async {
    // Wide enough for the test font (Ahem) in the existing group header.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = DemoStore(now: kTestNow);
    await tester.pumpWidget(
      buildCalendarTestApp(
        store: store,
        initialLocation: '/group',
        routes: [
          GoRoute(path: '/group', builder: (_, _) => const GroupScreen()),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final switchTile = find.byKey(const ValueKey('share-shifts-switch'));
    await tester.scrollUntilVisible(
      switchTile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Compartir mis turnos con este grupo'), findsOneWidget);
    expect(find.text('Comparten sus turnos: Lucía.'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(switchTile).value, isFalse);

    // It asks first, and "Ahora no" changes nothing.
    await tester.tap(switchTile);
    await tester.pumpAndSettle();
    expect(find.text('¿Compartir tus turnos con «Casa»?'), findsOneWidget);
    expect(_iShareInCasa(store), isFalse);
    await tester.tap(find.text('Ahora no'));
    await tester.pumpAndSettle();
    expect(_iShareInCasa(store), isFalse);
    expect(tester.widget<SwitchListTile>(switchTile).value, isFalse);

    await tester.tap(switchTile);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Compartir'));
    await tester.pumpAndSettle();

    expect(_iShareInCasa(store), isTrue);
    expect(tester.widget<SwitchListTile>(switchTile).value, isTrue);
    expect(find.text('Comparten sus turnos: tú, Lucía.'), findsOneWidget);
    expect(find.text('Ahora «Casa» ve tus turnos.'), findsOneWidget);
    final playa = store
        .getGroup(DemoStore.playaGroupId)
        .members
        .firstWhere((m) => m.userId == DemoStore.currentUserId);
    expect(playa.sharesShifts, isFalse);

    // Turning it off doesn't ask.
    await tester.tap(switchTile);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(_iShareInCasa(store), isFalse);
  });

  testWidgets('a long group name keeps its width: the role badge goes below', (
    tester,
  ) async {
    // A small phone (360 dp) and a 33-character name.
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const longName = 'Casa compartida de la calle Mayor';
    final store = DemoStore(now: kTestNow)
      ..updateGroup(
        DemoStore.casaGroupId,
        const UpdateGroupRequest(name: longName),
      );
    await tester.pumpWidget(
      buildCalendarTestApp(
        store: store,
        initialLocation: '/group',
        routes: [
          GoRoute(path: '/group', builder: (_, _) => const GroupScreen()),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final name = find.descendant(
      of: find.byType(Card).first,
      matching: find.text(longName),
    );
    final badge = find.descendant(
      of: find.byType(Card).first,
      matching: find.byType(RoleBadge),
    );
    expect(
      tester.getTopLeft(badge).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(name).dy),
    );
    // Every member shows their role as a badge, not as loose text.
    expect(find.byType(RoleBadge), findsNWidgets(4));
  });
}
