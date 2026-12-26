// Writes BibleAtlasTests/deep-fixtures.json: what the site itself shows for the
// notes of the Deep level (figures, structure, patterns, seen, grammar and
// peshitta), which the app must equal exactly. The site's own extras
// (web/src/ui/extras/<id>.extra.tsx and their panels) are run here on every verse
// and drawn as lines of words, once as a page opens and once with everything on it
// opened. A book is one hash; a few pages are kept whole, to read when one differs.
// Run after changing those folders, or after `make data` (Node 22.15 or later, and any
// TypeScript 5 folder to read TSX with; a second folder gets every page as text):
//   node ios/scripts/deep-fixtures.mjs <folder of the typescript package> [folder]

import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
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
const chapterAt = [];
a.books.forEach((b, book) => b.chapters.forEach((n, c) => { for (let i = 0; i < n; i++) chapterAt.push([book, c, i]); }));
/** A verse as the site's text files have it. */
const row = (v) => {
  const [b, c, i] = chapterAt[v];
  return json(`text/${a.books[b].osis}.json`).chapters[c][i];
};

/** What the panels stand on, as little of it as they need. A press is written down, not done. */
globalThis.site = {
  json,
  row,
  /** Whether what opens on a page is open. */
  open: false,
  act: '',
  now: null,
  h: (tag, props, ...kids) => ({ tag, props: { ...props, ...(kids.length ? { children: kids.length === 1 ? kids[0] : kids } : {}) } }),
  Fragment: 'fragment',
  chapter: (book, chapter) => json(`text/${a.books[book].osis}.json`).chapters[chapter - 1],
};

globalThis.document = { getElementById: () => null };

const url = (f) => JSON.stringify(pathToFileURL(join(web, f)).href);
const kit = `import { label, rangeLabel } from ${url('src/data/atlas.ts')};
  export const refName = (a, v, to) => (to === undefined || to <= v ? label(a, v) : rangeLabel(a, v, to - v + 1));
  export const usePassage = (a, v, to = v) => { const out = []; for (let i = v; i <= to; i++) out.push(site.row(i)); return out; };
  export const showSources = (w) => { site.act = 'source ' + w; };
  export const openWord = (r) => { site.act = 'word ' + r; };
  export const Lead = (p) => site.h('p', null, p.children);
  export const SourceNote = (p) => site.h('p', null, 'source: ', p.children);
  export const Unsure = (p) => site.h('span', { class: 'xt-unsure' }, p.children);
  export const SideBySide = (p) => p.children;
  export const Passage = (p) => site.h('p', null, 'passage ', String(p.from), p.to === undefined || p.to <= p.from ? '' : '-' + p.to, p.note ? ' ' + p.note : '');
  export const Facts = (p) => p.rows.map(([k, v]) => site.h('p', null, k, ': ', v));`;
