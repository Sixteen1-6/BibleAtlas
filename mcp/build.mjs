// Bundles the server into one file, dist/bible-atlas-mcp.mjs, and the hosted
// server into dist/hosted (wrangler.jsonc puts that on Cloudflare).
//
// The lookups, search and themes are the site's own code (web/src/data), so
// both always give the same results. Three things differ from the browser: the
// site's download function is swapped for src/files.ts, which reads a short
// list of open files from disk, and the Rust engine, Strong's dictionaries and
// the BSB's footnotes on manuscripts are packed into the bundle.
import { execFileSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { build, transformSync } from 'esbuild';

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

const own = { strongs, footnotes };

const shared = {
  bundle: true,
  format: 'esm',
  define: { 'import.meta.env.BASE_URL': '"/"' },
  legalComments: 'eof',
};

/** `packed` is how strongs() and footnotes() get into the server. */
const supplied = (packed) => ({
  name: 'supplied',
  setup(b) {
    b.onResolve({ filter: /^atlas:strongs$/ }, () => ({ path: 'strongs', namespace: 'atlas' }));
    b.onResolve({ filter: /^atlas:places$/ }, () => ({ path: here('../web/src/ui/extras/real-map/places.ts') }));
    b.onResolve({ filter: /^atlas:place-index$/ }, () => ({ path: here('../web/src/ui/extras/real-map/model.ts') }));
    b.onResolve({ filter: /^atlas:footnotes$/ }, () => ({ path: 'footnotes', namespace: 'atlas' }));
    b.onLoad({ filter: /.*/, namespace: 'atlas' }, (args) => packed(args.path));
  },
});

/** Puts one of the server's own files in place of the site's download function. */
const readsWith = (file) => ({
  name: 'reads-with',
  setup(b) {
    b.onResolve({ filter: /^\.\/fetch$/ }, (args) => (args.importer.startsWith(here('../web/src/data/')) ? { path: here(file) } : undefined));
  },
});

await build({
  ...shared,
  entryPoints: [here('src/main.ts')],
  outfile: here('dist/bible-atlas-mcp.mjs'),
  platform: 'node',
  target: 'node22',
  loader: { '.wasm': 'binary' },
  // Some of the SDK's dependencies are CommonJS and call require().
  banner: { js: "#!/usr/bin/env node\nimport { createRequire as atlasRequire } from 'node:module';\nconst require = atlasRequire(import.meta.url);" },
  plugins: [supplied((name) => ({ contents: own[name](), loader: 'json' })), readsWith('src/files.ts')],
});

// The index the first search would otherwise wait for (src/ready.ts).
rmSync(here('dist/search-index.json'), { force: true });
execFileSync(process.execPath, [here('dist/bible-atlas-mcp.mjs'), '--save-index'], { stdio: 'inherit' });

// ---------------------------------------------------------------- the hosted server

const DATA = here('../web/public/data/');
const { isOpen } = await import(`data:text/javascript,${encodeURIComponent(transformSync(readFileSync(here('src/open.ts'), 'utf8'), { loader: 'ts' }).code)}`);

/** Read while the hosted server starts: what most answers need. The other open
 *  files (a chapter, a book or a shard each) go beside it. */
const HELD = /^[^/]+$|^search\/|^ask\/index\.json$|^extras\/([^/]+|(quotes|readings|prophecies|real-map)\/[^/]+)$/;
const files = readdirSync(DATA, { recursive: true })
  .map((f) => f.replaceAll('\\', '/'))
  .filter(isOpen)
  .sort();
const held = files.filter((f) => HELD.test(f));

for (const dir of ['held', 'hosted']) rmSync(here(`dist/${dir}`), { recursive: true, force: true });
mkdirSync(here('dist/held'), { recursive: true });
/** Named .bin, so Cloudflare hands every one over as bytes. */
const flat = (name) => `${name.replaceAll('/', '.')}.bin`;
for (const f of held) cpSync(DATA + f, here(`dist/held/${flat(f)}`));
cpSync(here('dist/search-index.json'), here(`dist/held/${flat('search-index.json')}`));
for (const [name, make] of Object.entries(own)) writeFileSync(here(`dist/held/${flat(`${name}.json`)}`), make());
const heldNames = [...held, 'search-index.json', ...Object.keys(own).map((name) => `${name}.json`)];
for (const f of files) if (!held.includes(f)) cpSync(DATA + f, here(`dist/hosted/files/${f}`));

await build({
  ...shared,
  entryPoints: { server: here('src/hosted.ts') },
  outdir: here('dist/hosted/server'),
  platform: 'neutral',
  mainFields: ['module', 'main'],
  conditions: ['workerd', 'worker', 'import'],
  target: 'es2023',
  external: ['node:*', 'cloudflare:workers'],
  // Copied beside the server as they are. Cloudflare compiles the engine.
  loader: { '.wasm': 'copy', '.bin': 'copy' },
  plugins: [
    supplied((name) => ({ contents: `import { ownFile } from ${JSON.stringify(here('src/hosted-files.ts'))}; export default ownFile('${name}');`, resolveDir: here('.') })),
    readsWith('src/hosted-files.ts'),
    {
      name: 'hosted',
      setup(b) {
        b.onResolve({ filter: /^\.\/(files|ready)$/ }, (args) => (args.importer.startsWith(here('src/')) ? { path: here('src/hosted-files.ts') } : undefined));
        b.onResolve({ filter: /^atlas:held$/ }, () => ({ path: 'held', namespace: 'held' }));
        b.onLoad({ filter: /.*/, namespace: 'held' }, () => ({
          contents: [...heldNames.map((name, i) => `import f${i} from './${flat(name)}';`), `export const files = {${heldNames.map((name, i) => `${JSON.stringify(name)}: f${i}`)}};`].join('\n'),
          resolveDir: here('dist/held'),
        }));
        // The site keeps every chapter and shard it has read. Here they are kept for one call.
        b.onLoad({ filter: /web\/src\/data\/(text|lex|forms)\.ts$/ }, (args) => {
          const code = readFileSync(args.path, 'utf8');
          const parts = code.split(/^const (?:cache|shards) = new Map</m);
          if (parts.length !== 2) throw new Error(`${args.path}: the list of files it keeps has changed; see src/hosted-files.ts`);
          const name = code.includes('const cache = new Map<') ? 'cache' : 'shards';
          return { contents: `import { shelf } from './fetch';\n${parts[0]}const ${name} = shelf<${parts[1]}`, loader: 'ts' };
        });
      },
    },
  ],
});
