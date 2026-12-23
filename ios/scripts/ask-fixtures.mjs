// Writes BibleAtlasTests/ask-fixtures.json: what the site itself answers and shows for
// Ask the Bible and for Nave's subjects, which the app must equal exactly. The site's
// own code (web/src/ui/ask, ask.extra.tsx, VerseThemes.tsx) is run here, at each level,
// and its panels are drawn as lines of words. A book, or a run of questions, is one hash.
// Run after changing those files, or after `make data` (Node 22.15 or later, and any
// TypeScript 5 folder to read TSX with):
//   node ios/scripts/ask-fixtures.mjs <folder of the typescript package> [<folder of meaning.json and model.bin>] [every message, to <file>]
// The learned files are read from web/public/data/ask unless a folder is named
// (ask-meaning.mjs makes them). A third path writes the answers to every message of the
// eval set instead, for the long check in AskTests.

import { createHash } from 'node:crypto';
import { existsSync, readFileSync, realpathSync, writeFileSync } from 'node:fs';
import { createRequire, registerHooks } from 'node:module';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const web = realpathSync(join(here, '../../web'));
const data = join(web, 'public/data');
const ts = createRequire(import.meta.url)(resolve(process.argv[2] ?? join(web, 'node_modules/typescript')));
const learned = resolve(process.argv[3] ?? join(data, 'ask'));
const everyTo = process.argv[4];

const files = new Map();
const pathOf = (f) => (/^ask\/(meaning\.json|model\.bin)/.test(f) ? join(learned, f.slice(4)) : join(data, f));
const json = (f) => {
  if (!files.has(f)) files.set(f, JSON.parse(readFileSync(pathOf(f), 'utf8')));
  return files.get(f);
};
const lines = (f) => {
  const ls = readFileSync(join(data, f), 'utf8').split('\n');
  if (ls.at(-1) === '') ls.pop();
  return ls;
};
const LEVELS = ['simple', 'study', 'deep'];
const bsb = lines('bsb.txt');

