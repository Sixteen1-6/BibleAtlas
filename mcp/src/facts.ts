// The people, places, journeys and paired passages of the build, each file
// read the first time a tool needs it. crates/atlas-cli writes them all, and
// the loaders beside the site's own panels (web/src/ui/extras) read them the
// same way.

import { type Data as PlaceIndex, decodeIndex } from 'atlas:place-index';
import type { PlacesFile } from 'atlas:places';
import printed from 'atlas:footnotes';
import { type Atlas, DATA_BASE, locate, verseIndex } from '../../web/src/data/atlas';
import { fetchRetry, isHeld, shelf } from './files';

const kept = new Map<string, Promise<unknown>>();
const shelved = shelf<string, Promise<unknown>>();

/** The first answer of `make`, kept under a name. */
function once<T>(name: string, make: () => Promise<T>, where = kept): Promise<T> {
  let p = where.get(name) as Promise<T> | undefined;
  if (!p) where.set(name, (p = make()));
  return p;
}

const json = <T>(file: string) => once(file, async () => (await (await fetchRetry(`${DATA_BASE}${file}`)).json()) as T, isHeld(file) ? kept : shelved);

/** What each verse holds, from what holds which verses. */
function byVerse<T>(items: readonly T[], versesOf: (x: T) => Iterable<number>): Map<number, T[]> {
  const at = new Map<number, T[]>();
  for (const x of items) {
    for (const v of versesOf(x)) {
      const l = at.get(v);
      if (!l) at.set(v, [x]);
      else if (l[l.length - 1] !== x) l.push(x);
    }
  }
  return at;
}

// ---------------------------------------------------------------- people

export interface Person {
  name: string;
  verses: number[];
  /** Father, mother, partners, children, brothers and sisters: places in the list. */
  family: number[][];
}

export interface People {
  all: Person[];
  at: Map<number, Person[]>;
}

export const people = () =>
  once('people', async (): Promise<People> => {
    const f = await json<{ people: [string, number[], number[][]][] }>('extras/people.json');
    const all = f.people.map(([name, gaps, family]) => {
      let v = 0;
      return { name, verses: gaps.map((g) => (v += g)), family };
    });
    const at = byVerse(all, (p) => p.verses);
    // In a verse, the person named most often in the Bible comes first.
    for (const l of at.values()) l.sort((x, y) => y.verses.length - x.verses.length);
    return { all, at };
  });

// ---------------------------------------------------------------- places

export interface Places extends PlaceIndex {
  file: PlacesFile;
  /** [title, year (-1490 is 1491 BC), first verse] */
  events: [string, number, number][];
  eventsAt: (0 | number[])[];
  tiedNames: string[];
  /** Per place: [person, 1 born + 2 died + 4 was there, a verse or -1]. */
  tiesAt: (0 | [number, number, number][])[];
}

export const placeIndex = (a: Atlas) => once('places', async () => decodeIndex(await json('extras/real-map.json'), a.n));

export const places = (a: Atlas) =>
  once('places in full', async (): Promise<Places> => {
    const [index, file, ev, who] = await Promise.all([
      placeIndex(a),
      json<PlacesFile>('extras/real-map/places.json'),
      json<{ events: Places['events']; places: Places['eventsAt'] }>('extras/real-map/events.json'),
      json<{ names: string[]; places: Places['tiesAt'] }>('extras/real-map/people.json'),
    ]);
    return { ...index, file, events: ev.events, eventsAt: ev.places, tiedNames: who.names, tiesAt: who.places };
  });

// ---------------------------------------------------------------- journeys and tours

/** A path through the Bible: a journey's stops, or the steps of a guided tour. */
export interface Path {
  id: string;
  title: string;
  kind: 'journey' | 'tour';
  /** [verse, the place as the verse names it, the place's number] */
  steps: [number, string?, number?][];
}

