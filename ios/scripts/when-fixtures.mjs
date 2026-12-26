// Writes BibleAtlasTests/when-fixtures.json: the site's own line on when each
// chapter happened and was written, and the page behind it, which the app must
// equal exactly. The panel itself (web/src/ui/ChapterWhen.tsx) is run here and
// drawn as lines of words: the line before and after the commentary notice, the
// page as it opens, and the page with everything unfolded, timeline and all.
// Each book is one hash of all its chapters; a few chapters are kept as they are.
// Run after changing that file or web/src/data/eras.ts, or after `make data`
// (Node 22.15 or later, and any TypeScript 5 folder to read TSX with):
//   node ios/scripts/when-fixtures.mjs <folder of the typescript package>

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
const json = (f) => JSON.parse(readFileSync(join(data, f), 'utf8'));

/** What the panel stands on, as little of it as it needs. `nulls` is what its own
 * empty states start as (the data, then what is open), `open` what every fold is. */
globalThis.site = { nulls: [], open: false, accepted: { value: false }, h: (tag, props, ...kids) => ({ tag, props: { ...props, children: kids } }), Fragment: 'fragment' };
const STUBS = {
  preact: 'export const Fragment = "fragment";',
  'preact/hooks': 'export const useState = (x) => [x === false ? site.open : x === null ? site.nulls.shift() : x, () => {}]; export const useRef = () => ({}); export const useEffect = () => {}; export const useLayoutEffect = () => {}; export const useId = () => "n";',
  './when.css': '',
  '../state': 'export const marks = { value: null };',
  './commentary/Gate': 'export const ASKS = {}; export const CommentaryFoot = () => null;',
  './commentary/state': 'export const accepted = site.accepted; export const askNotice = () => {};',
  './common': 'export const Provenance = (p) => site.h("source", null, p.children);',
  './fetch': 'export const fetchRetry = () => {};',
};
registerHooks({
  resolve(name, context, next) {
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
    if (url.startsWith('stub:')) return { format: 'module', source: STUBS[url.slice(5)], shortCircuit: true };
    if (!/\/web\/src\/.*\.tsx?$/.test(url)) return next(url, context);
    const code = readFileSync(fileURLToPath(url), 'utf8').replaceAll('import.meta.env.BASE_URL', '"/"');
    const { outputText } = ts.transpileModule(code, { compilerOptions: { target: 'ES2022', module: 'ESNext', jsx: 'react', jsxFactory: 'site.h', jsxFragmentFactory: 'site.Fragment', verbatimModuleSyntax: false }, fileName: url });
    return { format: 'module', source: outputText, shortCircuit: true };
  },
});
const { ChapterWhen } = await import(pathToFileURL(join(web, 'src/ui/ChapterWhen.tsx')).href);

const books = json('meta.json').books;
const bookChapterStart = [];
let count = 0;
for (const b of books) {
  bookChapterStart.push(count);
  count += b.chapters.length;
}
const a = { books, bookChapterStart };
const eras = json('eras.json');

const words = (x, see) => {
  if (x === null || x === undefined || x === false || x === true) return '';
  if (Array.isArray(x)) return x.map((y) => words(y, see)).join('');
  if (typeof x !== 'object') return String(x);
  if (typeof x.tag === 'function') return words(x.tag(x.props), see);
  return see(x, () => words(x.props.children, see));
};
const KIND = { 'tp-when': 'line', 'tp-frame': 'frame', 'tp-h': 'h', 'tp-era': 'era', 'tp-q': 'q', 'tp-chs': 'chs', 'tp-vlabel': 'view', 'tp-cite': 'cite', 'tp-whyh': 'why' };

