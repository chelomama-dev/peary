# ADR 0011: Each member's last known location, shared per group, sent from the background without a foreground service

- Status: accepted (the owner chose it on 2026-12-11)
- Date: 2026-12-11

## Context

v0.4 brings location to Peary. The owner wants the family to see where each member is on a map, and the position
must keep updating with the app closed, as in other family-locator apps. That is the roadmap's v0.4 step 2 ("the
last known position of each member"); step 1 (places and geofencing) comes later.

Background location on Android is the hardest part of the project:

- Periodic background work (WorkManager) runs every **15 minutes at least**, background location is limited to a
  few fixes an hour, and Doze stretches both while the phone is still and asleep.
- Anything faster needs a foreground service with a **persistent notification**, which the owner doesn't want.
- `ACCESS_BACKGROUND_LOCATION` ("Permitir todo el tiempo") is granted in Settings on Android 11+, and Google Play
  asks for a prominent in-app disclosure, a declaration form and a video before approving it.
- The family's phones are **Xiaomi and Poco**, whose system stops background work on its own unless the user
  exempts the app.
- Location is personal data (GDPR): only what the feature needs, every piece deletable.

The best-known Flutter library for this (`flutter_background_geolocation`) needs a paid licence for Android
release builds; the owner ruled it out for its cost.

## Decision

- **Last position only, no history.** One row per user (latitude, longitude, accuracy, when it was captured),
  overwritten by each update. An update older than the stored one is ignored.
- **It belongs to the user and is shared per group**, as shifts are (ADR 0004): written under `/api/me/location`,
  read from a group only through its `GroupMember` rows with `SharesLocation = true`. Off by default; only the member
  turns it on, per group.
- **Nothing is kept for someone who shares with no group**: the row is deleted when the last `SharesLocation` goes
  (turned off, leaving, removed, group deleted), with the account (ADR 0007), and after **24 hours** without an
  update (a daily sweep, and the reads filter it out anyway). The app shows a position older than an hour as stale.
- **The phone sends it on its own**, with no foreground service: a WorkManager periodic task (15 minutes), plus when
  the app opens, when sharing is turned on, and on "Actualizar ahora". Each send is one one-shot position (never
  continuous GPS) and one `PUT`. `PUT`'s answer says whether the user still shares with any group; if not, the app
  cancels the task.
- **Fresh positions when someone looks**: opening the map asks the API to send a **data-only, high-priority FCM
  message** (`locationRequest`) to members whose position is older than 5 minutes; their phones answer in the
  background with a new `PUT`. At most one per member every 5 minutes, because Android deprioritises silent
  high-priority messages that are overused. FCM is already in place (v0.1).
- **Built with free, common packages** (`workmanager`, `geolocator`), behind the app's own interfaces so iOS or
  another engine can come later.
- **Permissions in steps**, after a disclosure screen in Spanish that says what is shared, with whom, how often and
  how to stop: the foreground permission, then "Permitir todo el tiempo" in Settings, then a "Que funcione en tu
  móvil" step that guides the user to set Peary's battery saver to "Sin restricciones" and turn on autostart
  (Xiaomi/Poco in detail). It opens the settings screens; it doesn't use `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, a
  restricted permission in Play. With only the foreground permission, the app shares while it is open.

## Consequences

Good:

- No persistent notification, no paid SDK, no extra Azure cost: about 14,000 small `PUT`s a month for five people
  fit in the always-on replica and SQL Basic (ADR 0008).
- Data minimisation is built in: one row per user, gone 24 hours after the last update or as soon as sharing stops.
- Opening the map usually shows positions a few seconds old, close to what family-locator apps feel like.

Bad:

- A position can be **15 to 60 minutes old** when nobody is looking, more with the phone still. The owner accepted
  it on 2026-12-11.
- Xiaomi and Poco may still stop the background task if the user skips the battery step; the map then shows them
  stale. It is tried on a family Xiaomi/Poco for a day once Peary is in Azure.
- The background task refreshes the Entra token in another isolate while the app may be doing the same; the app
  must make that safe (one refresh at a time, re-reading the stored session), or the user could be signed out.
- Google Play's background-location review is a separate step before release and may ask for changes.

## Alternatives considered

- **`flutter_background_geolocation`**: motion detection and the best battery handling, but a paid licence for
  release builds. Too expensive for a free family app.
- **A foreground service with a notification**: updates every minute, but the owner doesn't want the notification.
- **`tracelet`** (an open-source clone of the above): too young to trust with this.
- **Only while the app is open**: simplest and no Play review, but it isn't what the owner asked for. It stays as
  the fallback if background work fails on the family's phones.
- **Keeping a short history**: routes and "where was X at 3 pm" aren't needed, and every point kept is more personal
  data to justify.
