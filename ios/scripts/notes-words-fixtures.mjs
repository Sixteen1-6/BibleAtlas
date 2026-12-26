// Writes BibleAtlasTests/notes-words-fixtures.json: what the site itself shows for
// Aramaic and Hebrew words, wordplay, two readings and people, which the app must
// equal exactly. The site's own extras (web/src/ui/extras/<id>.extra.tsx and
// their panels) are run here, at each level, and drawn as lines of words. A book is
// one hash of all its verses; a few pages are kept whole, to read when one differs.
// Run after changing those folders, or after `make data` (Node 22.15 or later, and any
// TypeScript 5 folder to read TSX with):
//   node ios/scripts/notes-words-fixtures.mjs <folder of the typescript package>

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

const files = new Map();
const json = (f) => {
  if (!files.has(f)) files.set(f, JSON.parse(readFileSync(join(data, f), 'utf8')));
  return files.get(f);
};
const LEVELS = ['simple', 'study', 'deep'];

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
const chapterOf = (v) => {
  let c = a.bookChapterStart[a.verseBook[v]];
  while (a.chapterStart[c + 1] <= v) c++;
  return c;
};
/** A verse as the site's text files have it. */
const row = (v) => {
  const c = chapterOf(v);
  const b = a.verseBook[v];
  return json(`text/${a.books[b].osis}.json`).chapters[c - a.bookChapterStart[b]][v - a.chapterStart[c]];
};

/** What the panels stand on, as little of it as they need. A press is written down, not done. */
globalThis.site = {
  json,
  row,
  level: 'simple',
  /** Whether a "show all" is pressed, and the stop of the wordplay walk that is up. */
  open: false,
  stop: null,
  act: '',
  atLeast: (l) => LEVELS.indexOf(site.level) >= LEVELS.indexOf(l),
  h: (tag, props, ...kids) => ({ tag, props: { ...props, ...(kids.length ? { children: kids.length === 1 ? kids[0] : kids } : {}) } }),
  Fragment: 'fragment',
  notes: new Map(json('layers.json').map((p) => [p.id, p])),
};
globalThis.requestAnimationFrame = (f) => f();
globalThis.CSS = { escape: (s) => s };
globalThis.document = { querySelector: (q) => void (site.act ||= `to ${q.replace(/^.*?="(.*)"\]$/, '$1')}`) };

const url = (f) => JSON.stringify(pathToFileURL(join(web, f)).href);
const kit = `import { label, rangeLabel } from ${url('src/data/atlas.ts')};
  export const refName = (a, v, to) => (to === undefined || to <= v ? label(a, v) : rangeLabel(a, v, to - v + 1));
  export const usePassage = (a, v, to) => [site.row(v)];
  export const showSources = (w) => { site.act = 'source ' + w; };
  export const openWord = (r, v, pos) => { site.act = 'word ' + r; };
  export const Lead = (p) => site.h('lead', null, p.children);
  export const SourceNote = (p) => site.h('source', null, p.children);
  export const Unsure = (p) => ['‹', p.children, '›'];
  export const SideBySide = (p) => p.children;
  export const Passage = (p) => site.h('passage', null, String(p.from), p.to === undefined ? '' : '-' + p.to, site.atLeast('deep') ? ' and its original words' : '');
  export const Facts = (p) => p.rows.map(([k, v]) => site.h('fact', null, k, ': ', v));`;
