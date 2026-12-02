---
name: Peary (website)
description: getpeary.com, the family's month drawn as the app draws it, on the app's own colours.
colors:
  leaf-green: "#3b6b26"
  on-leaf-green: "#ffffff"
  leaf-green-container: "#cdebb0"
  on-leaf-green-container: "#0f2004"
  pear-skin: "#5d6300"
  pear-skin-container: "#e6ec9a"
  on-pear-skin-container: "#1c1f00"
  russet: "#9a4a2b"
  on-russet: "#ffffff"
  russet-container: "#ffdbcc"
  on-russet-container: "#3a0d00"
  surface: "#f8faf0"
  on-surface: "#1a1c16"
  on-surface-variant: "#44483d"
  surface-container-lowest: "#ffffff"
  surface-container-low: "#f2f5ea"
  surface-container: "#ecefe4"
  surface-container-high: "#e7e9de"
  surface-container-highest: "#e1e4d9"
  outline: "#75796c"
  outline-variant: "#c5c8ba"
  inverse-surface: "#2f312a"
  on-inverse-surface: "#f1f2e7"
  band: "#3b6b26"
  on-band: "#ffffff"
  on-band-variant: "#e0f3cf"
  band-container: "#2e5a1c"
  member-lake: "#1f6a8a"
  member-orchid: "#9c2f8f"
  member-teal: "#00696a"
  on-member: "#ffffff"
  dark-leaf-green: "#a2d68a"
  dark-on-leaf-green: "#133800"
  dark-leaf-green-container: "#245113"
  dark-pear-skin-container: "#3f4d16"
  dark-russet: "#ffb77a"
  dark-on-russet: "#4e2600"
  dark-russet-container: "#70370b"
  dark-surface: "#11140e"
  dark-on-surface: "#e1e4d9"
  dark-surface-container-low: "#1a1c16"
  dark-surface-container: "#1e201a"
  dark-inverse-surface: "#e1e4d9"
  dark-band: "#245113"
  dark-on-band: "#e7f7da"
  dark-on-band-variant: "#bef2a4"
  dark-band-container: "#1a3d0c"
  dark-member-lake: "#85cff2"
  dark-member-orchid: "#ffa8ee"
  dark-member-teal: "#6fd7d7"
typography:
  display:
    fontFamily: "Bricolage Grotesque Variable, Roboto Variable, system-ui, sans-serif"
    fontSize: "clamp(2.2rem, 1.4rem + 4.2vw, 4.5rem)"
    fontWeight: 600
    lineHeight: 1.02
    letterSpacing: "-0.035em"
  headline:
    fontFamily: "Bricolage Grotesque Variable, Roboto Variable, system-ui, sans-serif"
    fontSize: "clamp(1.75rem, 1.3rem + 2vw, 2.75rem)"
    fontWeight: 600
    lineHeight: 1.1
    letterSpacing: "-0.02em"
  headline-page:
    fontFamily: "Bricolage Grotesque Variable, Roboto Variable, system-ui, sans-serif"
    fontSize: "clamp(2rem, 1.4rem + 3vw, 3.25rem)"
    fontWeight: 600
    lineHeight: 1.1
    letterSpacing: "-0.02em"
  title:
    fontFamily: "Bricolage Grotesque Variable, Roboto Variable, system-ui, sans-serif"
    fontSize: "1.5rem"
    fontWeight: 600
    lineHeight: 1.1
    letterSpacing: "-0.02em"
  body:
    fontFamily: "Roboto Variable, system-ui, -apple-system, Segoe UI, sans-serif"
    fontSize: "1rem"
    fontWeight: 400
    lineHeight: 1.55
    fontFeature: "tnum"
  body-large:
    fontFamily: "Roboto Variable, system-ui, -apple-system, Segoe UI, sans-serif"
    fontSize: "1.0625rem"
    fontWeight: 400
    lineHeight: 1.65
    fontFeature: "tnum"
  label:
    fontFamily: "Roboto Variable, system-ui, -apple-system, Segoe UI, sans-serif"
    fontSize: "0.9375rem"
    fontWeight: 600
    letterSpacing: "0.01em"
    fontFeature: "tnum"
  label-small:
    fontFamily: "Roboto Variable, system-ui, -apple-system, Segoe UI, sans-serif"
    fontSize: "0.6875rem"
    fontWeight: 500
    letterSpacing: "0.03em"
    fontFeature: "tnum"
