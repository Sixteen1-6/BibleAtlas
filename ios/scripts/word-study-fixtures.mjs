// Writes BibleAtlasTests/word-study-fixtures.json: what the site itself shows in a word
// study, between two linked verses and on the roads between two, which the app must
// equal. The site's own code is run here (web/src/ui/WordStudy.tsx, WordWorld.tsx,
// WordSky.tsx, WhyLinked.tsx, Roads.tsx, web/src/data and web/src/engine/atlas.wasm) and
// drawn as lines of words. Each hash is of many words' or a book's lines.
// Run after changing those files, or after `make data` (Node 22.15 or later, and any
// TypeScript 5 folder to read TSX with):
//   node ios/scripts/word-study-fixtures.mjs <folder of the typescript package> [folder to write the lines themselves to]
// The engine is made by `make wasm`; ATLAS_WASM names one that is kept elsewhere.

import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { createRequire, registerHooks } from 'node:module';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const web = resolve(here, '../../web');
const data = join(web, 'public/data');
const ts = createRequire(import.meta.url)(resolve(process.argv[2] ?? join(web, 'node_modules/typescript')));
const dump = process.argv[3];
if (dump) mkdirSync(dump, { recursive: true });

const files = new Map();
const json = (f) => {
  if (!files.has(f)) files.set(f, JSON.parse(readFileSync(join(data, f), 'utf8')));
  return files.get(f);
};
const LEVELS = ['simple', 'study', 'deep'];

const bin = readFileSync(join(data, 'atlas.bin'));
function atlas() {
  const buf = bin.buffer.slice(bin.byteOffset, bin.byteOffset + bin.byteLength);
  const dv = new DataView(buf);
  const types = [Uint8Array, Uint16Array, Uint32Array, Int16Array, Float32Array, Int32Array];
  const s = {};
  for (let i = 0; i < dv.getUint32(8, true); i++) {
    const p = 16 + i * 32;
    const name = String.fromCharCode(...new Uint8Array(buf, p, 16)).replace(/\0.*$/s, '');
    s[name] = new types[dv.getUint32(p + 16, true)](buf, dv.getUint32(p + 24, true), dv.getUint32(p + 20, true));
  }
  const meta = json('meta.json');
  const n = s.v_book.length;
  const m = s.x_dst.length;
  const xSrc = new Uint32Array(m);
  const xInOff = new Uint32Array(n + 1);
  for (let v = 0; v < n; v++) for (let e = s.x_off[v]; e < s.x_off[v + 1]; e++) (xSrc[e] = v), xInOff[s.x_dst[e] + 1]++;
  for (let v = 0; v < n; v++) xInOff[v + 1] += xInOff[v];
  const next = xInOff.slice();
  const xInEdge = new Uint32Array(m);
  for (let e = 0; e < m; e++) xInEdge[next[s.x_dst[e]]++] = e;
  return {
    meta, books: meta.books, n, version: 'x', lemmas: json('lemmas.json'),
    bookChapterStart: s.vz_bchap, chapterStart: s.vz_chap, verseBook: s.v_book, rank: s.v_rank,
    xOff: s.x_off, xDst: s.x_dst, xSpan: s.x_span, xVotes: s.x_votes, xSrc, xInOff, xInEdge, lOff: s.l_off, lVerse: s.l_verse, lPos: s.l_pos,
  };
}
const a = atlas();
const chapterOf = (() => {
  const by = new Uint32Array(a.n);
  for (let c = 0; c + 1 < a.chapterStart.length; c++) by.fill(c, a.chapterStart[c], a.chapterStart[c + 1]);
  return (v) => by[v];
})();
const row = (v) => {
  const c = chapterOf(v);
  const b = a.verseBook[v];
  return json(`text/${a.books[b].osis}.json`).chapters[c - a.bookChapterStart[b]][v - a.chapterStart[c]];
};

/** What the panels stand on, as little of it as they need. */
globalThis.site = {
  json, row,
  level: 'study',
  /** What the next useState calls give, in order. */
  states: [],
  atLeast: (l) => LEVELS.indexOf(site.level) >= LEVELS.indexOf(l),
  state: (x) => (site.states.length ? site.states.shift() : typeof x === 'function' ? true : x),
  h: (tag, props, ...kids) => ({ tag, props: { ...props, ...(kids.length ? { children: kids.length === 1 ? kids[0] : kids } : {}) } }),
  Fragment: 'fragment',
};
globalThis.window = globalThis;
const url = (f) => JSON.stringify(pathToFileURL(join(web, f)).href);
const signal = 'const signal = (v) => ({ value: v, peek() { return this.value; }, subscribe() {} });';
const HOOKS = `export const useState = (x) => [site.state(x), () => {}]; export const useMemo = (f) => f(); export const useCallback = (f) => f;
  export const useRef = () => ({ current: null }); export const useEffect = () => {}; export const useLayoutEffect = () => {};`;
