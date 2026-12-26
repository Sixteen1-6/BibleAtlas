// The people, places, themes, events and words of the sky page, and how everything on it is
// connected: a name to the verses that use it, names to each other through
// the verses they share (and people through their families), and verses to
// verses through the cross-references.
//
// People: Theographic Bible Metadata (CC BY-SA 4.0), kept by the build only
// in verses whose BSB words use one of their names (extras/people.json).
// Places: OpenBible.info Bible Geocoding Data (CC BY 4.0), as the Places
// extra's index (extras/real-map.json). Themes: the map's own themes.
// Events: Theographic too, each at the verse where its telling starts
// (extras/real-map/events.json); its years are disputed and are not shown.
// Words: every other noun of the Hebrew, Aramaic and Greek under its English name, from
// STEPBible's grammar tags and glosses (CC BY 4.0; extras/nouns.json).

import { type Atlas, DATA_BASE, label } from '../data/atlas';
import { fetchRetry } from '../data/fetch';
import { themeVerses } from '../data/thread';
import type { Stars } from './layout';

export type Kind = 'person' | 'place' | 'theme' | 'event' | 'word';
export const KINDS: readonly Kind[] = ['person', 'place', 'theme', 'event', 'word'];

export const KIND_LABEL: Record<Kind, string> = { person: 'Person', place: 'Place', theme: 'Theme', event: 'Event', word: 'Word' };
export const KIND_PLURAL: Record<Kind, string> = { person: 'People', place: 'Places', theme: 'Themes', event: 'Events', word: 'Words' };
/** Each kind's colour on the sky and in the lists. */
export const KIND_COLOR: Record<Kind, string> = { person: '#ffb08a', place: '#7fd4ff', theme: '#ffd27a', event: '#c3a6ff', word: '#c9e58c' };

export interface Noun {
  kind: Kind;
  name: string;
  /** The name as shown, made unique among names that are alike. */
  label: string;
  /** Verses that use it, in canon order. */
  verses: Uint32Array;
  /** Theme id, for a theme. */
  id?: string;
  /** A noun's Hebrew, Aramaic and Greek words, by root index. */
  roots?: number[];
  /** Family, by noun index (people only). */
  family?: { father: number[]; mother: number[]; partners: number[]; children: number[]; siblings: number[] };
  /** The Bible's own words on a tie in the family: [verse, whom it speaks of, its words]. */
  said?: [number, string, string][];
}

export interface Nouns {
  list: Noun[];
  /** The nouns each verse uses: nounOff[v]..nounOff[v + 1] in nounAt. */
  nounOff: Uint32Array;
  nounAt: Uint32Array;
}

export async function getJson<T>(a: Atlas, file: string): Promise<T> {
  const r = await fetchRetry(`${DATA_BASE}${file}?${a.version}`);
  if (!r.ok) throw new Error(`${file}: HTTP ${r.status}`);
  return r.json() as Promise<T>;
}

interface PeopleFile {
  people: [string, number[], number[][]][];
  notes?: [number, [number, string, string][]][];
}
interface PlacesFile {
  names: string[];
  alts: [number, string][];
  at: number[];
}

interface EventsFile {
  /** [title, year, verse] */
  events: [string, number, number][];
}

interface NounsFile {
  /** [name, roots] */
  nouns: [string, number[]][];
}

/** "Mission to Corinth, 1&2 Thess Written": the letters' dates are a view, not the event. */
const LETTERS = /[,/]\s*[1-3&]+ \w+ Written$/;

