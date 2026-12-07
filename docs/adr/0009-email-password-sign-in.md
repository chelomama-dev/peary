# ADR 0009: Sign in with email and password, for 90-day sessions

- Status: accepted (the owner chose it on 2026-12-07)
- Date: 2026-12-07
- Amends: [ADR 0001](0001-authentication-with-entra-external-id.md) (the sign-in method only)

## Context

ADR 0001 left the `signup-signin` user flow open to **email + one-time code or password**, and the tenant was set up
with the one-time code. With it, people had to sign in again every day:

- The Microsoft identity platform issues refresh tokens that last **24 hours to apps that use the email one-time
  passcode flow** (and to single-page apps). Every other scenario, including a native app with a password, gets
  **90 days**. Neither limit can be configured, and redeeming a refresh token doesn't extend it.
- The access token the API validates lasts about an hour by design. How long a session lasts is decided by the
  refresh token, not by the access token, so a longer JWT is neither possible nor the fix.

Peary is opened now and then, to check a task or a shift: asking for a new code every day makes it worse than a
paper list on the fridge.

Checked on 2026-12-07 against Microsoft Learn:
[Refresh tokens in the Microsoft identity platform](https://learn.microsoft.com/en-us/entra/identity-platform/refresh-tokens),
[Sign-up and sign-in user flows](https://learn.microsoft.com/en-us/entra/external-id/customers/how-to-user-flow-sign-up-sign-in-customers),
[Self-service password reset](https://learn.microsoft.com/en-us/entra/external-id/customers/how-to-enable-password-reset-customers),
[Authentication methods](https://learn.microsoft.com/en-us/entra/external-id/customers/concept-authentication-methods-customers).

## Decision

- The `signup-signin` user flow uses **Email with password** instead of the email one-time passcode. Entra stores
  and checks the password; Peary never sees, stores or logs it.
- **Self-service password reset** is on: the Email OTP authentication method is enabled for all users (used only to
  verify a reset), and the "Show self-service password reset" link is on in company branding.
- **No code changes.** The app already asks for `offline_access`, keeps the tokens (access, refresh and ID token)
  only in `flutter_secure_storage` (encrypted with the Android Keystore, never in plain preferences), refreshes the
  access token when it is less than two minutes from expiring and stores the rotated refresh token. It now gets the
  90-day refresh token. Peary has no web app, so the fixed 24-hour SPA limit doesn't apply.
- The API doesn't change: it still validates Entra access tokens and identifies users by `oid`.

## Consequences

- Sessions in the app last up to 90 days instead of 24 hours, as long as the app is opened at least once in that
  time (each refresh returns a new refresh token).
- Signing up asks for a password. Entra handles the strength rules, smart lockout and the reset. Recovering an
  account depends on self-service password reset being configured.
- Account deletion (ADR 0007) is unaffected: deleting the Entra user removes the password with it, and the privacy
  policy already says the password is managed by Microsoft and never seen by Peary.
- The Play Console reviewer can use an ordinary account with a password and a demo group: no special sign-in for
  reviewers is needed.
- **Existing one-time-code users keep their method.** Microsoft documents that changing the sign-in method affects
  only new users. It isn't documented whether an account without a password can set one through "Forgot password?".
  Before launch the only accounts are the owner's and test ones, so either of these is fine:
  1. Try "Forgot password?" with the existing account. If it sets a password, nothing else changes.
  2. Otherwise delete the user in Entra and sign up again. The new account has a new `oid`, so the API creates a new
     user; start fresh, or point the old row at the new `oid` with a one-off SQL statement before signing in again.
- Rejected: issuing long-lived sessions from `Peary.Api` after a one-time-code sign-in. That means building and
  securing our own session and refresh-token system, which ADR 0001 avoided on purpose.

## Owner steps in the Entra admin center

1. **External Identities > User flows > `signup-signin` > Identity providers**: switch **Email Accounts** to **Email
   with password** and save. If the portal doesn't allow it, create a new flow with Email with password, add
   `peary-api` and `peary-android` to it, and remove them from the old one.
2. **Authentication methods > Policies > Email OTP**: enable it for **All users**. Password reset needs it.
3. **Company Branding > Default sign-in > Sign-in form**: turn on **Show self-service password reset**.
4. Migrate your own account as described above, then check that the app stays signed in for more than 24 hours.
