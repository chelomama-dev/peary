---
version: 1
slug: "mobile-lib"
primary_target: "mobile/lib"
related_targets: []
---

# Surface: Peary Android app (all screens)

Mode: Operate. Audience: parents running a household and adults who work shifts, one-handed, in short bursts.
Task: see who works and what's due today, write down a shift, a task or an appointment in a tap or two.
Constraints: Material 3 components and navigation, Spanish UI, light and dark that follow the system, Android first.

## Direction contract

THESIS: The family's week, readable at a glance, in a Material 3 app that is simply well made. Refuses the
default seed-colour theme with outlined cards and grey-on-grey lists; owns precision instead of a concept.

OWN-WORLD: Pear greens on green-tinted neutrals: a deep leaf green primary, a pear-skin yellow-green secondary
container, and one warm russet tertiary (the blush of a ripe pear) reserved for "today" and reminders. Tonal
surfaces, no outlines on cards, 16dp cards, 12dp inputs, stadium buttons. Roboto with clear weight steps and
tabular figures for every time and date. Member and shift colours are the only other hues.

STORY: Opening the app answers "what's on today?" before any tap; every list item names who, what and when;
adding something is the one FAB on each screen; empty states speak like family ("Aún no hay tareas. ¡Qué
tranquilidad!").

FIRST VIEWPORT: Top app bar with the group name and switcher; the screen's content on tinted surface; the
NavigationBar (Tareas, Calendario, Grupo) with a pear-yellow indicator; one FAB in the primary container colour.

FORM: canon (the category standard, played straight), seed:d24f379c5d8d1eed. Craft bar: TimeTree.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
