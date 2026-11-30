import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app/app.dart';
import 'core/config.dart';
import 'core/formatting/date_formatting.dart';
import 'core/push/firebase_push_messaging.dart';
import 'core/push/push_messaging.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  initializeAppTimeZones();
  await initializeDateFormatting(kSpanishLocale);
  final push = await createPushMessaging(AppConfig.fromEnvironment());
  runApp(
    ProviderScope(
      retry: (retryCount, error) => null,
      overrides: [pushMessagingProvider.overrideWithValue(push)],
      child: const PearyApp(),
    ),
  );
}
