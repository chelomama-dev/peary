// Fails if the built site would make the browser request anything from another origin.
// Usage: node scripts/check-no-third-parties.mjs <dir>
// Checks every .html and .css file for src=, srcset=, <link href=> and CSS url() values that start with
// http:, https: or //. Plain <a href> links are allowed: following them is the reader's choice.
import { readdir, readFile } from 'node:fs/promises';
import { join, relative } from 'node:path';

const root = process.argv[2];
if (!root) {
  console.error('Usage: node scripts/check-no-third-parties.mjs <dir>');
  process.exit(2);
}

const external = /^\s*(https?:|\/\/)/i;

async function* walk(dir) {
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) yield* walk(path);
    else if (/\.(html|css)$/i.test(entry.name)) yield path;
  }
}

function cssUrls(css) {
  return [...css.matchAll(/url\(\s*(['"]?)([^'")]*)\1\s*\)/gi)].map((m) => m[2]);
}

function htmlUrls(html) {
  const urls = [];
  // src="..." and srcset="..." on any element (script, img, iframe, source, video, audio...)
  for (const m of html.matchAll(/\s(src|srcset)\s*=\s*(["'])(.*?)\2/gis)) {
    if (m[1].toLowerCase() === 'srcset') urls.push(...m[3].split(',').map((s) => s.trim().split(/\s+/)[0]));
    else urls.push(m[3]);
  }
  // <link ... href="..."> (stylesheets, preloads, icons, manifests)
  for (const tag of html.matchAll(/<link\b[^>]*>/gi)) {
    const href = tag[0].match(/\shref\s*=\s*(["'])(.*?)\1/is);
    // rel=canonical and rel=alternate name this site's own URLs; the browser doesn't fetch them
    const rel = tag[0].match(/\srel\s*=\s*(["'])(.*?)\1/is)?.[2].toLowerCase() ?? '';
    if (href && !/\b(canonical|alternate)\b/.test(rel)) urls.push(href[2]);
  }
  // Inline <style> blocks and style="" attributes
  for (const m of html.matchAll(/<style\b[^>]*>(.*?)<\/style>/gis)) urls.push(...cssUrls(m[1]));
  for (const m of html.matchAll(/\sstyle\s*=\s*(["'])(.*?)\1/gis)) urls.push(...cssUrls(m[2]));
  return urls;
}

const problems = [];
let files = 0;
for await (const file of walk(root)) {
  files++;
  const text = await readFile(file, 'utf8');
  const urls = file.endsWith('.css') ? cssUrls(text) : htmlUrls(text);
  for (const url of urls) if (external.test(url)) problems.push(`${relative(root, file)}: ${url}`);
}

if (files === 0) {
  console.error(`No .html or .css files under ${root}: build the site first.`);
  process.exit(2);
}
if (problems.length > 0) {
  console.error(`Third-party requests found (${problems.length}):`);
  for (const p of problems) console.error(`  ${p}`);
  process.exit(1);
}
console.log(`No third-party requests in ${files} files.`);
