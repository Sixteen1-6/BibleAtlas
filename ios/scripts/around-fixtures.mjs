// Writes BibleAtlasTests/around-fixtures.json: what the site itself says and shows
// for the guided tours, the most connected verses and the wheel of books, which the
// app must equal exactly. The site's own files are run here (data/tours.ts,
// ui/extras/tours.extra.tsx, ui/Explore.tsx, ui/Wheel.tsx, ui/WheelCards.tsx), with
// a few lines in place of the page they stand in.
//   lines:  one hash a book, over the tour's line under every verse;
//   panels: the tour panel of every verse that has one, in full;
//   edges:  the links the map draws for each tour;
//   hubs:   the list of the most connected verses, and its words;
//   wheel:  where each book and ribbon stands, each book's card, and one hash a
//           book over the cards of every pair of books with a link.
// Run after changing those files or after `make data` (Node 22.15 or later, and any
// TypeScript 5 folder to read TSX with):
//   node ios/scripts/around-fixtures.mjs <folder of the typescript package>

import { createHash } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { createRequire, registerHooks } from 'node:module';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(join(here, '../..'));
const web = existsSync(join(repo, 'web/src')) ? join(repo, 'web') : resolve('web');
const data = join(web, 'public/data');
const ts = createRequire(import.meta.url)(resolve(process.argv[2] ?? join(web, 'node_modules/typescript')));

/** What the panels stand on, as little of it as they need. Every fold is open. */
globalThis.site = {
  read: (url) => readFileSync(join(data, url.slice(url.indexOf('data/') + 5).split('?')[0])),
  h: (tag, props, ...kids) => ({ tag, props: { ...props, children: kids.flat().length === 1 && typeof kids[0] === 'function' ? kids[0] : kids } }),
  signal: (value) => ({ value, peek: () => value }),
  Fragment: 'fragment',
  /** The rows a list shows before the rest are asked for. */
  first: [],
};
const STUBS = {
  preact: 'export const Fragment = "fragment"; export const createPortal = (x) => x;',
  'preact/hooks': 'export const useState = (x) => [x === false ? true : typeof x === "function" ? x() : x, () => {}]; export const useMemo = (f) => f(); export const useRef = () => ({}); export const useEffect = () => {}; export const useLayoutEffect = () => {}; export const useId = () => "n";',
  '@preact/signals': 'export const signal = site.signal; export const computed = (f) => ({ get value() { return f(); } }); export const effect = () => {};',
  '/fetch': 'export const fetchRetry = async (f) => { const b = site.read(f); return { ok: true, json: async () => JSON.parse(b.toString("utf8")), arrayBuffer: async () => b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength) }; };',
  '/state': 'export const TAP = "Tap"; export const atlas = site.signal(null), selected = site.signal(null), tour = site.signal(null), arcColor = site.signal("spectrum"), theme = site.signal(null); export const selectVerse = () => {}, openSources = () => {};',
  '/common': 'export const Provenance = (p) => site.h("source", null, p.children); export const Snippet = (p) => site.h("snip", null, String(p.v)); export const useFiles = () => null, sharedRoots = () => [], useVerseRow = () => null, Distribution = () => null, RootChip = () => null;',
  '/ThemeThread': 'export const Few = (p) => { site.first.push(p.first); return p.items.map((x, i) => p.children[0]?.(x, i) ?? p.children(x, i)); }; export const PreviewRow = (p) => site.h("row", { v: p.v }, p.children); export const OftenLinked = 0, SeptuagintPairs = 0, ThemeJourney = 0, closeTheme = 0, lightTheme = 0, themeLevel = 0;',
  '/Roads': 'export const RoadCards = 0, RoadsStatus = 0, useRoads = 0;',
  '/WhyLinked': 'export const WhyLinked = 0;',
  '/ThemeSky': 'export const MiniSky = 0, warmThemes = 0;',
  '/VerseThemes': 'export const VerseThemeCard = 0;',
  '/thread': 'export const themeVerses = 0;',
  '/themes': 'export const featuredThemes = 0, shownAt = 0, themeCount = 0, themeGroups = 0;',
  '/depth': 'export const atLeast = () => true;',
  '/extras/data': 'export const loadJson = async (a, f) => JSON.parse(site.read(`data/${f}`).toString("utf8"));',
  '/first-move': 'export const readerHere = async () => {};',
  '/types': 'export const defineExtra = (x) => x;',
  '/kit': 'export { label as refName } from "../../data/atlas";',
};
const stub = (name) => (name in STUBS ? name : name.endsWith('.css') ? 'css' : name.startsWith('.') ? Object.keys(STUBS).find((k) => k[0] === '/' && name.endsWith(k)) : undefined);
registerHooks({
  resolve(name, context, next) {
    const s = context.parentURL ? stub(name) : undefined;
    // A stub's own import is of the real file it stands beside.
    if (s && !context.parentURL.startsWith('stub:')) return { url: `stub:${encodeURIComponent(s)}`, shortCircuit: true };
    if (context.parentURL?.startsWith('stub:')) return { url: pathToFileURL(join(web, 'src/data/atlas.ts')).href, shortCircuit: true };
    if (name.startsWith('.') && context.parentURL?.startsWith('file:')) {
      for (const end of ['.ts', '.tsx']) {
        const at = new URL(name + end, context.parentURL);
        if (existsSync(at)) return { url: at.href, shortCircuit: true };
      }
    }
    return next(name, context);
  },
  load(url, context, next) {
    if (url.startsWith('stub:')) return { format: 'module', source: STUBS[decodeURIComponent(url.slice(5))] ?? '', shortCircuit: true };
    if (!/\/web\/src\/.*\.tsx?$/.test(url)) return next(url, context);
    let code = readFileSync(fileURLToPath(url), 'utf8').replaceAll('import.meta.env.BASE_URL', '"/"');
    // Two of the wheel's own workings, and the links of a tour, asked for by name.
    if (url.endsWith('/ui/Wheel.tsx')) code += '\nexport { geometry, bookAtAngle };';
    if (url.endsWith('/data/tours.ts')) code += '\nexport { edgesAmong };';
    const { outputText } = ts.transpileModule(code, { compilerOptions: { target: 'ES2022', module: 'ESNext', jsx: 'react', jsxFactory: 'site.h', jsxFragmentFactory: 'site.Fragment', verbatimModuleSyntax: false }, fileName: url });
    return { format: 'module', source: outputText, shortCircuit: true };
  },
});
const of = (f) => import(pathToFileURL(join(web, 'src', f)).href);
const A = await of('data/atlas.ts');
const T = await of('data/tours.ts');
const X = (await of('ui/extras/tours.extra.tsx')).default;
const { Hubs } = await of('ui/Explore.tsx');
const W = await of('ui/Wheel.tsx');
const C = await of('ui/WheelCards.tsx');