/** One chapter: how it is drawn, as lines of a kind, a tab and its words. */
function lines(book, chapter, { ok, open, all }) {
  site.accepted.value = ok;
  site.open = all;
  site.nulls = [eras, open ? `${book}:${chapter}` : null];
  const out = [];
  let bars = [];
  let fade = '';
  let stops = 0;
  let key = '';
  const see = (x, kids) => {
    const c = x.props.class ?? '';
    const num = (s) => parseFloat(s).toFixed(2);
    if (x.tag === 'svg') {
      bars = [];
      kids();
      out.push(`time\t${x.props['aria-label']}`, `bars\t${bars.join('; ')}`);
      return '';
    }
    if (x.tag === 'linearGradient') {
      stops = 0;
      kids();
      return '';
    }
    if (x.tag === 'stop') {
      if (stops++ === 0) fade = x.props['stop-opacity'] === 0 ? ' left' : ' right';
      return '';
    }
    if (x.tag === 'rect' || (x.tag === 'line' && c !== 'tp-axis')) {
      const at = x.tag === 'rect' ? `${num(x.props.x)} ${num(x.props.width)}` : `${num(x.props.x1)} tick`;
      bars.push(`${c.replace(' tp-tick', '')} ${at}${x.tag === 'rect' ? fade : ''}`);
      fade = '';
      return '';
    }
    if (x.tag === 'text') {
      if (c === 'tp-label') bars.push(`${num(x.props.x)} ${kids()}`);
      return '';
    }
    if (c === 'tp-when') {
      // The parts and the dot between them, without the button.
      out.push(`line\t${words(x.props.children.filter((k) => k?.tag !== 'button'), (y, k) => k())}`);
      return '';
    }
    if (x.tag === 'button') {
      const w = kids();
      if (/tp-show/.test(c)) out.push(`more\t${w}`);
      return '';
    }
    if (c === 'tp-pref') {
      const w = kids().trim();
      // Beside a view of the era it stands on that view's own line.
      if (x.tag === 'span') return ` | ${w}`;
      out.push(`pref\t${w}`);
      return '';
    }
    // "From" and its date are two elements, one line.
    if (x.tag === 'dt') {
      key = kids();
      return '';
    }
    if (x.tag === 'dd') {
      out.push(`end\t${key}: ${kids()}`);
      return '';
    }
    if (x.tag === 'th' || x.tag === 'td') {
      out.push(`${x.tag}\t${kids()}`);
      return '';
    }
    if (x.tag === 'source') {
      out.push(`source\t${kids()}`);
      return '';
    }
    if (c === 'tp-why') {
      // Its quotation stands beside the heading, with no element of its own.
      const [head, , rest] = x.props.children;
      out.push(`why\t${words(head, (y, k) => k())}`);
      const r = words(rest, see);
      if (r.trim()) out.splice(out.length - 1, 0, `whyq\t${r.trim()}`);
      return '';
    }
    if (x.tag === 'li' && !c) {
      out.push(`li\t${kids()}`);
      return '';
    }
    const kind = KIND[c];
    const w = kids();
    if (!kind) return w;
    out.push(`${kind}\t${w}`);
    return '';
  };
  words({ tag: ChapterWhen, props: { a, book, chapter, ready: true } }, see);
  return out;
}

const WAYS = [
  { ok: false, open: false, all: false },
  { ok: true, open: false, all: false },
  { ok: true, open: true, all: false },
  { ok: true, open: true, all: true },
];
const hash = (s) => createHash('sha256').update(s).digest('hex').slice(0, 16);
const keep = new Set(['Gen 1', 'Gen 12', 'Exod 14', 'Ezra 5', 'Ps 23', 'Ps 137', 'Isa 40', 'John 3', '2Pet 1', 'Rev 1']);
const byBook = [];
const kept = {};
let none = 0;
books.forEach((b, i) => {
  const text = WAYS.map(() => '');
  for (let c = 1; c <= b.chapters.length; c++) {
    WAYS.forEach((w, k) => {
      const ls = lines(i, c, w);
      if (k === 0 && !ls.length) none++;
      text[k] += `${c}\n${ls.join('\n')}\n`;
      if (k === 3 && keep.has(`${b.osis} ${c}`)) kept[`${i}.${c}`] = ls;
    });
  }
  byBook.push(text.map(hash));
});
writeFileSync(join(here, '../BibleAtlasTests/when-fixtures.json'), `${JSON.stringify({ books: byBook, chapters: kept }).replaceAll('],[', '],\n[')}\n`);
console.log(`${count} chapters, ${none} with nothing to say; ${Object.keys(kept).length} kept`);
