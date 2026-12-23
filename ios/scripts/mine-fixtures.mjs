// Writes BibleAtlasTests/mine-fixtures.json: what the site's own code makes of the
// reader's own things, which the app must equal. Its data/mine.ts and ui/mine run here:
// how every verse is cut into words and hidden (one hash a book), the days a verse
// comes back and how they are said, the site's "Save a copy", and what the site's
// code reads of lists the app wrote (BibleAtlasTests/mine-app-file.json, which
// MineTests checks is still what the app writes).
// Run after changing web/src/data/mine.ts or web/src/ui/mine, or after `make data`
// (Node 22.15 or later, and any TypeScript 5 folder to read TSX with):
//   node ios/scripts/mine-fixtures.mjs <folder of the typescript package> [<folder with the site's src>]

import { createHash } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { createRequire, registerHooks } from 'node:module';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

process.env.TZ = 'America/New_York';
const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(join(here, '../..'));
const data = join(repo, 'web/public/data');
const src = resolve(process.argv[3] ?? join(repo, 'web/src'));
const ts = createRequire(import.meta.url)(resolve(process.argv[2] ?? join(repo, 'web/node_modules/typescript')));
const json = (f) => JSON.parse(readFileSync(join(data, f), 'utf8'));

// A browser's storage, its clock and its signals, as little of them as the code needs.
const store = new Map();
globalThis.localStorage = { getItem: (k) => store.get(k) ?? null, setItem: (k, v) => store.set(k, v), removeItem: (k) => store.delete(k) };
globalThis.window = { addEventListener() {}, setTimeout() {} };
globalThis.document = { createElement: () => ({ click() {} }) };
let saved;
globalThis.Blob = class { constructor(parts) { saved = parts.join(''); } };
URL.createObjectURL = () => 'blob:';
const RealDate = Date;
let clock = new RealDate(2026, 11, 22, 21, 4, 5).getTime();
globalThis.Date = class extends RealDate { constructor(...x) { if (x.length) super(...x); else super(clock); } };

const STUBS = {
  '@preact/signals': 'export const signal = (value) => ({ value, peek() { return this.value; } }); export const computed = (f) => ({ get value() { return f(); }, peek: f });',
  preact: 'export const Fragment = "fragment"; export const h = () => null;',
  'preact/hooks': 'export const useState = () => []; export const useRef = () => ({}); export const useEffect = () => {}; export const useLayoutEffect = () => {}; export const useMemo = () => null;',
  '../../state': 'export const TAP = "Tap";',
  '../common': 'export const NOT_LOADED = "";',
  '../extras/open': 'export const closeExtra = () => {}; export const openPanel = { peek: () => null };',
  './index': 'export const Removed = null; export const WhereKept = null;',
};
registerHooks({
  resolve(name, context, next) {
    if (name in STUBS) return { url: `stub:${name}`, shortCircuit: true };
    if (name.startsWith('.') && context.parentURL?.startsWith('file:'))
      for (const end of ['.ts', '.tsx']) {
        const at = new URL(name + end, context.parentURL);
        if (existsSync(at)) return { url: at.href.split('?')[0] + (/data\/mine$/.test(name) ? (new URL(context.parentURL).search ?? '') : ''), shortCircuit: true };
      }
    return next(name, context);
  },
  load(url, context, next) {
    if (url.startsWith('stub:')) return { format: 'module', source: STUBS[url.slice(5)], shortCircuit: true };
    const file = fileURLToPath(url.split('?')[0]);
    if (!/\/src\/.*\.tsx?$/.test(file)) return next(url, context);
    let code = readFileSync(file, 'utf8').replaceAll('import.meta.env.BASE_URL', '"/"').replaceAll('import.meta.env', '({})');
    // The address module draws in the whole app; only the one rule in it is needed.
    if (file.endsWith('/url.ts')) code = `import { verseIndex } from './data/atlas';\n${/export function fromOsis[\s\S]*?\n}\n/.exec(code)[0]}`;
    if (file.endsWith('/mine/View.tsx')) code += '\nexport { saveCopy };\n';
    const { outputText } = ts.transpileModule(code, { compilerOptions: { target: 'ES2022', module: 'ESNext', jsx: 'react', jsxFactory: 'h', verbatimModuleSyntax: false }, fileName: file });
    return { format: 'module', source: outputText, shortCircuit: true };
  },
});
const load = (f) => import(pathToFileURL(join(src, f)).href);
/** The site opened anew: it reads its storage again. */
let visit = 0;
const open = () => import(`${pathToFileURL(join(src, 'ui/mine/View.tsx')).href}?${++visit}`).then(async (view) => ({ ...view, mine: await import(`${pathToFileURL(join(src, 'data/mine.ts')).href}?${visit}`) }));

const books = json('meta.json').books;
const bookChapterStart = [];
const chapterStart = [];
const verseBook = [];
for (const [i, b] of books.entries()) {
  bookChapterStart.push(chapterStart.length);
  for (const n of b.chapters) {
    chapterStart.push(verseBook.length);
    for (let k = 0; k < n; k++) verseBook.push(i);
  }
}
chapterStart.push(verseBook.length);
const a = { books, bookChapterStart, chapterStart, verseBook, n: verseBook.length };

