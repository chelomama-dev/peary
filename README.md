# Peary

A shared space for families (and any small group) to get organised: who does what and when, where everyone is,
and the receipts and documents that come with it, all in one app.

Built as a portfolio project with **.NET 10, Flutter, Azure SQL, Azure Container Apps and Microsoft Entra External
ID**, deployed with Bicep and GitHub Actions.

Website, privacy policy and account deletion: [getpeary.com](https://getpeary.com) (source in `landing/`).

> **Status: planning.** The scope and the first decisions are in [docs/roadmap.md](docs/roadmap.md) and
> [docs/adr/](docs/adr/).

## What it does

- **Groups**: anyone can sign up, create a group (a family, a shared flat) and invite others. A person can belong
  to several groups.
- **Errands** ("recados"): who does what and when (the shopping, the dentist, the car's MOT, a birthday), with a
  category, an optional time and place, repetition, reminders and push notifications
  ([ADR 0010](docs/adr/0010-tasks-and-appointments-become-errands.md)).
- **Calendar**: everyone's work shifts (each person decides which groups see them) and the group's errands, in one
  month view.
- **Shopping list**: a shopping errand that carries its own list, ticked off in real time by whoever is at the shop.
- **Receipts and documents**: photos and PDFs attached to an errand or kept in the group's documents. Receipts are read
  with AI, so the group can see what it spends and where without linking any bank.
- **Places and location**: places on a map (home, school, Roberto's work) and, at a glance, who is at which one.

## Architecture

```mermaid
flowchart LR
    app([Flutter app]) -->|HTTPS + JWT| api
    app -.->|sign in| entra[Entra External ID]
    fcm[Firebase Cloud Messaging] -.->|push| app

    subgraph aca[Azure Container Apps]
        api[api<br/>ASP.NET Core]
    end

    api --> sql[(Azure SQL<br/>serverless)]
    api --> blob[(Blob Storage)]
    api --> fcm
    api -.->|v0.3| di[Document<br/>Intelligence]
```

The backend follows a light **Clean Architecture** (`Domain`, `Application`, `Infrastructure`, `Api`). Locally,
**Aspire** starts everything with one command.

## First-time setup (owner)

The identity side can't be created with Bicep ([ADR 0001](docs/adr/0001-authentication-with-entra-external-id.md)),
so it is done once, by hand, in this order:

1. **Create the external tenant** `peary` in the [Entra admin center](https://entra.microsoft.com) (Entra ID > Overview >
   Manage tenants > Create > External; not the Azure portal, which only creates workforce tenants) and note its
   tenant ID.
2. **Create the user flow** `signup-signin` in that tenant (External Identities > User flows), with *Email with
   password* and self-service password reset, collecting the display name. Not the one-time passcode: its refresh
   tokens last 24 hours, the password's 90 days ([ADR 0009](docs/adr/0009-email-password-sign-in.md) has the exact
   steps).
3. **Run the bootstrap script**, signed in to the new tenant (needs `az` and `jq`; try it first with `--dry-run`):

   ```bash
   az login --tenant <tenant id> --allow-no-subscriptions
   infra/scripts/bootstrap-entra-apps.sh --tenant-id <tenant id>
   ```

   It creates or updates `peary-api` and `peary-android`, grants admin consent and links both apps to the user
   flow when it can (otherwise it prints the step to do in the portal). The app's redirect URI is
   `dev.chelomama.peary://auth`, the same for every build and signing key.
4. **Save the outputs locally**, never in the repo: the `Entra:Authority` and `Entra:Audience` values with
   `dotnet user-secrets` for `src/Peary.Api` (the script prints the commands), and the printed JSON as the
   git-ignored `mobile/config/azure.json` for the app. With the `Entra` section in user secrets the local API
   only accepts real tokens; `dotnet user-secrets clear --project src/Peary.Api` goes back to the development
   sign-in (`X-Dev-User-*` headers).
5. **Let the API delete accounts in Entra** ([ADR 0007](docs/adr/0007-account-deletion.md)): in the same tenant, an
   app registration (e.g. `peary-graph`) with the Microsoft Graph **application** permissions `User.ReadWrite.All`
   and `User.DeleteRestore.All`, admin consent granted, and a client secret. Save its tenant ID, client ID and
   secret as `Entra:Graph:TenantId`, `Entra:Graph:ClientId` and `Entra:Graph:ClientSecret` with
   `dotnet user-secrets` for `src/Peary.Api` (in Azure, from Key Vault). Until then deleted accounts stay in Entra
   and the API logs a warning at startup.

## How it's built

A team of Claude Code agents builds it in parallel under the owner's direction: the rules they share are in
[AGENTS.md](AGENTS.md), and the HTTP contract in [docs/api.md](docs/api.md) is what lets the backend and the app
move independently.
