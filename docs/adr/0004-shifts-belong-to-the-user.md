# ADR 0004: Work shifts belong to the user, and each group sees them only if the user shares them

- Status: accepted
- Date: 2026-11-29

## Context

v0.2 adds a calendar per group: work shifts, appointments and the tasks that have a date. Shift calendar apps
work with **shift types** (name, short code, colour, hours) that the worker "paints" on the days of a month, and
the part that matters most to a family is seeing **everyone's shifts in one calendar**.

Everything in Peary so far belongs to a group ([ADR 0002](0002-groups-are-the-tenants.md)). A person's work
shifts don't: someone in "Casa" and in "Piso de la abuela" works the same shifts in both, and should write them
down once. But not every group should see them (a shared flat doesn't need to know your timetable).

Appointments do belong to a group ("the dentist on Friday" is the family's business), so they follow ADR 0002
like tasks do.

## Decision

- **Shift types and shifts belong to the user**, not to a group: they live under `/api/me/...` and have a
  `UserId`, not a `GroupId`. Only their owner can read or change them there.
- **A day has at most one shift.** The paint mode writes "this date has this type" or "this date has none", in
  batches, so the app can paint a whole month in one request.
- **Sharing is per group and off by default.** The membership (`GroupMember`) gets a `SharesShifts` flag that
  only the member can change, for each of their groups. Data protection by default (GDPR, art. 25): the app asks
  before turning it on.
- **Groups read shifts through the membership.** `GET /api/groups/{groupId}/shifts` goes through the usual
  membership check (`404` for non-members) and its query starts from the `GroupMember` rows of that `GroupId`
  with `SharesShifts = true`. It never reads shifts by `UserId` alone. Integration tests cover that a group
  doesn't see the shifts of a member who doesn't share them, nor of someone who isn't a member.
- **Leaving a group stops the sharing** with it, because the membership is gone. Deleting a shift type deletes
  its shifts, and a user can clear any range of days: every piece of it can be deleted.
- **Shift dates and times are the worker's local wall time**, with no time zone, unlike the group-scoped dates of
  the contract: "Mañana, 07:00 to 15:00" means the same wherever the group is.
- Rotation patterns, worked hours, pay and holidays are left for later. Hours can be computed from the types
  without changing this model; pay would need its own decision (it is personal financial data).

## Consequences

Good:

- Shifts are written once and appear in every group that the user chooses.
- Each person decides, per group, who sees their timetable, and the default is private.
- The paint mode is cheap: one request per batch of days, and one row per user and date (unique index).

Bad:

- It is the first data in Peary that is not group-scoped, so the rule "every query filters by `GroupId`" has an
  exception. It is contained: user-owned data is reached only under `/api/me`, and from a group only through
  `GroupMember` filtered by `GroupId`.
- Without time zones, a reminder before a shift (later) will need the user's time zone, which isn't stored yet.

## Alternatives considered

- **Shifts per group** (as tasks): no exception to ADR 0002, but the same person writes the same shifts in every
  group, and they drift apart.
- **User-owned and visible in all the user's groups**: simpler (no flag), but a shared flat would see your
  timetable with no way to stop it, short of leaving.
- **Several shifts per day**: closer to split shifts and on-call work, but it turns the paint mode into an editor.
  Can be added later with a new field if real use needs it.