// ---------------------------------------------------------------- words
const { cut, hidingOrder, rounds } = await load('ui/mine/words.ts');
const keep = new Set(['John.3.16', 'Ps.23.1', 'Ps.3.8', 'John.11.35', 'Rev.7.4', 'Matt.17.21', 'Isa.53.5']);
const cuts = {};
let v = 0;
const byBook = books.map((b) => {
  const t = json(`text/${b.osis}.json`);
  const all = createHash('sha256');
  b.chapters.forEach((n, c) => {
    const lines = Object.fromEntries(Object.entries(t.lines ?? {}).filter(([k]) => k.startsWith(`${c + 1}.`)).map(([k, x]) => [k.split('.')[1], x]));
    for (let k = 1; k <= n; k++, v++) {
      const x = cut({ verses: t.chapters[c], lines }, k);
      const shown = x.lines.map((l) => `${l.indent ? '>' : ''}${l.title ? '#' : ''}${l.pieces.map((p) => (p.word < 0 ? p.text : `[${p.word}:${p.text}]`)).join('')}`).join('\n');
      const said = `${shown}\n${x.words} ${rounds(x.words).join(',')} ${hidingOrder(x.words, v).join(',')}`;
      all.update(`${v}\n${said}\n`);
      if (keep.has(`${b.osis}.${c + 1}.${k}`)) cuts[v] = said;
    }
  });
  return all.digest('hex').slice(0, 16);
});

// ---------------------------------------------------------------- days
/** Every way of ten sayings, each on a day of its own, and what came of it. */
const days = [];
for (let way = 0; way < 64; way++) {
  store.clear();
  clock = new RealDate(2026, 9, 20 + way, 21, 4, 5).getTime();
  const { mine } = await open();
  mine.startLearning('John.3.16');
  const row = [];
  for (let i = 0; i < 6; i++) {
    const had = !(way >> i & 1);
    // Now and then a day early.
    const back = mine.said('John.3.16', had);
    const was = mine.learning.value['John.3.16'];
    row.push(`${had ? 'had' : 'not'} ${back} ${was.step} ${was.due} ${mine.whenDue(was.due)}`);
    const [y, m, d] = was.due.split('-').map(Number);
    clock = new RealDate(y, m - 1, d + (i % 3 === 2 ? -1 : 0), 21, 4, 5).getTime();
    mine.today.value = [new RealDate(clock).getFullYear(), new RealDate(clock).getMonth() + 1, new RealDate(clock).getDate()].map((n) => String(n).padStart(2, '0')).join('-');
  }
  days.push(row);
}

// ---------------------------------------------------------------- the lists, both ways
/** What the site shows once `lists` is what the browser holds, and the copy it saves. */
async function site(lists) {
  store.clear();
  for (const [k, x] of Object.entries(lists)) if (k !== 'version') store.set(k, JSON.stringify(x));
  const { mine, saveCopy } = await open();
  const inOrder = (all) => Object.keys(all).map((id) => [id, find(id)]).filter((x) => x[1] !== null).sort((x, y) => x[1] - y[1]);
  saveCopy(a, inOrder(mine.learning.value), inOrder(mine.notes.value), inOrder(mine.highlights.value));
  return { read: { 'atlas.learning': mine.learning.value, 'atlas.notes': mine.notes.value, 'atlas.highlights': mine.highlights.value }, copy: saved };
}
const { fromOsis } = await load('url.ts');
const find = (id) => fromOsis(a, id);

// A reader on the site, by the site's own hand.
store.clear();
clock = new RealDate(2026, 11, 22, 21, 4, 5).getTime();
const { mine } = await open();
mine.startLearning('Ps.23.1');
mine.said('Ps.23.1', true);
mine.startLearning('John.3.16');
mine.highlight('John.3.16', '#ffd34d');
mine.highlight('Gen.1.1', '#0a0a40');
mine.writeNote('Rom.8.28', 'Every trial.\n\nNot “good things”, but all things: 100% \\ "quoted" / é 𝄞\n');
mine.writeNote('Phil.4.13', 'In want too.');
const fromSite = Object.fromEntries(store);
const siteCopy = await site(Object.fromEntries(Object.entries(fromSite).map(([k, x]) => [k, JSON.parse(x)])));

const file = join(here, '../BibleAtlasTests/mine-app-file.json');
const app = existsSync(file) ? await site(JSON.parse(readFileSync(file, 'utf8'))) : null;

writeFileSync(join(here, '../BibleAtlasTests/mine-fixtures.json'), `${JSON.stringify({ books: byBook, cuts, days, stored: fromSite, copy: siteCopy.copy, app }, null, 1)}\n`);
console.log(`${v} verses, ${days.length} ways of learning; the app's file was ${app ? 'read' : 'not there'}`);
