# landing

The website at [getpeary.com](https://getpeary.com): what Peary is, and the pages Google Play links to (privacy
policy, terms, account deletion). A static [Astro](https://astro.build) site served from Cloudflare Workers static
assets. Site text in Spanish.

## Commands

From this folder, with Node 22 or later:

| Command | What it does |
|---|---|
| `npm ci` | Install the locked dependencies |
| `npm run dev` | Local server at http://localhost:4321 |
| `npm run check` | Type-check the `.astro` files (`astro check`) |
| `npm run build` | Build the site into `dist/` |
| `npm run check:third-parties` | Fail if `dist/` loads anything from another origin (scripts, styles, fonts, images) |
| `npx wrangler dev` | Serve `dist/` like production (404 page included), after a build |

## Rules

- No third-party requests: fonts are self-hosted, no analytics, no cookies, no embeds. CI enforces it.
- The legal pages state only what the app and the API do. A PR that changes the data they collect updates
  `src/pages/privacidad.astro` too.

## Deploy

`.github/workflows/landing.yml` builds and runs `wrangler deploy` on every push to `main` that touches `landing/`
(or by hand from the Actions tab). The Worker is `peary-landing` (`wrangler.jsonc`), on the custom domains
`getpeary.com` and `www.getpeary.com`, with no `workers.dev` URL.

### Owner setup (once)

1. Add the `getpeary.com` zone to the Cloudflare account.
2. Create an API token with **Workers Scripts: Edit** (account) and **Workers Routes: Edit** (zone `getpeary.com`).
3. In GitHub, create the environment `landing` with the secrets `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`.
   Until the token exists the workflow skips the deploy and stays green.
4. In Cloudflare Email Routing, forward `hola@getpeary.com` and `privacidad@getpeary.com` to your inbox.