const STUBS = {
  'preact/hooks': `const first = (x) => x === false ? site.open : x === null ? site.stop : typeof x === 'function' ? (x() instanceof Map ? { get: site.row } : x()) : x;
    export const useState = (x) => [first(x), (y) => { if (y && y.list) site.act = 'person ' + y.list.at(-1); if (typeof y === 'number') site.act = 'stop ' + y; }];
    export const useRef = () => ({}); export const useEffect = () => {};`,
  './lazy': 'export const Waiting = () => null; export const lazyCode = (f) => f; export const useCode = () => ({});',
  '../lazy': 'export const NotLoaded = () => { throw new Error("not loaded"); };',
  './first-move': 'export const readerHere = async () => {};',
  '../first-move': 'export const readerHere = async () => {};',
  '../data': 'export const loadJson = async (a, f) => site.json(f); export const useJson = (a, f) => (f ? site.json(f) : undefined); export const retryFailed = () => {};',
  '../kit': kit,
  '../level': 'export const levelAtLeast = (l) => site.atLeast(l);',
  '../../Depth': `export const GoDeeper = (p) => site.atLeast(p.to) ? null : site.h('deeper', null, p.to, ' ', p.children);`,
  '../../Sources': `import { workFor } from ${url('src/data/shelf.ts')};
    export const CitedSource = (p) => { const w = workFor(site.json('shelf.json'), p.text); return w ? '[source ' + w.id + '|' + p.text + ']' : p.text; };`,
  '../../commentary/Gate': 'export const CommentaryFoot = () => site.h("foot", null, "Commentary, not God’s Word");',
  '../../../state': 'export const TAP = "Tap"; export const marks = { set value(m) { site.act = "mark " + m.verses.length; }, get value() { return null; } };',
  '../../../data/layers': 'export const loadIndex = async () => site.json("layers-index.json"); export const loadNotes = async () => {}; export const notes = { value: site.notes };',
  './fetch': 'export class LoadError extends Error {} export const fetchRetry = () => { throw new Error("no network"); };',
};
registerHooks({
  resolve(name, context, next) {
    if (name.endsWith('.css')) return { url: 'stub:', shortCircuit: true };
    if (name in STUBS) return { url: `stub:${name}`, shortCircuit: true };
    if (name.startsWith('.') && context.parentURL?.startsWith('file:')) {
      for (const end of ['.ts', '.tsx']) {
        const at = new URL(name + end, context.parentURL);
        if (existsSync(at)) return { url: at.href, shortCircuit: true };
      }
    }
    return next(name, context);
  },
  load(u, context, next) {
    if (u.startsWith('stub:')) return { format: 'module', source: STUBS[u.slice(5)] ?? '', shortCircuit: true };
    if (!/\/web\/src\/.*\.tsx?$/.test(u)) return next(u, context);
    const code = readFileSync(fileURLToPath(u), 'utf8').replaceAll('import.meta.env.BASE_URL', '"/"').replaceAll('import.meta.env', '({})');
    const { outputText } = ts.transpileModule(code, { compilerOptions: { target: 'ES2022', module: 'ESNext', jsx: 'react', jsxFactory: 'site.h', jsxFragmentFactory: 'site.Fragment', verbatimModuleSyntax: false }, fileName: u });
    return { format: 'module', source: outputText, shortCircuit: true };
  },
});
const at = (f) => import(pathToFileURL(join(web, 'src', f)).href);
const { label, rangeLabel } = await at('data/atlas.ts');

const BLOCKS = new Set(['p', 'h3', 'h4', 'li', 'ul', 'ol', 'dl', 'div', 'section', 'article', 'figure', 'figcaption', 'nav', 'lead', 'source', 'passage', 'fact', 'deeper', 'foot']);

/** A panel as lines: what kind of line, a tab, its words. A button is [what it does|its words]. */
function lines(tree) {
  const out = [];
  let now = '';
  const flush = (kind) => {
    if (now.trim()) out.push(`${kind}\t${now.trim().replace(/\s+/g, ' ')}`);
    now = '';
  };
  const inline = (kids, kind) => {
    const before = now;
    now = '';
    draw(kids, kind);
    const words = now;
    now = before;
    return words;
  };
  function draw(x, kind) {
    if (x === null || x === undefined || x === false || x === true) return;
    if (Array.isArray(x)) return x.forEach((y) => draw(y, kind));
    if (typeof x !== 'object') return void (now += String(x));
    if (typeof x.tag === 'function') return draw(x.tag(x.props), kind);
    const { props: p, tag } = x;
    if (p['aria-hidden']) return;
    const c = (p.class ?? '').split(' ').find((s) => /^x-[a-z]+-/.test(s))?.replace(/^x-[a-z]+-/, '');
    if (tag === 'button') {
      const words = inline(p.children, kind).trim();
      site.act = p.disabled ? 'none' : '';
      if (!p.disabled) p.onClick();
      now += `[${site.act || 'set'}|${words}]`;
    } else if (tag === 'mark') now += `{${inline(p.children, kind)}}`;
    else if (tag === 'sup') now += `^${inline(p.children, kind)} `;
    else if (tag === 'span' && c && c !== 'strength' && c !== 'or' && c !== 'at') now += `(${inline(p.children, kind).trim()})`;
    else if (BLOCKS.has(tag)) {
      flush(kind);
      const mine = c ?? tag;
      draw(p.children, mine);
      flush(mine);
    } else draw(p.children, kind);
  }
  draw(tree, '');
  flush('');
  return out;
}

