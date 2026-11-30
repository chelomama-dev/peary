---
name: Peary
description: A family's week, readable at a glance, in a Material 3 Android app that is simply well made.
colors:
  leaf-green: "#3B6B26"
  on-leaf-green: "#FFFFFF"
  leaf-green-container: "#CDEBB0"
  on-leaf-green-container: "#0F2004"
  pear-skin: "#5D6300"
  pear-skin-container: "#E6EC9A"
  on-pear-skin-container: "#1C1F00"
  russet: "#9A4A2B"
  on-russet: "#FFFFFF"
  russet-container: "#FFDBCC"
  on-russet-container: "#3A0D00"
  error: "#BA1A1A"
  on-error: "#FFFFFF"
  error-container: "#FFDAD6"
  on-error-container: "#410002"
  surface: "#F8FAF0"
  on-surface: "#1A1C16"
  on-surface-variant: "#44483D"
  surface-container-lowest: "#FFFFFF"
  surface-container-low: "#F2F5EA"
  surface-container: "#ECEFE4"
  surface-container-high: "#E7E9DE"
  surface-container-highest: "#E1E4D9"
  outline: "#75796C"
  outline-variant: "#C5C8BA"
  inverse-surface: "#2F312A"
  on-inverse-surface: "#F1F2E7"
  inverse-leaf-green: "#A2D68A"
  dark-leaf-green: "#A2D68A"
  dark-on-leaf-green: "#133800"
  dark-leaf-green-container: "#245113"
  dark-on-leaf-green-container: "#BEF2A4"
  dark-pear-skin-container: "#3F4D16"
  dark-on-pear-skin-container: "#E6EC9A"
  dark-russet: "#FFB77A"
  dark-on-russet: "#4E2600"
  dark-error: "#FFB4AB"
  dark-error-container: "#93000A"
  dark-surface: "#11140E"
  dark-on-surface: "#E1E4D9"
  dark-on-surface-variant: "#C5C8BA"
  dark-surface-container-low: "#1A1C16"
  dark-surface-container: "#1E201A"
  dark-surface-container-high: "#282B24"
  dark-outline-variant: "#44483D"
  member-lake: "#1F6A8A"
  member-orchid: "#9C2F8F"
  member-violet: "#5B4CB0"
  member-teal: "#00696A"
  member-raspberry: "#B0265A"
  member-slate-blue: "#4C5C92"
  member-plum: "#7B4F9E"
  member-graphite: "#5B5F66"
  dark-member-lake: "#85CFF2"
  dark-member-orchid: "#FFA8EE"
  dark-member-violet: "#C8BFFF"
  dark-member-teal: "#6FD7D7"
  dark-member-raspberry: "#FF7FAE"
  dark-member-slate-blue: "#B7C4FF"
  dark-member-plum: "#DDB8FF"
  dark-member-graphite: "#C4C7CF"
typography:
  display-small:
    fontFamily: "Roboto, sans-serif"
    fontSize: "36px"
    fontWeight: 400
    lineHeight: "44px"
    fontFeature: "tnum"
  headline-small:
    fontFamily: "Roboto, sans-serif"
    fontSize: "24px"
    fontWeight: 600
    lineHeight: "32px"
    fontFeature: "tnum"
  title-large:
    fontFamily: "Roboto, sans-serif"
    fontSize: "22px"
    fontWeight: 600
    lineHeight: "28px"
    fontFeature: "tnum"
  title-medium:
    fontFamily: "Roboto, sans-serif"
    fontSize: "16px"
    fontWeight: 600
    lineHeight: "24px"
    letterSpacing: "0.15px"
    fontFeature: "tnum"
  title-small:
    fontFamily: "Roboto, sans-serif"
    fontSize: "14px"
    fontWeight: 600
    lineHeight: "20px"
    letterSpacing: "0.1px"
    fontFeature: "tnum"
  body-large:
    fontFamily: "Roboto, sans-serif"
    fontSize: "16px"
    fontWeight: 400
    lineHeight: "24px"
    letterSpacing: "0.5px"
    fontFeature: "tnum"
  body-medium:
    fontFamily: "Roboto, sans-serif"
    fontSize: "14px"
    fontWeight: 400
    lineHeight: "20px"
    letterSpacing: "0.25px"
    fontFeature: "tnum"
  body-small:
    fontFamily: "Roboto, sans-serif"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: "16px"
    letterSpacing: "0.4px"
    fontFeature: "tnum"
  label-large:
    fontFamily: "Roboto, sans-serif"
    fontSize: "14px"
    fontWeight: 600
    lineHeight: "20px"
    letterSpacing: "0.1px"
    fontFeature: "tnum"
  label-medium:
    fontFamily: "Roboto, sans-serif"
    fontSize: "12px"
    fontWeight: 600
    lineHeight: "16px"
    letterSpacing: "0.5px"
    fontFeature: "tnum"
  label-small:
    fontFamily: "Roboto, sans-serif"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: "16px"
    letterSpacing: "0.5px"
    fontFeature: "tnum"
