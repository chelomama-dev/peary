// @ts-check
import { defineConfig } from 'astro/config';
import sitemap from '@astrojs/sitemap';

// Static site: Cloudflare Workers serves dist/ as is (see wrangler.jsonc)
export default defineConfig({
  site: 'https://getpeary.com',
  trailingSlash: 'ignore',
  // Compression drops the space between a line of text and a link that starts the next source line
  compressHTML: false,
  // privacidad.html instead of privacidad/index.html: Workers then serves /privacidad directly and redirects
  // /privacidad/ to it, so the clean URLs used in links, the canonical and the sitemap never redirect
  build: { format: 'file' },
  integrations: [sitemap()],
});