const STUBS = {
  preact: 'export const Fragment = "fragment"; export const createContext = () => ({});',
  'preact/hooks': HOOKS,
  '@preact/signals': `${signal} export { signal }; export const computed = (f) => signal(f()); export const effect = () => () => {}; export const batch = (f) => f(); export const useSignalEffect = () => {}; export const useSignal = signal;`,
  '../state': `${signal} export const TAP = 'Tap'; export const study = signal(null), marks = signal(null), groupEdges = signal(null), mapMode = signal('arcs'), engine = signal(null), selected = signal(null),
    atlas = signal(null), studyKin = signal(null), path = signal(null), theme = signal(null), view = signal(null), paletteOpen = signal(false); site.study = study;`,
  '../depth': 'export const atLeast = (l) => site.atLeast(l);',
  './Depth': 'export const GoDeeper = (p) => p.children;',
  './mapSlot': 'export const mapSlot = { value: null, peek: () => null };',
  './fetch': 'export const fetchRetry = async (u) => ({ ok: true, json: async () => site.json(u.replace(/^.*?data\\//, "").replace(/\\?.*$/, "")) }); export const retry = (f) => f(); export class LoadError extends Error {}',
  '../data/fetch': 'export const retry = (f) => f(); export const fetchRetry = () => {};',
  './common': `export const useVerseRow = (a, v) => (v === undefined || v === null ? null : site.row(v));
    export const RootChip = (p) => p.a.lemmas.word[p.root] + '|' + p.a.lemmas.gloss[p.root].replace(/\`/g, '');
    export const Provenance = (p) => site.h('credit', null, p.children); export const Snippet = () => null; export const Distribution = () => null;`,
};
/** Parts of the site's files that are not for others, wanted here. */
const PRIVATE = {
  'WordStudy.tsx': 'formRows, ending, formCaption, kinRows, senses, EveryForm, Family',
  'WordWorld.tsx': 'hasLsj, OutsideTheBible',
  'Roads.tsx': 'headline, viaVerse, RoadsNote, RoadCard',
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
    const mine = PRIVATE[u.split('/').at(-1)];
    return { format: 'module', source: outputText + (mine ? `\nexport { ${mine} };` : ''), shortCircuit: true };
  },
});
const at = (f) => import(pathToFileURL(join(web, 'src', f)).href);
const { langName, label, versesWithRoot, linkCount } = await at('data/atlas.ts');
const F = await at('data/forms.ts');
const { getLex } = await at('data/lex.ts');
const { describeMorph } = await at('data/morph.ts');
const { describeVariant, describeVariantNote } = await at('data/variants.ts');
const { rootWorld, ubsIndex, ubsArticle, entriesFor, HANDBOOK_TITLE } = await at('data/world.ts');
const { loadBridges, bridges } = await at('data/bridges.ts');
const { FLAG } = await at('data/text.ts');
const { englishParts, piecesOf } = await at('data/align.ts');
const W = await at('ui/WordStudy.tsx');
const World = await at('ui/WordWorld.tsx');
const { WordSky } = await at('ui/WordSky.tsx');
const { WhyLinked } = await at('ui/WhyLinked.tsx');
const { sharedRoots } = await at('ui/common.tsx');
const R = await at('ui/Roads.tsx');

const SKIP = new Set(['WordWorld', 'WordSky', 'Occurrence', 'Distribution', 'EveryForm', 'Family', 'Definition']);
/** A drawing with its parts drawn too, save those looked at by themselves. */
function draw(x, skip = SKIP) {
  if (Array.isArray(x)) return x.map((y) => draw(y, skip));
  if (!x || typeof x !== 'object') return x;
  if (typeof x.tag === 'function') return skip.has(x.tag.name) ? null : draw(x.tag(x.props), skip);
  if (x.props['aria-hidden']) return null;
  return { tag: x.tag, props: { ...x.props, children: draw(x.props.children, skip) } };
}
const words = (x) => (Array.isArray(x) ? x.map(words).join('') : x === null || x === undefined || typeof x === 'boolean' ? '' : typeof x === 'object' ? words(x.props.children) : String(x));
const said = (x) => words(x).replace(/\s+/g, ' ').trim();
/** Every part of a drawing that fits, in order. */
function all(x, fits, out = []) {
  if (Array.isArray(x)) x.forEach((y) => all(y, fits, out));
  else if (x && typeof x === 'object') {
    if (fits(x)) out.push(x);
    else all(x.props.children, fits, out);
  }
  return out;
}
const isClass = (c) => (x) => (x.props.class ?? '').split(' ').includes(c);
const isTag = (t) => (x) => x.tag === t;
const hash = (s) => createHash('sha256').update(s).digest('hex').slice(0, 16);

