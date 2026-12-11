# API contract

The HTTP contract between the backend (`src/Peary.Api`) and the Flutter app (`mobile/`). It changes **before** the
API or the app do, and each side uses only what it describes ([AGENTS.md](../AGENTS.md)).

> **Status: v0.1 in progress.** The table below says which endpoints the API implements. Until one is, the app
> uses its demo repositories (`--dart-define=DEMO=true`) with the examples below. Every change goes in the
> [changelog](#changelog).

| Endpoint | Purpose | Implemented |
|---|---|---|
| `GET /api/me` | The signed-in user, their groups and pending invitations | Yes |
| `PUT /api/me/devices/{installationId}` | Register this phone for push notifications | Yes |
| `DELETE /api/me/devices/{installationId}` | Stop push notifications to this phone (sign out) | Yes |
| `POST /api/groups` | Create a group | Yes |
| `GET /api/groups/{groupId}` | A group and its members | Yes |
| `PATCH /api/groups/{groupId}` | Rename a group or change its time zone (admin) | Yes |
| `PATCH /api/groups/{groupId}/members/{userId}` | Change a member's role (admin) | Yes |
| `DELETE /api/groups/{groupId}/members/{userId}` | Remove a member (admin) or leave the group (yourself) | Yes |
| `GET /api/groups/{groupId}/invitations` | Open invitations of a group (admin) | Yes |
| `POST /api/groups/{groupId}/invitations` | Invite someone by email (admin) | Yes |
| `DELETE /api/groups/{groupId}/invitations/{invitationId}` | Cancel an invitation (admin) | Yes |
| `POST /api/invitations/{invitationId}/accept` | Join the group you were invited to | Yes |
| `POST /api/invitations/{invitationId}/decline` | Turn an invitation down | Yes |
| `GET /api/groups/{groupId}/errands` | A group's errands, filtered | Yes |
| `POST /api/groups/{groupId}/errands` | Create an errand | Yes |
| `GET /api/groups/{groupId}/errands/{errandId}` | One errand | Yes |
| `PATCH /api/groups/{groupId}/errands/{errandId}` | Change an errand | Yes |
| `DELETE /api/groups/{groupId}/errands/{errandId}` | Delete an errand | Yes |
| `GET /api/groups/{groupId}/errands/{errandId}/attachments` | An errand's attachments | Yes |
| `POST /api/groups/{groupId}/errands/{errandId}/attachments` | Add a photo or PDF to an errand | Yes |
| `GET /api/groups/{groupId}/errands/{errandId}/attachments/{attachmentId}/content` | Download an attachment | Yes |
| `DELETE /api/groups/{groupId}/errands/{errandId}/attachments/{attachmentId}` | Delete an attachment | Yes |
| `POST /api/groups/{groupId}/errands/{errandId}/complete` | Mark an errand done (and schedule the next one) | Yes |
| `POST /api/groups/{groupId}/errands/{errandId}/reopen` | Undo a completion | Yes |
| **v0.2: calendar** | | |
| `GET /api/me/shift-types` | My shift types | Yes |
| `POST /api/me/shift-types` | Create a shift type | Yes |
| `PATCH /api/me/shift-types/{shiftTypeId}` | Change a shift type | Yes |
| `DELETE /api/me/shift-types/{shiftTypeId}` | Delete a shift type and its shifts | Yes |
| `GET /api/me/shifts` | My shifts in a range of dates | Yes |
| `PUT /api/me/shifts` | Paint or clear my shifts on some days | Yes |
| `PATCH /api/groups/{groupId}/membership` | My settings in a group (share my shifts) | Yes |
| `GET /api/groups/{groupId}/shifts` | The shifts of the members who share them | Yes |
| **v0.4: location** | | |
| `PUT /api/me/location` | Send my current position | Yes |
| `DELETE /api/me/location` | Delete my position | Yes |
| `GET /api/groups/{groupId}/locations` | The last position of the members who share it | Yes |
| `POST /api/groups/{groupId}/locations/refresh` | Ask the members' phones for a fresh position | Yes |
| `GET /api/maps/tiles/{z}/{x}/{y}` | A map tile (Azure Maps, through the API) | Yes |
| `GET /api/maps/attribution` | The copyright text the map must show | Yes |

The calendar (v0.2) shows the errands of a month (`from`, `to` and `status=all`) with the shifts, and adds
`sharesShifts` to the members of a group. Tasks (`/tasks`) and appointments (`/events`) were replaced by errands on
2026-12-10 ([ADR 0010](adr/0010-tasks-and-appointments-become-errands.md)).

Location (v0.4) shows each member's last position on a map, per group, only while they share it there
([ADR 0011](adr/0011-last-known-location-shared-per-group.md)); the map tiles come from Azure Maps through the API
([ADR 0012](adr/0012-azure-maps-tiles-through-the-api.md)).

## Conventions

- **Base URL**: local `http://localhost:5080` (`http://10.0.2.2:5080` from the Android emulator). All paths start
  with `/api`.
- **JSON** in camelCase. Fields marked *nullable* can be `null`; all other fields are always present. Unknown
  fields must be ignored by the app, so adding a field is never a breaking change.
- **IDs** are UUIDs as strings. Don't parse them.
- **Users are identified by `userId`**, the same in every group they belong to.
- **Timestamps** are UTC ISO 8601 (`"2026-11-25T17:46:00Z"`). **Dates** with no time are `"2026-11-28"` and
  **times of day** are `"17:30"`; both are in the **group's time zone** (`timeZone`, an IANA name such as
  `"Europe/Madrid"`), because "the dentist on Friday at 17:30" means the same for every member.
