// Writes BibleAtlasTests/bible-notes-fixtures.json: what the site itself says and
// shows for Quotations, Prophecy and fulfilment, and Parallel passages, which the
// app must equal exactly, and the colored links its map draws for them. The
// site's own files are run here (web/src/ui/extras/{quotes,prophecies,parallels},
// ui/mapKinds.ts), with a few lines in place of the page they stand in.
//   lines: one hash a book, over the line under every verse;
//   pages: one hash a chapter, over the panel of every verse that has one;
//   kinds: one hash a book, over the colored links of every verse;
//   kept:  a few panels in full, to see what differs.
// Each at Simple, at Study, at Deep before the commentary notice and after it.
// Run after changing those folders or after `make data` (Node 22.15 or later, and
// any TypeScript 5 folder to read TSX with):
//   node ios/scripts/bible-notes-fixtures.mjs <folder of the typescript package>
// To print one panel: add <quotes|prophecies|parallels> <verse> <mode 0 to 3>.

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

// ---------------------------------------------------------------- a small Preact

/** What each part of the panel being drawn remembers, by where it stands. */
let parts = new Map();
let part = null;
let changed = false;
const same = (a, b) => a && b && a.length === b.length && a.every((x, i) => Object.is(x, b[i]));
function slot(make) {
  const i = part.i++;
  if (i === part.slots.length) part.slots.push(make());
  return part.slots[i];
}
function effect(run, deps) {
  const s = slot(() => ({ deps: null }));
  if (same(s.deps, deps)) return;
  s.deps = deps;
  part.after.push(run);
}
globalThis.site = {
  json,
  h: (tag, props, ...kids) => ({ tag, key: props?.key, props: { ...props, children: kids.length === 1 ? kids[0] : kids } }),
  Fragment: 'fragment',
  /** 0 Simple, 1 Study, 2 Deep; whether the commentary notice was finished; which passage to compare with. */
  level: 0, open: false, pick: 0,
  ready: {},
  useState(x) {
    const s = slot(() => ({ value: typeof x === 'function' ? x() : x }));
    return [s.value, (y) => {
      const next = typeof y === 'function' ? y(s.value) : y;
      if (!Object.is(next, s.value)) { s.value = next; changed = true; }
    }];
  },
  useRef: (x) => slot(() => ({ current: x })),
  useEffect: effect,
  useMemo(make, deps) {
    const s = slot(() => ({ deps: null }));
    if (!same(s.deps, deps)) { s.deps = deps; s.value = make(); }
    return s.value;
  },
};

