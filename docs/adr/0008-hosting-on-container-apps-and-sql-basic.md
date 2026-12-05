# ADR 0008: The API runs always on, in Container Apps with Azure SQL Basic, in Spain Central

- Status: accepted (the owner chose it on 2026-12-05)
- Date: 2026-12-05

## Context

v0.1 needs Peary in Azure so the family can use it outside home. It earns nothing, so it must cost a few euros a
month, and the privacy policy already promises EU regions and logs and backups kept 30 days at most.

Peary is never idle. The API receives the reminders from Service Bus as they fall due (ADR 0005), and its
background jobs run on their own: `IdentityDeletionWorker` queries the database every 5 minutes (ADR 0007),
`RemindersRepairer` and `OrphanBlobSweeper` daily. So the database is queried at least every 5 minutes, all day.
The serverless free offer (100,000 vCore-seconds a month) only lasts with auto-pause, which needs at least 15
minutes without a query: at the 0.5 vCore minimum, awake all the time, it runs out in about 2.3 days. Yuzuy hit the
same wall with its check worker.

Prices checked on 2026-12-05 with the Azure Retail Prices API (EUR):

| | spaincentral | westeurope | francecentral |
|---|---|---|---|
| SQL Database Basic (5 DTU, 2 GB), per day | 0.1468 | 0.1468 | 0.1832 |
| Service Bus Basic, per million operations | 0.0456 | 0.0456 | 0.0456 |

Container Apps consumption in `spaincentral` (the API rounds it to zero in EUR, so in USD): 0.000004 per idle
vCPU-second and per GiB-second, 0.000034 per active vCPU-second, after a monthly free grant of 180,000 vCPU-seconds
and 360,000 GiB-seconds. One 0.25 vCPU / 0.5 GiB replica idle all month is about 5.7 USD.

## Decision

- **Region `spaincentral`**: the cheapest SQL Basic with `westeurope`, in the EU and next to the users. If a service
  is missing there at deploy time, `westeurope` costs the same.
- **Azure SQL Database Basic** (5 DTU, 2 GB, about 4.5 € a month), Entra-only authentication. Point-in-time restore
  for 7 days and no long-term retention. `sqlSkuName = 'S0'` is the online scale-up path.
- **Container Apps, consumption plan, one replica always** (min 1, max 1): reminders arrive on time and the
  background jobs, which aren't written to run twice at once, run once.
- **Keyless**: one user-assigned managed identity for the API with data roles on Blob, Service Bus, Application
  Insights and Key Vault secrets. Local auth is off in Storage, Service Bus and Application Insights. The only secrets
  (the Firebase service account and the Graph client secret) live in Key Vault, are written by the owner, and are
  referenced only once they exist.
- **Logs 30 days**: Log Analytics and Application Insights keep 30 days, with a daily ingestion cap inside the
  monthly free allowance. Blob soft delete is off (ADR 0006).
- **Cost guardrails from day one**: a budget of **20 € a month** on the resource group, with email alerts at 25, 50,
  80 and 100 % of the actual cost and 100 % of the forecast, plus metric alerts and a Workbook panel
  (`infra/observability.bicep`).
- **Deploy from GitHub Actions with OIDC**, by hand (`workflow_dispatch`), from `main` only. Migrations run as an EF
  Core bundle before the new image rolls out, so they must stay additive. Nothing is deployed until the owner decides
  to (prepared on 2026-12-05).

## Consequences

- Expected cost: about 10–12 € a month (SQL Basic about 4.5 €, the mostly idle replica about 5–7 €, cents for
  Service Bus, Storage, Key Vault and logs). The budget catches anything else.
- The API never has a cold start.
- 2 GB is plenty for a family's tasks and calendar; attachments live in Blob Storage, not in SQL.
- SQL's firewall allows Azure services (`AllowAllWindowsAzureIps`), which means any tenant's, not only ours, so the
  Container App reaches it without a virtual network. Entra-only authentication keeps that acceptable for now; a
  private endpoint is the step up if it ever isn't.
- A second replica needs the background jobs made safe to run twice first (a lease or a single-run job).
- A migration that drops or renames a column needs two deploys (add, then drop), because the old revision keeps
  serving while it runs.

## Alternatives considered

- **Scale to zero**: serverless SQL on the free offer and the API at zero replicas, woken by a KEDA scaler on the
  reminders queue, with the periodic jobs moved to Container Apps Jobs on a cron. About 0–2 € a month, but it needs
  backend changes and the first request after a quiet time waits for a cold start. Worth it if the cost ever matters
  more than the work.
- **Serverless SQL with the overage billed**: about 200 € a month awake all the time, far above the budget.
- **`francecentral`**, as Yuzuy: the same services, SQL Basic 25 % dearer.
- **App Service**: a B1 plan costs more than this whole setup, and Container Apps is what Yuzuy already uses.
