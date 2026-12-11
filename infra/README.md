# Peary in Azure

Everything Peary needs in Azure, as code ([ADR 0008](../docs/adr/0008-hosting-on-container-apps-and-sql-basic.md)).
**Prepared on 2026-12-05, not deployed**: nothing exists in Azure and nothing costs until the owner follows
[Go live](#go-live).

Resource API versions checked against Bicep CLI 0.49.2 on 2026-12-05.

## What `main.bicep` creates

All in the resource group `peary-prod-rg`, in `spaincentral` (Azure Maps in `westeurope`, the closest EU region it
offers):

| Resource | Notes |
|---|---|
| Log Analytics + Application Insights | 30 days of logs, daily cap of 0.15 GB, keyless telemetry |
| Managed identity `peary-prod-api-id` | The API's only identity: data roles on Blob, Service Bus, App Insights, Key Vault secrets, Azure Maps |
| Key Vault | `firebase-credentials` and `graph-client-secret`, written by hand; referenced only when enabled |
| Azure SQL, database `pearydb` | **Basic** (5 DTU, 2 GB), Entra-only, 7 days of point-in-time restore, no long-term backups |
| Storage account, container `attachments` | Private, no Shared Key, no soft delete (ADR 0006) |
| Service Bus **Basic**, queue `reminders` | No keys, 10 deliveries then dead-letter (ADR 0005) |
| Azure Maps **Gen2** | Map tiles for the location map through the API, no keys (local auth off), Data Reader for the API (ADR 0012) |
| Container Apps `peary-prod-api` | Always one replica, 0.25 vCPU / 0.5 GiB, probes on `/alive` and `/health` |

`observability.bicep` adds the guardrails:

- **Budget of 20 € a month** on the resource group only, with emails at 25, 50, 80 and 100 % of the actual cost and
  at 100 % of the forecast.
- **Metric alerts**: 10 or more failed requests in 5 minutes, 3 or more restarts in 15 minutes, SQL DTU at 85 % for
  15 minutes, any reminder in the dead-letter queue, more than 2,500 Azure Maps calls in a day (the pace that would
  pass the monthly free tier).
- **Panel** (Workbook, in Spanish): *Salud y errores*, *Logs de contenedores*, *Seguridad y auditoría* (401/403/404,
  Key Vault audit) and *Consumo y costes*. A portal **Dashboard** with the month's cost and forecast, requests,
  latency, SQL DTU and the reminders queue. The deploy prints both links (`workbookPortalUrl`, `dashboardPortalUrl`).

An empty `alertEmail` skips the budget and the alerts.

## Cost

About **10–12 € a month** (prices checked on 2026-12-05, details in ADR 0008): SQL Basic about 4.5 €, the always-on
replica about 5–7 € after the Container Apps free grant, cents for the rest. If SQL falls short, `sqlSkuName = 'S0'`
(0.4411 € a day, about 13.4 € a month in `spaincentral`) is an online change.

Azure Maps adds nothing while it stays in the free tier: 5,000 tile transactions a month, one per 15 tiles (about
75,000 tiles), then 4.10 € per 1,000 transactions (checked on 2026-12-11). The API caches tiles, so a family uses a
fraction of it.

## Go live

Everything here is the owner's: it creates billable resources.

1. **Bootstrap** (once). Signed in to the subscription's tenant with `az login` and to GitHub with `gh auth login`:

   ```bash
   infra/scripts/bootstrap-azure.sh --subscription <id> --entra-tenant-id <External ID tenant id> \
     --entra-api-client-id <peary-api client id> --alert-email <you@...>
   ```

   It creates the resource group, the deploy app registration `peary-github-deploy` with a federated credential
   (OIDC, no secrets), its roles on the resource group only, and the GitHub environment `production` with its
   variables and the secret `ALERT_EMAIL`.
2. **Actions → Deploy → Run workflow** with **infra_only** ticked: every resource except the API. It already pushes
   the first image.
3. **GitHub → Packages → peary-api → Package settings → Change visibility → Public** (once): a new package is
   private, and Container Apps pulls the image without credentials.
4. **Database users** (needs [go-sqlcmd](https://learn.microsoft.com/sql/tools/sqlcmd/go-sqlcmd-utility)):
   `infra/scripts/grant-sql.sh`.
5. **Actions → Deploy → Run workflow** again: migrations first, then the API is created. It ends by checking
   `/health`.
6. **Secrets**, when you want them, in the Key Vault the deploy created (you are its Secrets Officer):

   ```bash
   az keyvault secret set --vault-name <vault> --name firebase-credentials --file <service-account.json>
   az keyvault secret set --vault-name <vault> --name graph-client-secret --value <secret>
   ```

   Then set `FIREBASE_SECRET_ENABLED` (and `GRAPH_SECRET_ENABLED`, `GRAPH_TENANT_ID`, `GRAPH_CLIENT_ID`) in the
   `production` environment and deploy again.
7. **The app**: build it with `API_BASE_URL` set to the `apiUrl` the deploy printed.

## Every deploy

`deploy.yml`, by hand from `main` only:

1. Publishes `ghcr.io/chelomama-dev/peary-api:<commit SHA>`.
2. Deploys `main.bicep` with the image that runs now, so the old revision keeps serving (with no app yet, without the app).
3. Opens SQL to the runner's IP, runs the EF Core migrations bundle as `peary-github-deploy`, closes it again.
4. Deploys `main.bicep` with the new image and waits for `/health`.

So **migrations must be additive**: the old revision runs against the new schema while step 4 rolls out. Dropping or
renaming a column takes two deploys.

From your machine instead: copy `main.bicepparam.example` to `main.bicepparam` (git-ignored), fill it in, and
`az deployment group create --resource-group peary-prod-rg --parameters infra/main.bicepparam`.

## Azure Maps for local development

The location map's tiles come from Azure Maps through the API (ADR 0012). Without an account the API answers `503`
for tiles and the map shows the members on a plain background; everything else works. To see the map locally,
once:

```bash
az maps account create --resource-group <a dev resource group> --name <a name> --sku G2 --kind Gen2 \
  --location westeurope --disable-local-auth true --accept-tos
az role assignment create --assignee "$(az ad signed-in-user show --query id -o tsv)" \
  --role "Azure Maps Data Reader" --scope "$(az maps account show -g <group> -n <name> --query id -o tsv)"
dotnet user-secrets set "AzureMaps:ClientId" "$(az maps account show -g <group> -n <name> \
  --query properties.uniqueId -o tsv)" --project src/Peary.Api
```

The API then uses your `az login`. The client ID isn't a secret, but it stays out of the repo like the other IDs.

## Scripts

- `scripts/bootstrap-entra-apps.sh`: the app registrations in the External ID tenant (ADR 0001), run on 2026-11-28.
- `scripts/bootstrap-azure.sh`: the subscription and GitHub side of the deploy (step 1).
- `scripts/grant-sql.sh`: the database users (step 3).
