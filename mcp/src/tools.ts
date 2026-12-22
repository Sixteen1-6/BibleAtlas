// What each tool answers, as plain text that ends with its sources.
//
// The answers hold only the Bible's own words and data about them: no
// commentary and nothing written to explain a verse. Every number and match
// comes from the site's own code, so the two always agree.

import { englishParts } from '../../web/src/data/align';
import { type Atlas, type Theme, label, langName, locate, rangeLabel, versesWithRoot } from '../../web/src/data/atlas';
import { type Forms, type Relation, getForms, relation } from '../../web/src/data/forms';
import { getLex } from '../../web/src/data/lex';
import { describeMorph } from '../../web/src/data/morph';
import { searchEnglish, searchRoots } from '../../web/src/data/search';
import { FLAG, type VerseRow, getVerse } from '../../web/src/data/text';
import { themeWordsIn, themesThroughLinks, verseThemes } from '../../web/src/data/themes';
import { themeThread, themeVerses } from '../../web/src/data/thread';
import { describeVariant } from '../../web/src/data/variants';
import { Ask, type Bible, type Range, narrow, parseRefs, parseWithin, rangeName } from './atlas';
import { people, placeIndex, subjectVerses, subjects, subjectsAt, syriac } from './facts';
import { named } from './names';
import { strongs } from './strongs';
import { DATASETS, type Dataset, type Sources, credit } from './sources';

/** Most verses one lookup gives: longer than the longest chapter (Psalm 119). */
export const MAX_VERSES = 200;
/** Most verses shown word by word at once. */
export const MAX_WORD_VERSES = 5;
/** Most verses of a linked passage printed in the list. */
const MAX_SPAN = 3;

/** The BSB leaves a few verses to a footnote (Matthew 17:21). */
const OMITTED = '(The BSB does not include this verse in its main text; some manuscripts add it.)';

export const count = (n: number, one: string, many = `${one}s`) => `${n.toLocaleString('en-US')} ${n === 1 ? one : many}`;
export const text = (b: Bible, v: number) => b.bsb[v] || OMITTED;
export const quote = (b: Bible, v: number) => `${label(b.a, v)}  ${text(b, v)}`;

export function each(r: Range): number[] {
  return Array.from({ length: r[1] - r[0] + 1 }, (_, i) => r[0] + i);
}

/** Every verse of some ranges once, in the order asked for. */
export function versesOf(ranges: Range[]): number[] {
  return [...new Set(ranges.flatMap(each))];
}

export const names = (a: Atlas, ranges: Range[]) => ranges.map((r) => rangeName(a, r)).join('; ');

/** "within" would otherwise be passed over without a word. */
export const ONLY_NAMED = (what: string) => `"within" goes with the name of a ${what}. To ask about one part of the Bible, give it as the reference alone.`;

export function keepWithin(b: Bible, within: string | undefined): { ok: (v: number) => boolean; name: string } {
  if (!within) return { ok: () => true, name: '' };
  const ranges = parseWithin(b, within);
  return { ok: (v) => ranges.some(([x, y]) => v >= x && v <= y), name: ` in ${partName(b, ranges)}` };
}

/** The name of a part of the Bible as parseWithin reads it. */
export function partName(b: Bible, ranges: Range[]): string {
  const nt = b.a.books.find((k) => k.testament === 'NT')!.start;
  const [f, t] = ranges[0];
  const whole = ranges.length > 1 ? '' : f === 0 && t === nt - 1 ? 'the Old Testament' : f === nt && t === b.a.n - 1 ? 'the New Testament' : '';
  return whole || names(b.a, ranges);
}

// ---------------------------------------------------------------- verses

const OLDER = {
  KJV: "the King James Version (1769). This copy prints the name of God as Lord, where the printed KJV has LORD",
  ASV: 'the American Standard Version (1901)',
};

