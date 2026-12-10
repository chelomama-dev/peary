# ADR 0010: Tasks and appointments become one thing, errands ("recados")

- Status: accepted (the owner asked for it and answered the open questions on 2026-12-10)
- Date: 2026-12-10
- Amends: the tasks of v0.1 and the appointments (events) of v0.2

## Context

v0.1 built tasks (title, notes, one assignee, a due date and time, recurrence, completion, attachments) and v0.2
built appointments (title, notes, place, start and end, whole day, participants, reminder). Using the app for real,
the owner sees them as the same thing: "llevar el coche al taller", "dentista de Ana" and "comprar pañales" are all
something someone in the family has to do on a day, maybe at a time and in a place. Two tabs, two forms and two
lists for one idea make the app harder to use than it needs to be.

## Decision

Tasks and appointments merge into **errands** (`recados` in the UI). One resource, one tab, one form.

An errand has:

| Field | Rules |
|---|---|
| Title | Required, 1 to 200 characters |
| Category | Required, one of the list below. `otros` when nothing fits |
| Notes | Optional, up to 2000 characters |
| Assignment | One member of the group, or everyone |
| Date | Required: the day it is for, in the group's time zone. One day per errand |
| Starts, ends | Optional times on that day. No start means the whole day; an end needs a start and comes after it |
| Place | Optional, up to 200 characters of free text (no coordinates) |
| Repeats | Never, daily, weekly, monthly or yearly (birthdays) |
| Reminder | None, at the time, 30 minutes, 1 hour, 2 hours or 1 day before. A whole-day errand can only have none or 1 day before, which fires at 20:00 the day before in the group's time zone |
| Status | Open or done, with who completed it and when, as tasks today. Completing a repeating errand creates the next one |

Categories (the code is what the API sends; the emoji and the name are the app's):

| Code | In the app | Examples |
|---|---|---|
| `shopping` | 🛒 Compra | Supermercado, ropa, farmacia |
| `health` | 🩺 Salud | Dentista, médico, vacunas |
| `vehicle` | 🚗 Vehículo | Taller, ITV, gasolina |
| `home` | 🏠 Hogar | Reparaciones, recoger paquetes |
| `paperwork` | 📋 Gestión | Banco, papeleo, trámites |
| `event` | 🎉 Evento | Cumpleaños, celebraciones, reuniones |
| `pickup` | 📦 Recogida / Entrega | Correos, devoluciones, recoger pedidos |
| `other` | 🎯 Otros | Cualquier cosa que no encaje |

How it is built (details go to `docs/api.md` first, as always):

- A new resource `/api/groups/{groupId}/errands` replaces `/tasks` and `/events`, which are removed in the same
  release. Attachments move to errands. The push types become `errandAssigned` and `errandReminder`.
- The calendar shows errands and shifts. The tasks and appointments tabs become one "Recados" tab.
- A migration converts the existing rows: a task keeps its assignee, its date and its time as the start, and one
  with no date gets the day it was created (in the group's time zone); an appointment with exactly one participant
  is assigned to them, and to everyone otherwise, keeps only its first day, and its category is `event`; one that already ended is done, by nobody. Tasks
  become `other`. A reminder that isn't in the new list becomes the closest one that is earlier. Nothing is deployed yet
  (ADR 0008), so this only touches local databases, but it is done properly anyway.
- Reminders keep working through Service Bus scheduled messages ([ADR 0005](0005-reminders-with-service-bus-scheduled-messages.md)).

## The owner's answers (2026-12-10)

1. An errand can be marked as done, like tasks.
2. Errands repeat as tasks do, plus **yearly**.
3. **The date is required.** The owner chose it over an optional date; something with no day gets the day it should
   be done by.
4. One day per errand: appointments over several days are gone.
5. Reminders: none, at the time, 30 minutes, 1 hour, 2 hours, 1 day before ("8 or 10 hours" was dropped). For a
   whole-day errand, 1 day before means 20:00 the day before.
6. One member or everyone: no list of participants.

## Consequences

Good:

- One mental model, one tab, one form: less to learn for a family that isn't technical.
- The category gives the list and the calendar a quick visual cue (emoji and colour) and a filter.
- The v0.3 shopping list fits as errands of the `shopping` category with a checklist, instead of "a kind of task".

Bad:

- It rewrites code from v0.1 and v0.2 that works: domain, endpoints, reminders, push, attachments, calendar, and
  the app's tasks and events features. It is the biggest change since the start, and must go in slices (contract,
  backend, app) like any other feature.
- An appointment with several participants loses who they were (it becomes "everyone"), and one over several days
  keeps only its first day.
- "Whenever" tasks are gone: every errand needs a day.
- The `tasks` and `events` endpoints disappear without a deprecation period. That is fine only because no build
  outside the owner's phone uses them yet.

## Alternatives considered

- **Keep both and only share the form**: less code to change, but the app would still show two lists for one idea,
  which is what the owner wants to fix.
- **Keep the old endpoints as aliases of errands**: nothing outside the owner's phone uses them, so they would only
  be code to maintain.
- **Free tags instead of fixed categories**: more flexible, but the owner wants a small, fixed set with icons, and
  fixed codes keep the app's emoji and translations simple.