export async function loadNouns(a: Atlas): Promise<Nouns> {
  const [pf, rf, ef, nf] = await Promise.all([
    getJson<PeopleFile>(a, 'extras/people.json'),
    getJson<PlacesFile>(a, 'extras/real-map.json'),
    // The sky still opens without its events or its nouns.
    getJson<EventsFile>(a, 'extras/real-map/events.json').catch((): EventsFile => ({ events: [] })),
    getJson<NounsFile>(a, 'extras/nouns.json').catch((): NounsFile => ({ nouns: [] })),
  ]);
  const list: Noun[] = [];

  // People: verses are written as gaps.
  const personBase = list.length;
  for (const [name, gaps] of pf.people) {
    let v = 0;
    const vs = Uint32Array.from(gaps, (g) => (v += g)).filter((x) => x < a.n);
    list.push({ kind: 'person', name, label: name, verses: vs });
  }
  pf.people.forEach(([, , fam], i) => {
    const [father = [], mother = [], partners = [], children = [], siblings = []] = fam;
    const at = (xs: number[]) => xs.filter((x) => x >= 0 && x < pf.people.length).map((x) => personBase + x);
    list[personBase + i].family = { father: at(father), mother: at(mother), partners: at(partners), children: at(children), siblings: at(siblings) };
  });

  for (const [i, said] of pf.notes ?? []) list[personBase + i].said = said;

  // Places: per verse, [verse step, count, place or -(alt + 1), ...].
  const placeVerses: number[][] = rf.names.map(() => []);
  {
    const at = rf.at;
    let v = 0;
    for (let i = 0; i + 1 < at.length; ) {
      v += at[i];
      const k = at[i + 1];
      if (!(k > 0) || i + 2 + k > at.length || v >= a.n) break;
      for (let j = i + 2; j < i + 2 + k; j++) {
        const tok = at[j];
        const p = tok >= 0 ? tok : rf.alts[-tok - 1]?.[0];
        if (p !== undefined && p >= 0 && p < rf.names.length) {
          const l = placeVerses[p];
          if (l[l.length - 1] !== v) l.push(v);
        }
      }
      i += 2 + k;
    }
  }
  rf.names.forEach((name, p) => {
    if (placeVerses[p].length) list.push({ kind: 'place', name, label: name, verses: Uint32Array.from(placeVerses[p]) });
  });

  // A person who shares a name with a place (Moab, Edom, Asshur) is not
  // counted in a verse that names that place: the word is the place there.
  const placeNamesAt = new Map<string, Set<number>>();
  for (const x of list) {
    if (x.kind !== 'place') continue;
    const key = x.name.toLowerCase();
    const set = placeNamesAt.get(key) ?? new Set<number>();
    for (const v of x.verses) set.add(v);
    placeNamesAt.set(key, set);
  }
  for (const x of list) {
    if (x.kind !== 'person') continue;
    const at = placeNamesAt.get(x.name.toLowerCase());
    if (at) x.verses = x.verses.filter((v) => !at.has(v));
  }

  // Themes: the ones shown at Simple on the map.
  for (const t of a.themes) {
    if (t.level === 'study') continue;
    const vs = themeVerses(a, t);
    if (vs.length) list.push({ kind: 'theme', name: t.name, label: t.name, verses: vs, id: t.id });
  }

  // Events.
  for (const [title, , v] of ef.events) {
    if (v < 0 || v >= a.n) continue;
    const name = title.replace(LETTERS, '');
    list.push({ kind: 'event', name, label: name, verses: Uint32Array.of(v) });
  }

  // Nouns: the verses of every word a name gathers.
  const seen = new Int32Array(a.n).fill(-1);
  for (const [name, roots] of nf.nouns) {
    const vs: number[] = [];
    for (const r of roots)
      for (let k = a.lOff[r]; k < a.lOff[r + 1]; k++) {
        const v = a.lVerse[k];
        if (seen[v] === list.length) continue;
        seen[v] = list.length;
        vs.push(v);
      }
    if (vs.length) list.push({ kind: 'word', name, label: name, verses: Uint32Array.from(vs).sort(), roots });
  }

  // Names that are alike: the one named most keeps the plain name, the others
  // read "Abdon (Judges 12:13)", by their first verse. A person and a place
  // of one name are told apart by their kind.
  const same = new Map<string, number[]>();
  list.forEach((x, i) => {
    const k = `${x.kind}|${x.name.toLowerCase()}`;
    const l = same.get(k);
    if (l) l.push(i);
    else same.set(k, [i]);
  });
  for (const ids of same.values()) {
    if (ids.length < 2) continue;
    const top = ids.reduce((p, q) => (list[q].verses.length > list[p].verses.length ? q : p));
    for (const i of ids) if (i !== top && list[i].verses.length) list[i].label = `${list[i].name} (${label(a, list[i].verses[0])})`;
  }

  // Verse -> nouns.
  const nounOff = new Uint32Array(a.n + 1);
  for (const x of list) for (const v of x.verses) nounOff[v + 1]++;
  for (let v = 0; v < a.n; v++) nounOff[v + 1] += nounOff[v];
  const nounAt = new Uint32Array(nounOff[a.n]);
  const cur = nounOff.slice(0, a.n);
  list.forEach((x, i) => {
    for (const v of x.verses) nounAt[cur[v]++] = i;
  });
  return { list, nounOff, nounAt };
}