rounded:
  chip: "8px"
  field: "12px"
  card: "16px"
  sheet: "28px"
  stadium: "9999px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "24px"
  xxl: "32px"
components:
  button-filled:
    backgroundColor: "{colors.leaf-green}"
    textColor: "{colors.on-leaf-green}"
    typography: "{typography.label-large}"
    rounded: "{rounded.stadium}"
    height: "48px"
    padding: "0 24px"
  button-tonal:
    backgroundColor: "{colors.pear-skin-container}"
    textColor: "{colors.on-pear-skin-container}"
    typography: "{typography.label-large}"
    rounded: "{rounded.stadium}"
    height: "48px"
  button-outlined:
    textColor: "{colors.leaf-green}"
    typography: "{typography.label-large}"
    rounded: "{rounded.stadium}"
    height: "48px"
  button-destructive:
    backgroundColor: "{colors.error}"
    textColor: "{colors.on-error}"
    typography: "{typography.label-large}"
    rounded: "{rounded.stadium}"
    height: "48px"
  fab-extended:
    backgroundColor: "{colors.leaf-green-container}"
    textColor: "{colors.on-leaf-green-container}"
    typography: "{typography.label-large}"
    rounded: "{rounded.card}"
    height: "56px"
  card:
    backgroundColor: "{colors.surface-container}"
    textColor: "{colors.on-surface}"
    rounded: "{rounded.card}"
  text-field:
    backgroundColor: "{colors.surface-container-lowest}"
    textColor: "{colors.on-surface}"
    typography: "{typography.body-large}"
    rounded: "{rounded.field}"
    padding: "16px"
  chip:
    textColor: "{colors.on-surface-variant}"
    typography: "{typography.label-large}"
    rounded: "{rounded.chip}"
  chip-selected:
    backgroundColor: "{colors.pear-skin-container}"
    textColor: "{colors.on-pear-skin-container}"
    rounded: "{rounded.chip}"
  navigation-bar:
    backgroundColor: "{colors.surface-container}"
    textColor: "{colors.on-surface-variant}"
    typography: "{typography.label-medium}"
    height: "72px"
  navigation-indicator:
    backgroundColor: "{colors.pear-skin-container}"
    textColor: "{colors.on-pear-skin-container}"
    rounded: "{rounded.stadium}"
  snackbar:
    backgroundColor: "{colors.inverse-surface}"
    textColor: "{colors.on-inverse-surface}"
    typography: "{typography.body-medium}"
    rounded: "{rounded.field}"
  bottom-sheet:
    backgroundColor: "{colors.surface-container-low}"
    rounded: "{rounded.sheet}"
  dialog:
    backgroundColor: "{colors.surface-container-high}"
    typography: "{typography.headline-small}"
    rounded: "{rounded.sheet}"
  badge:
    backgroundColor: "{colors.error}"
    textColor: "{colors.on-error}"
  today-mark:
    backgroundColor: "{colors.russet}"
    textColor: "{colors.on-russet}"
  member-avatar:
    backgroundColor: "{colors.member-lake}"
    textColor: "{colors.on-leaf-green}"
    rounded: "{rounded.stadium}"
    size: "40px"
---

# Design System: Peary

The code is the source of truth: `mobile/lib/app/theme.dart` (`PearyTheme.light()` / `PearyTheme.dark()` and the
`PearyPalette` theme extension). This file explains how to use it. Never hard-code a hex in a screen: read
`Theme.of(context).colorScheme`, `Theme.of(context).textTheme` and `PearyPalette.of(context)`. Frontmatter keys
prefixed `dark-` are the dark-theme values of the same role; the theme switches them for you.

## Overview

**Creative North Star: "The Well-Kept Family Fridge"**

