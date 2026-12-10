# Product

<!-- impeccable:product-schema 1 -->

## Platform

android

## Users

- **Parents running a household**: they split chores, keep track of the dentist, school meetings and the family's
  plans, and want everyone to know who does what without chasing them on WhatsApp.
- **Adults who work shifts**: they write down their shifts quickly, often right before or after one, and want the
  rest of the family to see at a glance who works when.

Both are comfortable with a phone; the app is used in short bursts, one-handed, between other things.

## Product Purpose

A shared space for a family (or any small group) to get organised: errands with reminders, a calendar with
everyone's work shifts and the group's errands, and later shopping lists, receipts and places. Success: the
owner's family uses it every day instead of WhatsApp messages and paper calendars.

## Positioning

One place where the family's errands and **everyone's work shifts** meet. Shift-calendar apps are
personal; family organisers ignore shifts. Peary puts both in the same month view, and each person decides which
groups see their shifts.

## Operating Context

- Multi-group: a person can belong to several groups (their family, a shared flat), and switches between them.
- Spanish UI, `es_ES` dates and numbers; times in the group's time zone (shifts in the worker's local time).
- Push notifications for assigned errands and reminders.
- Light and dark themes that follow the system.

## Capabilities and Constraints

- Flutter, Material 3, Android first (ADR 0003); keep it free of Android-only assumptions so iOS can follow.
- Every screen has loading, empty and error ("Reintentar") states, and pull to refresh where it lists data.
- Features in place: sign in (Entra External ID), groups and invitations, calendar (shift types painted on days),
  attachments, push. Tasks and appointments became errands on 2026-12-10 (ADR 0010). Later: shopping list,
  receipts, places.
- GDPR: location and documents are personal data; shift sharing is off by default.

## Brand Commitments

- Name: **Peary**. The logo will be a pear, so the identity leans on **green tones**. No logo asset exists yet.
- Look: **the category standard, done well** (chosen 2026-11-29 over three own-world directions): Material 3 with
  pear greens and no visual concept of its own. The craft bar is **TimeTree**: Peary should sit beside it on a
  phone without looking unfinished.
- Voice: **warm and close**, like someone in the family: informal "tú", short sentences, the odd wink, never
  corporate.

## Evidence on Hand

No real users, testimonials or data yet. Demo content is made up (`docs/api.md` examples); never use real family
data.

## Product Principles

1. Glanceable first: who works today, what's due, what's next, readable in a couple of seconds.
2. Fast capture: writing down a shift or an errand takes a tap or two, one-handed.
3. Everyone's, not just mine: each member's colour and name make the family visible in every view.
4. Private by default: sharing is a choice the person makes, per group.
