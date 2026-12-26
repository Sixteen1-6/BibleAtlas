// Writes BibleAtlasTests/layers-fixtures.json: what the site's own Layers card
// (web/src/ui/Layers.tsx), "Often asked" and "Hard passages" show on every verse
// at each level, which the app must equal exactly. The site's components are run
// here and drawn as lines of words. A book is one hash; a few cards are kept whole.
// No passage is on the "Hard passages" list just now, so that extra is run on a
// few made up here as well, which the app is given too.
// Run after changing those files, or after `make data` (Node 22.15 or later, and
// any TypeScript 5 folder to read TSX with):
//   node ios/scripts/layers-fixtures.mjs <folder of the typescript package>

import { createHash } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { createRequire, registerHooks } from 'node:module';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const web = resolve(join(here, '../../web'));
const data = join(web, 'public/data');
const ts = createRequire(import.meta.url)(resolve(process.argv[2] ?? join(web, 'node_modules/typescript')));

const files = new Map();
const json = (f) => {
  if (!files.has(f)) files.set(f, JSON.parse(readFileSync(join(data, f), 'utf8')));
  return files.get(f);
};
/** `open`: the notice is finished. `all`: the passage whose every note was asked for. */
globalThis.site = { json, open: false, all: null, quotes: null, h: (tag, props, ...kids) => ({ tag, props: { ...props, children: kids } }), Fragment: 'fragment' };
const atlasUrl = pathToFileURL(join(web, 'src/data/atlas.ts')).href;
const shelfUrl = pathToFileURL(join(web, 'src/data/shelf.ts')).href;
const DATA = 'export const loadJson = async (a, f) => site.json(f); export const useJson = (a, f) => site.json(f); export const retryFailed = () => {}; export const ensureData = () => {}; export const dataState = () => ({ state: "ready", data: site.quotes });';
const STUBS = {
  '@preact/signals': 'export const signal = (v) => { const on = []; return { get value() { return v; }, set value(x) { v = x; on.forEach((f) => f(x)); }, peek: () => v, subscribe(f) { on.push(f); f(v); } }; }; export const computed = (f) => ({ get value() { return f(); } }); export const effect = () => {};',
  'preact/hooks': 'export const useState = (x) => [x === null ? site.all : x, () => {}]; export const useRef = () => ({}); export const useEffect = () => {}; export const useLayoutEffect = () => {}; export const useId = () => "n";',
  './fetch': 'const get = async (url) => ({ ok: true, json: async () => site.json(url.replace(/^\\/data\\//, "").replace(/\\?.*/, "")) }); export const fetchRetry = get; export const retry = (f) => f(); export const onBackOnline = () => {}; export class LoadError extends Error {}',
  '../state': 'export const selectVerse = () => {};',
  './state': 'export const accepted = { get value() { return site.open; } }; export const askNotice = async () => false; export const notice = { value: null }; export const noticeDone = () => {}; export const noticeOpener = () => null; export const reviewNotice = async () => false;',
  './extras/registry': 'export const extraById = () => ({});',
  './extras/data': DATA,
  '../data': DATA,
  '../kit': `import { label, rangeLabel } from ${JSON.stringify(atlasUrl)};
    export const refName = (a, v, to) => (to === undefined || to <= v ? label(a, v) : rangeLabel(a, v, to - v + 1));
    export const Lead = (p) => site.h('lead', null, p.children); export const SourceNote = (p) => site.h('source', null, p.children);
    export const Unsure = (p) => site.h('unsure', null, p.children); export const SideBySide = (p) => p.children;
    export const Passage = (p) => site.h('passage', null, p.from + '-' + (p.to ?? p.from));`,
  '../../Depth': 'export const GoDeeper = () => null;',
  '../../Sources': `import { workFor } from ${JSON.stringify(shelfUrl)};
    export const CitedSource = ({ text }) => { const w = workFor(site.json('shelf.json'), text); return w ? site.h('about', { shelf: w.id }, text) : text; };`,
  './first-move': 'export const readerHere = async () => {};',
  './lazy': 'export const lazyCode = (f) => f; export const useCode = () => ({}); export const Waiting = () => null;',
  '../lazy': 'export const NotLoaded = () => { throw new Error("not loaded"); };',
};
registerHooks({
  resolve(name, context, next) {
    if (name.endsWith('.css')) return { url: 'stub:css', shortCircuit: true };
    // depth.ts and level.ts are the site's own, with everything else around the cards stood in for.
    if (name in STUBS) return { url: `stub:${name}`, shortCircuit: true };
    if (name.startsWith('.') && context.parentURL?.startsWith('file:')) {
      for (const end of ['.ts', '.tsx']) {
        const at = new URL(name + end, context.parentURL);
        if (existsSync(at)) return { url: at.href, shortCircuit: true };
      }
    }
    return next(name, context);
  },
  load(url, context, next) {
    if (url === 'stub:css') return { format: 'module', source: '', shortCircuit: true };
    if (url.startsWith('stub:')) return { format: 'module', source: STUBS[url.slice(5)], shortCircuit: true };
    if (!/\/web\/src\/.*\.tsx?$/.test(url)) return next(url, context);
    const code = readFileSync(fileURLToPath(url), 'utf8').replaceAll('import.meta.env.BASE_URL', '"/"');
    const { outputText } = ts.transpileModule(code, { compilerOptions: { target: 'ES2022', module: 'ESNext', jsx: 'react', jsxFactory: 'site.h', jsxFragmentFactory: 'site.Fragment', verbatimModuleSyntax: false }, fileName: url });
    return { format: 'module', source: outputText, shortCircuit: true };
  },
});
const at = (f) => import(pathToFileURL(join(web, f)).href);
const L = await at('src/data/layers.ts');
const { LayersCard } = await at('src/ui/Layers.tsx');
const D = await at('src/depth.ts');
const Q = await at('src/ui/extras/quotes/model.ts');
const asked = (await at('src/ui/extras/hard-verses.extra.tsx')).default;
const hard = (await at('src/ui/extras/hard-passages.extra.tsx')).default;
const AskedPanel = (await at('src/ui/extras/hard-verses/Panel.tsx')).Panel;
const HardPanel = (await at('src/ui/extras/hard-passages/Panel.tsx')).Panel;

