// Writes BibleAtlasTests/writers-fixtures.json: what the site's own "Christian
// writers" panel shows on every verse, which the app must equal exactly. The
// panel itself (web/src/ui/extras/voices/Panel.tsx) is run here, drawn as
// lines of words, folded as it opens and again with everything unfolded.
// A chapter is one hash of all its verses; a few verses are kept as they open.
// Run after changing that folder or the notice, or after `make data` (Node 22.15 or later,
// and any TypeScript 5 folder to read TSX with):
//   node ios/scripts/writers-fixtures.mjs <folder of the typescript package>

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
/** What the panel stands on, as little of it as it needs. `open` is what every fold starts as. */
globalThis.site = { json, open: false, page: 1, h: (tag, props, ...kids) => ({ tag, props: { ...props, children: kids } }), Fragment: 'fragment' };
const STUBS = {
  'preact/hooks': 'export const useState = (x) => [x === false ? site.open : x === 1 ? site.page : x, () => {}]; export const useRef = () => ({}); export const useEffect = () => {}; export const useLayoutEffect = () => {}; export const useId = () => "n";',
  '../voices.css': '',
  '../lazy': 'export const NotLoaded = () => { throw new Error("not loaded"); };',
  '../../commentary/Gate': 'export const CommentaryFoot = () => null;',
  '../data': 'export const loadJson = async (a, f) => site.json(f); export const useJson = (a, f) => (f ? site.json(f) : undefined); export const retryFailed = () => {};',
  '../kit': `import { label, rangeLabel } from ${JSON.stringify(pathToFileURL(join(web, 'src/data/atlas.ts')).href)};
    export const refName = (a, v, to) => (to === undefined || to <= v ? label(a, v) : rangeLabel(a, v, to - v + 1));
    export const verseHash = (a, v) => String(v); export const showSources = () => {};
    export const Lead = (p) => site.h('lead', null, p.children); export const SourceNote = (p) => site.h('source', null, p.children);
    export const Facts = (p) => site.h('facts', null, JSON.stringify(p.rows));`,
  './state': 'export const escapeJustPressed = () => false; export const noticeDone = () => {}; export const noticeOpener = () => null;',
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
const at = (f) => import(pathToFileURL(join(web, f)).href);
const { Panel } = await at('src/ui/extras/voices/Panel.tsx');
const M = await at('src/ui/extras/voices/model.ts');
const { Notice } = await at('src/ui/commentary/Notice.tsx');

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
  return { books: json('meta.json').books, n: s.v_book.length, bookChapterStart: s.vz_bchap, chapterStart: s.vz_chap, verseBook: s.v_book };
}
const a = atlas();
const d = await M.load(a);

/** Every element with its functions run. */
function draw(x, see) {
  if (x === null || x === undefined || x === false || x === true) return '';
  if (Array.isArray(x)) return x.map((y) => draw(y, see)).join('');
  if (typeof x !== 'object') return String(x);
  const kids = () => draw(x.props.children, see);
  if (typeof x.tag === 'function') return draw(x.tag(x.props), see);
  return see(x, kids);
}

/** The panel as lines: what kind of line, a tab, its words. */
function lines(v, open) {
  site.open = open;
  const out = [];
  const see = (x, kids) => {
    const c = x.props.class ?? '';
    if (c === 'x-voices-ref') return `[${x.props['data-lv']}|${x.props.title}|${kids()}]`;
    if (x.tag === 'svg') return '';
    if (x.tag === 'a') return `<${x.props.href}|${kids()}>`;
    const kind = c === 'x-voices-more' || /^x-voices-(h|book|on|who|p|quiet)$/.test(c) ? c.slice(9) : x.tag === 'li' ? 'link' : ['lead', 'source', 'facts'].includes(x.tag) ? x.tag : '';
    const words = kids();
    if (!kind || words === 'Show less') return words;
    out.push(`${kind}\t${words}`);
    return '';
  };
  draw({ tag: Panel, props: { a, data: d, verse: v, navigate() {} } }, see);
  return out;
}

/** The notice's pages: the words of each, in order. */
function notice(review, second) {
  const out = [];
  const keep = (x, kids) => {
    if (x.tag === 'svg' || (x.props['aria-hidden'] && x.tag === 'span')) return '';
    const words = kids();
    if (['p', 'h2', 'b', 'button'].includes(x.tag) || (x.tag === 'span' && x.props.class !== 'sr-only')) {
      if (words.trim()) out.push(words.trim());
      return '';
    }
    return words;
  };
  site.open = true; // a phone: "Back" is last
  site.page = second ? 2 : 1;
  draw({ tag: Notice, props: { review } }, keep);
  return out;
}

const all = [];
const per = { lead: '', facts: '', source: '' };
const KEEP = new Set();
const verse = (osis, c, v) => a.chapterStart[a.bookChapterStart[a.books.findIndex((b) => b.osis === osis)] + c - 1] + v - 1;
for (const [b, c, v] of [['Matt', 24, 36], ['John', 3, 16], ['Acts', 17, 11], ['Gal', 2, 20], ['Rev', 22, 21]]) KEEP.add(verse(b, c, v));
KEEP.add(d.gone[0][0]);
const kept = {};
const hash = (s) => createHash('sha256').update(s).digest('hex').slice(0, 16);
for (let c = 0; c < a.chapterStart.length - 1; c++) {
  // A chapter's own files are the only ones it needs; keep memory small.
  for (const k of files.keys()) if (k.includes('/voices/')) files.delete(k);
  const text = { folded: '', open: '' };
  let counts = '';
  for (let v = a.chapterStart[c]; v < a.chapterStart[c + 1]; v++) {
    const ws = M.worksOn(d, v);
    counts += ws.length;
    for (const how of ['folded', 'open']) {
      const ls = lines(v, how === 'open');
      for (const k of Object.keys(per)) {
        const l = ls.find((x) => x.startsWith(`${k}\t`)).slice(k.length + 1);
        per[k] = k === 'lead' ? (v === 0 ? l : per[k]) : l;
      }
      const mine = [`closed\t${M.writersLine(d, v, ws)}`, ...ls.filter((l) => !/^(lead|facts|source)\t/.test(l) && !['h\tRead more on other websites', 'h\tHow these are chosen'].includes(l))].join('\n');
      text[how] += `${v}\n${mine}\n`;
      if (KEEP.has(v) && how === 'folded') kept[v] = mine;
    }
  }
  all.push([hash(text.folded), hash(text.open), counts]);
}
per.facts = JSON.parse(per.facts);
const out = { chapters: all, verses: kept, ...per, notice: null };
out.notice = [notice(false, false), notice(false, true), notice(true, false), notice(true, true)];
writeFileSync(join(here, '../BibleAtlasTests/writers-fixtures.json'), `${JSON.stringify(out, null, 0).replace('"chapters":[', '"chapters":[\n').replaceAll('"],[', '"],\n[')}\n`);
console.log(`${a.n} verses in ${all.length} chapters; ${Object.keys(kept).length} kept as they open`);
