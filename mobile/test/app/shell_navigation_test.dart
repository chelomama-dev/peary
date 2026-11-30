import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peary/app/app.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/formatting/date_formatting.dart';

void main() {
  setUpAll(() async {
    initializeAppTimeZones();
    await initializeDateFormatting(kSpanishLocale);
  });

  // Both tabs stay alive, so their floating buttons need different hero tags.
  testWidgets('a screen can open over the calendar after visiting both tabs', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: (c, e) => null,
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(apiBaseUrl: 'http://x', demoMode: true),
          ),
        ],
        child: const PearyApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Calendario'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