Peary is the Material 3 category standard, played straight and done with care. There is no visual concept of its
own to defend: the craft is in precision. Hand-tuned pear greens on green-tinted neutrals, tonal surfaces in place
of outlines and shadows, clear weight steps, and tabular figures so every time and date lines up. The quality bar
is TimeTree: a Peary screen should sit next to it on a phone without looking unfinished.

The app is used one-handed, in short bursts. Every screen answers its question before any tap ("what's due today?",
"who's in this group?"), every list item says who, what and when, and adding something is the one FAB on the
screen. Colour is spent on meaning, not decoration: green is the brand and the action, russet means today or a
reminder, red means late or needs attention, and the eight member colours mean a person. Light and dark follow the
system; both schemes are tuned by hand, not generated from a seed.

The voice is warm and close, like someone in the family: informal "tú", short sentences, the odd wink
("Aún no hay tareas. ¡Qué tranquilidad!"), never corporate.

**Key Characteristics:**
- Stock Material 3 components and navigation; the theme does the styling, screens rarely override it.
- Tonal layering: cards are filled `surfaceContainer` with no outline and no shadow.
- Roboto (system) with 600-weight titles and labels, and tabular figures everywhere.
- One brand hue family (greens), one warm accent with a single job (russet = today/reminders).
- Members are identified by a stable colour that is the same on every screen.

## Colors

Pear greens on green-tinted neutrals, one russet blush, and a separate set of person colours.

### Primary
- **Leaf Green** (`primary`): the brand and the main action. Filled buttons, focused field borders, the progress
  indicator, the text cursor, an "Administrador" role label (w600), and section headers that are not overdue
  ("Hoy", "Próximamente").
- **Pale Leaf** (`primaryContainer`): the FAB fill, and only the FAB. One FAB per screen.

### Secondary
- **Pear Skin** (`secondaryContainer`): the yellow-green of selection. NavigationBar indicator, selected
  segmented button, selected ChoiceChip, tonal buttons ("Invitar", "Reintentar"), the empty-state icon badge, the
  linear progress track. If something is "currently chosen", it is pear skin.

### Tertiary
- **Russet** (`tertiary`): the blush of a ripe pear, reserved for **today and reminders**. A due date that is
  today ("Hoy · 19:00"), a reminder badge ("30 min antes"), and `PearyPalette.today` (same value) for the today
  mark in calendars and date headers, with `onToday` for text on it.

### Error
- **Alarm Red** (`error`): late and needs-attention. Overdue section header ("Atrasadas") and overdue due-date
  badges, `Badge` counts (pending invitations), field errors, inline load-more errors, and destructive actions
  ("Quitar", "Salir del grupo"). `errorContainer` backs the error-state icon badge.

### Neutral
- **Pear-Tinted Paper** (`surface`): the scaffold and app bar background.
- **Surface containers** (`surfaceContainerLowest` to `Highest`): the depth ladder. Lowest = text field fill;
  Low = bottom sheets; base = cards and NavigationBar; High = dialogs.
- **Bark Ink** (`onSurface`) for text; **Moss Grey** (`onSurfaceVariant`) for secondary text, metadata badges,
  list-tile icons and subtitles.
- **Outline** for outlined-button strokes; **Outline Variant** for dividers, chip strokes and resting field
  borders.
- **Inverse surface** for snackbars and tooltips, with `inversePrimary` as the snackbar action colour.

### Member colours (PearyPalette)
Eight person colours, deliberately away from the brand hues: lake, orchid, violet, teal, raspberry, slate blue,
plum, graphite. Each comes as a fill + on-fill pair tuned per theme for 4.5:1 or better (white text in light,
deep tinted text on pastel fills in dark).