/** Where each name shines: among the verses that use it, a little above the
 *  disc for people, below it for places, higher still for themes. Written
 *  into the star buffers after the verses (index n + noun). */
export function placeNouns(st: Stars, nouns: Nouns): { pos: Float32Array; size: Float32Array; color: Float32Array } {
  const m = nouns.list.length;
  const pos = new Float32Array(m * 3);
  const size = new Float32Array(m);
  const color = new Float32Array(m * 3);
  const lift: Record<Kind, number> = { person: 0.16, place: -0.16, theme: 0.32, event: 0.24, word: -0.34 };
  nouns.list.forEach((x, i) => {
    let sx = 0;
    let sy = 0;
    let sz = 0;
    let r = 0;
    for (const v of x.verses) {
      sx += st.pos[v * 3];
      sy += st.pos[v * 3 + 1];
      sz += st.pos[v * 3 + 2];
      r += Math.hypot(st.pos[v * 3], st.pos[v * 3 + 2]);
    }
    const c = Math.max(1, x.verses.length);
    sx /= c;
    sz /= c;
    // The mean of many verses falls toward the centre: keep it out at the
    // verses' own mean distance, in the direction of their mean.
    const d = Math.hypot(sx, sz);
    const want = r / c;
    if (d > 1e-6 && want > d) {
      sx *= want / d;
      sz *= want / d;
    }
    // A small fixed nudge so names that share their verses do not sit on one point.
    const h = Math.sin((i + 1) * 12.9898) * 43758.5453;
    const j = h - Math.floor(h);
    const k = Math.sin((i + 1) * 78.233) * 12345.678;
    const j2 = k - Math.floor(k);
    pos[i * 3] = sx + (j - 0.5) * 0.04;
    pos[i * 3 + 1] = sy / c + lift[x.kind] * (0.6 + 0.4 * Math.min(1, Math.log10(c + 1) / 3)) + (j2 - 0.5) * 0.04;
    pos[i * 3 + 2] = sz + (j2 - 0.5) * 0.04;
    size[i] = 3 + 3.2 * Math.log10(c + 1);
    const hex = parseInt(KIND_COLOR[x.kind].slice(1), 16);
    color[i * 3] = ((hex >> 16) & 255) / 255;
    color[i * 3 + 1] = ((hex >> 8) & 255) / 255;
    color[i * 3 + 2] = (hex & 255) / 255;
  });
  return { pos, size, color };
}

// ------------------------------------------------------------ connections

export interface Tie {
  noun: number;
  /** Verses the two share. */
  shared: number;
  /** Family word, if they are family ("father", "son or daughter"...). */
  family?: string;
}

/** Names that share verses with noun i (and family), strongest first, by kind. */
export function tiesOf(nouns: Nouns, i: number): Tie[] {
  const x = nouns.list[i];
  const count = new Map<number, number>();
  for (const v of x.verses) {
    for (let k = nouns.nounOff[v]; k < nouns.nounOff[v + 1]; k++) {
      const j = nouns.nounAt[k];
      if (j !== i) count.set(j, (count.get(j) ?? 0) + 1);
    }
  }
  const fam = new Map<number, string>();
  const f = x.family;
  if (f) {
    for (const j of f.father) fam.set(j, 'father');
    for (const j of f.mother) fam.set(j, 'mother');
    for (const j of f.partners) fam.set(j, 'married');
    for (const j of f.children) fam.set(j, 'child');
    for (const j of f.siblings) fam.set(j, 'brother or sister');
  }
  const ids = new Set([...count.keys(), ...fam.keys()]);
  const n = Math.max(1, x.verses.length);
  return [...ids]
    .map((j) => ({ noun: j, shared: count.get(j) ?? 0, family: fam.get(j) }))
    .sort((p, q) => {
      // Family first, then by the verses the two share, then by how much of
      // their own verses those are.
      if (!!p.family !== !!q.family) return p.family ? -1 : 1;
      const sp = p.shared / Math.sqrt(n * Math.max(1, nouns.list[p.noun].verses.length));
      const sq = q.shared / Math.sqrt(n * Math.max(1, nouns.list[q.noun].verses.length));
      return q.shared - p.shared || sq - sp || p.noun - q.noun;
    });
}