export async function verses(b: Bible, s: Sources, q: { reference: string; context: number; translation: 'BSB' | 'KJV' | 'ASV' }): Promise<string> {
  const ranges = parseRefs(b, q.reference);
  // Verses around a passage stay inside its book.
  const wide = ranges.map(([f, t]): Range => {
    const k = b.a.books[b.a.verseBook[f]];
    const last = b.a.books[b.a.verseBook[t]];
    return [Math.max(k.start, f - q.context), Math.min(last.start + last.chapters.reduce((x, y) => x + y, 0) - 1, t + q.context)];
  });
  const all = versesOf(wide);
  const shown = all.slice(0, MAX_VERSES);
  const older = q.translation === 'BSB' ? null : await b.older(q.translation);
  const out = [`${names(b.a, ranges)}${q.context ? `, with ${count(q.context, 'verse')} on each side` : ''}${q.translation === 'BSB' ? '' : `, in ${OLDER[q.translation]}`}`, '', ...shown.map((v) => (older ? `${label(b.a, v)}  ${older[v] || `(The ${q.translation} does not include this verse in its main text.)`}` : quote(b, v)))];
  if (all.length > shown.length) out.push('', `These are the first ${shown.length} of ${count(all.length, 'verse')}. Ask again from ${label(b.a, all[shown.length])} for more.`);
  return [...out, '', credit(s, { [q.translation.toLowerCase() as Dataset]: 'Bible text' })].join('\n');
}

// ---------------------------------------------------------------- cross-references

export interface Link {
  /** The verse asked about, or the first of the linked passage it is in. */
  from: number;
  fromSpan: number;
  to: number;
  span: number;
  votes: number;
}

/** For each verse inside a linked passage but not its first: those links. */
const insideOf = new WeakMap<Atlas, Map<number, number[]>>();

function linksInto(a: Atlas): Map<number, number[]> {
  let at = insideOf.get(a);
  if (!at) {
    at = new Map();
    for (let e = 0; e < a.xDst.length; e++) {
      for (let v = a.xDst[e] + 1; v < a.xDst[e] + a.xSpan[e]; v++) {
        const l = at.get(v);
        if (l) l.push(e);
        else at.set(v, [e]);
      }
    }
    insideOf.set(a, at);
  }
  return at;
}

/** Every passage linked to some verses, either way, each once with its most
 *  votes. A verse and a passage that starts with it are two links, each with
 *  its own votes. */
export function linksOf(a: Atlas, vs: number[]): Link[] {
  const own = new Set(vs);
  const best = new Map<string, Link>();
  const add = (l: Link) => {
    if (own.has(l.to)) return;
    const key = `${l.to} ${l.span}`;
    const had = best.get(key);
    if (!had || l.votes > had.votes) best.set(key, l);
  };
  const into = linksInto(a);
  for (const v of vs) {
    for (let e = a.xOff[v]; e < a.xOff[v + 1]; e++) add({ from: v, fromSpan: 1, to: a.xDst[e], span: a.xSpan[e], votes: a.xVotes[e] });
    const back = (e: number) => add({ from: a.xDst[e], fromSpan: a.xSpan[e], to: a.xSrc[e], span: 1, votes: a.xVotes[e] });
    for (let i = a.xInOff[v]; i < a.xInOff[v + 1]; i++) back(a.xInEdge[i]);
    for (const e of into.get(v) ?? []) back(e);
  }
  return [...best.values()].sort((x, y) => y.votes - x.votes || x.to - y.to);
}

export function crossReferences(b: Bible, s: Sources, q: { reference: string; within?: string; min_votes: number; limit: number }): string {
  const { a } = b;
  const ranges = parseRefs(b, q.reference);
  const vs = versesOf(ranges);
  if (vs.length > MAX_VERSES) throw new Ask(`That is ${count(vs.length, 'verse')}. Ask for the links of ${MAX_VERSES} verses or fewer at a time.`);
  const inside = keepWithin(b, q.within);
  const all = linksOf(a, vs).filter((l) => l.votes >= q.min_votes && each([l.to, l.to + l.span - 1]).some(inside.ok));
  const shown = all.slice(0, q.limit);
  const out = [names(a, ranges)];
  if (vs.length === 1) out.push(text(b, vs[0]));
  out.push('');
  if (!all.length) out.push(`No linked passages${inside.name} with ${count(q.min_votes, 'net vote')} or more.`);
  else {
    out.push(`${count(all.length, 'linked passage')}${inside.name}, strongest first${shown.length < all.length ? ` (the first ${shown.length} are shown)` : ''}. The votes are OpenBible.info readers' votes for a link, less the votes against it.`, '');
    for (const l of shown) {
      out.push(`${rangeLabel(a, l.to, l.span)}  [${count(l.votes, 'vote')}${vs.length > 1 || l.fromSpan > 1 ? `, linked to ${rangeLabel(a, l.from, l.fromSpan)}` : ''}]`);
      const n = Math.min(l.span, MAX_SPAN);
      for (let k = 0; k < n; k++) out.push(`  ${l.span > 1 ? `${locate(a, l.to + k).chapter}:${locate(a, l.to + k).verse}  ` : ''}${text(b, l.to + k)}`);
      if (l.span > n) out.push(`  (the first ${n} of ${l.span} verses)`);
    }
  }
  return [...out, '', credit(s, { 'openbible-xref': 'Links and votes', bsb: 'Bible text' })].join('\n');
}

