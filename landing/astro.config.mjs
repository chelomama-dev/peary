// @ts-check
import { defineConfig } from 'astro/config';
import sitemap from '@astrojs/sitemap';

// Static site: Cloudflare Workers serves dist/ as is (see wrangler.jsonc)
export default defineConfig({
  site: 'https://getpeary.com',
  trailingSlash: 'ignore',
  integrations: [sitemap()],
});
