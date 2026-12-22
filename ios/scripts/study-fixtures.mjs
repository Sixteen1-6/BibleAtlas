// Writes BibleAtlasTests/study-fixtures.json: what the site's own study notes,
// "Life in Bible times" and "Old Bible dictionaries" say on every verse, which
// the app must equal exactly (StudyTests). The site's extras, their panels and
// its dictionary reader (web/src/ui/Dictionary.tsx) are run here and drawn as
// lines of words. A book is one hash of its verses' lines, a chapter one hash of
// its pages at Study and at Deep, a letter one hash of its dictionary entries; a few
// pages are kept in full.
// Run after changing those files, or after `make data` (Node 22.15 or later,
// and any TypeScript 5 folder to read TSX with):
//   node ios/scripts/study-fixtures.mjs <folder of the typescript package>

import { createHash } from 'node:crypto';
import { existsSync, readFileSync, realpathSync, writeFileSync } from 'node:fs';
import { createRequire, registerHooks } from 'node:module';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const web = realpathSync(join(here, '../../web'));
const data = join(web, 'public/data');
const ts = createRequire(import.meta.url)(resolve(process.argv[2] ?? join(web, 'node_modules/typescript')));

const files = new Map();
const json = (f) => {
  if (!files.has(f)) files.set(f, JSON.parse(readFileSync(join(data, f), 'utf8')));
  return files.get(f);
};
/** What the panels stand on, as little of it as they need. `open` is what every
 * fold starts as; `nul` the open entry or the picked letter; `query` the search. */
globalThis.site = {
  json, level: 'study', open: false, nul: null, query: '', loaded: new Map(), waiting: [],
  h: (tag, props, ...kids) => ({ tag, props: { ...props, children: kids } }), Fragment: 'fragment',
};
const real = (f) => JSON.stringify(pathToFileURL(join(web, 'src', f)).href);
const ORDER = "const order = ['simple', 'study', 'deep']; const at = (l) => order.indexOf(site.level) >= order.indexOf(l);";
/** By the name of a package, or by the file under web/src. */
const STUBS = {
  preact: '',
  'preact/hooks': `export const useState = (x) => [x === false ? site.open : x === null ? site.nul : x === '' ? site.query : x, () => {}];
    export const useRef = () => ({ current: null }); export const useEffect = () => {}; export const useLayoutEffect = () => {};`,
  '@preact/signals': 'export const signal = (value) => ({ value, peek() { return this.value; } });',
  'state.ts': 'export const selected = { peek: () => null };',
  'depth.ts': `${ORDER} export const atLeast = at;`,
  'data/fetch.ts': `export class LoadError extends Error {}
    export const fetchRetry = async (url) => ({ ok: true, json: async () => site.json(url.replace(/^\\/data\\/|\\?.*$/g, '')) });`,
  // The site's own loaders, with what they load ready the next time the page is drawn.
  'data/shelf.ts': `export * from ${real('data/shelf.ts').replace(/"$/, '?real"')};
    export const useLoaded = (key, load) => {
      if (key === null) return undefined;
      if (!site.loaded.has(key)) site.waiting.push(load().then((v) => site.loaded.set(key, v)));
      return site.loaded.get(key);
    };`,
  'ui/commentary/Gate.tsx': `export const CommentaryFoot = () => site.h('foot', null, 'Commentary, not God’s Word');
    export const Commentary = (p) => [site.h('closed', null, p.line, ' | ', p.button), p.children];`,
  'ui/extras/level.ts': `${ORDER} export const levelAtLeast = at;`,
  'ui/extras/first-move.ts': 'export const readerHere = async () => {};',
  'ui/extras/lazy.tsx': 'export const NotLoaded = () => { throw new Error("not loaded"); }; export const Waiting = NotLoaded; export const lazyCode = (x) => x; export const useCode = () => ({});',
  'ui/extras/data.ts': `export const loadJson = async (a, f) => site.json(f); export const useJson = (a, f) => (f ? site.json(f) : undefined);
    export const useJsonAll = (a, fs) => fs.map((f) => site.json(f)); export const retryFailed = () => {};`,
  'ui/extras/kit.tsx': `import { label, rangeLabel } from ${real('data/atlas.ts')};
    export const refName = (a, v, to) => (to === undefined || to <= v ? label(a, v) : rangeLabel(a, v, to - v + 1));
    export const verseHash = (a, v) => String(v); export const showSources = () => {};
    export const Lead = (p) => site.h('lead', null, p.children); export const SourceNote = (p) => site.h('source', null, p.children);
    export const Facts = (p) => p.rows.map(([k, v]) => site.h('fact', null, k, ' | ', v));`,
};
registerHooks({
  resolve(name, context, next) {
    if (name in STUBS) return { url: `stub:${name}`, shortCircuit: true };
    if (name.endsWith('.css')) return { url: 'stub:preact', shortCircuit: true };
    if (name.startsWith('.') && context.parentURL?.startsWith('file:')) {
      for (const end of ['.ts', '.tsx']) {
        const at = new URL(name + end, context.parentURL);
        const file = fileURLToPath(at);
        if (!existsSync(at)) continue;
        const own = file.slice(join(web, 'src/').length);
        return { url: own in STUBS ? `stub:${own}` : at.href, shortCircuit: true };
      }
    }
    return next(name, context);
  },
  load(url, context, next) {
    if (url.startsWith('stub:')) return { format: 'module', source: STUBS[url.slice(5)], shortCircuit: true };
    if (!/\/web\/src\/.*\.tsx?(\?real)?$/.test(url)) return next(url, context);
    const code = readFileSync(fileURLToPath(url), 'utf8').replaceAll('import.meta.env.BASE_URL', '"/"');
    const { outputText } = ts.transpileModule(code, { compilerOptions: { target: 'ES2022', module: 'ESNext', jsx: 'react', jsxFactory: 'site.h', jsxFragmentFactory: 'site.Fragment', verbatimModuleSyntax: false }, fileName: fileURLToPath(url) });
    return { format: 'module', source: outputText, shortCircuit: true };
  },
});
const at = (f) => import(pathToFileURL(join(web, 'src', f)).href);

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
  return { books: json('meta.json').books, n: s.v_book.length, bookChapterStart: s.vz_bchap, chapterStart: s.vz_chap, verseBook: s.v_book, version: '' };
}
const a = atlas();
const hash = (s) => createHash('sha256').update(s).digest('hex').slice(0, 16);

