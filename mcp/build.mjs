// Bundles the server into one file, dist/bible-atlas-mcp.mjs.
//
// The lookups, search and themes are the site's own code (web/src/data), so
// both always give the same results. Three things differ from the browser: the
// site's download function is swapped for src/files.ts, which reads a short
// list of open files from disk, and the Rust engine, Strong's dictionaries and
// the BSB's footnotes on manuscripts are packed into the bundle.
import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync, rmSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';

const here = (p) => fileURLToPath(new URL(p, import.meta.url));

if (!existsSync(here('../web/src/engine/atlas.wasm'))) {
  console.error('web/src/engine/atlas.wasm is missing. Run "make wasm" first.');
  process.exit(1);
}

/** The BSB's footnotes that speak of manuscripts or old translations, as printed:
 *  {"Mark 16:8": ["Some early manuscripts end ..."]}. The site's build reads only
 *  those whose every part it can tell apart; the server gives the others whole. */
function footnotes() {
  const src = JSON.parse(readFileSync(here('../sources.json'), 'utf8')).sources.find((s) => s.id === 'bsb-usfm');
  const about = /manuscript|Septuagint|Masoretic|Tischendorf|Samaritan|Syriac|Vulgate|Targum|\b(MT|LXX|DSS|BYZ|TR|NA|NE|WH|SBL|GOC|SP)\b/;
  const all = {};
  for (const [book, file] of Object.entries(src.files)) {
    const path = here(`../data/raw/${src.repo.split('/').pop()}@${src.commit.slice(0, 10)}/${file}`);
    if (!existsSync(path)) throw new Error(`${path} is missing. Run "make data" first.`);
    for (const [, at, raw] of readFileSync(path, 'utf8').matchAll(/\\f \+ \\fr ([\d:]+) \\ft (.*?)\\f\*/g)) {
      const text = raw.replace(/\\\+?\w+\*/g, '').replace(/\\\+?\w+ ?/g, ' ').replace(/\s+/g, ' ').replace(/ ([,.;)])/g, '$1').trim();
      if (about.test(text)) (all[`${book} ${at}`] ??= []).push(text);
    }
  }
  return JSON.stringify(all);
}

/** Strong's Hebrew and Greek dictionaries, from the pinned copy "make data" downloads. */
function strongs() {
  const src = JSON.parse(readFileSync(here('../sources.json'), 'utf8')).sources.find((s) => s.id === 'strongs');
  const all = {};
  for (const file of Object.values(src.files)) {
    const path = here(`../data/raw/strongs@${src.commit.slice(0, 10)}/${file}`);
    if (!existsSync(path)) throw new Error(`${path} is missing. Run "make data" first.`);
    const text = readFileSync(path, 'utf8');
    // The file is "var name = {...}; module.exports = name;".
    Object.assign(all, JSON.parse(text.slice(text.indexOf('{"'), text.lastIndexOf('}') + 1)));
  }
  return JSON.stringify(all);
}

await build({
  entryPoints: [here('src/main.ts')],
  outfile: here('dist/bible-atlas-mcp.mjs'),
  bundle: true,
  platform: 'node',
  format: 'esm',
  target: 'node22',
  loader: { '.wasm': 'binary' },
  define: { 'import.meta.env.BASE_URL': '"/"' },
  legalComments: 'eof',
  // Some of the SDK's dependencies are CommonJS and call require().
  banner: { js: "#!/usr/bin/env node\nimport { createRequire as atlasRequire } from 'node:module';\nconst require = atlasRequire(import.meta.url);" },
  plugins: [
    {
      name: 'supplied',
      setup(b) {
        b.onResolve({ filter: /^atlas:strongs$/ }, () => ({ path: 'strongs', namespace: 'atlas' }));
        b.onResolve({ filter: /^atlas:places$/ }, () => ({ path: here('../web/src/ui/extras/real-map/places.ts') }));
        b.onResolve({ filter: /^atlas:place-index$/ }, () => ({ path: here('../web/src/ui/extras/real-map/model.ts') }));
        b.onResolve({ filter: /^atlas:footnotes$/ }, () => ({ path: 'footnotes', namespace: 'atlas' }));
        b.onLoad({ filter: /.*/, namespace: 'atlas' }, (args) => ({ contents: args.path === 'strongs' ? strongs() : footnotes(), loader: 'json' }));
      },
    },
    {
      name: 'files-from-disk',
      setup(b) {
        b.onResolve({ filter: /^\.\/fetch$/ }, (args) => (args.importer.startsWith(here('../web/src/data/')) ? { path: here('src/files.ts') } : undefined));
      },
    },
  ],
});

// The index the first search would otherwise wait for (src/ready.ts).
rmSync(here('dist/search-index.json'), { force: true });
execFileSync(process.execPath, [here('dist/bible-atlas-mcp.mjs'), '--save-index'], { stdio: 'inherit' });