// ---------------------------------------------------------------- original words

/** Words too common to show that a link is right or wrong. */
const COMMON = new Set(
  'a an the and of to in on at by for with from into he him his it its they them their you your i my me is are was were be will shall that who which this these'.split(' '),
);

const contentWords = (t: string) => (t.toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? []).filter((w) => !COMMON.has(w));

/** Forms of one word: "son" and "sons". */
const alike = (x: string, y: string) => {
  const n = Math.min(4, x.length, y.length);
  return n >= 3 && x.slice(0, n) === y.slice(0, n);
};

/** The BSB's English for each original word of a verse, where the alignment gives it.
 *
 *  In about one verse in eight the alignment has a link a word or two off
 *  (Daniel 2:4 joins "tell!" to "your", beside "Tell"). It shows when a word's
 *  meaning matches none of its English but matches a word right beside it. The
 *  English is then left out for that word and the two on each side, or for the
 *  whole verse when it happens twice, rather than say something untrue. */
export function englishOf(row: VerseRow): { said: (string | null)[]; left: boolean } {
  const al = row[2];
  if (!al) return { said: row[1].map(() => null), left: false };
  const eng = englishParts(row[0]).filter((p) => p.word >= 0).map((p) => p.text);
  const off = new Set<number>();
  let slips = 0;
  const said = row[1].map((w, i) => {
    const entry = al.w[i];
    const groups = new Set((Array.isArray(entry) ? entry.map((p) => p[2]) : [entry ?? -1]).filter((g) => g >= 0));
    const at = al.e.flatMap((g, k) => (groups.has(g) && eng[k] ? [k] : []));
    if (!at.length) return null;
    const meaning = contentWords(w[2].replace(/\[[^\]]*\]|<[^>]*>/g, ' '));
    const fits = (k: number) => !!eng[k] && meaning.some((x) => alike(x, eng[k].toLowerCase()));
    if (!at.some(fits) && at.some((k) => [k - 2, k - 1, k + 1, k + 2].some((n) => !at.includes(n) && fits(n)))) {
      slips++;
      for (let k = i - 2; k <= i + 2; k++) off.add(k);
    }
    // Words apart from each other are shown apart: "did ... give".
    return at.map((k, j) => `${j === 0 ? '' : k === at[j - 1] + 1 ? ' ' : ' … '}${eng[k]}`).join('');
  });
  return { said: said.map((x, i) => (slips > 1 || off.has(i) ? null : x)), left: slips > 0 };
}

/** "3", "1 to 14". */
function wordNumbers(ns: number[]): string {
  const runs: [number, number][] = [];
  for (const n of ns) {
    const r = runs[runs.length - 1];
    if (r && r[1] === n - 1) r[1] = n;
    else runs.push([n, n]);
  }
  return `${ns.length === 1 ? 'word' : 'words'} ${runs.map(([x, y]) => (x === y ? `${x}` : `${x} to ${y}`)).join(', ')}`;
}

