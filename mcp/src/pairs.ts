// Passages that belong together: linked by a chain of cross-references, quoted
// from the Old Testament in the New, fulfilled, or told twice. And the places
// where the old copies of one verse differ.

import { type Atlas, label } from '../../web/src/data/atlas';
import { Ask, type Bible, type Range, parseRefs, parseWithin, rangeName, roads } from './atlas';
import { type Difference, type Parallel, differences, fulfilments, headings, parallels, quotations, span } from './facts';
import { type Dataset, type Sources, credit } from './sources';
import { count, partName, quote, text, versesOf } from './tools';

// ---------------------------------------------------------------- how two verses are joined

export function connections(b: Bible, s: Sources, q: { from: string; to: string; min_votes: number; limit: number }): string {
  const { a } = b;
  const one = (t: string) => {
    const rs = parseRefs(b, t);
    if (rs.length > 1 || rs[0][0] !== rs[0][1]) throw new Ask(`Give one verse for each end, not a passage ("${t}").`);
    return rs[0][0];
  };
  const [from, to] = [one(q.from), one(q.to)];
  if (from === to) throw new Ask('Those are the same verse. Give two different ones.');
  const found = roads(b, from, to, q.min_votes, q.limit);
  const out: string[] = [];
  if (!found.length) out.push(`No chain of links with ${count(q.min_votes, 'net vote')} or more joins ${label(a, from)} and ${label(a, to)}. ${q.min_votes > 1 ? 'Try again with a lower min_votes.' : ''}`.trim());
  else {
    out.push(`${label(a, from)} and ${label(a, to)}: ${count(found.length, 'chain')} of cross-references joining them, strongest first. Each verse is linked to the next by readers' votes. A chain shows which verses readers have linked, not that one verse was written about the other.`);
    found.forEach((r, i) => {
      out.push('', `Chain ${i + 1}, ${count(r.links.length, 'link')}:`);
      r.verses.forEach((v, k) => out.push(`${quote(b, v)}${k < r.links.length ? `\n  [linked by ${count(a.xVotes[r.links[k]], 'vote')} to]` : ''}`));
    });
  }
  return [...out, '', credit(s, { 'openbible-xref': 'Links and votes', bsb: 'Bible text' })].join('\n');
}

// ---------------------------------------------------------------- quoted, fulfilled, told twice

/** The items that touch any of some verses, each once, in Bible order. */
function touching<T>(at: Map<number, T[]>, vs: number[]): T[] {
  return [...new Set(vs.flatMap((v) => at.get(v) ?? []))];
}

export interface Related {
  quotes: Awaited<ReturnType<typeof quotations>>['all'];
  fulfilled: Awaited<ReturnType<typeof fulfilments>>['all'];
  told: Parallel[];
}

export async function relatedTo(vs: number[]): Promise<Related> {
  const [q, f, p] = await Promise.all([quotations(), fulfilments(), parallels()]);
  return { quotes: touching(q.at, vs).sort((x, y) => Number(x.echo) - Number(y.echo)), fulfilled: touching(f.at, vs), told: touching(p.at, vs) };
}

const TOLD: Record<string, string> = {
  account: 'The same account',
  event: 'The same event',
  song: 'The same song',
  list: 'The same list',
  law: 'The same law',
  prophecy: 'Much the same prophecy',
  letter: 'Much the same words in two letters',
};

export const toldAs = (s: Parallel) => TOLD[s.kind] ?? 'The same';

/** Most verses of one side printed. */
const MAX_SIDE = 4;

const side = (b: Bible, r: Range) => {
  const all = span(r);
  return [...all.slice(0, MAX_SIDE).map((v) => `  ${quote(b, v)}`), ...(all.length > MAX_SIDE ? [`  (the first ${MAX_SIDE} of ${all.length} verses)`] : [])];
};