const L = a.lemmas;
const rootCount = L.key.length;
const rowsOf = [];
const lex = [];
const world = [];
const forms = [];
for (let r = 0; r < rootCount; r++) {
  forms.push(await F.getForms(a, r));
  lex.push(await getLex(a, r));
  world.push(await rootWorld(a, r));
  rowsOf.push(forms[r] ? W.formRows(forms[r], L.lang[r], L.key[r]) : []);
}
await loadBridges(a);
const kinds = (out, name, text) => {
  out[name] = text.map(hash);
  if (dump) text.forEach((t, i) => writeFileSync(join(dump, `${name}-${i}.txt`), t));
};
const out = { kept: {} };

// ---------------------------------------------------------------- every word by itself
const CHUNK = 500;
const segments = (segs) => {
  const paragraphs = [[]];
  for (const s of segs) s[0] === '\n' && s[2] < 0 ? paragraphs.push([]) : paragraphs.at(-1).push(s);
  return paragraphs.filter((p) => p.length).map((p) => p.map(([t, style, v]) => `${t}~${style}~${v}`).join('^')).join('\n');
};
const roots = [];
for (let r = 0; r < rootCount; r++) {
  const verses = versesWithRoot(a, r);
  site.states = [{ root: r, e: lex[r] }, { root: r, f: forms[r] }, 40];
  site.study.value = { root: r };
  const page = draw(W.WordStudy({ a }));
  const lines = [`${r} ${L.key[r]} ${langName(L, r)}`];
  for (const d of all(page, isTag('dd'))) lines.push(said(d));
  lines.push(said(all(page, isTag('credit'))));
  lines.push(`definition ${lex[r] ? segments(lex[r].d) : ''}`);
  if (forms[r]) {
    const props = { a, r, fm: forms[r], here: -1, hereCode: '', hereGloss: '', total: verses.length };
    site.states = [false, false];
    lines.push(`forms ${said(draw(W.EveryForm(props))).replace(/ See every form ›$/, '')}`);
    if (rowsOf[r].length > 1) {
      site.states = [true, true];
      const open = draw(W.EveryForm(props));
      const drawn = all(open, isClass('formrow')).map(said);
      rowsOf[r].forEach((x, i) => {
        const vs = F.versesWithForm(a, r, forms[r], x.forms);
        lines.push(`${drawn[i]} / ${W.formCaption(x, rowsOf[r], L.word[r])} ${vs.length}`);
      });
    }
    site.states = [true];
    const family = W.Family({ a, r, fm: forms[r] });
    if (family) {
      const parts = draw(family);
      lines.push(said(all(parts, isTag('h3'))));
      site.states = [true];
      for (const k of all(draw(family), isClass('kinrow'))) lines.push(said(k));
      lines.push(said(all(parts, isClass('more')).at(-1)).replace(/^.*\(([\d,]+ verses)\)$/, '$1'));
      site.states = [];
    }
  }
  const w = world[r];
  if (w && World.hasLsj(w)) {
    const box = draw(World.OutsideTheBible({ w, id: '', open: true, onToggle() {} }));
    lines.push(said(all(box, isClass('ww-line'))[0]).replace(/ (More|Show less)$/, ''));
    lines.push(all(box, (x) => ['li', 'p', 'credit'].includes(x.tag) && !isClass('ww-line')(x)).map(said).join('|'));
  }
  if (w) lines.push(`things ${entriesFor(a, w, r).map((l) => l[0]).join(',')}`);
  roots.push(`${lines.join('\n')}\n`);
}
kinds(out, 'roots', Array.from({ length: Math.ceil(rootCount / CHUNK) }, (_, i) => roots.slice(i * CHUNK, (i + 1) * CHUNK).join('')));
for (const k of ['G0026', 'H2617A', 'G2316']) if (L.key.includes(k)) out.kept[k] = roots[L.key.indexOf(k)];