/** Which lines of a panel are kept, by their class or, for the rest, their tag. */
const KINDS = {
  'x-notes-h': 'h', 'x-notes-p': 'p', 'x-customs-title': 'h', 'x-customs-quote': 'quote', 'x-customs-p': 'p', 'x-customs-more': 'more', 'x-customs-from': 'from',
  'x-dictionary-head': 'item', 'dict-text': 'text', 'dict-name': 'h', 'dict-twin': 'twin', 'dict-refs': 'refs', 'dict-sub': 'sub', 'muted dict-sub': 'sub', 'muted dict-count': 'count',
  'dict-credit': 'credit', 'dict-start': 'start', summary: 'fold', lead: 'lead', source: 'source', fact: 'fact', foot: 'foot', closed: 'closed', h3: 'h',
};
/** An element as lines: what kind of line, a tab, its words. */
function lines(root) {
  const out = [];
  const draw = (x, list, open) => {
    if (x === null || x === undefined || x === false || x === true) return '';
    if (Array.isArray(x)) return x.map((y) => draw(y, list, open)).join('');
    if (typeof x !== 'object') return String(x);
    if (typeof x.tag === 'function') return draw(x.tag(x.props), list, open);
    const p = x.props, c = p.class ?? '';
    const kids = () => draw(p.children, ['ul', 'ol'].includes(x.tag) ? x.tag : list, x.tag === 'details' ? !!p.open : open);
    if (p['aria-hidden']) return '';
    if (p['data-lv'] !== undefined) return `[${p['data-lv']}|${p.title ? `${p.title}|` : ''}${kids()}]`;
    if (x.tag === 'a') return `<${p.href}|${kids()}>`;
    if (x.tag === 'em') return `{${kids()}}`;
    if (c === 'x-dictionary-from') return ` | ${kids()}`;
    let kind = KINDS[c] ?? KINDS[x.tag];
    if (x.tag === 'li' && c === '') kind = list;
    if (x.tag === 'p' && c === '') kind = 'p';
    if (c === 'shelf-back') return '';
    const words = kids();
    if (!kind || !words.trim()) return words;
    out.push(`${kind}${x.tag === 'summary' ? (open ? ' open' : ' closed') : ''}\t${words.trim()}`);
    return '';
  };
  draw(root, '', false);
  return out;
}
const draw = (tag, props) => lines({ tag, props: { ...props, children: [] } });