- Get a group's slots once with `PearyPalette.assignMemberSlots(userIds)`, passing user IDs **in `joinedAt`
  order** (the order of the group object's `members`). Then `palette.memberColorAt(slot)` /
  `palette.onMemberColorAt(slot)`.
- The same map must be used on every screen of the group: the avatar on Grupo, the assignee in Tareas, a
  person's shift chips and agenda rows in Calendario.
- Use member colours for things that **belong to a person**: avatar, the person's lane or dot, a shift chip's
  owner marker. Never for status.

### Shift-type colours
Shift types ("Mañana", "Noche", "Libre") get their colour **from the user**, who picks it when creating the type.
The choices are nine swatches in `PearyPalette`, away from the russet, error and brand-green roles:

- `PearyPalette.shiftSwatchValues` is what the API stores (`#RRGGBB`, upper case): arena, sol, menta, cielo, noche,
  lavanda, rosa, turquesa, gris. The picker offers only these.
- `palette.shiftSwatches` / `palette.onShiftSwatches` are the fill + on-fill pairs shown for them, by the same index,
  tuned per theme for 4.5:1 or better (mostly pastels in light, deep fills with tinted text in dark).
- Screens never index them: `palette.shiftColorsFor(type.color)` gives the `(fill, onFill)` pair of a stored colour. A
  colour that isn't a swatch (made by another client) shows as is, with black or white text, whichever reads better.

### Named Rules
**The One Job Rule.** Russet means today or a reminder. Nothing else is russet: not a category, not a highlight,
not a decorative accent.

**The Red Means Late Rule.** `error` is for overdue, counts that need attention, validation and destruction. A
neutral count (the number beside "Hoy") stays `onSurfaceVariant`.

**The Same Person, Same Colour Rule.** A member's colour comes only from `assignMemberSlots` in `joinedAt` order.
Never pick a member colour by list index, by name, or by hand; never let a screen compute its own map.

## Typography

**Display Font:** Roboto (the Android system face, via `Typography.material2021()`)
**Body Font:** Roboto

**Character:** One family, the M3 type scale, with the hierarchy carried by weight: titles and labels step up to
600 so a list reads in two levels at a glance. Every style has tabular figures, so "19:00" and "17:30" line up
in a column.

### Hierarchy
- **Display** (400, 36-57px): unused so far; reserved for a single big number if a screen ever needs one.
- **Headline Small** (600, 24px/32px): the group name in the group header card, dialog titles.
- **Title Large** (600, 22px/28px): the app bar title (group switcher), empty and error state titles.
- **Title Medium** (600, 16px/24px): list item and card titles (a task's title, a member's name), section
  titles on Grupo ("Miembros (3)").
- **Title Small** (600, 14px/20px): coloured section headers in lists ("Atrasadas", "Hoy").
- **Body Large** (400, 16px/24px): ListTile titles, text field input.
- **Body Medium** (400, 14px/20px): ListTile subtitles, dialog content, snackbars, empty/error messages.
- **Body Small** (400, 12px/16px): notes under a task title, secondary facts ("Zona horaria: Europe/Madrid").
- **Label Large** (600, 14px/20px): every button, chip and segmented-button label, extended FAB.
- **Label Medium** (600, 12px/16px): NavigationBar labels, counts beside section headers.
- **Label Small** (500, 11px/16px): metadata badges on a card (date, repeat, reminder, assignee).

### Named Rules
**The Tabular Time Rule.** Times and dates always render through the theme text styles (which carry
`FontFeature.tabularFigures()`). If you build a `TextStyle` from scratch, you lose it: use `copyWith` on a theme
style instead.

**The Two Weights Rule.** Hierarchy is 400 vs 600 (500 only for label small). No 300, no 700+, no italics for
emphasis.

## Layout

Single column, phone first. Screen content sits on `surface` with a **16px** gutter (`ListView` padding 16, or
`fromLTRB(16, 8, 16, 96)` on lists under a FAB so the last item scrolls clear of it).

- **Spacing steps:** 4, 8, 12, 16, 24, 32. 8 between a section title and its content, 6-8 between cards (card
  margin is 6 vertical), 20-24 between sections, 12 between metadata badges in a wrap (4 run spacing).
- **Card internals:** 16 padding for content cards; list-style cards use ListTile's 16 horizontal padding and
  dividers between rows inside one card (a group of rows = one card, divided by 1px `outlineVariant`).
- **Horizontal filter rows:** a 44px-tall horizontally scrolling row of ChoiceChips with 8 between chips and 16
  side padding, under a full-width SegmentedButton.
- **Tap targets:** 48dp minimum (`MaterialTapTargetSize.padded`, buttons 48 high, text buttons 48x48).
- **Centred states** (loading, empty, error) are capped at 360px wide with 32 horizontal / 24 vertical padding.
- Every list is wrapped in `RefreshIndicator` with `AlwaysScrollableScrollPhysics`, including its empty state.

## Elevation & Depth

Depth is tonal. Cards, the NavigationBar, sheets and dialogs are separated by stepping up the surface container
ladder, with `surfaceTintColor` set to transparent so no tint muddies them. Shadows exist in only two places: the
FAB (elevation 2, 4 when pressed) and the app bar once content scrolls under it (scrolled-under elevation 3,
tinted with `surfaceTint`).

### Named Rules
**The No-Outline Card Rule.** A card is a filled `surfaceContainer` rounded rectangle with elevation 0. No border,
no shadow. Outlines belong to inputs, chips and outlined buttons only.

## Shapes

Rounded, friendly, never sharp, with radius tied to role:
- **Stadium** (fully rounded): every button (filled, tonal, outlined, text), segmented buttons, the
  NavigationBar indicator, avatars.
- **Softly rounded cards** (16dp): cards, the extended FAB.
- **Gently rounded fields** (12dp): text fields, ListTile ink shape, snackbars.
- **Small rounding** (8dp): chips and tooltips.
- **Large sheet corners** (28dp): bottom sheets (top corners only, with a drag handle) and dialogs.
- Circles: avatars and the 80dp icon badge of empty/error states.

## Components

### Buttons
Stadium, 48dp tall, label large.
- **Filled:** leaf green; the one confirming action ("Guardar", "Invitar" in a dialog).
- **Tonal (`FilledButton.tonal`):** pear skin; secondary actions that should still invite a tap ("Invitar" on the
  section header, "Reintentar").
- **Outlined:** `outline` stroke; quieter actions ("Ver todas", "Cargar más").
- **Text:** dialog dismissals ("Cancelar", "Mantener").
- **Destructive:** in a confirmation dialog, a filled button styled `error`/`onError` ("Quitar", "Salir"); on a
  screen, an outlined button with `error` text and stroke ("Salir del grupo"). Every destructive action asks
  first in an `AlertDialog` that says what will happen.

### FAB
Extended FAB in `primaryContainer` with icon + label ("Nueva tarea"). One per screen, and it is how that screen
adds its thing (in Calendario: "Nuevo turno" or "Nueva cita"; paint mode is entered from the calendar, not by a
second FAB).

### Chips
- **Filter (`ChoiceChip`):** 8dp, `outlineVariant` stroke, selected = pear skin with a check. Used for
  assignee filters ("Todas", "Mías", "Sin asignar", then members).
- **Shift chip (`ShiftCodeChip`, signature):** the type's short code on its colour (`shiftColorsFor`), 8dp, label
  small in the month grid (16dp tall) and label large from 24dp up. In the group's month it carries the **owner
  dot**: a leading 7dp circle in the owner's member colour, ringed 1px in the chip's on-fill so it reads on any
  shift colour. Where the owner is already clear (the agenda row with the member's avatar, my own paint mode) there
  is no dot.
- **Status chip (`Chip`, compact):** a role label in a header ("Administrador").

### Segmented button
Full-width status switch ("Pendientes" / "Hechas") with icons; selected segment in pear skin.

### Cards / Containers
- **Corner Style:** 16dp. **Background:** `surfaceContainer`. **Shadow:** none. **Border:** none.
- **Task card:** checkbox column (44 wide) on the left, title (title medium), optional notes (body small, 2
  lines), then a wrap of metadata badges.
- **Metadata badge:** 14px outlined icon + label small, in one colour: `error` if overdue, `tertiary` if due
  today or a reminder, `onSurfaceVariant` otherwise. Order: date, repeat, reminder, assignee ("Cualquiera" if
  unassigned).
- **Section header:** title small w600 in `primary` (or `error` for "Atrasadas"), followed by the count in
  label medium `onSurfaceVariant`.

### Month day cell (signature)
Day number on top (russet circle for today), then the shift chips: one or two, or the first and "+N" when there are
more. At the bottom, centred 6dp marks: a **filled dot** in `primary` if the day has appointments and a **ring**
(1.5px, `onSurfaceVariant`) if it has tasks, one of each at most. The chosen day is filled pear skin
(`secondaryContainer`, 12dp); days of other months are dimmed. The marks are decorative: the cell's semantic label
says the date, "hoy" and how many shifts, appointments and tasks there are.

### Lists
`ListTile` with 16 horizontal padding, 10 min vertical padding, `onSurfaceVariant` icons. Rows that belong
together sit in one card with 1px dividers.

### Member tile and avatar (signature)
`CircleAvatar` filled with the member's colour and their initial in the on-colour; title medium name, with
" (tú)" appended for the current user; subtitle of email, role and "desde el 30 oct 2026", with non-breaking spaces so the date phrase never wraps
mid-date (do the same for any "día mes año" fact in a subtitle). The admin role is
`primary` w600. Trailing overflow menu for admins; a 24px circular progress replaces it while busy.

### Inputs / Fields
- **Style:** filled `surfaceContainerLowest`, 12dp, 1px `outlineVariant` border, 16 content padding, floating
  label, `hintText` with a Spanish example ("Ej. Casa").
- **Focus:** border becomes 2px `primary`.
- **Error:** 1px `error` (2px when focused), with a short instruction ("Escribe un nombre para el grupo.").
- Pickers (date, time) are opened from a ListTile row with a leading outlined icon and a trailing chevron, or a
  clear (×) button once set.

### Navigation
- **Top app bar:** `surface`, left-aligned title large; on main tabs the title is the group switcher ("Casa ▾").
  Actions are outlined icons with Spanish tooltips; an invitations icon carries an error `Badge.count`.
- **NavigationBar:** 72dp, `surfaceContainer`, pear-skin indicator, outlined icon at rest and filled icon when
  selected, label medium. Tabs: Tareas, Calendario, Grupo.
- **Motion:** `PredictiveBackPageTransitionsBuilder` on Android (Cupertino on iOS). Use go_router routes and
  the default M3 transitions; no custom page animations.

### Feedback
- **Snackbar:** floating, inverse surface, 12dp. Confirms every finished action in a short sentence ("Has
  quitado a Lucía del grupo.", "Invitación enviada a marta@example.com.").
- **Dialog:** `surfaceContainerHigh`, headline small title, body medium content in `onSurfaceVariant`.
- **Bottom sheet:** `surfaceContainerLow`, 28dp top corners, drag handle.

### States (every screen)
- **Loading:** centred `CircularProgressIndicator` (primary) with a short "Cargando …" line ("Cargando tareas…").
  Inline busy states use a 18-24px indicator with 2px stroke in place of the control.
- **Empty (`EmptyView`):** an 80dp pear-skin circle with a 40px outlined icon, a warm title in title large, an
  optional help line in body medium `onSurfaceVariant`, and an optional action. Write it like family: "Aún no hay
  turnos esta semana. ¡A descansar!", not "No data".
- **Error (`ErrorView`):** the same layout with an `errorContainer` circle, title "Algo ha salido mal" (or a
  specific one), the user-facing message, and a tonal "Reintentar" button.

### Icons
Material Icons, **outlined** variants (`Icons.event_outlined`, `Icons.person_outline`,
`Icons.notifications_outlined`), switching to the filled variant only for the selected NavigationBar destination.
Glyphs that have no outlined form (`Icons.add`, `Icons.repeat`, `Icons.close`, `Icons.chevron_right`) use the base
icon. 24px in bars and tiles, 16px for inline facts, 14px in metadata badges.

## Do's and Don'ts

### Do:
- **Do** read every colour from `colorScheme` or `PearyPalette.of(context)`; both themes are tuned, so a role
  used correctly works in dark too.
- **Do** use russet (`tertiary` / `PearyPalette.today`) for today and reminders only, and `error` for overdue,
  attention badges and destructive actions.
- **Do** compute member colours once per group with `assignMemberSlots` in `joinedAt` order and pass the slot
  down; the same person is the same colour on Tareas, Calendario and Grupo.
- **Do** take shift-type colours from what the user picked, as fill + on-fill pairs with 4.5:1 contrast.
- **Do** build on stock M3 widgets and let the theme style them: cards 16dp, fields 12dp, buttons stadium, chips
  8dp.
- **Do** give every screen loading, empty and error states, pull to refresh on lists, and one FAB.
- **Do** write UI copy in warm, informal Spanish ("tú"), short sentences, and name who, what and when in every
  list item.

### Don't:
- **Don't** add outlines or shadows to cards; depth comes from the surface container ladder.
- **Don't** use russet, red or a member colour as decoration, a category colour or a highlight.
- **Don't** pick member colours by index, by name or by hand, or recompute a different map per screen.
- **Don't** hard-code hex values, font weights outside 400/500/600, or `TextStyle`s that drop tabular figures.
- **Don't** generate a scheme with `ColorScheme.fromSeed`; the hand-tuned schemes are the identity.
- **Don't** mix icon families: no rounded or sharp variants beside the outlined set.
- **Don't** write corporate or error-code copy ("Error 500", "No se encontraron resultados").