// ---------------------------------------------------------------- every word of every verse
const inVerse = a.books.map(() => '');
for (let v = 0; v < a.n; v++) {
  let t = `${v}\n`;
  const english = englishParts(row(v)[0]).filter((p) => p.word >= 0).map((p) => p.text);
  row(v)[1].forEach((w, pos) => {
    const r = w[3];
    if (r < 0) return;
    const greek = L.lang[r] === 'G';
    const f = forms[r] ? F.formAt(a, r, forms[r], v, pos) : -1;
    const i = rowsOf[r].findIndex((x) => x.forms.has(f));
    const ending = !greek && i >= 0 && !rowsOf[r][i].grammar.includes('pronoun suffix') ? W.ending(w[4], L.key[r], w[2]) : '';
    t += `${pos} ${describeMorph(w[4], w[5] & FLAG.aramaic ? 'A' : greek ? 'G' : 'H', L.key[r])} ${i} ${ending}`;
    if (w[5] & FLAG.variant && w[6]) {
      const x = describeVariant(w[6].k, greek, w[6].e, !!(w[5] & FLAG.significant));
      t += ` / ${x.significant} ${x.summary} ${x.witnesses.join('; ')}${w[6].v ? ` ${describeVariantNote(w[6].v, greek)}` : ''}`;
    }
    if (world[r]?.u) t += ` / ${entriesFor(a, world[r], r, v).map((l) => l[0]).join(',')}`;
    // The BSB's words of the same color.
    const al = row(v)[2];
    const mine = al ? piecesOf(al.w[pos], w[0], w[2]).map((p) => p[2]).filter((g) => g >= 0) : [];
    if (mine.length) t += ` = ${english.filter((_, i) => mine.includes(al.e[i])).join(' ')}`;
    t += '\n';
  });
  inVerse[a.verseBook[v]] += t;
}
kinds(out, 'words', inVerse);

// ---------------------------------------------------------------- the page in a verse, and its echoes
const EVERY = 211;
const pages = a.books.map(() => '');
const verse = (osis, c, v) => a.chapterStart[a.bookChapterStart[a.books.findIndex((b) => b.osis === osis)] + c - 1] + v - 1;
const also = new Set([['Ps', 22, 16], ['John', 1, 1], ['John', 3, 16], ['Gen', 1, 1], ['Ps', 3, 1], ['Mark', 16, 9], ['Matt', 6, 13], ['Dan', 2, 4], ['Ruth', 1, 16], ['Heb', 1, 3]].map((x) => verse(...x)));
let echoes = 0;
for (let v = 0; v < a.n; v++) {
  if (v % EVERY && !also.has(v)) continue;
  let t = `${v}\n`;
  const seen = new Set();
  row(v)[1].forEach((w, pos) => {
    const r = w[3];
    if (r < 0 || seen.has(r)) return;
    seen.add(r);
    for (site.level of ['study', 'deep']) {
      site.states = [{ root: r, e: lex[r] }, { root: r, f: forms[r] }, 40];
      site.study.value = { root: r, verse: v, pos };
      const page = draw(W.WordStudy({ a }));
      const facts = all(page, isClass('facts')).at(-1);
      t += `${pos} ${site.level} ${said(all(page, isTag('h3'))[0])} ${all(facts, isTag('dd')).map(said).join(' / ')} ${all(page, isClass('variantbox')).flatMap((x) => [x.props.children].flat()).map(said).filter(Boolean).join(' ')}\n`;
    }
    site.level = 'study';
    site.states = [{ key: `${r}:${v}`, n: 1e9 }, null];
    const sky = WordSky({ a, root: r, verse: v });
    site.states = [];
    if (!sky) return;
    const drawn = draw(sky);
    t += `${said(all(drawn, isTag('h3')))} / ${said(all(drawn, isClass('ws-lede')))}\n`;
    for (const e of all(drawn, isClass('ws-row'))) {
      echoes++;
      const known = all(e, isClass('ws-known')).length;
      t += `${said(all(e, isClass('ref'))).replace(/already linked$/, '')}${known ? ' already linked' : ''} / ${said(all(e, isClass('vt')))} ${said(all(e, isClass('ws-note')))}\n`;
    }
    out.how ??= said(all(drawn, isTag('credit')));
  });
  pages[a.verseBook[v]] += t;
  if (v === verse('John', 3, 16)) out.kept.john = t;
}
kinds(out, 'pages', pages);
out.every = EVERY;
out.also = [...also].sort((x, y) => x - y);

// ---------------------------------------------------------------- the handbooks
const index = await ubsIndex(a);
let books = '';
for (let i = 0; i < index.entries.length; i++) {
  const [b, , title, lead] = index.entries[i];
  books += `${title} / ${lead} / ${HANDBOOK_TITLE[b]}\n`;
  for (const [heading, segs] of await ubsArticle(a, i)) books += `${heading}\n${segments(segs)}\n`;
}
kinds(out, 'handbooks', [books]);