const out = { extras: {}, dictionaries: {}, search: {}, pages: {} };
const verse = (osis, c, v) => a.chapterStart[a.bookChapterStart[a.books.findIndex((b) => b.osis === osis)] + c - 1] + v - 1;
const KEEP = new Set([['Gen', 1, 1], ['Gen', 24, 2], ['Exod', 16, 13], ['Ps', 23, 1], ['Luke', 2, 7], ['John', 3, 16], ['Rev', 22, 21]].map((x) => verse(...x)));
for (const id of ['notes', 'customs', 'dictionary']) {
  const extra = (await at(`ui/extras/${id}.extra.tsx`)).default;
  const { Panel } = await at(`ui/extras/${id}/Panel.tsx`);
  const d = await extra.load(a);
  if (id === 'dictionary') for (let b = 0; b < a.books.length; b++) await d.want(b);
  const books = [], chapters = [];
  let on = 0, longest = 0;
  for (let b = 0; b < a.books.length; b++) {
    let said = '';
    for (let c = a.bookChapterStart[b]; c < a.bookChapterStart[b + 1]; c++) {
      let text = '';
      for (let v = a.chapterStart[c]; v < a.chapterStart[c + 1]; v++) {
        const line = extra.note(v, d);
        said += `${v}\t${line ?? ''}\n`;
        if (line === null) continue;
        on++;
        longest = Math.max(longest, line.length);
        const shut = extra.closed(v, d, a);
        const page = [`closed\t${shut.line} | ${shut.button}`];
        if (shut.source !== lines({ tag: 'source', props: { children: [shut.source] } })[0].slice(7)) throw new Error('a closed state with another source');
        for (const level of ['study', 'deep']) {
          site.level = level;
          site.open = level === 'deep'; // long entries: folded at first, then after "Read all"
          page.push(level, ...draw(Panel, { a, data: d, verse: v, navigate() {}, close() {} }));
        }
        text += `${v}\n${page.join('\n')}\n`;
        if (KEEP.has(v)) out.pages[`${id} ${v}`] = page;
      }
      chapters.push(hash(text));
    }
    books.push(hash(said));
  }
  out.extras[id] = { title: extra.title, level: extra.level, commentary: extra.commentary, on, books, chapters };
  console.log(`${id}: ${on} verses, the longest line ${longest} characters`);
}

// The dictionary reader: its first page, a letter, a search, and every entry.
const { Dictionary } = await at('ui/Dictionary.tsx');
const shelf = json('shelf.json');
site.open = false;
async function reader(dict, term) {
  for (;;) {
    site.waiting = [];
    const got = draw(Dictionary, { a, shelf, dict, term });
    if (!site.waiting.length) return got;
    await Promise.all(site.waiting);
  }
}
const QUERIES = ['holy spirit', 'manna', '1 cor', 'sea', 'ark', 'zz', 'Élam', 'baal peor'];
const LIST = await at('data/shelf.ts');
for (const dict of ['easton', 'smith']) {
  site.level = 'study';
  site.nul = null;
  const first = await reader(dict, null);
  const index = json(`dict/${dict}/index.json`);
  const by = new Map();
  site.level = 'deep';
  for (const [, slug] of index) {
    const k = slug[0];
    const page = (await reader(dict, slug)).filter((l) => !/^(sub|credit|count|start)\t/.test(l));
    by.set(k, `${by.get(k) ?? ''}${slug}\n${page.join('\n')}\n`);
    if (['quails', 'medicine', 'judah-tribe-of'].includes(slug)) out.pages[`${dict}/${slug}`] = page;
  }
  out.dictionaries[dict] = { first, entries: index.length, letters: [...by].map(([k, s]) => [k, hash(s)]) };
  out.search[dict] = QUERIES.map((q) => [q, ...LIST.searchIndex(index, q).map((r) => r[1])]);
}
writeFileSync(join(here, '../BibleAtlasTests/study-fixtures.json'), `${JSON.stringify(out, null, 0).replaceAll('],"', '],\n"')}\n`);
