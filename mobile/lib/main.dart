import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app/app.dart';
import 'core/config.dart';
import 'core/formatting/date_formatting.dart';
import 'core/push/firebase_push_messaging.dart';
import 'core/push/push_messaging.dart';
import 'features/attachments/data/attachment_cache.dart';
import 'features/attachments/data/attachment_picker.dart';
import 'features/location/data/location_background.dart';
import 'features/location/data/location_task_scheduler.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  useAndroidPhotoPicker();
  unawaited(const AttachmentCache().clear());
  initializeAppTimeZones();
  await initializeDateFormatting(kSpanishLocale);
  final config = AppConfig.fromEnvironment();
  final push = await createPushMessaging(config);
  if (push is FirebasePushMessaging) {
    // Answers the locationRequest push with the app closed (ADR 0011).
    FirebaseMessaging.onBackgroundMessage(firebaseBackgroundMessageHandler);
  }
  final backgroundLocation =
      !config.demoMode && defaultTargetPlatform == TargetPlatform.android;
  runApp(
    ProviderScope(
      retry: (retryCount, error) => null,
      overrides: [
        pushMessagingProvider.overrideWithValue(push),
        if (backgroundLocation)
          locationTaskSchedulerProvider.overrideWithValue(
            WorkmanagerLocationTaskScheduler(
              callbackDispatcher: locationTaskDispatcher,
            ),
          ),
      ],
      child: const PearyApp(),
    ),
  );
}