export async function originalWords(b: Bible, s: Sources, q: { reference: string; syriac: boolean }): Promise<string> {
  const { a } = b;
  const ranges = parseRefs(b, q.reference);
  const all = versesOf(ranges);
  const shown = all.slice(0, MAX_WORD_VERSES);
  const out: string[] = [];
  const used: Partial<Record<Dataset, string>> = {};
  for (const v of shown) {
    const row = await getVerse(a, v);
    const greek = a.books[a.verseBook[v]].testament === 'NT';
    if (row[1].length) used[greek ? 'tagnt' : 'tahot'] = `${greek ? 'Greek' : 'Hebrew and Aramaic'} words, meanings and grammar`;
    if (row[2]) used['clear-align'] = 'Which BSB words translate each word';
    const { said, left } = englishOf(row);
    const differ = new Map<string, number[]>();
    out.push(quote(b, v), '');
    row[1].forEach((w, i) => {
      const [form, sound, gloss, root, code, flags, note] = w;
      const other = !!(flags & FLAG.otherEditions);
      const lang = flags & FLAG.aramaic ? 'A' : greek ? 'G' : 'H';
      const parts = [`${i + 1}. ${form} (${sound}) "${gloss}"`];
      if (said[i]) parts.push(`BSB: "${said[i]}"`);
      if (root >= 0) parts.push(`root ${a.lemmas.word[root]}, Strong's ${a.lemmas.key[root]}`);
      if (lang === 'A') parts.push('Aramaic');
      parts.push(describeMorph(code, lang, root >= 0 ? a.lemmas.key[root] : undefined));
      out.push(parts.filter(Boolean).join(' | '));
      if (note && (other || flags & FLAG.significant)) {
        const said = describeVariant(note.k, greek, note.e, !!(flags & FLAG.significant)).summary;
        differ.set(said, [...(differ.get(said) ?? []), i + 1]);
      }
    });
    for (const [what, ns] of differ) out.push(`Manuscripts differ at ${wordNumbers(ns)}. ${ns.length > 1 ? 'For each of these: ' : ''}${what}`);
    if (left) out.push('The BSB words are left out where the links between the languages look out of place.');
    const syr = q.syriac ? await syriac(a, v) : null;
    if (syr) {
      used['dsc-peshitta'] = 'Syriac text';
      out.push(
        `In Syriac, a dialect of Aramaic: ${syr.text}`,
        `Its letters, roughly: ${syr.sound}`,
        `This is a later translation made from the Greek${syr.later ? ', from a Syriac version later than the Peshitta (probably the 500s or 600s; which version is debated)' : ', the Peshitta (around AD 350 to 450)'}, not the words as first spoken.${syr.unproofed ? ' The digital copy has not been fully proofread.' : ''} It can divide verses a few words differently.`,
      );
    } else if (q.syriac) out.push(greek ? 'The Syriac has no text for this verse.' : 'The Syriac here is the New Testament only.');
    out.push('');
  }
  if (all.length > shown.length) out.push(`These are the first ${shown.length} of ${count(all.length, 'verse')}. Ask again from ${label(a, all[shown.length])} for more.`, '');
  return [...out, credit(s, { bsb: 'Bible text', ...used })].join('\n');
}

/** Most forms and relatives of a word listed. */
const MAX_FORMS = 12;
const MAX_KIN = 15;

/** A word's relatives: [the word, how it is related, uses in all its senses]. */
function family(a: Atlas, forms: Forms | null): [number, Relation, number][] {
  const rows = new Map<string, [number, Relation, number]>();
  for (const [root, how, head] of forms?.r ?? []) {
    // Each other sense of the word itself is a line; a relative's senses are one.
    const at = how === 'n' ? root : head;
    const row = rows.get(`${how}${at}`) ?? [at, how, 0];
    row[2] += a.lemmas.count[root];
    rows.set(`${how}${at}`, row);
  }
  return [...rows.values()];
}