const panel = (P, props) => lines({ tag: P, props: { a, navigate: (v) => (site.act = `go ${v}`), close() {}, ...props } });
const hash = (s) => createHash('sha256').update(s).digest('hex').slice(0, 16);
const plain = (line) => (line === null || line === undefined ? '' : typeof line === 'string' ? line : line.map((p) => (typeof p === 'string' ? p : (p.text ?? (p.to === undefined || p.to <= p.verse ? label(a, p.verse) : rangeLabel(a, p.verse, p.to - p.verse + 1))))).join(''));
const verse = (osis, c, v) => a.chapterStart[a.bookChapterStart[a.books.findIndex((b) => b.osis === osis)] + c - 1] + v - 1;

const KEEP = {
  aramaic: [['Mark', 5, 41], ['Matt', 5, 22], ['John', 5, 2], ['Dan', 2, 4], ['Gen', 31, 47]],
  wordplay: [['Gen', 2, 7], ['Gen', 29, 34], ['Ps', 2, 9], ['Matt', 16, 18]],
  readings: [['Matt', 5, 22], ['Matt', 17, 21], ['Mark', 16, 9], ['Gen', 4, 8], ['2Kgs', 25, 3], ['Mark', 16, 8], ['Luke', 22, 43], ['Gen', 46, 27]],
  people: [['Exod', 2, 10], ['Matt', 1, 2], ['Acts', 18, 2], ['Matt', 1, 16]],
};
const out = { notes: {}, pages: [], chapters: [], walk: [], stops: 0, closed: '' };
let count = 0;
for (const id of ['aramaic', 'wordplay', 'readings', 'people']) {
  const x = (await at(`ui/extras/${id}.extra.tsx`)).default;
  const code = await at(`ui/extras/${id}/Panel.tsx`);
  const d = await x.load(a);
  const keep = new Set(KEEP[id].map((k) => verse(...k)));
  const mine = (out.notes[id] = { title: x.title, level: x.level ?? 'simple', commentary: x.commentary ?? false, lines: [], pages: {} });
  const text = a.books.map(() => '');
  const pages = Object.fromEntries(LEVELS.map((l) => [l, a.books.map(() => '')]));
  let closed = '';
  for (let v = 0; v < a.n; v++) {
    const line = plain(x.note(v, d));
    text[a.verseBook[v]] += `${v}\t${line}\n`;
    if (!line) continue;
    count++;
    if (x.closed) {
      const c = x.closed(v, d, a);
      closed += `${v}\t${c.line}\t${c.button}\t${c.source}\n`;
    }
    for (const level of LEVELS.slice(LEVELS.indexOf(mine.level))) {
      site.level = level;
      for (const open of id === 'people' ? [false, true] : [false]) {
        site.open = open;
        const ls = panel(code.Panel, { data: d, verse: v });
        pages[level][a.verseBook[v]] += `${v}\n${ls.join('\n')}\n`;
        if (keep.has(v) && !open && level !== 'study') out.pages.push({ id, verse: v, level, lines: ls });
      }
    }
    site.open = false;
  }
  if (closed) out.closed = hash(closed);
  mine.lines = text.map(hash);
  for (const l of LEVELS) mine.pages[l] = pages[l].map(hash);
  if (x.chapterNote) {
    a.books.forEach((b, book) =>
      b.chapters.forEach((_, c) => {
        const chapter = { book, chapter: c + 1 };
        const line = plain(x.chapterNote(chapter, d));
        if (!line) return;
        const levels = LEVELS.map((level) => {
          site.level = level;
          return hash(panel(code.ChapterPanel, { data: d, chapter }).join('\n'));
        });
        out.chapters.push([id, `${book}.${c + 1}`, line, ...levels]);
      }),
    );
  }
  if (id === 'wordplay') {
    // The walk: every stop, as it is after "Next".
    out.stops = d.walk.length;
    site.level = 'study';
    let all = '';
    d.walk.forEach((s, i) => {
      site.stop = i;
      all += `${i}\n${panel(code.Panel, { data: d, verse: 0 }).join('\n')}\n`;
    });
    site.stop = null;
    out.walk = hash(all);
  }
}
writeFileSync(join(here, '../BibleAtlasTests/notes-words-fixtures.json'), `${JSON.stringify(out, null, 1)}\n`);
console.log(`${count} notes on ${a.n} verses; ${out.chapters.length} chapters; ${out.pages.length} pages kept whole`);
