# Roadmap

Status: accepted (2026-11-25; calendar added as v0.2 on 2026-11-29). The owner has 5-10 hours a week, so each phase is small enough to be used for real
by a family before the next one starts.

## v0.1: Foundation and tasks (MVP)

The goal: the owner's family uses it every day.

- [x] Repo, docs and contract (this file, `AGENTS.md`, ADRs, `docs/api.md`)
- [x] Backend solution: Clean Architecture, EF Core + SQL Server, Aspire, tests, CI
- [x] Flutter app skeleton: navigation, theme, demo mode, CI
- [x] Sign in with Entra External ID (API + app)
- [x] Groups: create, rename, leave, list members, roles (admin, member)
- [x] Invitations by email, accepted from the app
- [x] Tasks: title, notes, assignee, due date, simple recurrence (daily, weekly, monthly), complete
- [x] Push notifications (FCM): a task assigned to you (tried on a real phone on 2026-12-01)
- [x] Push notifications (FCM): a reminder before it's due
  ([ADR 0005](adr/0005-reminders-with-service-bus-scheduled-messages.md))
- [x] Attachments on a task: photo or PDF, in Blob Storage ([ADR 0006](adr/0006-attachments-go-through-the-api.md))
- [x] Azure, prepared ([ADR 0008](adr/0008-hosting-on-container-apps-and-sql-basic.md)): Bicep for Container Apps,
      Azure SQL Basic, Blob Storage and Service Bus in `spaincentral`, a cost panel, a 20 € budget with alerts, and a
      deploy from GitHub Actions with OIDC. SQL backups and logs kept 30 days at most (the privacy policy promises it).
      Written on 2026-12-05, nothing deployed
- [ ] Azure, deployed: the owner follows [infra/README.md](../infra/README.md#go-live) when the family is ready to use it

### Before Google Play

From the Play policy check of 2026-12-02: a public privacy policy, and deleting the account from the app and from
the web.

- [x] Landing at [getpeary.com](https://getpeary.com) with the privacy policy, terms and account deletion pages
      (built in `landing/` on 2026-12-02, live on 2026-12-05)
- [x] Delete the account from the app ([ADR 0007](adr/0007-account-deletion.md)), 2026-12-02
- [x] Refuse to re-create a user whose deletion is pending (a sign-in or a token from before the deletion must not
      bring the account back), keeping only the `oid` for the token's lifetime (2026-12-10: `401`, two days)
- [x] Graph app registration `peary-graph` in the `getpeary` tenant (`User.ReadWrite.All`, `User.DeleteRestore.All`),
      for ADR 0007. Working locally on 2026-12-11; production still needs its secret in Key Vault (`infra/README.md`)
- [x] The app tells a deleted account's `401` apart from an expired session ("Esta cuenta se ha eliminado") and
      ends the browser session too, so signing in again doesn't look like a loop (from PR #52's review)

## v0.2: Calendar

One calendar per group with the members' work shifts, the group's appointments and the tasks that have a date
([ADR 0004](adr/0004-shifts-belong-to-the-user.md)). The owner brought it forward (2026-11-29): it is built while
v0.1's push and Azure are still open, and its reminders reach the phone once push is done.

- [x] Shift types (name, code, colour, hours) and a paint mode to set them day by day, under `/api/me`
- [x] Share my shifts per group (off by default), and the group's shifts in its calendar
- [x] Appointments: title, place, start and end (or whole day), participants, reminder
- [x] Month view with shifts, appointments and dated tasks; tapping a day shows its agenda

From the owner's first use (2026-12-01), for later:

- [x] The month view feels small: make better use of the screen
- [x] Some things that should show up as tasks aren't marked in the calendar: tasks changed in the tasks tab
      didn't reach the calendar until a pull to refresh (fixed 2026-12-02; to confirm on the phone)

From the owner's use (2026-12-10), next:

- [x] Tasks and appointments become **errands** ("recados"): one tab, one form, a category (compra, salud,
      vehículo, hogar, gestión, evento, recogida, otros) and a fixed list of reminders
      ([ADR 0010](adr/0010-tasks-and-appointments-become-errands.md)), 2026-12-10

Later, if real use asks for it: rotation patterns (M-M-T-T-N-N-L-L), worked hours per month, pay per hour,
holidays, repeating appointments, several shifts in one day.

## v0.3: Documents in Recados

Files only live inside an errand: a photo or a PDF always belongs to one, never on its own, so there is no separate
place for the group's documents. Up to 10 per errand, 10 MB each, in Blob Storage (Azurite locally),
[ADR 0006](adr/0006-attachments-go-through-the-api.md).

- [x] Photos and PDFs on an errand: add, see and delete them (built in v0.1 for tasks, moved to errands in PR #55)
- [x] Attach files while creating an errand, not only once it exists: chosen in the form, uploaded when it is saved
      (tried on the phone on 2026-12-11)

## v0.4: Places and location

In steps, because background location is the hardest part of the project (permissions, store reviews, battery,
GDPR). The owner brought step 2 ahead of step 1 on 2026-12-11.

1. [ ] Places on a map (home, school, work) and arrive/leave events from the phone's native geofencing: "Roberto
       is at work since 9:12" on the home screen, with very little battery
2. [x] The last known position of each member on a map, shared per group only while each person allows it, sent
       from the background every 15 minutes and refreshed when someone opens the map, over Azure Maps tiles
       ([ADR 0011](adr/0011-last-known-location-shared-per-group.md),
       [ADR 0012](adr/0012-azure-maps-tiles-through-the-api.md)). Built on 2026-12-11 (PRs #62, #64, #63)
   - [ ] Tried for a day on a family Xiaomi/Poco once Peary is in Azure
3. [ ] Continuous tracking, only if 1 and 2 turn out not to be enough

Every member can stop sharing at any time. There is no location history: only the last position, deleted after 24
hours without an update.

## Later, maybe

- iOS (needs a Mac or a macOS CI runner, and an Apple developer account)
- Read-only calendar export (iCal)
- Email for invitations (Azure Communication Services)

## Left out on purpose

- **Bank connections.** PSD2 needs a regulated aggregator. Enable Banking's free mode (used in Finances Hub) only
  allows the developer's own accounts, and a multi-user product needs a commercial contract, plus the
  responsibility of storing other people's bank data. Reading receipts covers most of the value.
- **Group chat.** WhatsApp already won.
- **A web app.** Phones first.
- **Monetisation.** Peary is multi-tenant but free; no plans, no payments.