export async function wordStudy(b: Bible, s: Sources, q: { word: string; within?: string; limit: number }): Promise<string> {
  const { a } = b;
  const L = a.lemmas;
  const hits = searchRoots(a, q.word, 9);
  // Hebrew's rough h is written ch here, and often h elsewhere ("hesed").
  if (/^h[a-z]+$/i.test(q.word.trim())) {
    const rough = searchRoots(a, `c${q.word.trim().toLowerCase()}`, 9).filter((r) => !hits.includes(r));
    if (rough.length && (!hits.length || L.count[rough[0]] > L.count[hits[0]])) hits.unshift(...rough);
  }
  if (!hits.length) throw new Ask(`No Hebrew, Aramaic or Greek word matches "${q.word}". Try a Strong's number (G0026), a short English meaning ("love"), its sound in English letters ("agape") or its own letters (ἀγάπη).`);
  const name = (r: number) => `${L.word[r]} (${L.translit[r]}) "${L.gloss[r]}", ${langName(L, r)}, Strong's ${L.key[r]}`;
  const [r, ...others] = hits;
  const greek = L.lang[r] === 'G';
  // Strong's own entry covers every sense of its number (H7225G and H7225H are both 7225).
  const strong = strongs(`${L.key[r][0]}${Number(L.key[r].slice(1).replace(/\D+$/, ''))}`);
  const lex = greek ? await getLex(a, r) : null;
  const abbott = lex?.s === 'tbesg' ? lex.d.map((x) => x[0]).join('').trim() : '';
  const inside = keepWithin(b, q.within);
  const every = Array.from(versesWithRoot(a, r));
  const vs = every.filter(inside.ok);
  const per = new Map<string, number>();
  for (const v of every) per.set(a.books[a.verseBook[v]].name, (per.get(a.books[a.verseBook[v]].name) ?? 0) + 1);
  const out = [name(r), '', `Used ${count(L.count[r], 'time')} in ${count(every.length, 'verse')}. Verses by book: ${[...per].map(([k, n]) => `${k} ${n}`).join(', ')}.`];
  if (strong) out.push('', `Strong's dictionary, number ${strong.n}: ${strong.entry}`, ...(strong.kjv ? [`King James words for it: ${strong.kjv}`] : []));
  // Only entries marked as Abbott-Smith's: STEPBible filled a few gaps from elsewhere.
  if (/\(AS\)$/.test(abbott)) out.push('', "Abbott-Smith's lexicon:", abbott.replace(/\s*\(AS\)$/, ''));
  const forms = await getForms(a, r);
  if (forms && forms.f.length > 1) {
    const lang = L.lang[r];
    const shown = forms.f.slice(0, MAX_FORMS);
    out.push('', `Its forms, most used first${shown.length < forms.f.length ? ` (${shown.length} of ${forms.f.length})` : ''}:`, ...shown.map(([w, code, n]) => `- ${w}, ${count(n, 'time')}: ${describeMorph(code, lang, L.key[r])}`));
  }
  const kin = family(a, forms);
  if (kin.length) out.push('', 'Its family:', ...kin.slice(0, MAX_KIN).map(([head, how, n]) => `- ${name(head)}: ${relation(how, L.lang[head])}, used ${count(n, 'time')}`), ...(kin.length > MAX_KIN ? [`- and ${kin.length - MAX_KIN} more`] : []));
  if (q.limit && vs.length) {
    const shown = vs.slice(0, q.limit);
    out.push('', `Verses that use it${inside.name}${shown.length < vs.length ? ` (the first ${shown.length} of ${vs.length.toLocaleString('en-US')}, in Bible order)` : ''}:`, ...shown.map((v) => quote(b, v)));
  } else if (q.limit) out.push('', `No verse${inside.name} uses it.`);
  if (others.length) out.push('', 'Other words that match what you asked for:', ...others.map((x) => `- ${name(x)}, used ${count(L.count[x], 'time')}`));
  const used: Partial<Record<Dataset, string>> = { [greek ? 'tagnt' : 'tahot']: 'The word and its uses' };
  // A word kept in Hebrew or Aramaic can stand in either testament.
  if (every.some((v) => (a.books[a.verseBook[v]].testament === 'NT') !== greek)) used[greek ? 'tahot' : 'tagnt'] = 'The word and its uses';
  used[greek ? 'tbesg' : 'tbesh'] = 'Short meanings';
  if (/\(AS\)$/.test(abbott)) used.tbesg = "Short meanings, and the entry abridged from G. Abbott-Smith's lexicon (1922)";
  if (strong) used.strongs = kin.length ? "Strong's dictionary entry, and the word's family" : "Strong's dictionary entry";
  else if (kin.length) used.strongs = "The word's family";
  if (q.limit && vs.length) used.bsb = 'Bible text';
  return [...out, '', credit(s, used)].join('\n');
}

// ---------------------------------------------------------------- themes

/** Where a theme comes from, said wherever themes are shown. */
export const THEME_NOTE = "A theme is a set of Hebrew, Aramaic and Greek words chosen by Bible Atlas; its verses are every verse that uses one of them. It is a way to find verses, not a teaching about them.";

export const THEME_LISTS = 'Theme word lists: Bible Atlas (config/themes.json)';

export const themeSources = (s: Sources, more: Partial<Record<Dataset, string>> = {}) =>
  credit(s, { tahot: 'Hebrew and Aramaic words', tagnt: 'Greek words', ...more }, THEME_LISTS);

const reach = (a: Atlas, t: Theme) => count(themeVerses(a, t).length, 'verse');

function listThemes(b: Bible, s: Sources): string {
  const { a } = b;
  const out = [`${count(a.themes.length, 'theme')}. ${THEME_NOTE}`];
  for (const g of a.meta.themeGroups ?? []) {
    const ts = a.themes.filter((t) => t.group === g.id);
    if (ts.length) out.push('', `${g.name}: ${ts.map((t) => `${t.name} (${themeVerses(a, t).length.toLocaleString('en-US')})`).join(', ')}`);
  }
  out.push('', 'The number is how many verses each theme has.', '', themeSources(s));
  return out.join('\n');
}

