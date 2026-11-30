# Peary mobile (Flutter)

Android-first Flutter client for Peary ([ADR 0003](../docs/adr/0003-android-first.md)), implementing the HTTP contract in [docs/api.md](../docs/api.md) and Entra External ID sign-in ([ADR 0001](../docs/adr/0001-authentication-with-entra-external-id.md)).

## Commands

Run all commands from `mobile/`:

```bash
# Install dependencies
flutter pub get

# Generate json_serializable code (*.g.dart)
dart run build_runner build --delete-conflicting-outputs

# Static analysis
flutter analyze --fatal-infos

# Unit and widget tests
flutter test

# Run in demo mode (in-memory fake repositories, no backend or Entra required)
flutter run --dart-define=DEMO=true

# Run against a local API with Entra External ID config (git-ignored file)
flutter run --dart-define-from-file=config/azure.json

# Build a debug APK in demo mode
flutter build apk --debug --dart-define=DEMO=true
```

## Configuration

Runtime settings come from `--dart-define` (or `--dart-define-from-file=config/azure.json`, see [config/azure.example.json](config/azure.example.json)):

- `DEMO` (`bool`, default `false`): uses in-memory demo repositories and `FakeAuthenticator` (no network).
- `API_BASE_URL` (`String`, default `http://10.0.2.2:5080`): base URL of the Peary API.
- `ENTRA_TENANT_ID`, `ENTRA_CLIENT_ID`, `ENTRA_API_SCOPE` (required when `DEMO=false`): Entra External ID tenant ID, public-client app ID, and API scope (`api://<api-client-id>/access_as_user`).
- `ENTRA_REDIRECT_URI` (optional, default `dev.chelomama.peary://auth`): OAuth redirect URI registered on `peary-android` in the Entra admin center; its scheme is passed to Android `manifestPlaceholders["appAuthRedirectScheme"]` at build time.

## Push notifications

Firebase Cloud Messaging, and no other Firebase product. To turn it on, download `google-services.json` for the
`dev.chelomama.peary` Android app from the Firebase console into `android/app/`. It is git-ignored and must never be
committed. Without it (and in demo mode) the app builds and runs with push off.

- `lib/core/push/` hides Firebase behind `PushMessaging`; `lib/app/push_host.dart` shows and opens notifications.
- Pushes go to the Firebase Installation ID (FID), not the deprecated registration token: don't mix both APIs. The
  phone is registered (`PUT /api/me/devices/{installationId}`) once the signed-in user is loaded, removed before
  signing out, and unregistered from Firebase whenever nobody is signed in. Unregistering keeps the FID, so
  `push_registration.dart` never registers while an unregistration is running or pending.
- Background notifications use the channel `peary_default` ("Avisos de Peary"), created in `MainActivity.kt`.
  Firebase auto-init and data collection are off in the manifest.

Plain HTTP is only permitted in debug builds (`android/app/src/debug/res/xml/network_security_config.xml`); release builds require HTTPS.