export async function quotationsAndParallels(b: Bible, s: Sources, q: { reference: string; limit: number }): Promise<string> {
  const { a } = b;
  const ranges = parseWithin(b, q.reference);
  const r = await relatedTo(versesOf(ranges));
  const out = [partName(b, ranges)];
  const cut = (n: number) => (n > q.limit ? ` (the first ${q.limit} of ${n} are shown)` : '');
  if (r.quotes.length) {
    out.push('', `Old Testament words in the New Testament, from the BSB's footnotes${cut(r.quotes.length)}:`);
    for (const x of r.quotes.slice(0, q.limit)) {
      out.push('', `${rangeName(a, x.nt)} ${x.echo ? 'echoes' : 'quotes'} ${rangeName(a, x.ot)}${x.intro ? `, introduced by "${x.intro}"` : ''}. Footnote: ${x.note}`, ...side(b, x.nt), ...side(b, x.ot));
    }
  }
  if (r.fulfilled.length) {
    out.push('', `Fulfilled, in the New Testament's own words${cut(r.fulfilled.length)}:`);
    for (const x of r.fulfilled.slice(0, q.limit)) out.push('', `${rangeName(a, x.ot)}, fulfilled in ${rangeName(a, x.nt)}. ${label(a, x.says[0])} says: "${x.says[1]}"`, ...side(b, x.ot), ...side(b, x.nt));
  }
  if (r.told.length) {
    out.push('', `Told or given more than once${cut(r.told.length)}:`);
    for (const x of r.told.slice(0, q.limit)) {
      const over = await headings(a, x);
      out.push(`- ${toldAs(x)}: ${x.passages.map((p, i) => `${rangeName(a, p)}${over[i] ? ` ("${over[i]}")` : ''}`).join('; ')}`);
    }
    out.push('Use verses to read them side by side.');
  }
  if (out.length === 1) out.push('', 'The BSB\'s footnotes mark no quotation here, no New Testament writer calls it fulfilled, and it is not told again elsewhere. cross_references gives the passages readers link it to.');
  return [...out, '', credit(s, { 'bsb-usfm': 'Quotations, footnotes and passage headings', bsb: 'Bible text' }, 'Which passages are parallel or fulfilled, checked against the text: Bible Atlas (config/parallels.json and config/prophecies.json)')].join('\n');
}

// ---------------------------------------------------------------- where the copies differ

const DOES = ['read', 'add', 'leave out'];

function difference(a: Atlas, d: Difference): string[] {
  const out = d.others.map((o) => {
    const what = o.p ? rangeName(a, o.p) : o.q.length ? o.q.map((x) => `"${x}"`).join(' or ') : o.n !== null ? `verse ${o.n}` : 'this verse';
    return `- ${o.who.join(', ')}: ${DOES[o.k]} ${what}`;
  });
  if (d.likely) out.push('- The translators call the BSB\'s wording here the probable one.');
  if (d.follows.length) out.push(`- The BSB here ${d.near ? 'is close to' : 'follows'} ${d.follows.join(', ')}.`);
  return [...out, `- Footnote as printed: ${d.foot}`];
}

export async function manuscripts(b: Bible, s: Sources, q: { reference: string; limit: number }): Promise<string> {
  const ranges = parseWithin(b, q.reference);
  const notes = await differences(b.a);
  // One footnote can cover many verses (John 7:53 to 8:11), so it is given once.
  const all = new Map<string, { note: Difference; verses: number[] }>();
  for (const v of versesOf(ranges)) {
    for (const note of notes.get(v) ?? []) {
      const key = `${note.on} ${note.at} ${note.foot}`;
      const had = all.get(key);
      if (had) had.verses.push(v);
      else all.set(key, { note, verses: [v] });
    }
  }
  const out = [`${partName(b, ranges)}: ${all.size ? `${count(all.size, 'footnote')} of the BSB ${all.size === 1 ? 'gives' : 'give'} other wording${all.size > q.limit ? ` (the first ${q.limit} are shown)` : ''}.` : 'the BSB has no footnote here on other wording in the old copies or translations.'}`];
  let before = -1;
  for (const { note, verses } of [...all.values()].slice(0, q.limit)) {
    if (verses.length > 1) out.push('', `${rangeName(b.a, [verses[0], verses[verses.length - 1]])}, from the footnote on ${label(b.a, note.on)}:`);
    else if (verses[0] !== before) out.push('', quote(b, verses[0]), ...(note.on === verses[0] ? [] : [`From the footnote on ${label(b.a, note.on)}: ${text(b, note.on)}`]));
    else out.push('In the same verse:');
    before = verses[0];
    out.push(...difference(b.a, note));
  }
  if (!all.size) out.push('original_words also marks single words the manuscripts differ on.');
  const used: Partial<Record<Dataset, string>> = { 'bsb-usfm': 'Footnotes' };
  if (all.size) used.bsb = 'Bible text';
  return [...out, '', credit(s, used)].join('\n');
}
