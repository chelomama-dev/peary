# ADR 0005: Reminders are Service Bus scheduled messages

- Status: accepted (the owner chose Service Bus on 2026-11-30)
- Date: 2026-12-01

## Context

Tasks and events have a reminder: a push some minutes before they are due. Something must act at that instant, but
the API is meant to run on Container Apps **scaled to zero** and the database is the Azure SQL free offer, which
pauses after 15 minutes without use and has a monthly allowance. Polling the database every minute would keep it
awake all the time (about 55 h of the month's allowance at 0.5 vCore), and an in-memory timer dies with the replica.

Facts checked: scheduled messages are in the Basic tier, 0.0449 EUR per million operations in West Europe, and
KEDA's Service Bus scaler reads `ActiveMessageCount` only, so a message still waiting shouldn't keep the API awake
(2026-11-30). A message's time to live counts from its scheduled time, with 14 days at most in Basic; no maximum
horizon is documented for scheduling; scale rules support managed identity; the scaler polls every 30 s by default
(2026-12-01). That a waiting message really lets the app scale to zero is deduced from KEDA's code: check it once it
is deployed.

## Decision

- **One Basic namespace with one queue, `reminders`.** The API schedules a message for the reminder's instant. When
  it becomes active, KEDA wakes the API, and a hosted service in it sends the push.
- **A message only has IDs**: kind (task or event), `groupId`, `taskId` or `eventId`, and the UTC instant of the
  reminder. No titles, names or tokens: what it says is read from the database when it is sent.
- **The database is the truth, messages are only alarms.** The row keeps `ReminderAt` (UTC, computed from its date,
  time and the group's time zone). The worker reloads the row, filtered by `GroupId` (ADR 0002), and drops the
  message unless `ReminderAt` is still the message's instant, the task is open, and the reminder wasn't sent yet.
  So **nothing is cancelled**: changing, completing or deleting leaves a stale message that does nothing, and
  recipients are read at that moment too.
- **Scheduling is best effort, and repaired.** It runs right after the save, waits 1.5 s at most and never fails
  the request. The row keeps which instant was scheduled (`ReminderScheduledFor`); when the API starts, daily while it
  runs, and about a minute after a scheduling failed or timed out, it schedules the future reminders where it isn't
  `ReminderAt`. This also covers rows from before this feature and a change of the group's time zone, which
  recomputes `ReminderAt` of its open tasks and its events.
- **Marks don't fight users' saves.** Tasks and events have a version token the API renews on each save of the
  user's, not a `rowversion`: SQL Server would change that on every update, so marking `ReminderScheduledFor` or
  `ReminderSentFor` would make a concurrent edit fail. Marks are conditional updates on `ReminderAt` and `GroupId`.
  Saving a reminder also saves the group's version, so it can't race with a change of time zone; a save that loses a
  race is tried again up to 5 times, after short random waits.
- **At least once, never twice to the same phone on purpose.** The push is sent and then the row is marked
  (`ReminderSentFor`), and the message is completed last. The sender tells what became of each phone: if any phone may
  have got it (accepted, or no answer in time), it counts as sent and isn't retried; only if nobody got it is the
  message abandoned, and Service Bus delivers it again up to 10 times and then dead-letters it. If only the mark fails
  after sending, or the API stops in the middle, it is marked as sent too, so the push isn't repeated. Messages are
  processed one at a time per replica. After a crash at the wrong instant a reminder can still arrive twice: better
  than losing it.
- **Up to one hour late.** A later one (the API or the queue was down) is dropped: a reminder for something long
  gone is noise.
- **Daylight saving**: a local time that doesn't exist moves forward by the gap; one that happens twice uses the
  first. Minutes before are real minutes: a week before, across a change of hour, is 168 hours.
- **No queue configured**: no reminders, one line in the startup log, like push without Firebase. Locally, Aspire runs
  the Service Bus emulator; in Azure, the API uses its managed identity (Data Sender and Data Receiver on the queue).

## Consequences

Good:

- Nothing runs, and the database sleeps, until a reminder is due. It costs cents.
- Queue, scaler and managed identity are standard Azure pieces, with no clock of our own to keep alive.
- A wrong or stale message can't send anything wrong.

Bad:

- It's late by up to the scaler's poll, the API's cold start and the database's resume: a minute or two. Fine for a
  family's reminder.
- Every stale message wakes the API once.
- If the queue is lost (the emulator doesn't keep it across restarts), what it had must be scheduled again by
  clearing `ReminderScheduledFor`.
- Local development needs the emulator's container. Its documentation doesn't say whether it supports scheduled
  messages (checked 2026-12-01): the first thing the implementation does is a test that proves it.

## Alternatives considered

- **A replica always on, with an in-memory schedule**: over the free grant, and only correct with one replica.
- **Alarms on the phone**: stale when someone else edits the task while the app is closed.
- **Polling the database**: keeps Azure SQL awake (see the context).
- **Cancelling messages**: needs the sequence number of each, and still can't be trusted if the save and the
  cancellation don't both happen. The check when sending is needed anyway.