rounded:
  mini: "5px"
  cell: "10px"
  chip: "8px"
  field: "12px"
  card: "16px"
  sheet: "28px"
  stadium: "9999px"
spacing:
  gutter-phone: "16px"
  gutter-tablet: "24px"
  gutter-desktop: "40px"
  page: "72rem"
  prose: "42rem"
  copy: "34rem"
components:
  button-filled:
    backgroundColor: "{colors.leaf-green}"
    textColor: "{colors.on-leaf-green}"
    typography: "{typography.label}"
    rounded: "{rounded.stadium}"
    padding: "0 1.5rem"
    height: "48px"
  button-tonal:
    backgroundColor: "{colors.pear-skin-container}"
    textColor: "{colors.on-pear-skin-container}"
    typography: "{typography.label}"
    rounded: "{rounded.stadium}"
    padding: "0 1.5rem"
    height: "48px"
  play-badge:
    backgroundColor: "{colors.inverse-surface}"
    textColor: "{colors.on-inverse-surface}"
    rounded: "{rounded.stadium}"
    padding: "0.5rem 1.5rem"
    height: "56px"
  month-card:
    backgroundColor: "{colors.surface-container}"
    textColor: "{colors.on-surface}"
    rounded: "{rounded.sheet}"
    padding: "1.25rem 1rem 1rem"
  month-day:
    backgroundColor: "{colors.surface-container-low}"
    rounded: "{rounded.cell}"
  month-day-today:
    backgroundColor: "{colors.russet}"
    textColor: "{colors.on-russet}"
    rounded: "{rounded.stadium}"
  shift-chip:
    backgroundColor: "{colors.member-lake}"
    textColor: "{colors.on-member}"
    rounded: "{rounded.mini}"
    size: "1.35rem"
  legend-chip-selected:
    backgroundColor: "{colors.pear-skin-container}"
    textColor: "{colors.on-pear-skin-container}"
    rounded: "{rounded.chip}"
    height: "40px"
  week-strip:
    backgroundColor: "{colors.surface-container}"
    rounded: "20px"
    padding: "0.5rem"
  sample-row:
    backgroundColor: "{colors.surface-container-lowest}"
    rounded: "{rounded.card}"
    padding: "0.75rem"
  reminder-badge:
    backgroundColor: "{colors.russet-container}"
    textColor: "{colors.on-russet-container}"
    typography: "{typography.label-small}"
    rounded: "6px"
  band:
    backgroundColor: "{colors.band}"
    textColor: "{colors.on-band}"
    padding: "5rem 0"
  callout-brand:
    backgroundColor: "{colors.leaf-green-container}"
    textColor: "{colors.on-leaf-green-container}"
    rounded: "{rounded.card}"
    padding: "1.25rem"
  footer:
    backgroundColor: "{colors.surface-container-low}"
    textColor: "{colors.on-surface-variant}"
    padding: "2.5rem 0 2rem"
---

# Design System: Peary (website)

This is the web layer of Peary's system. The colour roles, the colour rules and the shape language are the
app's, recorded in the repo-root [DESIGN.md](../DESIGN.md) (pear greens on green-tinted neutrals, russet only for
today and reminders, member colours only for people, tonal cards with no outlines). Those rules bind here
unchanged; this file does not restate them. It records only what the website adds: its own faces, the band, the
page layout, the web components and two web-only rules. The source of truth is `landing/src/styles/global.css`
plus the scoped styles in `landing/src/components/` and `landing/src/pages/`.

## Overview

**Creative North Star: "The Family's Month on the Page"**