const STUBS = {
  'preact/hooks': 'export const { useState, useRef, useEffect, useMemo } = site; export const useLayoutEffect = site.useEffect;',
  '../../depth': 'export const atLeast = (d) => ["simple", "study", "deep"].indexOf(d) <= site.level; export const deepen = () => {}; export const DEPTH_INFO = { study: {}, deep: {} };',
  '../state': 'export const study = { peek() {} };',
  './state': 'export const accepted = { get value() { return site.open; } }; export const notice = {}; export const askNotice = async () => {}; export const reviewNotice = askNotice, noticeDone = askNotice, noticeOpener = askNotice;',
  './open': 'export const closeExtra = () => {};',
  './fetch': 'export const fetchRetry = async (f) => ({ ok: true, json: async () => site.json(f.slice(f.indexOf("data/") + 5).split("?")[0]) }); export const retry = (f) => f();',
  './data': 'export const loadJson = async (a, f) => site.json(f); export const useJson = (a, f) => (f ? site.json(f) : undefined); export const retryFailed = () => {}; export const dataState = (x) => ({ state: "ready", data: site.ready[x.id] });',
  './registry': 'export const extraById = (id) => ({ id });',
  './first-move': 'export const readerHere = async () => {};',
  './lazy': 'export const NotLoaded = () => null, Waiting = () => null; export const lazyCode = (f) => f; export const useCode = () => ({});',
  './types': 'export const defineExtra = (x) => x;',
  './Depth': 'export const GoDeeper = (p) => (["simple", "study", "deep"].indexOf(p.to) <= site.level ? null : site.h("deeper", { to: p.to }, p.children));',
};
/** A module by the end of its name, however far up it is asked for. */
const stub = (name) => {
  if (STUBS[name] !== undefined) return name;
  const end = name.replace(/^(\.\.\/)+(ui\/|extras\/|data\/)?/, './');
  if (['./depth'].includes(end)) return '../../depth';
  if (end === './Depth' || end === './data' || end === './lazy' || end === './open' || end === './state' || end === './fetch' || end === './types') return end;
  if (/commentary\/state$/.test(name)) return './state';
  if (/extras\/(data|registry)$/.test(name)) return `./${name.split('/').pop()}`;
  if (name === '../../../state' || name === '../../state' || name === '../state') return '../state';
  return null;
};
/** What a phone has no width for is asked for by name: the two texts beside each other, and which. */
const CHANGES = {
  'Compare.tsx': [['const [wide, setWide] = useState(false);', 'const [wide, setWide] = [true, () => {}];'], ['const [other, setOther] = useState(others[0]);', 'const [, setOther] = useState(0); const other = others[site.pick] ?? others[0];']],
};
registerHooks({
  resolve(name, context, next) {
    if (name.endsWith('.css')) return { url: 'stub:css', shortCircuit: true };
    const s = context.parentURL?.includes('/web/src/') || name === 'preact/hooks' ? stub(name) : null;
    if (s) return { url: `stub:${s}`, shortCircuit: true };
    if (name.startsWith('.') && context.parentURL?.startsWith('file:')) {
      for (const end of ['.ts', '.tsx']) {
        const at = new URL(name + end, context.parentURL);
        if (existsSync(at)) return { url: at.href, shortCircuit: true };
      }
    }
    return next(name, context);
  },
  load(url, context, next) {
    if (url.startsWith('stub:')) return { format: 'module', source: STUBS[url.slice(5)] ?? '', shortCircuit: true };
    if (!/\/web\/src\/.*\.tsx?$/.test(url)) return next(url, context);
    let code = readFileSync(fileURLToPath(url), 'utf8').replaceAll('import.meta.env.BASE_URL', '"/"');
    for (const [from, to] of CHANGES[url.split('/').pop()] ?? []) {
      const was = code;
      code = code.replace(from, to);
      if (was === code) throw new Error(`${url} no longer has ${from}`);
    }
    const { outputText } = ts.transpileModule(code, { compilerOptions: { target: 'ES2022', module: 'ESNext', jsx: 'react', jsxFactory: 'site.h', jsxFragmentFactory: 'site.Fragment', verbatimModuleSyntax: false }, fileName: url });
    return { format: 'module', source: outputText, shortCircuit: true };
  },
});
const at = (f) => import(pathToFileURL(join(web, 'src/ui', f)).href);
const { refName } = await at('extras/kit.tsx');
const extras = {
  quotes: (await at('extras/quotes.extra.tsx')).default,
  prophecies: (await at('extras/prophecies.extra.tsx')).default,
  parallels: { ...(await at('extras/parallels.extra.tsx')).default, Panel: (await at('extras/parallels/Panel.tsx')).Panel },
};
const { kindLinks } = await at('mapKinds.ts');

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
for (const [id, x] of Object.entries(extras)) site.ready[id] = await x.load(a);

// ---------------------------------------------------------------- a panel as lines

/** The panel's elements with every function run. */
function run(x, path) {
  if (x === null || x === undefined || x === false || x === true) return '';
  if (Array.isArray(x)) return x.map((y, i) => run(y, `${path}/${y?.key ?? i}`));
  if (typeof x !== 'object') return String(x);
  if (typeof x.tag !== 'function') return { ...x, kids: run(x.props.children, `${path}/${x.tag}`) };
  const at = `${path}/${x.tag.name}`;
  const mine = parts.get(at) ?? { slots: [], after: [] };
  parts.set(at, mine);
  mine.i = 0;
  part = mine;
  const out = x.tag(x.props);
  return run(out, at);
}

async function settled(make) {
  parts = new Map();
  for (let n = 0; n < 20; n++) {
    changed = false;
    const tree = run(make(), '');
    const due = [...parts.values()].flatMap((p) => p.after.splice(0));
    for (const f of due) f();
    if (due.length) await new Promise((r) => setImmediate(r));
    if (!changed && !due.length) return tree;
  }
  throw new Error('a panel never settled');
}