function atlas() {
  const file = readFileSync(join(data, 'atlas.bin'));
  const buf = file.buffer.slice(file.byteOffset, file.byteOffset + file.byteLength);
  const dv = new DataView(buf);
  const types = [Uint8Array, Uint16Array, Uint32Array, Int16Array, Float32Array, Int32Array];
  const s = {};
  for (let i = 0; i < dv.getUint32(8, true); i++) {
    const p = 16 + i * 32;
    const name = String.fromCharCode(...new Uint8Array(buf, p, 16)).replace(/\0.*$/s, '');
    s[name] = new types[dv.getUint32(p + 16, true)](buf, dv.getUint32(p + 24, true), dv.getUint32(p + 20, true));
  }
  return { books: json('meta.json').books, n: s.v_book.length, bookChapterStart: s.vz_bchap, chapterStart: s.vz_chap, verseBook: s.v_book, lemmas: json('lemmas.json') };
}
const a = atlas();
await L.loadLayers(a);
site.quotes = await Q.load(a);
const askedData = await asked.load(a);
const hardData = await hard.load(a);

/** Every element with its functions run. */
function draw(x, see) {
  if (x === null || x === undefined || x === false || x === true) return '';
  if (Array.isArray(x)) return x.map((y) => draw(y, see)).join('');
  if (typeof x !== 'object') return String(x);
  const kids = () => draw(x.props.children, see);
  if (typeof x.tag === 'function') return draw(x.tag(x.props), see);
  return see(x, kids);
}

const WRAPS = new Set(['fragment', 'section', 'div', 'ol', 'ul', 'article']);
/** What kind of line an element is, by its tag and class. */
const KINDS = [
  [/^h3$/, /^(cn-start)?$/, 'h'], [/^h3$/, /q$/, 'q'], [/^h4$/, /^/, 'h4'],
  [/^p$/, /^cn-line$/, 'closed'], [/^button$/, /^cn-open$/, 'button'], [/^p$/, /^cn-again$/, 'foot'],
  [/^p$/, /^(layerdeep|x-hard-verses-meta)$/, 'deep'], [/^p$/, /x-hard-verses-label/, 'label'], [/^p$/, /quiet$/, 'quiet'], [/^p$/, /^$/, 'p'],
  [/^span$/, /^strength$/, 'strength'], [/^button$/, /^godeeper$/, 'all'], [/^(lead|source|passage)$/, /^$/, ''],
];

function lines(component, props) {
  const out = [];
  const see = (x, kids) => {
    const c = x.props.class ?? '', put = (kind, words) => (out.push(`${kind}\t${words.trim()}`), '');
    if (x.tag === 'a') return x.props.href.startsWith('#') ? `{${x.props.href.replace(/.*src=/, '')}|${kids()}}` : `<${x.props.href}|${kids()}>`;
    if (x.tag === 'about') return `{${x.props.shelf}|${kids()}}`;
    if (x.tag === 'button' && x.props['data-lv'] !== undefined && c === 'godeeper') return put('points', `${x.props['data-lv']}|${kids()}`);
    if (c.startsWith('layerref')) return put('ref', `${x.props['data-lv']}|${c.includes('noarc') ? 'dashed' : 'drawn'}|${x.props.title}|${kids()}`);
    if (c === 'x-hard-verses-ref') return put('ref', `${x.props['data-lv']}|${kids()}`);
    if (c === 'chip') return put('word', `${x.props['data-lr']}|${kids()}`);
    if (c === 'kind') return put('kind', `${x.props.title}|${kids()}`);
    if (/^o (he|gr)$/.test(c)) return `${kids()} `;
    if (x.tag === 'li') {
      const words = kids();
      return words.trim() ? put('li', words) : '';
    }
    for (const [tag, cls, kind] of KINDS) if (tag.test(x.tag) && cls.test(c)) return put(kind || x.tag, kids());
    if (WRAPS.has(x.tag) || c === 'cn-act' || x.tag === 'span' || x.tag === 'button') return kids();
    throw new Error(`what is <${x.tag} class="${c}">?`);
  };
  draw({ tag: component, props }, see);
  return out;
}