The site does not describe the app; it draws it. The hero is a real-scale month calendar built in HTML, with
member-coloured shift chips, appointment dots and the russet today mark, and every feature row repeats one week
of that same made-up month above a sample drawn the way the app draws it. The page is the product at work, with
labelled demo data ("Datos de ejemplo"), never a phone mock and never a screenshot.

Around those samples the page is calm and editorial: a wide display face for headlines, generous rows that
alternate copy and sample, one full-bleed leaf-green band for the privacy promise, and a quiet tonal footer. It
follows the system light/dark scheme exactly as the app does, works without JavaScript and loads nothing from
another site.

**Key Characteristics:**
- The app's Material 3 colour roles, same values, both schemes.
- Bricolage Grotesque at 600 for every heading; Roboto with tabular figures for everything else.
- The calendar grid as the recurring motif: the hero month card, then a week strip over every feature sample.
- Tonal depth only: no shadows anywhere on the site.
- One brand-coloured band per page at most, carrying the privacy promise.

## Colors

The app's palette, carried over role for role ([../DESIGN.md](../DESIGN.md)), plus one web-only role: the band.

### Primary
- **Leaf Green** (leaf-green): links, the filled button, list markers in prose, the focus ring, appointment dots
  in the calendar, section headers in samples.
- **Pale Leaf** (leaf-green-container): the brand callout on the legal pages, the highlighted day in a week
  strip, the appointment mark in the agenda, text selection.

### Secondary
- **Pear Skin Container** (pear-skin-container): the tonal button, the selected state of the legend chips, the
  PDF file thumbnail, the 404 badge.