const a = await A.loadAtlas(undefined, { roots: false, english: false });
const hash = (s) => createHash('sha256').update(s).digest('hex').slice(0, 16);

/** A panel as lines: each block's class or tag, a tab, and its words as they run on. */
const BLOCK = new Set(['h2', 'h3', 'p', 'li', 'button', 'summary', 'source', 'row', 'snip']);
function lines(x) {
  const out = [];
  const words = (y) => {
    if (y === null || y === undefined || y === false || y === true) return '';
    if (Array.isArray(y)) return y.map(words).join('');
    if (typeof y !== 'object') return String(y);
    if (typeof y.tag === 'function') return words(y.tag(y.props));
    const c = y.props.class ?? '';
    if (/sr-only|wh-dot/.test(c) || y.tag === 'svg') return '';
    if (!BLOCK.has(y.tag)) return words(y.props.children);
    const at = out.length;
    out.push('');
    const w = words(y.props.children).replace(/\s+/g, ' ').trim();
    out[at] = w ? `${c.split(' ')[0] || y.tag}\t${w}` : '';
    return '';
  };
  words(x);
  return out.filter(Boolean);
}

// ---------------------------------------------------------------- tours
const d = await X.load(a);
const text = a.books.map(() => '');
for (let v = 0; v < a.n; v++) text[a.verseBook[v]] += `${v - a.books[a.verseBook[v]].start}\t${X.note(v, d) ?? ''}\n`;
const panels = {};
for (const v of [...d.at.keys()].sort((x, y) => x - y)) panels[v] = lines(X.Panel({ a, data: d, verse: v, close() {}, navigate() {} }));
const edges = Object.fromEntries(d.tours.map((t) => [t.id, T.edgesAmong(a, t.steps).map((e) => [a.xSrc[e], a.xDst[e], a.xSpan[e]])]));

// ---------------------------------------------------------------- the most connected
const hubs = lines(Hubs({ a }));

// ---------------------------------------------------------------- the wheel
const geo = W.geometry(a);
const B = a.books.length;
const common = { a, selected: null, onPick() {}, onPreview() {}, onClose() {}, titleId: 't' };
const cards = a.books.map((_, i) => lines(C.BookCard({ ...common, i, onPair() {}, onRead() {}, onStep() {} })));
let count = 0;
const pairs = a.books.map((_, i) => {
  let all = '';
  for (let j = i + 1; j < B; j++) {
    if (!C.pairTotal(a, i, j)) continue;
    count++;
    all += `${i} ${j}\n${lines(C.PairCard({ ...common, i, j, hasRibbon: geo.index.has(i * B + j), onBook() {} })).join('\n')}\n`;
  }
  return hash(all);
});
const kept = lines(C.PairCard({ ...common, i: 0, j: 57, hasRibbon: geo.index.has(57), onBook() {} }));
const num = (x) => Number(x.toFixed(6));
const angles = Array.from({ length: 1440 }, (_, k) => W.bookAtAngle(geo, ((k - 720) * Math.PI) / 360));

writeFileSync(
  join(here, '../BibleAtlasTests/around-fixtures.json'),
  `${JSON.stringify({
    lines: text.map(hash),
    panels,
    edges,
    hubs,
    hubsFirst: site.first[0],
    wheel: {
      books: geo.books.map((s) => [num(s.a0), num(s.a1)]),
      top: geo.top.map((p, k) => [p.i, p.j, p.n, ...geo.ends[k].flatMap((s) => [num(s.a0), num(s.a1)])]),
      angles,
      cards,
      pairs,
      kept,
    },
  }).replaceAll('],[', '],\n[')}\n`,
);
console.log(`${Object.keys(panels).length} verses on ${d.tours.length} tours; ${hubs.length} lines of hubs; ${count} pairs of books, ${geo.top.length} ribbons`);