async function themesOfVerse(b: Bible, s: Sources, reference: string): Promise<string> {
  const { a } = b;
  const vs = versesOf(parseRefs(b, reference));
  if (vs.length > MAX_WORD_VERSES) throw new Ask(`That is ${count(vs.length, 'verse')}. Ask for the themes of ${MAX_WORD_VERSES} verses or fewer at a time.`);
  const out: string[] = [];
  let linked = false;
  for (const v of vs) {
    const row = await getVerse(a, v);
    out.push(quote(b, v), '');
    const own = verseThemes(a, v, 'study');
    if (!own.length) out.push('No theme uses a word of this verse.');
    else {
      out.push('Themes in its own words:');
      for (const o of own) {
        const t = a.themes[o.theme];
        const w = themeWordsIn(a, row, t);
        const roots = [...new Set(w.words.map((x) => x.root))].map((r) => `${a.lemmas.word[r]}, Strong's ${a.lemmas.key[r]}`);
        out.push(`- ${t.name}: ${w.quotes.map((x) => `"${x}"`).join(', ')}${w.gloss ? ' (the word\'s own meaning)' : ''} [${roots.join('; ')}], ${reach(a, t)} in the Bible`);
      }
    }
    const through = themesThroughLinks(a, v, 'study');
    if (through.length) {
      linked = true;
      out.push('', 'Not in its words, but in the verses it is most strongly linked to:');
      for (const h of through) out.push(`- ${a.themes[h.theme].name}: through ${h.via.map(([u]) => label(a, u)).join(', ')}`);
    }
    out.push('');
  }
  return [...out, THEME_NOTE, '', themeSources(s, { bsb: 'Bible text', 'clear-align': 'Which BSB words translate each word', ...(linked ? { 'openbible-xref': 'Links' } : {}) })].join('\n');
}

function oneTheme(b: Bible, s: Sources, q: { theme: string; within?: string; limit: number }): string {
  const { a } = b;
  const want = q.theme.trim().toLowerCase();
  const exact = a.themes.find((t) => t.id === want || t.name.toLowerCase() === want);
  if (!want) throw new Ask('Give the name of a theme, or call themes with nothing to see them all.');
  const near = exact ? [exact] : a.themes.filter((t) => t.name.toLowerCase().includes(want));
  if (!near.length) throw new Ask(`There is no theme called "${q.theme}". Call themes with nothing to see them all, or use search to look for the word itself.`);
  if (near.length > 1) throw new Ask(`Several themes match "${q.theme}": ${near.map((t) => t.name).join(', ')}. Ask for one of them by name.`);
  const t = near[0];
  const L = a.lemmas;
  const inside = keepWithin(b, q.within);
  const every = Array.from(themeVerses(a, t));
  const vs = every.filter(inside.ok);
  const out = [`${t.name}: ${count(every.length, 'verse')}`, THEME_NOTE, '', `Its words: ${t.roots.map((r) => `${L.word[r]} (${L.translit[r]}) "${L.gloss[r]}" ${L.key[r]}`).join('; ')}`];
  let linked = false;
  if (!q.within) {
    if (t.keyVerses?.length) out.push('', 'Key verses:', ...t.keyVerses.map((v) => quote(b, v)));
    const thread = themeThread(a, t);
    if (thread.kind === 'thread') {
      linked = true;
      out.push('', 'A chain of linked verses through the Bible (each is cross-referenced to the next):', ...thread.verses.map((v) => quote(b, v)));
    }
  }
  if (q.limit) {
    const shown = vs.slice(0, q.limit);
    if (!vs.length) out.push('', `None of its verses are${inside.name}.`);
    else out.push('', `Its verses${inside.name}${shown.length < vs.length ? ` (the first ${shown.length} of ${vs.length.toLocaleString('en-US')}, in Bible order)` : ''}:`, ...shown.map((v) => quote(b, v)));
  }
  if (t.near?.length) {
    linked = true;
    out.push('', `Themes often linked with it: ${t.near.map(([j]) => a.themes[j].name).join(', ')}.`);
  }
  return [...out, '', themeSources(s, { tbesh: 'Hebrew and Aramaic meanings', tbesg: 'Greek meanings', bsb: 'Bible text', ...(linked ? { 'openbible-xref': 'Links' } : {}) })].join('\n');
}

