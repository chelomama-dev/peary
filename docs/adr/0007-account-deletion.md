# ADR 0007: Deleting an account keeps the group's content without its author

- Status: accepted (the owner chose it on 2026-12-02)
- Date: 2026-12-02

## Context

Google Play requires an app that lets people create an account to let them delete it, from the app and from the
web, and GDPR gives them the right to erasure. A Peary account is more than a row: the person belongs to groups
shared with others, and created tasks, appointments and attachments the rest of the family still uses. Their
sign-in identity lives in the Entra External ID tenant (ADR 0001), outside our database.

The question is what happens to what they created in groups shared with others, and how the Entra account goes.

## Decision

- **`DELETE /api/me` deletes the account** (`docs/api.md`, "Delete my account"). One database transaction:
  - Groups where they were the only member are deleted with everything in them.
  - In groups shared with others they leave as when leaving the group: their tasks become unassigned and they leave
    the participants of events. If they were the last admin, the member who joined first becomes admin (on a tie,
    the lowest user ID), so the deletion is never blocked.
  - **What they created in shared groups stays, without author**: tasks, events and attachments are the group's,
    like the messages of someone who leaves a chat group. Every reference to them as author (`CreatedById`,
    `CompletedById`, `UploadedById`, `InvitedById`) becomes `null`; the app shows "Cuenta eliminada".
  - Their own data is deleted: user, shift types and shifts, devices, memberships.
  - Invitations other groups sent **to** their email stay until they are answered or expire (7 days, then the
    purge deletes them): they are the inviting group's data, typed by its admin.
- **The Entra account is deleted for good** through Microsoft Graph: `DELETE /users/{oid}` and then
  `DELETE /directory/deletedItems/{oid}`, so it can't be restored during the 30 days Entra otherwise keeps it.
  Application permissions `User.ReadWrite.All` and `User.DeleteRestore.All` (checked on 2026-12-02), in an app
  registration of the `getpeary` tenant made by the owner.
- **The Entra deletion can't be lost**: the transaction also stores a pending deletion holding only the `oid`. A
  background job calls Graph and removes the row once Entra confirms (a `404` counts as done), retrying on failure.
  Without the Graph configuration (local development, tests) rows stay pending and the API logs a warning.

## Consequences

Good:

- The family keeps its lists, calendar and documents; nothing disappears without warning.
- Nothing personal remains: no name or email in the database, and no sign-in account.
- Deleting is never blocked by group roles.

Bad:

- Shared content may still mention the person in its text ("Llevar a Ana al dentista"). The group's members own
  that content; we don't rewrite it.
- The foreign keys to the user stay `Restrict`, because SQL Server rejects `SET NULL` there (multiple cascade paths
  through the group). The handler nulls the authors explicitly, and a new reference to the user must be added to it.
- A purge right after the delete can miss the user while Graph catches up (eventual consistency), so it only counts
  as done after a `404` on both calls; otherwise the job tries again on its next run.
- The access token stays valid until it expires, and a call with it would create an empty user. The app signs out
  locally right after, with no further calls; with the Entra account gone no new token can be issued. So that an old
  token, or a sign-in before the job reaches Entra, can't bring the account back, the pending deletion stays for two
  days after Entra confirms (amended 2026-12-10): longer than any access token lives (60 to 90 minutes by default, 1
  day at most with a lifetime policy, 28 hours in a CAE session; checked 2026-12-10). Meanwhile the API answers
  `401` instead of creating the user. Only the `oid` is kept. Without the Graph configuration the sign-in account
  is never deleted and that `oid` stays refused, so the Graph app registration is required before going live.
- A request by email (from someone without the app) needs an admin tool that runs the same deletion. It is on the
  roadmap before the Play release.

## Alternatives considered

- **Delete everything they created, also in shared groups**: the most complete erasure, but the rest of the family
  loses tasks, appointments and bills without warning.
- **Block the deletion while they are the last admin**, as leaving a group does: consistent, but an obstacle for
  someone who only wants to leave.
- **Keep the Entra account**: simpler, but their email and password would remain in our tenant.
