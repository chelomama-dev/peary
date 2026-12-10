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
| `GET /api/groups/{groupId}/tasks` | A group's tasks, filtered | Yes |
| `POST /api/groups/{groupId}/tasks` | Create a task | Yes |
| `GET /api/groups/{groupId}/tasks/{taskId}` | One task | Yes |
| `PATCH /api/groups/{groupId}/tasks/{taskId}` | Change a task | Yes |
| `DELETE /api/groups/{groupId}/tasks/{taskId}` | Delete a task | Yes |
| `GET /api/groups/{groupId}/tasks/{taskId}/attachments` | A task's attachments | Yes |
| `POST /api/groups/{groupId}/tasks/{taskId}/attachments` | Add a photo or PDF to a task | Yes |
| `GET /api/groups/{groupId}/tasks/{taskId}/attachments/{attachmentId}/content` | Download an attachment | Yes |
| `DELETE /api/groups/{groupId}/tasks/{taskId}/attachments/{attachmentId}` | Delete an attachment | Yes |
| `POST /api/groups/{groupId}/tasks/{taskId}/complete` | Mark a task done (and schedule the next one) | Yes |
| `POST /api/groups/{groupId}/tasks/{taskId}/reopen` | Undo a completion | Yes |
| **v0.2: calendar** | | |
| `GET /api/me/shift-types` | My shift types | Yes |
| `POST /api/me/shift-types` | Create a shift type | Yes |
| `PATCH /api/me/shift-types/{shiftTypeId}` | Change a shift type | Yes |
| `DELETE /api/me/shift-types/{shiftTypeId}` | Delete a shift type and its shifts | Yes |
| `GET /api/me/shifts` | My shifts in a range of dates | Yes |
| `PUT /api/me/shifts` | Paint or clear my shifts on some days | Yes |
| `PATCH /api/groups/{groupId}/membership` | My settings in a group (share my shifts) | Yes |
| `GET /api/groups/{groupId}/shifts` | The shifts of the members who share them | Yes |
| `GET /api/groups/{groupId}/events` | A group's appointments in a range of dates | Yes |
| `POST /api/groups/{groupId}/events` | Create an appointment | Yes |
| `GET /api/groups/{groupId}/events/{eventId}` | One appointment | Yes |
| `PATCH /api/groups/{groupId}/events/{eventId}` | Change an appointment | Yes |
| `DELETE /api/groups/{groupId}/events/{eventId}` | Delete an appointment | Yes |

The calendar (v0.2) also adds `from`, `to` and `status=all` to the task list, and `sharesShifts` to the members of a
group.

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
    "detail": "Task 3f2c… was not found."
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
      "memberCount": 4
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

- **Deleted**: the user (name, email), their shift types and shifts, their phones (devices), their memberships and
  settings in every group, and every group where they were the only member, with all its tasks, events,
  invitations and attachments.
