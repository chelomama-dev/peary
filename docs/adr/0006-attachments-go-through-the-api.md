# ADR 0006: Attachments go through the API to a private Blob Storage container

- Status: accepted (the owner chose it on 2026-12-01)
- Date: 2026-12-01

## Context

A task can have photos and PDFs. They are personal data (a medical letter, a receipt), so a file must be visible only
to the members of its group, and it must be possible to delete every one of them. Files live in Azure Blob Storage;
the question is how the bytes get there and back.

## Decision

- **Uploads and downloads go through the API**, under `/api/groups/{groupId}/tasks/{taskId}/attachments`, behind the
  same membership check as everything else (ADR 0002). The container is private: no public access, no SAS.
- **Small files only**: JPEG, PNG, WebP and PDF, up to 10 MB each and 10 per task. The API decides the type from the
  file's content, never from its name or the client's `Content-Type`, and streams it without keeping it in memory.
- **Any member** can add, see and delete an attachment, also on a done task. The next task of a series starts with
  none.
- **The app shrinks photos and removes their metadata** (GPS included) before uploading. The API doesn't rewrite files.
- **SQL has the metadata, Blob Storage the bytes.** The blob's name is made of IDs (`{groupId}/{attachmentId}`), never
  the file's name. Adding writes the blob and then the row; deleting removes the row and then the blob, best effort.
- **A sweeper removes orphan blobs**: those with no row that are over an hour old. It runs when the API starts and
  daily while it runs. Deleting a task or a group deletes its rows in cascade, and the sweeper their files.
- **No antivirus** for now: members of a group trust each other, files are always served as downloads with
  `X-Content-Type-Options: nosniff`, and only with the type the API detected.
- Locally and in tests, Azurite. In Azure, the API's managed identity with Storage Blob Data Contributor on the
  container. Storage is required: the API doesn't start without it.

## Consequences

Good:

- One place checks membership, type and size, before anything is stored.
- No link can leak a file, and losing the membership takes effect on the next request.
- The app makes one request per file, with the token it already has.

Bad:

- The bytes pass through the API. Fine for files of up to 10 MB and a family; not for video.
- After deleting a task or a group, a file can stay in the container until the next sweep. Nobody can reach it.
- A lost row can't be recovered from the blob, and Azure's soft delete must be off or short, so deleted means deleted.

## Alternatives considered

- **Direct upload with a user delegation SAS**: less work for the API, but more steps, half-finished uploads to clean
  up, the checks only after storing, and a link that works for whoever has it until it expires.
- **Files in SQL Server**: one less service, but the free database has a size limit and files fill it quickly.