globalThis.__ASK_KEY__ = '';
globalThis.document = {};
globalThis.site = {
  json,
  bsb,
  bytes: (f) => { const b = readFileSync(pathOf(f)); return b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength); },
  extra: null,
  level: 'simple',
  /** What a panel's data hook has got, by its key. */
  got: () => undefined,
  /** Whether "read the whole verse" is pressed, and the verse whose "+N more" is. */
  open: false,
  openFor: null,
  atLeast: (l) => LEVELS.indexOf(site.level) >= LEVELS.indexOf(l),
  h: (tag, props, ...kids) => ({ tag, props: { ...props, ...(kids.length ? { children: kids.length === 1 ? kids[0] : kids } : {}) } }),
  Fragment: 'fragment',
};
const signals = 'export const signal = (value) => ({ value, peek() { return this.value; } }); export const effect = () => {}; export const computed = (f) => ({ get value() { return f(); } });';
const STUBS = {
  '@preact/signals': signals,
  'preact/hooks': 'export const useState = (x) => [typeof x === "boolean" ? site.open : x === null ? site.openFor : x, () => {}]; export const useEffect = () => {}; export const useRef = () => ({}); export const useMemo = (f) => f();',
  'preact/compat': '', 'preact': 'export const createPortal = (x) => x;',
  '../../state': `${signals} export const paletteOpen = signal(false);`,
  '../state': '',
  '../../data/plain': 'export const loadPlainText = async () => site.bsb; export const plainText = () => site.bsb; export const loadExtraText = async () => site.extra; export const extraText = () => site.extra;',
  '../extras/data': 'export const loadJson = async (a, f) => site.json(f.replace(/\\?.*/, "")); export const loadBytes = async (a, f) => site.bytes(f.replace(/\\?.*/, ""));',
  '../extras/open': `${signals} export const openPanel = signal(null); export const closeExtra = () => {}; export const setOpener = () => {};`,
  '../../depth': 'export const atLeast = (l) => site.atLeast(l); export const deepen = () => {};',
  '../depth': 'export const atLeast = (l) => site.atLeast(l);',
  '../extras/kit': `import { label, rangeLabel } from ${JSON.stringify(pathToFileURL(join(web, 'src/data/atlas.ts')).href)};
    export const refName = (a, v, to) => (to === undefined || to <= v ? label(a, v) : rangeLabel(a, v, to - v + 1));
    export const Passage = (p) => site.h('passage', null, refName(p.a, p.from, p.to));
    export const SourceNote = (p) => site.h('source', null, p.children);`,
  './kit': 'export const Lead = (p) => site.h("lead", null, p.children);',
  './extras/kit': 'export const showSources = () => {};',
  '../extras/Sheet': 'export const Shell = (p) => [site.h("title", null, p.title), site.h("at", null, p.at), p.children];',
  '../common': 'export const useVerseLoad = () => ({});',
  './common': '',
  '../ThemeThread': 'export const PreviewRow = (p) => ["(", p.children, ")"];',
  './ThemeThread': '',
  './ask/ask': 'export const openAsk = () => {};',
  './first-move': 'export const readerHere = async () => {};',
  './types': 'export const defineExtra = (x) => x;',
  '../data/shelf': 'export const useLoaded = () => undefined;',
  './fetch': 'export class LoadError extends Error {} export const fetchRetry = async (u) => ({ ok: true, json: () => site.json(u.replace(/^.*data\\//, "").replace(/\\?.*/, "")) });',
};
/** What a file keeps to itself and these fixtures need. */
const INNER = { 'AskSheet.tsx': 'QuestionBody, GatheredBody, TopicBody, CareBody, Listen', 'VerseThemes.tsx': 'NavesRows' };
const isAsk = (u) => u?.includes('/ui/ask/');
registerHooks({
  resolve(name, context, next) {
    if (name.endsWith('.css')) return { url: 'stub:', shortCircuit: true };
    // A panel's note ("./kit") and a data file's helper ("./fetch") are other files elsewhere.
    if (name in STUBS && !(name === './common' && isAsk(context.parentURL))) return { url: `stub:${name}`, shortCircuit: true };
    if (name.startsWith('.') && context.parentURL?.startsWith('file:')) {
      for (const end of ['.ts', '.tsx']) {
        const at = new URL(name + end, context.parentURL);
        if (existsSync(at)) return { url: at.href, shortCircuit: true };
      }
    }
    return next(name, context);
  },
  load(u, context, next) {
    if (u.startsWith('stub:')) {
      // Names a stub leaves out are not used here: anything asked of it is there and does nothing.
      return { format: 'module', source: STUBS[u.slice(5)] ?? '', shortCircuit: true };
    }
    if (!/\/web\/src\/.*\.tsx?$/.test(u)) return next(u, context);
    let code = readFileSync(fileURLToPath(u), 'utf8').replaceAll('import.meta.env.BASE_URL', '"/"').replaceAll('import.meta.env', '({})');
    const name = u.split('/').pop();
    if (name === 'AskSheet.tsx') code = code.replace('function useAsync<T>', 'const useAsync = (key) => site.got(key);\nfunction unused<T>');
    if (name === 'VerseThemes.tsx') {
      code = code.replace(/import \{ RootChip.*\n/, 'const RootChip = null, Snippet = null, useVerseRow = null;\n').replace(/import \{ RelatedTie.*\n/, 'const RelatedTie = null, moreLinks = null, openThemeFromVerse = null, themeLevel = null, useHoverPreview = null;\n');
    }
    if (INNER[name]) code += `\nexport { ${INNER[name]} };\n`;
    const { outputText } = ts.transpileModule(code, { compilerOptions: { target: 'ES2022', module: 'ESNext', jsx: 'react', jsxFactory: 'site.h', jsxFragmentFactory: 'site.Fragment', verbatimModuleSyntax: false }, fileName: u });
    return { format: 'module', source: outputText, shortCircuit: true };
  },
});
const at = (f) => import(pathToFileURL(join(web, 'src', f)).href);

// ------------------------------------------------------------ the site's code

const { readContainer, label } = await at('data/atlas.ts');
const Search = await at('data/search.ts');
const Ask = await at('ui/ask/ask.ts');
const Route = await at('ui/ask/route.ts');
const Meaning = await at('ui/ask/meaning.ts');
const { gather } = await at('ui/ask/gather.ts');
const Sheet = await at('ui/ask/AskSheet.tsx');
const Themes = await at('data/themes.ts');
const Naves = await at('data/naves.ts');
const { NavesRows } = await at('ui/VerseThemes.tsx');
const extra = (await at('ui/extras/ask.extra.tsx')).default;

function atlas() {
  const file = readFileSync(join(data, 'atlas.bin'));
  const s = Object.fromEntries(readContainer(file.buffer.slice(file.byteOffset, file.byteOffset + file.byteLength)));
  const meta = json('meta.json');
  const n = s.v_book.length;
  const xSrc = new Uint32Array(s.x_dst.length);
  for (let v = 0; v < n; v++) xSrc.fill(v, s.x_off[v], s.x_off[v + 1]);
  const xInOff = new Uint32Array(n + 1);
  for (const d of s.x_dst) xInOff[d + 1]++;
  for (let i = 0; i < n; i++) xInOff[i + 1] += xInOff[i];
  const cursor = xInOff.slice(0, n);
  const xInEdge = new Uint32Array(s.x_dst.length);
  s.x_dst.forEach((d, e) => (xInEdge[cursor[d]++] = e));
  return {
    meta, n, books: meta.books, version: 'v', themes: json('themes.json'), lemmas: json('lemmas.json'), englishWords: json('words.json'),
    bookChapterStart: s.vz_bchap, chapterStart: s.vz_chap, verseBook: s.v_book, rank: s.v_rank,
    xOff: s.x_off, xDst: s.x_dst, xSpan: s.x_span, xVotes: s.x_votes, xSrc, xInOff, xInEdge,
    lOff: s.l_off, lVerse: s.l_verse, eOff: s.e_off, eVerse: s.e_verse,
  };
}
const a = atlas();
site.extra = Search.buildExtra(['KJV', 'ASV'], [lines('search/kjv.txt'), lines('search/asv.txt')], bsb);
const ix = await Ask.loadAsk(a);
await Promise.all([Route.loadSignals(a), Meaning.loadMeaning(a)]);
if (!Meaning.meaningOf('hope')) throw new Error('the word-meaning model did not load');

const hash = (s) => createHash('sha256').update(s).digest('hex').slice(0, 16);

// ------------------------------------------------------------ panels as lines

const BLOCKS = new Set(['p', 'h3', 'h4', 'li', 'ul', 'div', 'section', 'blockquote', 'footer', 'lead', 'source', 'passage', 'title', 'at']);
/** Each line: its kind, a tab, its words. A marked word is in brackets. */
function draw(tree) {
  const out = [];
  let now = '';
  const flush = (kind) => {
    const words = now.replace(/[\s\u00a0]+/g, ' ').trim();
    if (words) out.push(`${kind}\t${words}`);
    now = '';
  };
  const walk = (x, kind) => {
    if (x === null || x === undefined || typeof x === 'boolean') return;
    if (Array.isArray(x)) return x.forEach((y) => walk(y, kind));
    if (typeof x !== 'object') return void (now += x);
    if (typeof x.tag === 'function') return walk(x.tag(x.props), kind);
    if (x.props['aria-hidden'] === 'true') return;
    if (x.tag === 'mark') return void (now += `[${x.props.children}]`);
    if (x.tag === 'sup') return void (now += `${x.props.children} `);
    if (!BLOCKS.has(x.tag)) return walk(x.props.children, kind);
    flush(kind);
    walk(x.props.children, x.tag);
    flush(x.tag);
  };
  walk(tree, 'p');
  flush('p');
  return out;
}
const drawn = (level, tree) => {
  site.level = level;
  return draw(tree()).join('\n');
};
const el = (f, props) => ({ tag: f, props });

// ------------------------------------------------------------ what is typed

const seen = readFileSync(join(web, '../eval/ask/sets/seen19-8613.txt'), 'utf8').split('\n').filter((l) => l.trim());

async function answer(text) {
  const q = Route.route(ix, text, a);
  if (q) return { q };
  return { g: await gather(a, text) };
}
/** All of an answer in one line, so that anything that differs shows. */
const said = ({ q, g }) => (q ? `question ${q.id}` : [g.verses.join(' '), [...g.marks].sort().join(' '), g.concepts.map((c) => `${c.word}(${c.forms.join(',')})${c.found}`).join(';'), g.subjects.join(';'), g.questions.join(';')].join('\n'));
const short = ({ q, g }) => (q ? `question ${q.id}` : `${g.verses.length} ${g.verses.slice(0, 6).join(' ')}`);

if (everyTo) {
  const out = [];
  for (const text of seen) {
    const r = await answer(text);
    out.push({ text, is: short(r), hash: hash(said(r)) });
  }
  writeFileSync(everyTo, JSON.stringify(out));
  console.log(`${out.length} messages`);
  process.exit(0);
}

const PLAIN = [
  // Exact names and wordings, and phrases of verses that must not be crowded out
  'anger', 'Anger', 'baptism', 'heaven', 'prayer', 'love of god', 'afraid of failing', 'the lord is my shepherd', 'my grace is sufficient for you', 'grace', 'bitcoin', 'the', 'hope', 'faith', 'marriage', 'wine',
  // Questions, as they are typed
  'why', 'why do', 'why do we', 'why do we suffer', 'why do we suffer?', 'is anger a sin', 'is anger a sin?', 'anger?', 'what happens when we die', 'What happens when we die?', 'what does the bible say about work',
  'what does the bible say about money', 'what did jesus say about himself', 'who is jesus', 'who made god', 'where did jesus die', 'why did jesus die', 'how do i deal with worry', 'does god hear prayer', 'can i lose my salvation',
  'should christians drink alcohol', 'is gambling a sin', 'will i see my dog in heaven', 'how old was noah', 'what about dinosaurs', 'does god love me', 'am i good enough', 'who', 'what is love', 'what is the greatest commandment',
  // Telling what is happening
  'my dad has dementia', 'husband deploys in 3 weeks', 'i lost my job', 'my mom passed in her sleep', 'im so tired of trying', 'my wife and i keep fighting about money', 'we buried our son', 'i cheated', 'he left me for his secretary',
  // Verses cited and quoted
  'what does proverbs 16:31 mean', 'my wife swears proverbs 16:31 says gray hair is glory', 'why is 1 cor 13:4-7 read at weddings', 'esther 9 is confusing me', 'what is leviticus about', 'what is the mark of the beast in revelation 13',
  'in my king james it says suffer the little children to come unto me what does that mean', 'where does it say let not thy left hand know what thy right hand doeth', 'is god not the author of confusion', '2 tim 3:16 how was scripture written', 'philipians 4:13 meaning?',
  // Odd ones
  '???', 'why?', 'ok so', 'who who who', 'is 144,000 a real number?', 'what are the 40 days', '¿why does god let children suffer?', 'why do bad things happen \u2014 to good people…', 'Is GOD’S voice "real"?', 'does praying actually change anything', "what was lot's wife's sin", 'café why',
  'i just found out my husband has been hiding credit card debt from me for three years and we might lose the house and i do not know what to do or who to tell because everyone at church thinks we are fine',
  'suicide', 'i want to die', 'i dont want to be here anymore', 'kill', 'better off without me',
];
const messages = seen.filter((_, i) => i % 29 === 7);
const titles = ix.questions.filter((_, i) => i % 40 === 3).map((q) => q.q);
const phrasings = ix.questions.filter((_, i) => i % 25 === 11).map((q) => q.also[q.also.length >> 1] ?? q.q);
const subjects = ix.topics.filter((_, i) => i % 90 === 5).map(([t]) => t.toLowerCase());
const row = (x) => `${x.kind}|${Ask.askLabel(x).join('|')}`;
const match = [...PLAIN, ...messages.slice(0, 120), ...titles, ...phrasings, ...subjects].map((text) => {
  const free = Ask.matchAsk(ix, text).map(row);
  const quoted = Ask.matchAsk(ix, text, 3, true).map(row);
  return { text, rows: free, ...(quoted.join() === free.join() ? {} : { quoted }) };
});

const asked = [...new Set([...PLAIN, ...messages, ...phrasings].filter((t) => !Ask.isCare(t) && Ask.contentWords(t).length))].map((t) => t.trim().slice(0, 400));
const answers = [];
const live = Object.fromEntries(LEVELS.map((l) => [l, []]));
for (const text of asked) {
  const r = await answer(text);
  answers.push({ text, is: short(r), hash: hash(said(r)) });
  if (!r.g) continue;
  site.got = () => r.g;
  for (const l of LEVELS) live[l].push(drawn(l, () => el(Sheet.GatheredBody, { a, text })));
}

// ------------------------------------------------------------ pages

const pages = {};
for (const l of LEVELS) {
  const questions = ix.questions.map((q) => {
    site.got = () => json(`ask/q/${q.id}.json`);
    return drawn(l, () => el(Sheet.QuestionBody, { a, asked: { kind: 'question', q }, typed: 'typed' }));
  });
  const whole = ix.questions.map((q) => {
    site.got = () => json(`ask/q/${q.id}.json`);
    site.open = true;
    const s = drawn(l, () => el(Sheet.QuestionBody, { a, asked: { kind: 'question', q } }));
    site.open = false;
    return s;
  });
  const topics = ix.topics.map(([title, n], i) => {
    site.got = () => json(`ask/topics/${Math.floor(i / ix.shard)}.json`)[i % ix.shard];
    return drawn(l, () => el(Sheet.TopicBody, { a, asked: { kind: 'topic', i, title, n } }));
  });
  const runs = (list, by) => Array.from({ length: Math.ceil(list.length / by) }, (_, k) => hash(list.slice(k * by, (k + 1) * by).join('\n\n')));
  pages[l] = { questions: runs(questions, 50), whole: runs(whole, 50), topics: runs(topics, 250), live: runs(live[l], 20), sample: questions[0], topic: topics[100], gathered: live[l][0] };
}
Ask.askIndex.value = ix;
const sheet = (asked) => {
  Ask.askOpen.value = Ask.askId(asked);
  return drawn('simple', () => el(Sheet.AskSheet, { a }));
};
site.got = () => undefined;
const frames = [{ kind: 'care', text: '' }, { kind: 'live', text: 'why do we suffer?' }, { kind: 'question', q: ix.questions[0] }, { kind: 'topic', i: 100, title: ix.topics[100][0], n: ix.topics[100][1] }].map(sheet);

// ------------------------------------------------------------ verse by verse

const d = await extra.load(a);
const byBook = (of) => {
  const out = {};
  a.books.forEach((b, i) => {
    const end = a.books[i + 1]?.start ?? a.n;
    out[b.osis] = hash(Array.from({ length: end - b.start }, (_, k) => of(b.start + k)).join('\n'));
  });
  return out;
};
const line = (v) => extra.note(v, d) ?? '';
const panel = (v) => (d.byVerse.has(v) ? drawn('study', () => el(extra.Panel, { data: d, verse: v })) : '');
const rows = new Map();
for (let v = 0; v < a.n; v++) rows.set(v, await Naves.navesRow(a, v));
/** The Nave's line of the Themes tab: only where no theme reaches the verse, at Study and Deep. */
const naves = (level, open) => (v) => {
  const related = Themes.relatedThemes(a, v, 'study');
  const through = Themes.themesThroughLinks(a, v, 'study').filter((t) => !related.some((r) => r.theme === t.theme));
  if (Themes.verseThemes(a, v, 'study').length || related.length || through.length || !rows.get(v)) return '';
  site.openFor = open ? v : null;
  const text = drawn(level, () => NavesRows({ a, v, quiet: '' }));
  site.openFor = null;
  return text;
};
const shown = Array.from({ length: a.n }, (_, v) => v).filter((v) => naves('study', false)(v));

const out = {
  match, answers, pages, frames,
  line: byBook(line), panel: byBook(panel), naves: byBook(naves('study', false)), navesDeep: byBook(naves('deep', true)),
  lines: Object.fromEntries([0, 956, 26136, 31101, 16003].map((v) => [v, line(v)])),
  navesShown: shown.length,
  navesLines: Object.fromEntries(shown.filter((_, i) => i % 97 === 0).map((v) => [v, naves('study', false)(v)])),
};
writeFileSync(join(here, '../BibleAtlasTests/ask-fixtures.json'), `${JSON.stringify(out, null, 1)}\n`);
console.log(`${match.length} searches, ${answers.length} answers (${answers.filter((x) => x.is.startsWith('question')).length} prepared), ${ix.questions.length} questions, ${ix.topics.length} subjects, ${shown.length} verses with Nave’s subjects`);