/** How much of their verses two names share, 0 to 1: a common word like "day"
 *  shares verses with everything, and says little. */
export function closeness(nouns: Nouns, i: number, t: Tie): number {
  return t.shared / Math.sqrt(Math.max(1, nouns.list[i].verses.length) * Math.max(1, nouns.list[t.noun].verses.length));
}

/** Verses two nouns share. */
export function sharedVerses(nouns: Nouns, i: number, j: number): number[] {
  const a = nouns.list[i].verses;
  const b = nouns.list[j].verses;
  const out: number[] = [];
  for (let p = 0, q = 0; p < a.length && q < b.length; ) {
    if (a[p] === b[q]) {
      out.push(a[p]);
      p++;
      q++;
    } else if (a[p] < b[q]) p++;
    else q++;
  }
  return out;
}

// ------------------------------------------------------------ paths

/** One step of a path: from node to node (verse v < n, or noun n + i), and how. */
export interface Step {
  from: number;
  to: number;
  how: 'named' | 'names' | 'linked' | 'family';
  family?: string;
}

const isLarge = (k: Kind) => k === 'theme' || k === 'word';

/**
 * The shortest chain from one thing to another through what the page knows:
 * a name to a verse that uses it, a verse to a verse it is linked to (links
 * readers voted up), a person to their family. Themes and nouns are large, so
 * going through one costs three steps: a chain prefers people, places and links.
 */
export function findPath(a: Atlas, nouns: Nouns, from: number, to: number): Step[] | null {
  const n = a.n;
  const total = n + nouns.list.length;
  const dist = new Int32Array(total).fill(-1);
  const prev = new Int32Array(total).fill(-1);
  const how = new Uint8Array(total);
  // Buckets by cost (0..3 per edge): a small Dial's queue.
  const buckets: number[][] = [[from]];
  dist[from] = 0;
  const relax = (u: number, w: number, cost: number, kind: number) => {
    const d = dist[u] + cost;
    if (dist[w] !== -1 && dist[w] <= d) return;
    dist[w] = d;
    prev[w] = u;
    how[w] = kind;
    (buckets[d] ??= []).push(w);
  };
  for (let d = 0; d < buckets.length; d++) {
    const b = buckets[d];
    if (!b) continue;
    for (let qi = 0; qi < b.length; qi++) {
      const u = b[qi];
      if (dist[u] !== d) continue;
      if (u === to) break;
      if (u < n) {
        for (let e = a.xOff[u]; e < a.xOff[u + 1]; e++) if (a.xVotes[e] > 0) relax(u, a.xDst[e], 1, 2);
        for (let k = a.xInOff[u]; k < a.xInOff[u + 1]; k++) {
          const e = a.xInEdge[k];
          if (a.xVotes[e] > 0) relax(u, a.xSrc[e], 1, 2);
        }
        for (let k = nouns.nounOff[u]; k < nouns.nounOff[u + 1]; k++) {
          const j = nouns.nounAt[k];
          relax(u, n + j, isLarge(nouns.list[j].kind) ? 3 : 1, 1);
        }
      } else {
        const x = nouns.list[u - n];
        const cost = isLarge(x.kind) ? 3 : 1;
        for (const v of x.verses) relax(u, v, cost, 0);
        const f = x.family;
        if (f) for (const j of [...f.father, ...f.mother, ...f.partners, ...f.children, ...f.siblings]) relax(u, n + j, 1, 3);
      }
    }
    if (dist[to] !== -1 && dist[to] <= d) break;
  }
  if (dist[to] === -1) return null;
  const steps: Step[] = [];
  for (let w = to; w !== from; w = prev[w]) {
    const u = prev[w];
    const k = how[w];
    const step: Step = { from: u, to: w, how: k === 0 ? 'named' : k === 1 ? 'names' : k === 2 ? 'linked' : 'family' };
    if (k === 3) {
      const f = nouns.list[u - n].family!;
      const j = w - n;
      step.family = f.father.includes(j) ? 'father' : f.mother.includes(j) ? 'mother' : f.partners.includes(j) ? 'married to' : f.children.includes(j) ? 'child' : 'brother or sister';
    }
    steps.push(step);
  }
  return steps.reverse();
}