- **Kept without author**: in groups shared with others, the tasks, events and attachments they created stay, and
  they become `null` wherever they appeared as author (`createdBy`, `completedBy`, `uploadedBy`, `invitedBy`). As
  when leaving a group, their tasks become unassigned and they leave the participants of events.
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
      "joinedAt": "2026-11-25T17:46:00Z"
    },
    {
      "userId": "7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d",
      "name": "Lucía",
      "email": "lucia@example.com",
      "role": "member",
      "sharesShifts": true,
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
- Tasks assigned to the person who leaves become unassigned, and they leave the participants of the group's
  appointments. Their shifts stop being shared with the group.

### My settings in a group (v0.2)

`PATCH /api/groups/{groupId}/membership`

The caller's own settings in the group; any member can change theirs, nobody can change anyone else's.

```json
{ "sharesShifts": true }
```

`200 OK` with the group object. `sharesShifts` isn't nullable: `null` means "not sent".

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

## Tasks

### The task object

```json
{
  "taskId": "4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d",
  "title": "Dentista de Pablo",
  "notes": "Llevar la tarjeta sanitaria",
  "assignee": { "userId": "7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d", "name": "Lucía" },
  "dueDate": "2026-11-28",
  "dueTime": "17:30",
  "recurrence": "none",
  "reminderMinutesBefore": 60,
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
| `notes` | *nullable*, up to 2000 characters |
| `assignee` | *nullable*: `null` means anyone in the group can do it. Must be a member of the group |
| `dueDate` | *nullable*: a task with no date is "whenever". Between `2000-01-01` and `2100-12-31` |
| `dueTime` | *nullable*: only with `dueDate`. Without it, the task is for the whole day |
| `recurrence` | `none`, `daily`, `weekly` or `monthly`. Anything but `none` needs `dueDate` |
| `reminderMinutesBefore` | *nullable*, 0 to 10080 (a week). Needs `dueTime`. The assignee gets a push at that time; if there's no assignee, every member does |
| `status` | `open` or `done` |
| `attachmentCount` | How many attachments it has. Read only |
| `completedAt`, `completedBy` | *nullable*, set when `status` is `done` |

`assignee`, `completedBy` and `createdBy` are `{ userId, name }`, with `name` *nullable*. A user who left the group
keeps their name here. `createdBy` is *nullable*: `null` when its author deleted their account (as `completedBy`;
the app shows "Cuenta eliminada").

### List tasks

`GET /api/groups/{groupId}/tasks`

| Query parameter | Values | Default |
|---|---|---|
| `status` | `open`, `done`, `all` (v0.2) | `open` |
| `assignee` | `me`, `unassigned`, or a `userId` | all |
| `from`, `to` (v0.2) | dates, both included: only tasks whose `dueDate` is in the range (tasks with no date are left out). Either can go alone; with both, at most 366 days apart | no limit |
| `cursor` | the `nextCursor` of the previous page | first page |
| `limit` | 1 to 100 | 50 |

Open tasks come by `dueDate` and `dueTime` (the earliest first, overdue included); on the same date, tasks for the
whole day (`dueTime` `null`) come before the ones with a time, and ties go by `createdAt`. Then the ones with no
date, by `createdAt`. Done tasks come by `completedAt`, newest first. With `status=all` (what the calendar uses,
with `from` and `to`), every task comes in the order of open tasks.

`200 OK`

```json
{
  "items": [ task, ... ],
  "nextCursor": "opaque-string-or-null"
}
```

`nextCursor` is *nullable*: `null` when there are no more pages. It's opaque: don't parse it.

### Create a task

`POST /api/groups/{groupId}/tasks`

```json
{
  "title": "Recoger la secadora",
  "notes": null,
  "assigneeId": "7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d",
  "dueDate": "2026-11-26",
  "dueTime": null,
  "recurrence": "weekly",
  "reminderMinutesBefore": null
}
```

Only `title` is required; the rest default to `null` and `none`. `201 Created` with the task and a `Location`
header. If it's assigned to someone else, they get a push notification.

### Get, change or delete a task

- `GET /api/groups/{groupId}/tasks/{taskId}` → `200 OK` with the task.
- `PATCH /api/groups/{groupId}/tasks/{taskId}` with any of the fields of *create* → `200 OK` with the task.
  `null` clears a nullable field; for `title` and `recurrence`, which aren't nullable, it means "not sent".
  The rules of *create* apply to the result: clearing `dueDate` while the task keeps a `dueTime` is a `400` on
  `dueTime`, nothing is cleared for you.
  Changing `assigneeId` to someone else notifies them. A done task can't be changed (`409`): reopen it first.
- `DELETE /api/groups/{groupId}/tasks/{taskId}` → `204 No Content`.

### Complete a task

`POST /api/groups/{groupId}/tasks/{taskId}/complete`

Marks it `done` by the caller. If it repeats, a new open task is created with the same fields (including
`createdBy`) and the next `dueDate` (a day, a week or a month later; a monthly task on the 31st falls on the last
day of shorter months). If that date is already past in the group's time zone (the task was completed late), it
keeps moving one period at a time until it's today or later, so the new task is never overdue when it's created.

`200 OK`

```json
{
  "completed": task,
  "next": task
}
```

`next` is *nullable*: `null` if the task doesn't repeat. Completing a task that is already done is `409`.
Completing it again after reopening it doesn't create a second next task: `next` is the one the first completion
created (`null` if that one was deleted). If its `dueDate` or `recurrence` changed after the reopen, the series
changed: completing it creates a fresh next task (or none, if it no longer repeats). If two members complete it at the same time, one gets `200` and the
other `409`.

### Reopen a task

`POST /api/groups/{groupId}/tasks/{taskId}/reopen` → `200 OK` with the task, back to `open`. It doesn't delete
the `next` task a completion created. Reopening a task that is already open is `409`, like completing one that is
already done.

## Attachments

Photos and PDFs of a task ([ADR 0006](adr/0006-attachments-go-through-the-api.md)). Any member adds, sees and deletes
them, also on a done task. A task of another group, or an attachment of another task, answers `404`.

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
| `uploadedBy` | *nullable*, as `createdBy` in tasks: kept if they leave the group, `null` if they deleted their account |

- `GET .../attachments` → `200 OK` with `{ "items": [ attachment, ... ] }`, oldest first. Not paged.
- `POST .../attachments` as `multipart/form-data`, with exactly one file in the field `file` → `201 Created` with the
  attachment and a `Location` header pointing to its content. `400` on `file` if it is missing, empty or not one of
  the four types; `413` if it is over 10 MB; `409` if the task already has 10.
- `GET .../attachments/{attachmentId}/content` → `200 OK` with the bytes, its `Content-Type`, `Content-Disposition:
  attachment` with the file's name, `X-Content-Type-Options: nosniff` and `Cache-Control: private, no-store`.
- `DELETE .../attachments/{attachmentId}` → `204 No Content`.

Attachments can't be changed. They are deleted with their task or group, and adding or deleting one doesn't change
the task's `updatedAt`. Completing a repeating task doesn't copy them to the next one. The app sends photos already
shrunk and **without metadata** (no GPS); the API stores the file as it comes.

## Events (appointments, v0.2)

Appointments belong to the group, like tasks ([ADR 0002](adr/0002-groups-are-the-tenants.md)), and use its time
zone. Unlike a task, an appointment isn't completed: it just happens.

### The event object

```json
{
  "eventId": "5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a8b",
  "title": "Tutoría de Pablo",
  "notes": "Preguntar por la excursión",
  "location": "Colegio",
  "startDate": "2026-12-03",
  "startTime": "17:00",
  "endDate": "2026-12-03",
  "endTime": "17:45",
  "participants": [
    { "userId": "7c2e3d9f-6a1b-4d2f-8b8c-3e4f5a6b7c8d", "name": "Lucía" }
  ],
  "reminderMinutesBefore": 60,
  "createdBy": { "userId": "6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c", "name": "Roberto" },
  "createdAt": "2026-11-29T18:10:00Z",
  "updatedAt": "2026-11-29T18:10:00Z"
}
```

| Field | Rules |
|---|---|
| `title` | 1 to 200 characters |
| `notes` | *nullable*, up to 2000 characters |
| `location` | *nullable*, up to 200 characters of free text (no coordinates) |
| `startDate` | Between `2000-01-01` and `2100-12-31` |
| `startTime`, `endTime` | *nullable*, both or neither. Neither is an event for the whole day (or days) |
| `endDate` | Equal to `startDate` or later, at most 366 days after it. When the event has times, the end (`endDate` + `endTime`) must be after the start |
| `participants` | Members of the group, each once, at most 20. Empty means it's for the whole group |
| `reminderMinutesBefore` | *nullable*, 0 to 10080 (a week). Needs `startTime`. The participants get a push at that time; if there are none, every member does |

`participants[]` and `createdBy` are `{ userId, name }`, with `name` *nullable*, as in tasks. `createdBy` is *nullable*:
`null` when its author deleted their account. Events don't repeat
yet.

### List events

`GET /api/groups/{groupId}/events?from=2026-12-01&to=2026-12-31`

`from` and `to` are required dates, both included, at most 366 days apart. Returns every event that overlaps the
range (an event from 30 November to 2 December is in December's list). Ordered by `startDate`; on the same date,
whole-day events first, then by `startTime`, and ties by `createdAt`. Not paged: `200 OK` with
`{ "items": [ event, ... ] }`.

### Create an event

`POST /api/groups/{groupId}/events`

```json
{
  "title": "Cena en casa de los abuelos",
  "notes": null,
  "location": null,
  "startDate": "2026-12-24",
  "startTime": "21:00",
  "endDate": "2026-12-24",
  "endTime": "23:59",
  "participantIds": [],
  "reminderMinutesBefore": null
}
```

`title` and `startDate` are required; `endDate` defaults to `startDate`, `participantIds` to `[]` and the rest to
`null`. `201 Created` with the event and a `Location` header.

### Get, change or delete an event

- `GET /api/groups/{groupId}/events/{eventId}` → `200 OK` with the event.
- `PATCH /api/groups/{groupId}/events/{eventId}` with any of the fields of *create* → `200 OK` with the event.
  `null` clears a nullable field; for `title`, `startDate`, `endDate` and `participantIds`, which aren't
  nullable, it means "not sent" (`participantIds: []` clears them). The rules of *create* apply to the result,
  as in tasks: nothing is cleared for you.
- `DELETE /api/groups/{groupId}/events/{eventId}` → `204 No Content`.

Any member can create, change or delete any event of the group.

## Push notifications

Sent with FCM to every registered device of the recipients. The `data` payload lets the app open the right screen:

| When | Who gets it | `data` |
|---|---|---|
| A task is assigned to you by someone else | the assignee | `{ "type": "taskAssigned", "groupId": "…", "taskId": "…" }` |
| A task's reminder time arrives | the assignee, or every member if it has none | `{ "type": "taskReminder", "groupId": "…", "taskId": "…" }` |
| An event's reminder time arrives (v0.2) | the participants, or every member if it has none | `{ "type": "eventReminder", "groupId": "…", "eventId": "…" }` |

The title and body come already written in Spanish. For `taskAssigned`, the title is the group's name and the body
"Lucía te ha asignado: Recoger la secadora" ("Alguien te ha asignado: …" if the name is `null`).

For `taskReminder` and `eventReminder` the title is the group's name too, and the body says what and when, in the
group's time zone: "Dentista de Pablo, hoy a las 17:30" ("mañana a las 17:30", or "el 28/11 a las 17:30" on any
other day, also a late one that rings after midnight; for an event, the time it starts).

Reminders ([ADR 0005](adr/0005-reminders-with-service-bus-scheduled-messages.md)):

- Recipients are the ones at the time it is sent, members of the group only, whoever set the reminder.
- A done or deleted task, or a deleted event, sends none. Reopening a task sends it if its time is still to come.
- A reminder whose time has already passed when it is saved isn't sent. Changing the date, the time or the reminder
  moves it; moved to a later time, it is sent again.
- It can be a minute or two late. If it would be more than an hour late, it isn't sent. Very rarely it may arrive twice.

Every push uses the Android channel `peary_default`, which the app creates.

Completing a task that repeats, or reopening one, assigns nobody: the next task keeps its assignee and sends no
`taskAssigned`. Sending is best effort: a push that fails never fails the request that caused it.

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