const STUBS = {
  '@preact/signals': 'export const signal = (x) => ({ value: x, peek() { return this.value; } });',
  'preact/hooks': `const slot = (make) => { const c = site.now, i = c.i++; if (!(i in c.slots)) c.slots[i] = make(); return i; };
    const first = (x) => typeof x === 'function' ? Object.assign(new Set(), { has: () => site.open }) : x === false ? site.open : x;
    export const useState = (x) => { const c = site.now, i = slot(() => first(x)); return [c.slots[i], (y) => { c.slots[i] = y; c.changed = true; }]; };
    export const useRef = () => ({}); export const useEffect = (f) => { site.now.effects.push(f); };`,
  './lazy': 'export const Waiting = () => null; export const lazyCode = (f) => f; export const useCode = () => ({});',
  '../lazy': 'export const NotLoaded = () => { throw new Error("not loaded"); };',
  './first-move': 'export const readerHere = async () => {};',
  './figures/MapArcs': 'export const startMapArcs = () => {};',
  './structure/MapArcs': 'export const startMapArcs = () => {};',
  './data': 'export const loadJson = async (a, f) => site.json(f);',
  '../data': 'export const loadJson = async (a, f) => site.json(f); export const useJson = (a, f) => (f ? site.json(f) : undefined); export const retryFailed = () => {};',
  '../kit': kit,
  '../open': 'export const openExtra = (id) => { site.act = "extra " + id; };',
  '../../common': `export const OrigLine = (p) => site.h('p', null, 'original ' + p.v + ': ' + p.row[1].filter((w) => !(w[5] & 2)).map((w) => (p.mark.has(w[3]) ? '{' + w[0] + '}' : w[0])).join(' '));
    export const RootChip = (p) => site.h('p', null, 'word ' + p.root);`,
  './Strip': 'export { Strip } from "../figures/Strip";',
  '../figures/Strip': `const n = (x) => Number(x.toFixed(3));
    export const Strip = (p) => site.h('p', null, 'strip ' + JSON.stringify([p.ticks.map((t) => [t.label, t.letter ?? '', !!t.here]), p.arcs.map((x) => [n(x.from), n(x.to), x.style, x.pair]), !!p.stair, (p.spans ?? []).map((s) => [n(s.from), n(s.to), s.label]), p.centre === undefined ? -1 : p.centre, p.label]));`,
  '../../commentary/Gate': `export const CommentaryFoot = () => site.h('p', null, 'foot: Commentary, not God’s Word');
    export const Commentary = (p) => [site.h('p', null, 'closed: ', p.line, ' [' + p.button + ']'), p.children];`,
  '../../../state': 'export const selected = { peek: () => null };',
  '../../../data/text': `export const FLAG = { otherEditions: 2 }; export const loadChapter = (a, b, c) => ({ then: (f) => f({ verses: site.chapter(b, c) }) });`,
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

const BLOCKS = new Set(['p', 'h3', 'h4', 'li', 'ul', 'ol', 'dl', 'dt', 'dd', 'div', 'section', 'figure', 'figcaption', 'blockquote', 'details', 'summary']);

/** A component, drawn until nothing on it changes. */
function drawn(C, props) {
  const c = { slots: [], i: 0, effects: [], changed: false };
  let tree;
  for (let turn = 0; ; turn++) {
    Object.assign(c, { i: 0, effects: [], changed: false });
    site.now = c;
    tree = C(props);
    if (turn === 0) c.effects.forEach((f) => f());
    if (!c.changed) return tree;
  }
}

/** A panel as lines of words. A key is [what it does|its words], a link [its address|its words],
 * marked words {so}, a letter over a word ^so, words set apart in their line ‹so›. What is only
 * for a screen reader or only for the eye is left out. */
function lines(tree) {
  const out = [];
  let now = '';
  const flush = () => {
    if (now.trim()) out.push(now.trim().replace(/\s+/g, ' '));
    now = '';
  };
  const inline = (kids) => {
    const before = now;
    now = '';
    draw(kids);
    const words = now;
    now = before;
    return words;
  };
  function draw(x) {
    if (x === null || x === undefined || x === false || x === true) return;
    if (Array.isArray(x)) return x.forEach(draw);
    if (typeof x !== 'object') return void (now += String(x));
    if (typeof x.tag === 'function') return draw(drawn(x.tag, x.props));
    const { props: p, tag } = x;
    if (tag === 'sup') return void (now += `^${inline(p.children)}`);
    if (p['aria-hidden'] || p.class === 'sr-only') return;
    if (tag === 'button') {
      const words = inline(p.children).trim();
      site.act = '';
      p.onClick({});
      now += `[${site.act || 'set'}|${words}]`;
    } else if (tag === 'a') now += `[${p.href}|${inline(p.children).trim()}]`;
    else if (tag === 'mark') now += `{${inline(p.children)}}`;
    else if (tag === 'span' && p.class) now += `‹${inline(p.children).trim()}›`;
    else if (BLOCKS.has(tag)) {
      flush();
      draw(p.children);
      flush();
    } else draw(p.children);
  }
  draw(tree);
  flush();
  return out;
}

const panel = (P, props) => lines({ tag: P, props: { a, navigate: (v) => (site.act = `go ${v}`), close() {}, ...props } });
const hash = (s) => createHash('sha256').update(s).digest('hex').slice(0, 16);
const verse = (osis, c, v) => a.chapterStart[a.bookChapterStart[a.books.findIndex((b) => b.osis === osis)] + c - 1] + v - 1;

const KEEP = {
  figures: [['Ps', 1, 6], ['Isa', 6, 10], ['Matt', 5, 13]],
  structure: [['Ps', 8, 1], ['1Sam', 16, 14]],
  patterns: [['Gen', 1, 4], ['Matt', 14, 2]],
  seen: [['Gen', 1, 1], ['Ps', 19, 1]],
  grammar: [['Rom', 12, 1], ['Gen', 2, 17], ['Titus', 3, 1]],
  peshitta: [['John', 3, 16], ['John', 7, 53], ['Rev', 1, 1]],
};
/** Everything a note reads, there from the start. */
const FILL = {
  figures(d) {
    const m = new Map();
    a.books.forEach((b) => b.chapters.forEach((_, c) => {
      const f = `extras/figures/ch/${b.osis}.${c + 1}.json`;
      if (existsSync(join(data, f))) m.set(f, json(f));
    }));
    d.files.value = m;
  },
  seen(d) {
    const m = new Map();
    a.books.forEach((b) => b.chapters.forEach((_, c) => {
      const f = `extras/figures-seen/ch/${b.osis}.${c + 1}.json`;
      if (existsSync(join(data, f))) m.set(f, json(f));
    }));
    d.books.value = m;
  },
  structure: (d) => books(d, 'structure'),
  patterns: (d) => books(d, 'patterns'),
};
function books(d, id) {
  const m = new Map();
  for (const b of a.books) {
    const f = `extras/${id}/${b.osis}.json`;
    if (existsSync(join(data, f))) m.set(b.osis, new Map(json(f).notes.map((n) => [n.id, n])));
  }
  d.books.value = m;
}

const folder = process.argv[3];
if (folder) mkdirSync(folder, { recursive: true });
const out = { notes: {}, pages: [], chapters: [] };
for (const id of ['figures', 'structure', 'patterns', 'seen', 'grammar', 'peshitta']) {
  const x = (await at(`ui/extras/${id}.extra.tsx`)).default;
  const code = await at(`ui/extras/${id}/Panel.tsx`);
  const d = await x.load(a);
  FILL[id]?.(d);
  const keep = new Set(KEEP[id].map((k) => verse(...k)));
  const text = a.books.map(() => '');
  const pages = [false, true].map(() => a.books.map(() => ''));
  let closed = '';
  let count = 0;
  for (let v = 0; v < a.n; v++) {
    const line = x.note(v, d) ?? '';
    if (typeof line !== 'string') throw new Error(`${id} names a verse in its line`);
    text[a.verseBook[v]] += `${v}\t${line}\n`;
    if (!line) continue;
    count++;
    if (x.closed) {
      const c = x.closed(v, d, a);
      closed += `${v}\t${c.line}\t${c.button}\t${c.source}\n`;
    }
    for (const open of [false, true]) {
      site.open = open;
      const ls = panel(code.Panel, { data: d, verse: v });
      pages[Number(open)][a.verseBook[v]] += `${v}\n${ls.join('\n')}\n`;
      if (keep.has(v) && open) out.pages.push({ id, verse: v, line, lines: ls });
    }
  }
  if (folder) a.books.forEach((b, i) => { for (const k of [0, 1]) if (pages[k][i]) writeFileSync(join(folder, `${id}.${b.osis}.${k}.txt`), pages[k][i]); });
  out.notes[id] = { title: x.title, level: x.level, commentary: !!x.commentary, count, lines: text.map(hash), pages: pages.map((p) => p.map(hash)), closed: closed ? hash(closed) : '' };
  if (x.chapterNote) {
    site.open = true;
    a.books.forEach((b, book) => {
      const all = b.chapters.map((_, c) => {
        const chapter = { book, chapter: c + 1 };
        const line = x.chapterNote(chapter, d);
        return `${c + 1}\t${line ?? ''}\n${line ? panel(code.ChapterPanel, { data: d, chapter }).join('\n') : ''}\n`;
      }).join('');
      if (folder) writeFileSync(join(folder, `${id}.${b.osis}.chapters.txt`), all);
      out.chapters.push(hash(all));
    });
  }
  console.log(`${id}: ${count} verses`);
}
writeFileSync(join(here, '../BibleAtlasTests/deep-fixtures.json'), `${JSON.stringify(out, null, 1)}\n`);