export async function themes(b: Bible, s: Sources, q: { reference?: string; theme?: string; within?: string; limit: number }): Promise<string> {
  if (q.reference && q.theme) throw new Ask('Give a reference or a theme, not both. To see a theme inside one part of the Bible, give the theme and "within".');
  if (q.within && !q.theme) throw new Ask(ONLY_NAMED('theme'));
  if (q.reference) return themesOfVerse(b, s, q.reference);
  if (q.theme) return oneTheme(b, s, { ...q, theme: q.theme });
  return listThemes(b, s);
}

// ---------------------------------------------------------------- Nave's subjects

const NAVES_NOTE = "Nave's Topical Bible (1896) is one man's index of the Bible by subject. A verse is under a subject because he cited it there.";

/** Most verses a subject's own list opens with. */
const MAX_TOP = 5;

export async function topics(b: Bible, s: Sources, q: { topic?: string; reference?: string; within?: string; limit: number }): Promise<string> {
  const { a } = b;
  if (!q.topic === !q.reference) throw new Ask('Give a topic ("Forgiveness") or a reference ("Matthew 6:14"), one of the two.');
  if (q.reference) {
    if (q.within) throw new Ask(ONLY_NAMED('topic'));
    const ranges = parseRefs(b, q.reference);
    const vs = versesOf(ranges);
    if (vs.length > MAX_VERSES) throw new Ask(`That is ${count(vs.length, 'verse')}. Ask for the topics of ${MAX_VERSES} verses or fewer at a time.`);
    const by = await subjectsAt(a, vs);
    const shown = by.slice(0, Math.max(q.limit, 1));
    const out = [`${names(a, ranges)}: ${by.length ? `${count(by.length, 'subject')} in Nave's${shown.length < by.length ? ` (the first ${shown.length} are shown)` : ''}` : 'no subject listed'}. Only subjects about an idea are given here, not people or places, and mostly those that cite the verse closely, so he may cite it under others. ${NAVES_NOTE}`];
    if (by.length) out.push('', ...shown.map((t) => `- ${t.name} (${vs.length > 1 ? `${count(t.at.size, 'verse')} here, ` : ''}${count(t.verses, 'verse')} in the Bible${t.passage ? '; through a longer passage' : ''})`));
    return [...out, '', credit(s, { naves: 'Subjects and the verses they cite' })].join('\n');
  }
  const all = await subjects();
  const nameOf = (t: (typeof all)[number]) => [t.name];
  const found = named(all, nameOf, q.topic!, 1);
  if (!found.length) {
    const start = q.topic!.trim().toLowerCase().slice(0, 4);
    const close = all.filter((t) => t.name.toLowerCase().startsWith(start)).slice(0, 15);
    throw new Ask(`Nave's has no subject called "${q.topic}".${close.length ? ` Close ones: ${close.map((t) => t.name).join('; ')}.` : ''} Try another word for it, or themes, or search.`);
  }
  const [t] = found.sort((x, y) => y.verses - x.verses);
  const rest = [...new Set([...found, ...named(all, nameOf, q.topic!, 4)])].filter((x) => x !== t);
  const inside = keepWithin(b, q.within);
  const { verses, top } = await subjectVerses(t.i);
  const vs = verses.filter(inside.ok);
  const shown = vs.slice(0, q.limit);
  const out = [`${t.name}: ${count(verses.length, 'verse')}. ${NAVES_NOTE}`];
  if (q.limit && !q.within && vs.length > shown.length && top.length) out.push('', 'Those with the most cross-references:', ...top.slice(0, MAX_TOP).map((v) => quote(b, v)));
  if (q.limit) out.push('', vs.length ? `Its verses${inside.name}${shown.length < vs.length ? ` (the first ${shown.length} of ${vs.length.toLocaleString('en-US')}, in Bible order)` : ''}:` : `None of its verses are${inside.name}.`, ...shown.map((v) => quote(b, v)));
  if (rest.length) out.push('', `Other subjects that match: ${rest.slice(0, 30).map((x) => `${x.name} (${x.verses})`).join('; ')}${rest.length > 30 ? `; and ${rest.length - 30} more` : ''}`);
  return [...out, '', credit(s, { naves: 'Subjects and the verses they cite', bsb: 'Bible text' })].join('\n');
}

// ---------------------------------------------------------------- search

/** The other tools that know a name or subject someone searched for. */
async function elsewhere(b: Bible, query: string): Promise<string[]> {
  const [who, where, topic] = await Promise.all([people(), placeIndex(b.a), subjects()]);
  const out: string[] = [];
  const persons = named(who.all, (p) => [p.name], query, 3, 3);
  if (persons.length) out.push(`people: ${persons.length > 1 ? `${persons.length} people of that name` : persons[0].name}`);
  const spots = named(where.names.map((_, i) => i), (i) => [where.names[i], ...(where.aka.get(i) ?? [])], query, 1, 1);
  if (spots.length) out.push(`places: ${spots.length > 1 ? `${spots.length} places of that name` : where.names[spots[0]]}`);
  const theme = named(b.a.themes, (t) => [t.name], query, 1, 1);
  if (theme.length) out.push(`themes: ${theme.map((t) => t.name).join(', ')}`);
  const subject = named(topic, (t) => [t.name], query, 1, 1);
  if (subject.length) out.push(`topics: ${subject.map((t) => t.name).join(', ')}`);
  return out;
}

export async function search(b: Bible, s: Sources, q: { query: string; within?: string; limit: number }): Promise<string> {
  if (/\d/.test(q.query)) {
    let ref = '';
    try {
      ref = names(b.a, parseRefs(b, q.query));
    } catch (e) {
      if (!(e instanceof Ask)) throw e;
    }
    if (ref) throw new Ask(`"${q.query}" is a reference (${ref}), and search looks for words. Use verses for its text, or overview for everything about it.`);
  }
  const extra = await b.extra();
  const inside = keepWithin(b, q.within);
  const cut = q.within ? narrow(b.a, extra, parseWithin(b, q.within)) : { a: b.a, extra };
  // The space says the last word is finished, so "love" is not read as the start of "lovely".
  const r = searchEnglish(cut.a, `${q.query.trim()} `, q.limit, b.bsb, cut.extra);
  const out: string[] = [];
  if (!r.verses.length) out.push(`No verse${inside.name} matches "${q.query}".`);
  else {
    out.push(`${r.total ? `${count(r.total, 'verse')}${inside.name} ${r.total === 1 ? 'has' : 'have'} every word of "${q.query}", or a form of it` : `No verse${inside.name} has every word of "${q.query}"; these come closest`}. Best matches first:`, '');
    r.verses.forEach((v, i) => {
      if (r.total && i === r.total) out.push('', 'These have only some of the words:');
      const via = r.via[i] ? `  [its wording in the ${r.via[i]} is closest to the search]` : '';
      if (r.spans[i] > 1) out.push(`${rangeLabel(b.a, v, r.spans[i])}  ${each([v, v + r.spans[i] - 1]).map((x) => text(b, x)).join(' ')}${via}`);
      else out.push(`${quote(b, v)}${via}`);
    });
  }
  for (const [typed, read] of r.guesses) out.push('', `"${typed}" is not in the text, so it was read as ${read.join(' or ')}.`);
  if (r.unknown.length && r.verses.length) out.push('', `Not found${inside.name}: ${r.unknown.join(', ')}.`);
  const more = await elsewhere(b, q.query);
  if (more.length) out.push('', `Other tools know this name or subject. ${more.join('; ')}.`);
  return [...out, '', credit(s, { bsb: 'Bible text', kjv: 'Wording searched, not shown', asv: 'Wording searched, not shown' })].join('\n');
}

// ---------------------------------------------------------------- sources

export function sources(b: Bible, s: Sources): string {
  const out = [`Everything these tools give comes from the works below, all open data. Data build ${b.a.meta.buildId}.`];
  for (const id of DATASETS) {
    const x = s[id];
    out.push('', x.title, `  By: ${x.by}`, `  License: ${x.license}`, `  Credit: ${x.attribution}`, `  Citation: ${x.citation}`, `  This copy: ${x.copy}`);
  }
  out.push('', 'Theme word lists, journeys, guided tours, and which passages are listed as parallel or fulfilled', '  By: Bible Atlas (config/themes.json, journeys.json, tours.json, parallels.json and prophecies.json). https://github.com/Sixteen1-6/BibleAtlas');
  out.push('', 'Changes made to the data are listed in https://github.com/Sixteen1-6/BibleAtlas/blob/main/NOTICE.md');
  return out.join('\n');
}
