# ADR 0012: The map uses Azure Maps tiles, served through the API with its managed identity

- Status: accepted (the owner chose it on 2026-12-11)
- Date: 2026-12-11

## Context

The location map (ADR 0011) needs a base map. Checked on 2026-12-11:

- The Azure Maps native Android SDK was retired on 2025-03-31, and Render v1 on 2026-09-17. From Flutter, Azure Maps
  means Render v2 tiles (`GET https://atlas.microsoft.com/map/tile`, `api-version=2024-04-01`, tileset
  `microsoft.base.road`) drawn by a Flutter map widget, or the Web SDK in a WebView.
- Azure Maps Gen2 (Azure Retail Prices API, EUR): the first 5,000 base-map tile transactions a month are free, one
  transaction per 15 tiles (about 75,000 tiles), then 4.10 € per 1,000 transactions. A family opening the map a few
  times a day uses a fraction of it.
- Azure Maps requires showing the attribution that its Get Map Attribution API returns.
- The repo is public and an APK can be unpacked, so an Azure Maps key in the app would be public.

## Decision

- **Azure Maps Render v2 raster tiles, drawn with `flutter_map`**: keeps the project on Azure, which also fits the
  owner's career goals.
- **The app gets tiles and attribution from our API** (`/api/maps/...`), never from Azure Maps directly. The API
  calls Azure Maps **without a key**: an Entra token from its managed identity (`DefaultAzureCredential`, the
  developer's `az login` locally) plus the account's client ID in `x-ms-client-id`. The account has local (key)
  authentication disabled, and the identity has the **Azure Maps Data Reader** role.
- **Guardrails on the free tier**: the API caches tiles in memory (bounded), tells the app it may cache them a week,
  serves only users who belong to a group, and rate-limits each user. An alert in `infra/observability.bicep` warns
  when usage nears the free tier; the 20 € budget (ADR 0008) covers the rest.
- **An Azure Maps Gen2 account in an EU region** in `infra/main.bicep`, prepared and not deployed like the rest.
  For local development the owner creates a free account and gives their user the Data Reader role; its client ID
  lives in user secrets.

## Consequences

Good:

- No key or token for Azure Maps exists outside Azure: nothing to leak, nothing to rotate.
- Zero cost expected, and the cache makes the repeated tiles (the same streets) free twice over.
- The map provider is hidden behind our endpoints: changing it later doesn't change the app.

Bad:

- Every tile goes through the always-on replica: a little more traffic and latency than fetching from Azure
  directly. Fine for a family; a CDN or SAS tokens are the step up if it ever isn't.
- Raster tiles look less smooth than vector maps when zooming.
- Without an Azure Maps account (a fresh clone, the demo mode) the map has no background; the members still show.

## Alternatives considered

- **Google Maps (`google_maps_flutter`)**: the smoothest map and unlimited mobile use, but a Google Cloud billing
  account and nothing for the Azure story.
- **MapLibre with free OpenStreetMap-based tiles**: free and open, but another provider and no CV value; the public
  OpenStreetMap tile servers don't allow app traffic.
- **SAS tokens handed to the app**: no proxy hop, but they need a managed identity flow to mint them and still put a
  usable credential on the phone for its lifetime.
- **The Web SDK in a WebView**: the official route from the retired native SDK, but a web page inside a Flutter app,
  with its own JavaScript bridge, for four markers.