export const paths = () =>
  once('paths', async (): Promise<Path[]> => {
    const [j, t] = await Promise.all([
      json<{ journeys: { id: string; title: string; stops: [number, number, string][] }[] }>('extras/journeys.json'),
      json<{ tours: { id: string; title: string; steps: number[] }[] }>('tours.json'),
    ]);
    return [
      ...j.journeys.map((x): Path => ({ id: x.id, title: x.title, kind: 'journey', steps: x.stops.map(([v, place, name]) => [v, name, place]) })),
      ...t.tours.map((x): Path => ({ id: x.id, title: x.title, kind: 'tour', steps: x.steps.map((v) => [v]) })),
    ];
  });

// ---------------------------------------------------------------- passages in pairs

export interface Quotation {
  nt: [number, number];
  ot: [number, number];
  echo: boolean;
  /** The BSB's footnote. */
  note: string;
  /** How the quotation is introduced. */
  intro?: string;
}

export const quotations = () =>
  once('quotations', async () => {
    const [f, n] = await Promise.all([
      json<{ links: [number, number, number, number, number][] }>('extras/quotes.json'),
      json<{ notes: { n: string; f?: string }[] }>('extras/quotes/notes.json'),
    ]);
    if (f.links.length !== n.notes.length) throw new Error('extras/quotes.json and its notes do not match');
    const all = f.links.map(([nt, ntTo, ot, otTo, kind], i): Quotation => ({ nt: [nt, ntTo], ot: [ot, otTo], echo: kind !== 0, note: n.notes[i].n, intro: n.notes[i].f }));
    return { all, at: byVerse(all, (q) => [...span(q.nt), ...span(q.ot)]) };
  });

export interface Fulfilment {
  ot: [number, number];
  nt: [number, number];
  /** The New Testament verse that says so, and its words. */
  says: [number, string];
}

/** Only the pairs the New Testament itself calls fulfilled. The others rest on
 *  Christian writers' words, which are commentary, and are never read out. */
export const fulfilments = () =>
  once('fulfilments', async () => {
    const [f, n] = await Promise.all([
      json<{ pairs: [number, number, number, number, number, number][] }>('extras/prophecies.json'),
      json<{ notes: { says?: [number, string] }[] }>('extras/prophecies/notes.json'),
    ]);
    if (f.pairs.length !== n.notes.length) throw new Error('extras/prophecies.json and its notes do not match');
    const all = f.pairs.flatMap(([ot, otTo, nt, ntTo, own], i): Fulfilment[] => {
      const says = n.notes[i].says;
      return own === 1 && says ? [{ ot: [ot, otTo], nt: [nt, ntTo], says }] : [];
    });
    return { all, at: byVerse(all, (p) => [...span(p.ot), ...span(p.nt)]) };
  });

export interface Parallel {
  id: number;
  kind: string;
  passages: [number, number][];
}

export const parallels = () =>
  once('parallels', async () => {
    const f = await json<{ kinds: string[]; sets: number[][] }>('extras/parallels.json');
    const all = f.sets.map(([kind, ...ends], id): Parallel => ({ id, kind: f.kinds[kind], passages: ends.flatMap((v, i) => (i % 2 ? [] : [[v, ends[i + 1]] as [number, number]])) }));
    return { all, at: byVerse(all, (s) => s.passages.flatMap(span)) };
  });

/** The BSB's heading over each passage of a set. */
export async function headings(a: Atlas, s: Parallel): Promise<string[]> {
  const book = a.books[a.verseBook[s.passages[0][0]]].osis;
  const f = await json<{ sets: Record<string, { titles: string[] } | undefined> }>(`extras/parallels/${book}.json`);
  return f.sets[s.id]?.titles ?? [];
}

// ---------------------------------------------------------------- where copies differ

export interface Difference {
  on: number;
  /** Where in that verse it stands. */
  at: number | null;
  /** The texts the BSB follows here, when the footnote names them. */
  follows: string[];
  near: boolean;
  likely: boolean;
  /** k: 0 they read otherwise, 1 they add words, 2 they leave words out. */
  others: { k: number; who: string[]; q: string[]; n: number | null; p: [number, number] | null }[];
  foot: string;
}

/** Every verse's footnotes on other wording: those the build reads into parts,
 *  then the others, which hold only the footnote as printed. */