### Tertiary
- **Russet** (russet) and **Russet Container** (russet-container): only on today (the day number in the month
  and the week strip, "Hoy" headings) and on reminders (the reminder badge, today's time badges and notes). The
  app's One Job Rule holds without exception.

### Band
- **Band** (band, dark-band): a whole region in the brand green. Light uses Leaf Green itself; dark uses the
  deep leaf container value so the band stays a dark, low-glare field rather than a bright green slab.
- **On Band** (on-band) for headings and links on it, **On Band Variant** (on-band-variant) for its body copy, a
  pale leaf tint instead of a grey. **Band Container** (band-container) is defined for a nested surface on the
  band and is not yet used.

### Neutral
- **Pear-tinted paper** (surface) and **night-leaf** (dark-surface): the page ground.
- **The container ladder** (surface-container-lowest to surface-container-highest): sample cards sit on
  surface-container, rows inside them on surface-container-lowest, day cells on surface-container-low, the
  notification shade on surface-container-highest. The footer and the legal table of contents use
  surface-container-low.
- **Inverse surface**: the Play badge and the skip link.
- **Outline variant**: 1px dividers between rows inside one card, the legal header's bottom rule, the unselected
  legend chip's stroke.

### People
- **Member lake, orchid, teal** (member-lake, member-orchid, member-teal; dark values alongside): the first
  three member slots of the app, used only for a person's shift chips, avatars and legend dot.

### Named Rules
**The Band Rule.** The band is the only full-bleed colour region, and it carries one message (on the home page,
"Tus datos son tuyos"). Inside it, focus rings switch to on-band so they stay visible.

**The User's Colours Rule.** Shift-type swatches (sol, cielo, noche, menta) are the app's user-picked swatch
values, hard-coded only inside the shift-types sample with their dark variants. They are data, not palette: never
reuse them for anything else.

## Typography

**Display Font:** Bricolage Grotesque Variable (falls back to Roboto Variable, then system-ui)
**Body Font:** Roboto Variable (falls back to system-ui, -apple-system, Segoe UI)

**Character:** The app is Roboto only; the web adds a characterful grotesque for headings so the page has a
voice of its own, while every word inside a drawn sample stays in the app's Roboto. Both faces are self-hosted
through `@fontsource-variable` (weight axis only), imported at the top of the global stylesheet.

### Hierarchy
- **Display** (600, clamp 2.2rem to 4.5rem, 1.02, -0.035em, max 12ch): the hero headline only.
- **Headline** (600, clamp 1.75rem to 2.75rem, 1.1, -0.02em, max 16ch): feature row headings.
- **Headline page** (600, clamp 2rem to 3.25rem): the legal page title, the closing section, the 404 title; the
  band heading runs the same curve up to 3.5rem with -0.03em.
- **Title** (600, 1.5rem): prose section headings; 1.15rem for prose subheadings; the wordmark at 1.35rem.
- **Body** (400, 1rem, 1.55): the page default. Lede and feature copy step up to 1.0625rem in
  on-surface-variant, at most 34rem wide; legal prose is 1.0625rem at 1.65, at most 42rem wide.
- **Label** (600, 0.9375rem, +0.01em): buttons.
- **Label small** (500, 0.6875rem, +0.03em): metadata badges in samples and the reminder badge.

Headings use `text-wrap: balance`, paragraphs `text-wrap: pretty`.

### Named Rules
**The Tabular Everywhere Rule.** `font-variant-numeric: tabular-nums` is set on the body, so every time, date
and day number lines up, in samples and in prose alike.

**The Two Weights Rule, extended.** The app's 400/600 hierarchy holds; 500 appears only on small labels, day
numbers and crossed-out done tasks. Bricolage only ever renders at 600.

## Layout

One centred column, `max-width: 72rem`, with a side gutter that grows with the viewport: 16px on phones, 24px
from 40rem, 40px from 64rem. The gutter is a custom property, so the skip link and every `.wrap` share it.

- **Hero:** stacked on phones (copy, Play badge, then the month card starting above the fold). From 60rem it is
  a two-column grid at **5fr / 7fr**, copy left and the month card right, vertically centred, 4rem gap.
- **Feature rows:** stacked on phones with 3rem vertical padding; from 52rem the same **5fr / 7fr** split with
  4.5rem padding, alternating sides (`7fr / 5fr` with the copy moved second). Samples are capped at 34rem and
  centred in their column.
- **Band:** full bleed, content back inside the page column; 3.5rem vertical padding, 5rem from 52rem, where
  its three promises become three equal columns.
- **Legal pages:** a header capped at 46rem with a bottom rule, an optional two-column table of contents
  (`columns: 2 14rem`) on a tonal panel, then prose capped at 42rem.
- **Footer:** stacked on phones; from 48rem the wordmark and contact sit left, legal links align right, and the
  note spans both.
- **Page frame:** the page is a full-height flex column so the footer always reaches the bottom.
- **Tap targets:** buttons 48px, the Play badge 56px, legend chips 40px, footer and band links 44px.

## Elevation & Depth

Flat and tonal, like the app, but stricter: the website has no shadows at all, not even where the app has a
FAB or a scrolled app bar. Depth is the container ladder only: page on surface, card on surface-container, row
on surface-container-lowest.

### Named Rules
**The No-Shadow Web Rule.** No `box-shadow` anywhere on the site. A sample that needs to sit forward steps up
or down the surface ladder instead.

## Shapes

The app's radius roles carry over: stadium for buttons, the Play badge and day numbers; 28px sheets for the
month card and every sample card; 16px cards for rows inside samples, callouts and the table of contents; 8px for
legend chips. The calendar adds its own small radii: 10px day cells and file thumbnails, 20px for the week strip
and notification bubbles, 5-6px for shift chips and metadata badges. Avatars and the 404 badge are circles.

## Components

### Buttons
Stadium, 48px tall, label type, 1.5rem side padding, a 200ms background transition on the ease-out curve.
- **Filled:** leaf green; the one primary action of a section ("Avísame cuando salga", "Volver al inicio").
- **Hover:** the fill mixes 10% of its on-colour in (`color-mix`), a lightening in light mode and a subtle lift
  in dark.
- **Tonal:** pear skin container, hover mixes 12% of its on-colour. Defined in the global stylesheet to mirror
  the app; no page uses it yet.
- **Focus (all interactive elements):** a 3px leaf-green outline offset 3px.

### Play badge
A text-only stadium on inverse surface, 56px tall: "Próximamente en" in small type over "Google Play" in the
display face. It is a paragraph, not a link, because the app is not listed yet. It never redraws Google's logo
or badge art; at release it is replaced by Google's official badge linking to the listing.

### Month card (signature)
A `figure` on surface-container with 28px corners: a header with the group name, the month title in the display
face and the "Datos de ejemplo" label; the legend; a 7-column table of day cells (surface-container-low, 10px
corners, 2px gaps, 3.75rem tall, 4.25rem from 30rem, 3.6rem from 60rem); a key line; and today's agenda on
surface-container-lowest below it. Shift chips are 1.1rem squares (1.35rem from 30rem) in the member's colour
with the shift letter; appointments are a 6px leaf-green dot; today's number sits in a russet circle. Each chip,
event and today mark carries a visually hidden sentence for screen readers.

Motion: on load, the shift chips settle in week by week (fade up 6px from 0.85 scale, 520ms ease-out, delay
180ms plus 70ms per week). It is the site's single orchestrated moment and is off under reduced motion.

### Legend toggle (CSS only)
The legend's member names are real checkboxes styled as the app's filter chips: 8px corners, 40px tall, a 1px
outline-variant stroke and an outlined dot when off; pear-skin container fill and a dot in the member's colour
when on. Unchecking a person hides that person's chips and agenda rows through `:has()` on the month card, with
no JavaScript. The input covers the whole chip; its focus ring is drawn on the chip.

### Week strip
One week of the hero's month (Monday 7 to Sunday 13, today Thursday 10) on surface-container with 20px corners,
seven cells in a grid with 3px gaps. A cell can carry a member shift chip, a russet-container note ("21:00") or a
leaf-container highlight for the day the sample is about. It sits above each feature sample to tie it back to the
same family and days, and is hidden from assistive tech because the copy says the same thing.

### Samples
Sample cards are 28px sheets on surface-container; rows inside are 16px cards on surface-container-lowest with
12px gap and padding. Task rows show an outlined 22px checkbox, title, metadata badges (surface-container-high,
russet container for today and reminders) and a member avatar. Lists of rows inside one card divide with 1px
outline-variant. The whole sample is one `role="img"` with an `aria-label`.

### Prose and legal layout
Prose at 1.0625rem/1.65 with 1rem between blocks, 2.75rem above section headings, leaf-green list markers, and
600 for emphasis. Callouts are 16px cards on surface-container, or the brand variant on leaf-green container. The
table of contents is a tonal panel on surface-container-low with a body-face heading. The header shows the title,
an optional lede and "Última actualización".

### Footer
Surface-container-low, on-surface-variant text at 0.9375rem: the wordmark at 1.15rem with a 28px logo, the
contact address, the three legal links (on-surface, 44px targets) and a note stating there are no cookies,
analytics or third-party loads.

## Do's and Don'ts

### Do:
- **Do** take every colour role and rule from [../DESIGN.md](../DESIGN.md): russet only for today and reminders,
  member colours only for people, cards filled with no outline.
- **Do** draw the product in HTML with made-up data labelled "Datos de ejemplo", reusing the hero month's family
  and days.
- **Do** set every heading in Bricolage Grotesque at 600 and everything else in Roboto with tabular figures.
- **Do** use the 16/24/40 gutter and the 72rem page, and the 5fr / 7fr split for copy beside a sample.
- **Do** keep interactions working without JavaScript (the legend toggle is the model) and give each a visible
  3px focus ring.
- **Do** self-host every face, image and icon.

### Don't:
- **Don't** load anything from another origin: no web fonts from a CDN, no analytics, no cookies, no embeds, no
  third-party scripts. Outbound links are fine; outbound requests are not.
- **Don't** add a `box-shadow`; step the surface ladder instead.
- **Don't** redraw Google's logo or the Play badge art; the badge stays text-only until the official one can link
  to a live listing.
- **Don't** use a phone mock or screenshot where a drawn sample can show the same thing.
- **Don't** use the band for more than one message per page.