const hash = (s) => createHash('sha256').update(s).digest('hex').slice(0, 16);
/** By book, one hash of the verses' lines, "verse, tab, words". */
function byBook(of) {
  const books = a.books.map(() => '');
  for (let v = 0; v < a.n; v++) {
    const got = of(v);
    if (got) books[a.verseBook[v]] += `${v}\t${got}\n`;
  }
  return books.map(hash);
}
const out = { layers: { closed: {}, open: {}, kept: {} }, marks: '', asked: { lines: {}, pages: {}, kept: {} }, hard: { lines: {} }, sample: {} };
const said = (x, d, v) => (D.atLeast(x.level ?? 'simple') ? x.note(v, d) : null);

// The Layers card before the notice, on every verse, at every level.
site.open = false;
for (const level of D.DEPTHS) {
  D.depth.value = level;
  out.layers.closed[level] = byBook((v) => lines(LayersCard, { a, v }).join('\n'));
  out.asked.lines[level] = byBook((v) => said(asked, askedData, v));
  out.hard.lines[level] = byBook((v) => said(hard, hardData, v));
}
out.marks = hash([...new Set(L.passages.value.map((p) => p.v))].sort((x, y) => x - y).join(' '));

// Every passage's notes, as they open and with all of them asked for.
site.open = true;
const KEEP = new Set(['genesis-1-2', 'genesis-3-19', L.passages.value.at(-1).id]);
const ways = [['simple', 'simple', false], ['all', 'simple', true], ['study', 'study', false], ['deep', 'deep', false]];
const text = Object.fromEntries(ways.map(([k]) => [k, a.books.map(() => '')]));
for (const p of L.passages.value) {
  await L.loadNotes(a, p);
  for (const [k, level, all] of ways) {
    D.depth.value = level;
    site.all = all ? p.id : null;
    const ls = lines(LayersCard, { a, v: p.v }).join('\n');
    text[k][a.verseBook[p.v]] += `${p.id}\n${ls}\n`;
    if (KEEP.has(p.id)) out.layers.kept[`${p.v} ${k}`] = ls;
  }
}
site.all = null;
for (const [k] of ways) out.layers.open[k] = text[k].map(hash);

// "Often asked": the closed words and the panel, on every verse that has one.
const on = [...askedData.at.keys()].sort((x, y) => x - y);
for (const level of ['study', 'deep']) {
  D.depth.value = level;
  let all = '';
  for (const v of on) {
    const c = asked.closed(v, askedData);
    const ls = [`closed\t${c.line}`, `button\t${c.button}`, ...lines(AskedPanel, { a, data: askedData, verse: v, navigate() {} })].join('\n');
    all += `${v}\n${ls}\n`;
    if (askedData.at.get(v).length > 1 || v === on[0]) out.asked.kept[`${v} ${level}`] = ls;
  }
  out.asked.pages[level] = hash(all);
}
out.asked.count = on.length;

// "Hard passages" on a list made up here.
const link = (site, n) => ({ site, title: `Page ${n}`, url: `https://example.org/${n}` });
const file = {
  format: 1, questions: [], lines: [],
  pointers: [
    { v: 100, end: 102, also: [], links: [link('GotQuestions', 1)] },
    { v: 101, end: 101, also: [[23145, 23147], [100, 102]], links: [link('GotQuestions', 1), link('Bible.org', 2)] },
    { v: 30000, end: 30000, also: [[5, 5], [7, 9], [40, 41]], links: [link('Ligonier', 3), link('BibleRef', 4), link('Desiring God', 5), link('Nowhere', 6)] },
  ],
  pointer_lines: [[100, 0], [101, 0], [102, 0], [101, 1], [23145, 1], [30000, 2], [5, 2], [8, 2], [9, 7]],
};
const real = files.get('extras/hard-verses.json');
files.set('extras/hard-verses.json', file);
const made = await hard.load(a);
files.set('extras/hard-verses.json', real);
D.depth.value = 'deep';
out.sample = { file: JSON.stringify(file), pages: {} };
for (const v of made.at.keys()) {
  const all = [];
  for (const open of [false, true]) {
    site.open = open;
    all.push(lines(HardPanel, { a, data: made, verse: v, navigate() {} }).join('\n'));
  }
  out.sample.pages[v] = [said(hard, made, v), ...all];
}

writeFileSync(join(here, '../BibleAtlasTests/layers-fixtures.json'), `${JSON.stringify(out, null, 1)}\n`);
console.log(`${a.n} verses; ${L.passages.value.length} passages with layers, 4 ways each; ${on.length} verses with an answer; ${made.at.size} made up`);