export const differences = (a: Atlas) =>
  once('differences', async () => {
    const { notes } = await json<{ notes: Record<string, Difference[]> }>('extras/readings/notes.json');
    const all = new Map(Object.entries(notes).map(([v, l]) => [Number(v), [...l]]));
    // The BSB's apostrophe (ʼ) counts as a letter; the build writes it as ’.
    const letters = (t: string) => t.replace(/[^\p{L}\p{N}]|\p{Lm}/gu, '');
    for (const [at, foots] of Object.entries(printed)) {
      const [, osis, c, v] = /^(\S+) (\d+):(\d+)$/.exec(at) ?? [];
      const book = a.books.findIndex((k) => k.osis === osis);
      if (book < 0) continue;
      const on = verseIndex(a, book, Number(c), Number(v));
      const had = new Set((all.get(on) ?? []).map((d) => letters(d.foot)));
      for (const foot of foots) if (!had.has(letters(foot))) all.set(on, [...(all.get(on) ?? []), { on, at: null, follows: [], near: false, likely: false, others: [], foot }]);
    }
    return all;
  });

// ---------------------------------------------------------------- Nave's subjects

/** Every subject in Nave's Topical Bible and how many verses he cites under it.
 *  Only the subject names are his; his lines are not in the data. */
export const subjects = () => once('subjects', async () => (await json<{ topics: [string, number][]; shard: number }>('ask/index.json')).topics.map(([name, verses], i) => ({ i, name, verses })));

/** The verses he cites under a subject, and the few that readers' links lead to most. */
export async function subjectVerses(i: number): Promise<{ verses: number[]; top: number[] }> {
  const { shard } = await json<{ shard: number }>('ask/index.json');
  const t = (await json<{ top: [number, number][]; v: [number, number][] }[]>(`ask/topics/${Math.floor(i / shard)}.json`))[i % shard];
  return { verses: [...new Set(t.v.flatMap(span))].sort((x, y) => x - y), top: [...new Set(t.top.map(([v]) => v))] };
}

/** The subjects some verses are listed under, as the site's Themes tab shows
 *  them: subjects about an idea, never a person or place. A verse has those
 *  whose short references name it or, failing any, up to two longer passages. */
export async function subjectsAt(a: Atlas, vs: number[]): Promise<{ name: string; verses: number; at: Set<number>; passage: boolean }[]> {
  type Book = { topics: [number, string, number][]; chapters: (0 | number[] | [number, number, number][])[][] };
  const found = new Map<number, { name: string; verses: number; at: Set<number>; passage: boolean }>();
  for (const v of vs) {
    const l = locate(a, v);
    const book = await json<Book>(`naves/${a.books[l.book].osis}.json`);
    for (const e of book.chapters[l.chapter - 1]?.[l.verse - 1] || []) {
      const passage = typeof e !== 'number';
      const [id, name, verses] = book.topics[passage ? e[0] : e];
      const s = found.get(id) ?? { name, verses, at: new Set(), passage };
      s.at.add(v);
      s.passage &&= passage;
      found.set(id, s);
    }
  }
  return [...found.values()].sort((x, y) => y.at.size - x.at.size || x.verses - y.verses);
}

// ---------------------------------------------------------------- the Syriac

export interface Syriac {
  text: string;
  sound: string;
  /** From a later Syriac version: the early Peshitta did not have the verse. */
  later: boolean;
  unproofed: boolean;
}

export async function syriac(a: Atlas, v: number): Promise<Syriac | null> {
  const k = a.books[a.verseBook[v]];
  if (k.testament !== 'NT') return null;
  const [f, ix] = await Promise.all([
    json<{ first: number; syc: string[]; rom: string[]; status: string }>(`extras/peshitta/${k.osis}.json`),
    json<{ later: [number, number][] }>('extras/peshitta.json'),
  ]);
  const text = f.syc[v - f.first];
  return text ? { text, sound: f.rom[v - f.first], later: ix.later.some(([x, y]) => v >= x && v <= y), unproofed: /^uncorrected/i.test(f.status) } : null;
}

/** Every verse from the first to the last. */
export function span([from, to]: readonly [number, number]): number[] {
  return Array.from({ length: to - from + 1 }, (_, i) => from + i);
}
