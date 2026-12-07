# ADR 0001: Authentication with Microsoft Entra External ID

- Status: accepted (the sign-in method is amended by [ADR 0009](0009-email-password-sign-in.md): email + password)
- Date: 2026-11-25

## Context

Anyone must be able to sign up in Peary on their own, from the phone, and then create or join groups. Peary will
store personal data (who lives with whom, receipts, and later locations), so a breach is costly (GDPR), and the
project runs on a personal budget.

The owner already uses Microsoft Entra in two projects: Plumy (an **External ID** tenant: self-service sign-up,
multi-tenant, tenancy in its own database, see Plumy's ADR 0001 and 0002) and Finances Hub (a **workforce** tenant
with a single allowed user, and a Flutter app that signs in with MSAL through the browser). Peary is Plumy's model
with Finances Hub's app.

## Decision

- **Identity provider: Microsoft Entra External ID**, in an external tenant of its own (`peary`), not Plumy's:
  each product has its own users, branding and user flows.
- **Sign-up and sign-in method: email + one-time code or password**, in a `signup-signin` user flow (ADR 0009
  settles it: email + password). Google sign-in can be added later in the tenant without code changes, as long as
  it issues verified emails (ADR 0002 depends on that).
- **Two app registrations**, created by an idempotent script (`infra/scripts/bootstrap-entra-apps.sh`, adapted
  from Plumy's):
  - `peary-api`: exposes the delegated scope `access_as_user` and issues v2 access tokens with the `email` claim.
  - `peary-android`: a public client (no secret), with the custom redirect URI `dev.chelomama.peary://auth` for
    AppAuth (in addition to any `msauth://` URIs created by the initial bootstrap script). Admin consent is granted
    once.
- **The API** validates JWT bearer tokens against `https://<tenant id>.ciamlogin.com/<tenant id>/v2.0` (same code
  as Plumy's `EntraAuthentication`) and requires the scope on every endpoint except health checks.
- **Entra answers who the user is.** Groups, roles and memberships live in Peary's database, keyed by `oid`. A
  copy of the name and email from the token is kept in a `User` row and refreshed by `GET /api/me`.
- **The app signs in through the browser** (a Custom Tab on Android, `ASWebAuthenticationSession` on iOS), never a
  WebView, using `flutter_appauth` behind the app's `Authenticator` interface (settled by the spike below).

## Flutter package (settled 2026-11-28)

Evaluated on **2026-11-28** in the order planned above:

1. **`msal_auth` (`3.5.3`, published 2026-08-26)** — rejected for Entra External ID (CIAM):
   - On Android, `msal_auth` loads its base MSAL config from a static Flutter asset (`rootBundle.loadString`) and
     only injects `client_id` and `redirect_uri` into it, not `authorities` (putting the tenant ID in a committed
     asset would violate the public-repo rule in `AGENTS.md`). Its `acquireToken` method accepts a per-request
     `authority`, so passing a CIAM authority at runtime might work on Android without committing the tenant ID,
     though that path is unverified.
   - What decides it is iOS and redirect handling: on iOS/macOS, `msal_auth` 3.5.3 only supports `AuthorityType.aad`
     and `AuthorityType.b2c` (`MSALAuthority` / `MSALB2CAuthority`), with no `MSALCIAMAuthority` support —
     conflicting with ADR 0003 (packages must support iOS too).
   - On Android it also couples redirect URIs to each APK's signing-key SHA-1 hash
     (`msauth://dev.chelomama.peary/<hash>`), requiring a separate redirect URI per debug/release signing key.
2. **`flutter_appauth` (`^13.1.0`, published 2026-11-26) + `flutter_secure_storage` (`^11.2.0`, published 2026-09-16)** — **chosen**:
   - Standards-compliant OAuth 2.0 + OIDC + PKCE (RFC 8252) via Chrome Custom Tabs on Android (`net.openid:appauth`)
     and `ASWebAuthenticationSession` on iOS, never a WebView.
   - Works directly with Entra External ID's standard v2.0 discovery endpoint
     `https://<tenant id>.ciamlogin.com/<tenant id>/v2.0/.well-known/openid-configuration`, configured purely from
     `--dart-define` (`ENTRA_TENANT_ID`, `ENTRA_CLIENT_ID`, `ENTRA_API_SCOPE`) with no tenant or client IDs in the
     repository.
   - Uses a single signing-key-independent custom redirect URI `dev.chelomama.peary://auth` (overridable via
     `ENTRA_REDIRECT_URI`; Android scheme injected via Gradle `manifestPlaceholders["appAuthRedirectScheme"]`),
     which avoids `msauth://` scheme collisions and works identically for debug, release and future iOS builds.
   - Persists tokens (access token, refresh token, ID token, expiry) in platform-backed encrypted storage via
     `flutter_secure_storage`, behind the app's `Authenticator` interface.
   - Supports Android activity-recreation recovery (`resumePendingAuthorization`).

## Consequences

Good:

- No password hashes in Peary's database. Password policy, reset, lockout, MFA and attack detection come from
  Entra.
- Free up to 50,000 monthly active users (checked 2026-11-25), far above what Peary will reach.
- Standard OIDC and JWT: the API doesn't depend on the provider beyond configuration.

Bad:

- The sign-in page is on `<tenant>.ciamlogin.com`. A custom domain needs Azure Front Door, which has a fixed
  monthly fee. Accepted; company branding is applied instead.
- The external tenant can't be managed with Bicep: it's created once in the Entra admin center.
- Local development of the login depends on the external tenant. Without the `Entra` configuration section, and
  only in Development, the API signs every request in as the user its `X-Dev-User-Id`, `X-Dev-User-Email` and
  `X-Dev-User-Name` headers describe (or a default one), so several family members can be simulated with no
  tenant. Outside Development the API refuses to start without the section. API tests sign their own tokens.
- On Android, `flutter_appauth` requires removing Flutter's default `android:taskAffinity=""` on `MainActivity` so
  Chrome Custom Tab redirects return to the app task (`flutter_appauth` README, issue #503). That drops Flutter's
  task-hijacking mitigation; accepted for a public client with PKCE because the risk is UI phishing, not token theft.

## Alternatives considered

- **ASP.NET Core Identity**: everything in our code, simpler local development. Rejected for the same reasons as in
  Plumy: Peary would own password storage, reset emails, MFA and lockout.
- **Reusing Plumy's external tenant**: one tenant less to manage, but users, branding and sign-up flows would be
  shared between unrelated products.