// ---------------------------------------------------------------- two linked verses
const links = a.books.map(() => '');
const isOT = (v) => a.books[a.verseBook[v]].testament === 'OT';
let bridged = 0;
for (let v = 0; v < a.n; v += 3) {
  const [s, e] = [a.xOff[v], Math.min(a.xOff[v + 1], a.xOff[v] + 8)];
  for (let i = s; i < e; i++) {
    const u = a.xDst[i];
    if (u === v) continue;
    let t = `${v} ${u}`;
    if (isOT(v) === isOT(u)) t += ` ${sharedRoots(a, row(v), row(u)).map((r) => L.key[r]).join(' ')}`;
    else {
      const found = isOT(v) ? bridges(a, row(v), row(u)) : bridges(a, row(u), row(v));
      t += ` ${found.map((b) => `${L.key[b.hebrew]}>${L.key[b.greek]}`).join(' ')}`;
      if (found.length) {
        bridged++;
        // The table has come, and the rest is open.
        site.states = [0, true];
        const why = draw(WhyLinked({ a, from: v, to: u }));
        t += ` / ${all(why, isClass('br-says')).map((x) => said([x.props.children].flat().filter((k) => k?.tag !== 'button'))).join(' / ')}`;
        out.bridgeNote ??= said(all(why, isClass('br-note')));
        out.bridgeCredit ??= said(all(why, isTag('credit')));
      }
    }
    links[a.verseBook[v]] += `${t}\n`;
  }
}
kinds(out, 'links', links);

// ---------------------------------------------------------------- roads
const { instance } = await WebAssembly.instantiate(readFileSync(process.env.ATLAS_WASM ?? join(web, 'src/engine/atlas.wasm')), {});
const x = instance.exports;
{
  const p = x.atlas_alloc(bin.length);
  new Uint8Array(x.memory.buffer, p, bin.length).set(bin);
  if (x.atlas_load(p, bin.length) !== a.n) throw new Error('the engine did not load');
  x.atlas_free(p, bin.length);
}
function paths(from, to, least) {
  const k = x.atlas_paths(from, to, least, 3);
  if (k < 0) throw new Error(`paths ${k}`);
  const o = new Uint32Array(x.memory.buffer, x.atlas_out_ptr(), x.atlas_out_len());
  const list = [];
  for (let r = 0, i = 1; r < k; r++) {
    const n = o[i];
    list.push({ verses: Array.from(o.subarray(i + 1, i + 1 + n)), edges: Array.from(o.subarray(i + 1 + n, i + 2 * n)), ms: 0 });
    i += 2 * n;
  }
  return list;
}
const pairs = [[['Gen', 3, 15], ['Rev', 12, 9]], [['Gen', 22, 8], ['John', 1, 29]], [['Isa', 7, 14], ['Matt', 1, 23]], [['Exod', 12, 13], ['1Cor', 5, 7]], [['Ps', 110, 1], ['Heb', 1, 13]]].map(([f, t]) => [verse(...f), verse(...t)]);
// The same pairs every time, spread over the Bible.
let seed = 7;
const some = () => (seed = (seed * 48271) % 2147483647) % a.n;
while (pairs.length < 100) pairs.push([some(), some()]);
let walked = '';
for (const [f, t] of pairs) {
  for (const least of [1, 5, 20]) {
    walked += `${f} ${t} ${least}`;
    const lone = [f, t].find((v) => linkCount(a, v) === 0);
    const list = f === t || lone !== undefined ? [] : paths(f, t, least);
    if (lone !== undefined) walked += ` ${label(a, lone)} is alone`;
    walked += '\n';
    if (!list.length) continue;
    walked += `${R.headline(a, list, least)}\n`;
    list.forEach((r, i) => {
      const card = draw(R.RoadCard({ a, road: r, i, checked: false, tabbable: false }), new Set(['NightStrip']));
      walked += `${r.verses.join(' ')} / ${r.edges.join(' ')} / ${r.edges.map((e) => a.xVotes[e]).join(' ')} / ${card.props['aria-label'].replace(/\u00a0/g, ' ')}\n`;
    });
    walked += `${all(draw(R.RoadsNote({ list, at: least, onRetry() {} })), isTag('p')).map(said).join(' ').replace(/ Try with every link$/, '').replace(' Pick one to light it on the map.', '')}\n`;
  }
}
kinds(out, 'roads', [walked]);
out.pairs = pairs.length;

writeFileSync(join(here, '../BibleAtlasTests/word-study-fixtures.json'), `${JSON.stringify(out, null, 1)}\n`);
console.log(`${rootCount} words; ${a.n} verses; ${echoes} echoes; ${bridged} bridged links; ${pairs.length} pairs of verses`);
