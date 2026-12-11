import 'dart:ui';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import '../../../core/api/api_client.dart';
import '../../../core/auth/entra_authenticator.dart';
import '../../../core/config.dart';
import 'device_location.dart';
import 'location_reporter.dart';
import 'location_repository.dart';
import 'location_task_scheduler.dart';

/// Where WorkManager starts the periodic location task, in its own isolate.
@pragma('vm:entry-point')
void locationTaskDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    await reportLocationFromBackground();
    // Always "done": a failed run is simply tried again in 15 minutes,
    // without WorkManager's retries on top.
    return true;
  });
}

/// Firebase's handler for messages that arrive with the app in the
/// background or closed. Only `locationRequest` concerns it; it never shows
/// anything (the notifications with a title are shown by the system).
@pragma('vm:entry-point')
Future<void> firebaseBackgroundMessageHandler(RemoteMessage message) async {
  if (!isLocationRequest(message.data)) return;
  await reportLocationFromBackground();
}

/// Builds what one background run needs, with its own authenticator that
/// shares the stored session with the app but never ends it, and sends my
/// position once.
Future<ReportOutcome?> reportLocationFromBackground() async {
  try {
    DartPluginRegistrant.ensureInitialized();
    final config = AppConfig.fromEnvironment();
    final entra = config.entra;
    if (config.demoMode || entra == null) return null;

    const storage = SecureTokenStorage();
    final scheduler = WorkmanagerLocationTaskScheduler(
      callbackDispatcher: locationTaskDispatcher,
      initializeFirst: false,
    );
    final session = await storage.readOrThrow().catchError((_) => null);
    if (session == null) {
      // Signed out: the app cancels the task then, but it may have missed it.
      await scheduler.stop();
      return ReportOutcome.notSignedIn;
    }
    // The account may be gone: nothing may be sent with this session.
    if (session.deletionPending) return ReportOutcome.notSignedIn;

    final authenticator = EntraAuthenticator(
      config: entra,
      oidcClient: const FlutterAppAuthOidcClient(),
      tokenStorage: storage,
      mayEndSession: false,
    );
    final client = ApiClient(
      createDio(baseUrl: config.apiBaseUrl, authenticator: authenticator),
    );
    return await LocationReporter(
      device: const GeolocatorDeviceLocation(),
      repository: HttpLocationRepository(client),
      scheduler: scheduler,
      inBackground: true,
    ).report();
  } on Object catch (error) {
    debugPrint('Background location failed: ${error.runtimeType}');
    return ReportOutcome.failed;
  }
}