- **PATCH** sends only the fields that change. To clear a nullable field, send it as `null`.
- **Auth**: none in local development. In Azure, every request needs `Authorization: Bearer <token>`: an Entra
  External ID access token with the scope `api://<API client id>/access_as_user`
  ([ADR 0001](adr/0001-authentication-with-entra-external-id.md)). Without a valid token the API answers `401`.
  Health checks are the only anonymous endpoints.
- **Groups** ([ADR 0002](adr/0002-groups-are-the-tenants.md)): any `/api/groups/{groupId}/...` endpoint answers
  `404` if the group doesn't exist **or the caller isn't a member**. Endpoints marked *admin* answer `403` to a
  member who isn't an admin.
- **Errors** use ProblemDetails (RFC 9457), `Content-Type: application/problem+json`:

  ```json
  {
    "type": "https://tools.ietf.org/html/rfc9110#section-15.5.5",
    "title": "Not Found",
    "status": 404,
    "detail": "Errand 3f2c… was not found."
  }
  ```

  Validation errors (`400`) add an `errors` object: field name → list of messages. Business rule errors (`409`)
  have a `detail` written to be shown to the user, **in Spanish**. The app shows `detail` if it is there,
  otherwise a generic Spanish message.

## Me

### Get the signed-in user

`GET /api/me`

Creates the user on their first call and refreshes the copy of their name and email from the token on every call.
The app calls it right after signing in and when it comes back to the foreground.

`401` if the account was deleted (see "Delete my account"): the app signs out.

`200 OK`

```json
{
  "userId": "6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c",
  "name": "Roberto",
  "email": "roberto@example.com",
  "groups": [
    {
      "groupId": "0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e",
      "name": "Casa",
      "role": "admin",
      "memberCount": 4,
      "sharesLocation": false
    }
  ],
  "invitations": [
    {
      "invitationId": "9e8d7c6b-5a4f-4e3d-2c1b-0a9f8e7d6c5b",
      "group": { "groupId": "1d2e3f4a-5b6c-4d7e-8f9a-0b1c2d3e4f5a", "name": "Piso de la abuela" },
      "invitedBy": "Lucía",
      "expiresAt": "2026-12-02T10:00:00Z"
    }
  ]
}
```

- `name`: *nullable* if the token has none.
- `email`: *nullable*, `null` only if the token had no `email` claim (the tenant always issues it, so the app
  shouldn't see it in practice).
- `role`: `admin` or `member`.
- `groups[].sharesLocation` (v0.4): whether the user shares their location with that group. The app keeps its
  background location task only while at least one is `true`.
- `invitations[].invitedBy`: *nullable*, the inviter's name, `null` if their token had none (the app then shows
  "Alguien").
- `groups` is ordered by name; `invitations` lists only open (not expired) invitations sent to the user's email,
  newest first, leaving out groups the user already belongs to.

### Register this phone for push notifications

`PUT /api/me/devices/{installationId}`

`installationId` is a UUID the app generates once per installation and keeps. Calling it again replaces `pushToken`
(FCM can change it). If another user had registered the same `installationId` (someone else signed in on that
phone before), the registration moves to the caller.

```json
{ "platform": "android", "pushToken": "firebase-installation-id" }
```

`pushToken` is the **Firebase Installation ID** (FID) that FCM gives the app when it registers, not the deprecated
FCM registration token. The API treats it as opaque text. It isn't the same as `installationId`, which is Peary's.

`204 No Content`.

### Stop push notifications to this phone

`DELETE /api/me/devices/{installationId}`

Called when signing out. `204 No Content`, also if it didn't exist or belongs to another user (then nothing
changes).

### Delete my account

`DELETE /api/me`

Deletes the caller's account for good ([ADR 0007](adr/0007-account-deletion.md)). `204 No Content`, also if it was
already deleted.

- **Deleted**: the user (name, email), their shift types and shifts, their position, their phones (devices), their memberships and
  settings in every group, and every group where they were the only member, with all its errands, invitations
  and attachments.
- **Kept without author**: in groups shared with others, the errands and attachments they created stay, and they
  become `null` wherever they appeared as author (`createdBy`, `completedBy`, `uploadedBy`, `invitedBy`). As when
  leaving a group, the errands assigned to them become for everyone.
- **Admins**: if they were the last admin of a group with other members, the member who has been in the group the
  longest becomes admin (on a tie, the lowest `userId`).
