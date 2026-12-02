---
version: 1
slug: "landing-src"
primary_target: "landing/src"
related_targets: []
---

# Surface: landing (getpeary.com)

Scope: the public website in `landing/`: home (Persuade) and the legal pages `/privacidad`, `/terminos`,
`/eliminar-cuenta`, 404 (Read). Spanish only. Static, works without JS, no third-party requests.

Audience: parents running a household and adults who work shifts (PRODUCT.md), arriving from the Play listing,
a shared link or the owner's CV; plus Play reviewers who need the legal pages fast.
Job: understand in seconds that Peary puts the family's chores, appointments and everyone's work shifts in one
place, trust it with their data, and know it is coming to Google Play.
Action: there is no install yet; the primary action is the "Próximamente en Google Play" badge, the secondary
one is writing to hola@getpeary.com. Legal pages: find the answer, delete the account.
Proof: the product drawn at work in HTML with labelled demo data (a month with shifts, a task list, a
notification), never real family data.
Constraints: the app's world (DESIGN.md) is the identity: pear greens on green-tinted neutrals, russet only for
today and reminders, member colours only for people, tonal surfaces with no outlines on cards.

## Direction contract

THESIS: The family's month, drawn as Peary draws it, is the page. The first viewport shows a real-scale month
calendar where shift chips, appointments and today's mark meet: the one thing no other organiser shows. It
refuses the split hero of headline beside a phone mock with a row of feature cards beneath.

OWN-WORLD: Pear-tinted paper (#F8FAF0) and deep night-leaf (#11140E) grounds; Leaf Green as the brand field of
whole bands, Pale Leaf and Pear Skin tonal containers, russet only on "hoy" and reminders, member colours only on
people's shifts. Bricolage Grotesque display at 600, Roboto body with tabular figures. Stadium buttons, 16px
filled cards with no outline, the calendar grid as the recurring motif.

STORY: The visitor sees their own chaotic week tidied into one month, reads that tasks, shifts, reminders and
files live together, learns their data is theirs, and leaves knowing Peary arrives on Google Play soon and who
to write to.

FIRST VIEWPORT: Phone: wordmark row; headline "Toda la casa, en un mismo calendario" at ~2.4rem; one line of
subcopy; the Play badge; then the month card begins above the fold, its top two weeks visible with member-
coloured shift chips and the russet today ring. Desktop: headline and badge in a left column (5/12), the month
card large on the right (7/12), vertically centred.

FORM: "The month view with shifts", 6th of my 7 ranked structures (dealt lead). seed:2650f4325e352a35
Signature interaction: on the month card, the legend's member names toggle the visibility of that person's
shifts with CSS only (:has on checkboxes), so the page works without JS. Motion grammar: one orchestrated
settle of the shift chips on load (staggered fade-up, 400ms ease-out-expo), disabled under reduced motion.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