const KINDS = {
  'xt-lead': 'lead', 'xt-pnote': 'note', 'xt-ptext': 'text', 'x-parallels-text': 'text', 'x-quotes-hint': 'hint', 'x-parallels-hint': 'hint', 'x-quotes-sub': 'sub',
  'x-parallels-gap': 'gap', 'x-prophecies-says': 'says', 'x-prophecies-strength': 'strength', 'cn-line': 'closed', 'cn-act': 'ask', 'cn-again': 'foot', 'xt-source': 'source',
};
const TAGS = { h3: 'h', h4: 'h4', summary: 'summary', li: 'li', p: 'p', footer: 'by' };

/**
 * A line for each part of the panel: what it is, a tab, its words. In the words:
 * [m:shared words] (q:words around the quotation) ^verse number, [v12:words that go
 * to verse 12] [?uncertain] and, for a Hebrew or Greek word, {word|root|marks}.
 */
function lines(tree) {
  const out = [];
  const words = (x) => (Array.isArray(x) ? x.map(words).join('') : typeof x === 'object' ? see(x) : x);
  const add = (kind, s) => (out.push(`${kind}\t${s.trim()}`), '');
  const see = (x) => {
    const p = x.props;
    const c = (p.class ?? '').split(' ');
    const has = (k) => c.includes(k);
    const kids = () => words(x.kids);
    if (p['aria-hidden'] && x.tag === 'span' && !has('x-parallels-pick-label')) return '';
    if (has('x-parallels-sr') || has('xt-wait') && x.tag === 'p') return '';
    if (has('x-quotes-mark') || has('x-parallels-same')) return `[m:${kids()}]`;
    if (has('x-quotes-around')) return `(q:${kids()})`;
    if (has('xt-unsure')) return ` [?${kids()}]`;
    if (x.tag === 'sup') return `^${kids()} `;
    if (has('orig')) return add('orig', kids().replace(/\s+/g, ' '));
    if (has('w')) return `{${kids()}|${p['data-lr'] ?? ''}|${has('shared') ? 's' : ''}${has('other') ? 'o' : ''}${has('var') ? 'v' : ''}}`;
    if (has('x-quotes-word')) return `{${kids()}|${p['data-lr'] ?? ''}} `;
    if (has('x-parallels-line')) return `${kids()} / `;
    if (x.tag === 'a') return `<${p.href}|${kids()}>`;
    if (x.tag === 'deeper') return add('deeper', `${p.to}|${kids()}`);
    if (has('x-parallels-pick')) return add('pick', `${p['aria-label']}: ${x.kids[1].map((b) => (b.props['aria-pressed'] ? `*${words(b.kids)}` : words(b.kids))).join(', ')}`);
    if (has('xt-pref') && p['data-lv'] !== undefined) return add('name', `[v${p['data-lv']}:${kids().trim()}]`);
    if (x.tag === 'button') {
      const n = p['data-lv'] ?? goes(p.onClick);
      return n === undefined ? kids() : `[v${n}:${kids()}]`;
    }
    if (has('x-parallels-head')) {
      const s = kids().trim();
      return s ? add('unsure', s) : '';
    }
    if (x.tag === 'caption') return '';
    if (x.tag === 'tr' && x.kids.length === 2 && x.kids[0].tag === 'td') {
      out.push(`row\t${has('x-parallels-here') ? 'here' : ''}`);
      words(x.kids[0].kids);
      out.push('with\t');
      words(x.kids[1].kids);
      return '';
    }
    if (x.tag === 'tr' && x.kids.length === 3) return add('pair', x.kids.map((td) => words(td.kids)).join(' ').replace(/\s+/g, ' '));
    if (x.tag === 'dl') {
      for (const row of x.kids) add('fact', `${words(row.kids[0].kids)}\t${words(row.kids[1].kids).replace(/ \/ $/, '')}`);
      return '';
    }
    if (x.tag === 'blockquote') {
      add('cite', words(x.kids[0].kids));
      return add('by', words(x.kids[1].kids).replace(/\s+/g, ' '));
    }
    if (has('xt-source')) return add('source', kids().replace(/All sources$/, ''));
    const kind = c.map((k) => KINDS[k]).find(Boolean) ?? TAGS[x.tag];
    return kind ? add(kind, kids()) : kids();
  };
  const left = words(tree).trim();
  if (left) throw new Error(`words with no line of their own: ${left}`);
  return out;
}
/** Where a button takes the reader. */
let went;
const navigate = (v) => void (went = v);
function goes(click) {
  went = undefined;
  try { click?.(); } catch { /* it does something else */ }
  return went;
}