- **Sign-in account**: their Entra External ID account is deleted within minutes and can't be restored.

The access token stays valid until it expires. So right after a `2xx` or a `404` the app signs out **locally** and
makes no further call with that token (not even `DELETE /api/me/devices/{installationId}`: the device is already
gone).

A deleted account can't come back: until its sign-in account is gone and two more days have passed (longer than any
access token lives), the API keeps its `oid`, and nothing else, and every call that would create the user again
(`GET /api/me` and the other endpoints that need the user's row) answers `401` with ProblemDetails. Once the sign-in
account is gone, a new sign-up with the same email is a new account, with a new `oid`. Without the Graph
configuration the sign-in account is never deleted, so that email stays refused: the Graph app registration is
required before going live.

### Shift types (v0.2)

Work shifts belong to the user, not to a group, and each group sees them only if the user shares them there
([ADR 0004](adr/0004-shifts-belong-to-the-user.md)). Their dates and times are the worker's **local wall time**,
with no time zone.

```json
{
  "shiftTypeId": "2b3c4d5e-6f7a-4b8c-9d0e-1f2a3b4c5d6e",
  "name": "Mañana",
  "code": "M",
  "color": "#F4A261",
  "startTime": "07:00",
  "endTime": "15:00"
}
```

| Field | Rules |
|---|---|
| `name` | 1 to 30 characters, unique among the user's types (ignoring case) |
| `code` | 1 to 3 characters, shown in the day cell of the calendar |
| `color` | `#RRGGBB` |
| `startTime`, `endTime` | *nullable*, both or neither. Neither is a type with no hours ("Libre", "Vacaciones"). An `endTime` earlier than or equal to `startTime` ends the next day ("Noche", 23:00 to 07:00) |

A user has at most 20 types (`409` on the 21st).

- `GET /api/me/shift-types` → `200 OK` with `{ "items": [ shiftType, ... ] }`, ordered by `name`.
- `POST /api/me/shift-types` with every field but `shiftTypeId` → `201 Created` with the type and a `Location`
  header.
- `PATCH /api/me/shift-types/{shiftTypeId}` with any of the fields → `200 OK` with the type. `name`, `code` and
  `color` aren't nullable (`null` means "not sent"); to remove the hours, send both times as `null`. The days
  already painted with it change with it.
- `DELETE /api/me/shift-types/{shiftTypeId}` → `204 No Content`. **It also deletes every shift of that type**:
  the app asks before.

A type of another user answers `404`, like one that doesn't exist.

### My shifts (v0.2)

A day has at most one shift.

`GET /api/me/shifts?from=2026-12-01&to=2026-12-31`

`from` and `to` are required dates, both included, with at most 366 days between them (`400` otherwise).
`200 OK`, ordered by `date`, only the days that have a shift:

```json
{
  "items": [
    { "date": "2026-12-01", "shiftTypeId": "2b3c4d5e-6f7a-4b8c-9d0e-1f2a3b4c5d6e" },
    { "date": "2026-12-02", "shiftTypeId": "2b3c4d5e-6f7a-4b8c-9d0e-1f2a3b4c5d6e" }
  ]
}
```

`PUT /api/me/shifts`: the paint mode. Sets the shift of each day sent; `null` clears it. Days not sent don't
change.

```json
{
  "days": [
    { "date": "2026-12-03", "shiftTypeId": "2b3c4d5e-6f7a-4b8c-9d0e-1f2a3b4c5d6e" },
    { "date": "2026-12-04", "shiftTypeId": null }
  ]
}
```

1 to 366 days per request, each date once, between `2000-01-01` and `2100-12-31`. All or nothing: if a
`shiftTypeId` isn't one of the caller's types, nothing changes and it's a `400` on that day. `204 No Content`.

### My location (v0.4)

The user's **last position**, one per user and overwritten each time: no history is kept
([ADR 0011](adr/0011-last-known-location-shared-per-group.md)). It is stored only while the user shares their
location with at least one group (`sharesLocation`).

`PUT /api/me/location`

```json
{
  "latitude": 40.4168,
  "longitude": -3.7038,
  "accuracy": 18.5,
  "capturedAt": "2026-12-11T17:46:00Z"
}
```

| Field | Rules |
|---|---|
| `latitude` | -90 to 90 |
| `longitude` | -180 to 180 |
| `accuracy` | metres, 0 to 100,000 (the radius the phone reports) |
| `capturedAt` | UTC, when the phone got the fix; at most 5 minutes in the future (clock skew) |

`200 OK`:

```json
{ "sharing": true }
```

- `sharing: false` means the user shares with no group: **nothing was stored**, and the app cancels its background
  task. That way a phone learns it should stop even when sharing was turned off from another phone or the user
  was removed from the group.
- A `capturedAt` earlier than the stored one is ignored (a late background run never overwrites a newer fix); still
  `200` with `sharing`.
- `400` on any field out of range, missing, or a `capturedAt` too far in the future.

The app sends it from a background task about every 15 minutes (Android may stretch it), when the app opens, when
sharing is turned on, and when it gets a `locationRequest` push.

`DELETE /api/me/location` → `204 No Content`, also if there was none. The app calls it when signing out.

The position is also deleted, with no call, when the user stops sharing with their last group (by turning it off,
leaving, being removed or the group being deleted), when their account is deleted, and when it hasn't been updated
for **24 hours**.

## Groups

### The group object

```json
{
  "groupId": "0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e",
  "name": "Casa",
  "timeZone": "Europe/Madrid",
  "myRole": "admin",
  "members": [
    {
      "userId": "6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c",
      "name": "Roberto",
      "email": "roberto@example.com",
      "role": "admin",
      "sharesShifts": false,
      "sharesLocation": true,
      "joinedAt": "2026-11-25T17:46:00Z"
    },
    {
      "userId": "7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d",
      "name": "Lucía",
      "email": "lucia@example.com",
      "role": "member",
      "sharesShifts": true,
      "sharesLocation": true,
      "joinedAt": "2026-11-26T09:12:00Z"
    }
  ],
  "createdAt": "2026-11-25T17:46:00Z"
}
```

- `name`: 1 to 60 characters. `members[].name` and `members[].email`: *nullable* (as in `GET /api/me`). Members
  are ordered by `joinedAt`.
- `members[].sharesShifts` (v0.2): whether that member shares their work shifts with this group. `false` by
  default; only the member changes it ([ADR 0004](adr/0004-shifts-belong-to-the-user.md)).
- `members[].sharesLocation` (v0.4): whether that member shares their location with this group. `false` by default;
  only the member changes it ([ADR 0011](adr/0011-last-known-location-shared-per-group.md)).

### Create a group

`POST /api/groups`

```json
{ "name": "Casa", "timeZone": "Europe/Madrid" }
```

The caller becomes its first admin. `timeZone` must be a valid IANA name; the app sends the phone's.
`201 Created` with the group object and a `Location` header.

### Get a group

`GET /api/groups/{groupId}` → `200 OK` with the group object.

### Change a group (admin)

`PATCH /api/groups/{groupId}` with any of `name`, `timeZone` → `200 OK` with the group object. Neither field is
nullable, so `null` means "not sent".

### Change a member's role (admin)

`PATCH /api/groups/{groupId}/members/{userId}`

```json
{ "role": "member" }
```

`200 OK` with the group object. `409` if it would leave the group with no admin.

### Remove a member, or leave

`DELETE /api/groups/{groupId}/members/{userId}`

An admin can remove anyone; any member can remove themselves (leave). `204 No Content`.

- `409` if the caller is the last admin and other members remain: they must make someone else admin first.
- If the last member leaves, the group and all its data are deleted.
- Errands assigned to the person who leaves become for everyone. Their shifts and their location stop being shared
  with the group (and their position is deleted if it was their last group sharing it).

### My settings in a group (v0.2)

`PATCH /api/groups/{groupId}/membership`

The caller's own settings in the group; any member can change theirs, nobody can change anyone else's.

```json
{ "sharesShifts": true, "sharesLocation": true }
```

`200 OK` with the group object. Neither field is nullable: `null` means "not sent". Turning `sharesLocation` off
in the user's last group that had it on deletes their position.

### The group's shifts (v0.2)

`GET /api/groups/{groupId}/shifts?from=2026-12-01&to=2026-12-31`

The shifts of the members who share them with this group (`sharesShifts`), the caller included if they do.
`from` and `to` as in `GET /api/me/shifts`. `200 OK`, members in the order of the group object, with only the
types they use in the range:

```json
{
  "members": [
    {
      "userId": "7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d",
      "name": "Lucía",
      "shiftTypes": [
        {
          "shiftTypeId": "3c4d5e6f-7a8b-4c9d-0e1f-2a3b4c5d6e7f",
          "name": "Noche",
          "code": "N",
          "color": "#264653",
          "startTime": "23:00",
          "endTime": "07:00"
        }
      ],
      "days": [
        { "date": "2026-12-01", "shiftTypeId": "3c4d5e6f-7a8b-4c9d-0e1f-2a3b4c5d6e7f" }
      ]
    }
  ]
}
```

`name` is *nullable*, as in the group object. A member who shares but has no shifts in the range comes with empty
lists.

### The group's locations (v0.4)

`GET /api/groups/{groupId}/locations`

The last position of the members who share their location with this group (`sharesLocation`) and have one from
the last 24 hours, the caller included if they do. Members in the order of the group object. `200 OK`:

```json
{
  "members": [
    {
      "userId": "6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c",
      "name": "Roberto",
      "latitude": 40.4168,
      "longitude": -3.7038,
      "accuracy": 18.5,
      "capturedAt": "2026-12-11T17:46:00Z"
    },
    {
      "userId": "7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d",
      "name": "Lucía",
      "latitude": 40.4531,
      "longitude": -3.6883,
      "accuracy": 65,
      "capturedAt": "2026-12-11T17:21:00Z"
    }
  ]
}
```

`name` is *nullable*, as in the group object. The app shows how old each position is ("hace 12 min") and greys out
those older than an hour.

### Ask for fresh locations (v0.4)

`POST /api/groups/{groupId}/locations/refresh`

The app calls it when the map opens and from "Actualizar ahora". The API sends a `locationRequest` push (data only,
nothing shown) to the phones of the members who share their location with this group and whose position is
missing or older than **5 minutes**, the caller excluded. Each member gets **at most one every 5 minutes**, whoever
asks. `202 Accepted` with no body; the app reads `/locations` again a few seconds later.

## Maps (v0.4)

The map tiles come from Azure Maps (Render v2, `microsoft.base.road`, labels in Spanish) through the API, so no Azure credential
reaches the app ([ADR 0012](adr/0012-azure-maps-tiles-through-the-api.md)). Both endpoints need a user who belongs
to at least one group (`403` otherwise) and are rate limited per user (`429` with `Retry-After` when exceeded).

`GET /api/maps/tiles/{z}/{x}/{y}` → `200 OK`, `image/png`, a 256 px tile in the usual web map (XYZ) scheme, `z`
from 0 to 20. `Cache-Control: private, max-age=604800`: the app may keep tiles for a week. `400` out of range,
`503` if Azure Maps isn't configured or doesn't answer.

`GET /api/maps/attribution?zoom=12&bounds=-3.80,40.35,-3.60,40.50` (`bounds`: west, south, east, north) →
`200 OK`:

```json
{ "copyrights": ["© 2026 TomTom", "© 2026 Microsoft Corporation"] }
```

The map shows them joined, in a corner, as Azure Maps requires. The examples are made up: the real text comes from
Azure Maps.

## Invitations

### The invitation object (as the group's admins see it)

```json
{
  "invitationId": "9e8d7c6b-5a4f-4e3d-2c1b-0a9f8e7d6c5b",
  "email": "lucia@example.com",
  "invitedBy": "Roberto",
  "createdAt": "2026-11-25T18:00:00Z",
  "expiresAt": "2026-12-02T18:00:00Z"
}
```

`invitedBy` is *nullable*, as in `GET /api/me`.

### List open invitations (admin)

`GET /api/groups/{groupId}/invitations` → `200 OK` with `{ "items": [ invitation, ... ] }`, newest first.

### Invite someone (admin)

`POST /api/groups/{groupId}/invitations`

```json
{ "email": "lucia@example.com" }
```

`201 Created` with the invitation. The address is trimmed and lowercased. If there's already an open invitation for
it, that one is renewed (7 more days) and returned with `200 OK`. An expired one is replaced by a new
one (`201`). `409` if that address already belongs to a member. No email is sent ([ADR 0002](adr/0002-groups-are-the-tenants.md)).

### Cancel an invitation (admin)

`DELETE /api/groups/{groupId}/invitations/{invitationId}` → `204 No Content`.

### Accept or decline an invitation

`POST /api/invitations/{invitationId}/accept` → `200 OK` with the group object.

`POST /api/invitations/{invitationId}/decline` → `204 No Content`.

Both answer `404` if the invitation doesn't exist, has expired, was cancelled, or wasn't sent to the caller's
email. Accepted, declined and cancelled invitations are deleted, not kept with a status: nothing is stored that
the feature doesn't need.

## Errands

An errand ("recado" in the app) is anything someone in the group has to do or attend on a day: a purchase, the
dentist, the car's MOT, a birthday ([ADR 0010](adr/0010-tasks-and-appointments-become-errands.md)). Errands replace
the tasks of v0.1 and the appointments of v0.2. They belong to the group ([ADR 0002](adr/0002-groups-are-the-tenants.md))
and use its time zone.

### The errand object

```json
{
  "errandId": "4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d",
  "title": "Dentista de Pablo",
  "category": "health",
  "notes": "Llevar la tarjeta sanitaria",
  "assignee": { "userId": "7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d", "name": "Lucía" },
  "date": "2026-11-28",
  "startTime": "17:30",
  "endTime": "18:00",
  "location": "Clínica Dental Sonrisas",
  "recurrence": "none",
  "reminder": "hour1",
  "attachmentCount": 2,
  "status": "open",
  "completedAt": null,
  "completedBy": null,
  "createdBy": { "userId": "6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c", "name": "Roberto" },
  "createdAt": "2026-11-25T18:10:00Z",
  "updatedAt": "2026-11-25T18:10:00Z"
}
```

| Field | Rules |
|---|---|
| `title` | 1 to 200 characters |
| `category` | `shopping`, `health`, `vehicle`, `home`, `paperwork`, `event`, `pickup` or `other` (below) |
| `notes` | *nullable*, up to 2000 characters |
| `assignee` | *nullable*: `null` means it's for everyone in the group. Must be a member of the group |
| `date` | Required. Between `2000-01-01` and `2100-12-31` |
| `startTime` | *nullable*: without it, the errand is for the whole day |
| `endTime` | *nullable*: only with `startTime`, and later than it on the same day |
| `location` | *nullable*, up to 200 characters of free text (no coordinates) |
| `recurrence` | `none`, `daily`, `weekly`, `monthly` or `yearly` |
| `reminder` | `none`, `atStart`, `minutes30`, `hour1`, `hours2` or `dayBefore`. A whole-day errand only takes `none` or `dayBefore` |
| `status` | `open` or `done` |
| `attachmentCount` | How many attachments it has. Read only |
| `completedAt`, `completedBy` | *nullable*, set when `status` is `done` |

The categories, as the app shows them:

| `category` | In the app | Examples |
|---|---|---|
| `shopping` | 🛒 Compra | Supermercado, ropa, farmacia |
| `health` | 🩺 Salud | Dentista, médico, vacunas |
| `vehicle` | 🚗 Vehículo | Taller, ITV, gasolina |
| `home` | 🏠 Hogar | Reparaciones, recoger paquetes |
| `paperwork` | 📋 Gestión | Banco, papeleo, trámites |
| `event` | 🎉 Evento | Cumpleaños, celebraciones, reuniones |
| `pickup` | 📦 Recogida / Entrega | Correos, devoluciones, recoger pedidos |
| `other` | 🎯 Otros | Cualquier cosa que no encaje |

When the reminder rings, in the group's time zone: `atStart` at `startTime`; `minutes30`, `hour1` and `hours2` that
long before it; `dayBefore` 24 hours before `startTime`, or **at 20:00 the day before** for a whole-day errand.

`assignee`, `completedBy` and `createdBy` are `{ userId, name }`, with `name` *nullable*. A user who left the group
keeps their name here. `createdBy` and `completedBy` are *nullable*: `null` when their author deleted their account
(the app shows "Cuenta eliminada").

### List errands

`GET /api/groups/{groupId}/errands`

| Query parameter | Values | Default |
|---|---|---|
| `status` | `open`, `done`, `all` | `open` |
| `assignee` | `me` (assigned to me or to everyone), `everyone`, or a `userId` | all |
| `category` | one of the categories | all |
| `from`, `to` | dates, both included: only errands whose `date` is in the range. Either can go alone; with both, at most 366 days apart | no limit |
| `cursor` | the `nextCursor` of the previous page | first page |
| `limit` | 1 to 100 | 50 |

Open errands come by `date` (the earliest first, overdue included); on the same date, whole-day errands come before
the ones with a time, then by `startTime`, and ties go by `createdAt`. Done errands come by `completedAt`, newest
first. With `status=all` (what the calendar uses, with `from` and `to`), every errand comes in the order of open
errands.

`200 OK`

```json
{
  "items": [ errand, ... ],
  "nextCursor": "opaque-string-or-null"
}
```

`nextCursor` is *nullable*: `null` when there are no more pages. It's opaque: don't parse it.

### Create an errand

`POST /api/groups/{groupId}/errands`

```json
{
  "title": "Pasar la ITV",
  "category": "vehicle",
  "notes": null,
  "assigneeId": "7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d",
  "date": "2026-12-15",
  "startTime": "09:00",
  "endTime": null,
  "location": "ITV Getafe",
  "recurrence": "none",
  "reminder": "dayBefore"
}
```

`title` and `date` are required; `category` defaults to `other`, `recurrence` and `reminder` to `none`, and the rest
to `null`. `201 Created` with the errand and a `Location` header. If it's assigned to someone else, they get a push
notification.

### Get, change or delete an errand

- `GET /api/groups/{groupId}/errands/{errandId}` → `200 OK` with the errand.
- `PATCH /api/groups/{groupId}/errands/{errandId}` with any of the fields of *create* → `200 OK` with the errand.
  `null` clears a nullable field; for `title`, `category`, `date`, `recurrence` and `reminder`, which aren't
  nullable, it means "not sent". The rules of *create* apply to the result: clearing `startTime` while the errand
  keeps an `endTime` is a `400` on `endTime`, and so is a timed reminder left on a whole-day errand (`400` on
  `reminder`); nothing is cleared for you. Changing `assigneeId` to someone else notifies them. A done errand can't
  be changed (`409`): reopen it first.
- `DELETE /api/groups/{groupId}/errands/{errandId}` → `204 No Content`.

Any member can create, change, complete or delete any errand of the group.

### Complete an errand

`POST /api/groups/{groupId}/errands/{errandId}/complete`

Marks it `done` by the caller. If it repeats, a new open errand is created with the same fields (including
`createdBy`) and the next `date` (a day, a week, a month or a year later; a monthly errand on the 31st falls on the
last day of shorter months, and a yearly one on 29 February on the 28th of other years). If that date is already
past in the group's time zone (it was completed late), it keeps moving one period at a time until it's today or
later, so the new errand is never overdue when it's created.

`200 OK`

```json
{
  "completed": errand,
  "next": errand
}
```

`next` is *nullable*: `null` if the errand doesn't repeat. Completing an errand that is already done is `409`.
Completing it again after reopening it doesn't create a second next errand: `next` is the one the first completion
created (`null` if that one was deleted). If its `date` or `recurrence` changed after the reopen, the series changed:
completing it creates a fresh next errand (or none, if it no longer repeats). If two members complete it at the same
time, one gets `200` and the other `409`.

### Reopen an errand

`POST /api/groups/{groupId}/errands/{errandId}/reopen` → `200 OK` with the errand, back to `open`. It doesn't delete
the `next` errand a completion created. Reopening an errand that is already open is `409`, like completing one that
is already done.

## Attachments

Photos and PDFs of an errand ([ADR 0006](adr/0006-attachments-go-through-the-api.md)), under
`/api/groups/{groupId}/errands/{errandId}/attachments`. Any member adds, sees and deletes them, also on a done errand.
An errand of another group, or an attachment of another errand, answers `404`.

```json
{
  "attachmentId": "8c9d0e1f-2a3b-4c5d-8e6f-7a8b9c0d1e2f",
  "fileName": "volante-dentista.pdf",
  "contentType": "application/pdf",
  "sizeBytes": 245760,
  "uploadedBy": { "userId": "6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c", "name": "Roberto" },
  "uploadedAt": "2026-12-01T18:10:00Z"
}
```

| Field | Rules |
|---|---|
| `fileName` | 1 to 200 characters. Only what comes after the last `/` or `\` of the name sent, without control or text direction characters, and cut at 200 keeping its extension and whole characters; `adjunto` plus the type's extension if nothing but dots is left |
| `contentType` | `image/jpeg`, `image/png`, `image/webp` or `application/pdf`, from the file's content |
| `sizeBytes` | 1 to 10485760 (10 MB) |
| `uploadedBy` | *nullable*, as `createdBy` in errands: kept if they leave the group, `null` if they deleted their account |

- `GET .../attachments` → `200 OK` with `{ "items": [ attachment, ... ] }`, oldest first. Not paged.
- `POST .../attachments` as `multipart/form-data`, with exactly one file in the field `file` → `201 Created` with the
  attachment and a `Location` header pointing to its content. `400` on `file` if it is missing, empty or not one of
  the four types; `413` if it is over 10 MB; `409` if the errand already has 10.
- `GET .../attachments/{attachmentId}/content` → `200 OK` with the bytes, its `Content-Type`, `Content-Disposition:
  attachment` with the file's name, `X-Content-Type-Options: nosniff` and `Cache-Control: private, no-store`.
- `DELETE .../attachments/{attachmentId}` → `204 No Content`.

Attachments can't be changed. They are deleted with their errand or group, and adding or deleting one doesn't change
the errand's `updatedAt`. Completing a repeating errand doesn't copy them to the next one. The app sends photos already
shrunk and **without metadata** (no GPS); the API stores the file as it comes.

## Push notifications

Sent with FCM to every registered device of the recipients. The `data` payload lets the app open the right screen:

| When | Who gets it | `data` |
|---|---|---|
| An errand is assigned to you by someone else | the assignee | `{ "type": "errandAssigned", "groupId": "…", "errandId": "…" }` |
| An errand's reminder time arrives | the assignee, or every member if it's for everyone | `{ "type": "errandReminder", "groupId": "…", "errandId": "…" }` |
| A member opens the map (v0.4) | the members asked for a fresh position | `{ "type": "locationRequest" }` |

The title and body come already written in Spanish. For `errandAssigned`, the title is the group's name and the body
"Lucía te ha asignado: Recoger la secadora" ("Alguien te ha asignado: …" if the name is `null`).

For `errandReminder` the title is the group's name too, and the body says what and when, in the group's time zone:
"Dentista de Pablo, hoy a las 17:30" ("mañana a las 17:30", or "el 28/11 a las 17:30" on any other day, also a late
one that rings after midnight). For a whole-day errand: "Cumpleaños de la abuela, mañana".

Reminders ([ADR 0005](adr/0005-reminders-with-service-bus-scheduled-messages.md)):

- Recipients are the ones at the time it is sent, members of the group only, whoever set the reminder.
- A done or deleted errand sends none. Reopening an errand sends it if its time is still to come.
- A reminder whose time has already passed when it is saved isn't sent. Changing the date, the times or the reminder
  moves it; moved to a later time, it is sent again.
- It can be a minute or two late. If it would be more than an hour late, it isn't sent. Very rarely it may arrive twice.

Every push uses the Android channel `peary_default`, which the app creates. `locationRequest` is the exception: it is
**data only** (no title, no body, nothing shown), high priority, and the app answers it in the background with
`PUT /api/me/location`.

Completing an errand that repeats, or reopening one, assigns nobody: the next errand keeps its assignee and sends no
`errandAssigned`. Sending is best effort: a push that fails never fails the request that caused it.

## Changelog

- 2026-11-25: first draft for v0.1: me, devices, groups, members, invitations and tasks.
- 2026-11-25: `invitedBy` is nullable; whole-day tasks sort before timed ones on the same date; reopening an open
  task is `409` (questions from the app's first PR).
- 2026-11-28: `email` of the user and of members is nullable; order and filtering of `/me` invitations; re-inviting
  after expiry is `201`; answered invitations are deleted; devices move between users; `null` in the group PATCH
  (questions from the backend's first PR).
- 2026-11-28: completing a recurring task late skips past dates; completing again after reopening reuses the
  first next task; `null` in the task PATCH; `dueDate` range (questions from the tasks PR).
- 2026-11-28: changing `dueDate` or `recurrence` after a reopen starts a fresh series (from the tasks PR's review).
- 2026-11-29: v0.2 calendar draft: shift types and shifts under `/api/me` ([ADR 0004](adr/0004-shifts-belong-to-the-user.md)),
  `sharesShifts` per membership, the group's shifts, events (appointments) with their reminder push, and `from`,
  `to` and `status=all` in the task list. Not implemented yet.
- 2026-11-29: calendar endpoints implemented, with these readings (from the calendar API PR): a repeated shift-type
  name is a `400` on `name`; `from` after `to` is a `400` on `to` (also `endDate` before `startDate`); when only
  one of a pair of times is sent, the `400` goes on the missing one; a painted day must send `shiftTypeId`, and
  only an explicit `null` clears it (a missing one is a `400`); colours come back in upper case; event
  participants are ordered by name, then `userId`; the order of `shiftTypes[]` in the group's shifts isn't
  guaranteed; `PATCH /membership` with nothing to change answers `200`. **No reminder push is sent yet**, for
  tasks or events: it comes with v0.1's push notifications.
- 2026-11-30: `pushToken` carries the Firebase Installation ID, as FCM deprecates registration tokens (checked
  2026-11-30; same name and format, and no phone had registered yet); the title and body of `taskAssigned`, and
  that completing or reopening a task doesn't send it (questions from the push PRs).
- 2026-12-01: the title and body of the reminders, and when they are and aren't sent
  ([ADR 0005](adr/0005-reminders-with-service-bus-scheduled-messages.md)); the Android channel `peary_default`,
  already in use. Not implemented yet.
- 2026-12-01: attachments on tasks ([ADR 0006](adr/0006-attachments-go-through-the-api.md)) and `attachmentCount` in
  the task. Not implemented yet.
- 2026-12-02: reminders and attachments implemented (from their PRs and reviews): a reminder says "el dd/MM" for
  any day but today and tomorrow; attachment names lose text direction characters, are cut on whole characters,
  and a name of only dots becomes `adjunto` plus the extension.
- 2026-12-02: `DELETE /api/me`, and `createdBy` (tasks, events) and `uploadedBy` (attachments) become nullable for
  deleted accounts ([ADR 0007](adr/0007-account-deletion.md)). Not implemented yet.
- 2026-12-10: a deleted account's token can't create the user again: `401` until two days after its sign-in account
  is gone ([ADR 0007](adr/0007-account-deletion.md)). Not implemented yet.
- 2026-12-10: tasks and appointments are replaced by **errands** ([ADR 0010](adr/0010-tasks-and-appointments-become-errands.md)):
  `/tasks` and `/events` are removed, attachments move under `/errands`, and the pushes become `errandAssigned` and
  `errandReminder`. Not implemented yet.
- 2026-12-10: errands implemented (from the backend PR and its review): `assignee=unassigned` is gone (`400`); a
  whole-day reminder says "hoy", "mañana" or "el dd/MM" with no time; `dayBefore` on a timed errand is 24 real hours
  before. Converting the old data: an appointment that already ended is `done` with `completedBy` `null`, a reminder
  over 2 hours becomes `dayBefore`, and the old reminder messages of tasks and events are dropped.
- 2026-12-11: v0.4 location ([ADR 0011](adr/0011-last-known-location-shared-per-group.md),
  [ADR 0012](adr/0012-azure-maps-tiles-through-the-api.md)): `/api/me/location`, `sharesLocation` in the
  membership, the group object and `/api/me`'s groups, the group's locations and their refresh, the
  `locationRequest` push, and the map tiles and attribution through the API. Not implemented yet.
- 2026-12-11: v0.4 location implemented, with these readings (from the location API PR): `capturedAt` must carry
  its offset (`Z` or `+01:00`, `400` without one) and is stored in UTC; only an **earlier** `capturedAt` is ignored
  (an equal one overwrites); the 24 hours and the 5 minutes count from `capturedAt`; the refresh's "one every 5
  minutes" is kept in the API's memory (one replica, ADR 0008), so a restart may send one more. On the maps, a
  tile out of range is a `400` before the group check; `bounds` needs south ≤ north (west may be east of east, across
  the antimeridian); Azure Maps sends each copyright as HTML, and the API returns it as plain text (`©2026 TomTom`).
  The `503` and `429` carry a `detail` in Spanish.
- 2026-12-11: the map tiles' labels are in Spanish (`es-ES`), as the owner asked.