/** The four ways a reader can stand: Simple, Study, Deep, and Deep with commentary open. */
const MODES = [[0, false], [1, false], [2, false], [2, true]];
const mode = (m) => ([site.level, site.open] = MODES[m]);
const said = (l) => (typeof l === 'string' ? l : l.map((p) => (typeof p === 'string' ? p : p.text ?? refName(a, p.verse, p.to))).join(''));

async function page(id, v) {
  const { Panel } = extras[id];
  const one = async () => lines(await settled(() => ({ tag: Panel, props: { a, data: site.ready[id], verse: v, close() {}, navigate } })));
  site.pick = 0;
  const out = await one();
  if (id === 'parallels') {
    // The same page with each other passage chosen.
    const most = Math.max(...site.ready.parallels.at.get(v).map((k) => site.ready.parallels.sets.get(k).passages.length - 1));
    for (site.pick = 1; site.pick < most; site.pick++) out.push(`picked\t${site.pick}`, ...(await one()));
  }
  return out;
}

if (process.argv[3]) {
  mode(Number(process.argv[5] ?? 0));
  console.log((await page(process.argv[3], Number(process.argv[4]))).join('\n'));
  process.exit();
}

const hash = (s) => createHash('sha256').update(s).digest('hex').slice(0, 16);
const verse = (osis, c, v) => a.chapterStart[a.bookChapterStart[a.books.findIndex((b) => b.osis === osis)] + c - 1] + v - 1;
const KEEP = {
  quotes: [verse('Matt', 1, 23), verse('Isa', 40, 3), verse('Ps', 110, 1), verse('Acts', 2, 25), verse('Rev', 1, 7)],
  prophecies: [verse('Isa', 7, 14), verse('Matt', 1, 23), verse('Gen', 3, 15)],
  parallels: [verse('Mark', 2, 5), verse('Ps', 14, 1), verse('Matt', 15, 14), verse('Mark', 16, 9), verse('1Chr', 16, 8), verse('Jude', 1, 6)],
};
const out = { lines: {}, pages: {}, kinds: [], kept: {}, counts: {} };
for (const id of Object.keys(extras)) {
  const x = extras[id];
  out.lines[id] = a.books.map(() => []);
  out.pages[id] = {};
  out.kept[id] = {};
  out.counts[id] = [];
  for (let m = 0; m < 4; m++) {
    mode(m);
    let some = 0;
    for (const [b, book] of a.books.entries()) {
      let text = '';
      const end = a.books[b + 1]?.start ?? a.n;
      for (let c = a.bookChapterStart[b]; a.chapterStart[c] < end; c++) {
        let pages = '';
        for (let v = a.chapterStart[c]; v < a.chapterStart[c + 1]; v++) {
          const l = x.note(v, site.ready[id]);
          if (!l) continue;
          some++;
          text += `${v}\t${said(l)}\n`;
          // Only prophecies have more to say once commentary is open.
          if (m === 3 && id !== 'prophecies') continue;
          const p = (await page(id, v)).join('\n');
          pages += `${v}\n${p}\n`;
          if (KEEP[id].includes(v)) (out.kept[id][v] ??= {})[m] = p;
        }
        if (pages) (out.pages[id][c] ??= {})[m] = hash(pages);
      }
      out.lines[id][b].push(text ? hash(text) : '');
    }
    out.counts[id].push(some);
  }
}
// The map's colored links.
for (const book of a.books) out.kinds.push([]);
for (let m = 0; m < 4; m++) {
  mode(m);
  a.books.forEach((book, b) => {
    let text = '';
    for (let v = book.start; v < (a.books[b + 1]?.start ?? a.n); v++) {
      const ks = kindLinks(a, v);
      if (ks.length) text += `${v}\t${ks.map((k) => `${k.to} ${k.kind}`).join(',')}\n`;
    }
    out.kinds[b].push(text ? hash(text) : '');
  });
}
const file = join(here, '../BibleAtlasTests/bible-notes-fixtures.json');
writeFileSync(file, `${JSON.stringify(out)}\n`);
console.log(`${a.n} verses; with a line at Simple, Study, Deep, and Deep with commentary open:`, JSON.stringify(out.counts));
