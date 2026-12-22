// Loads the build output and exposes it as typed-array views.
//
// The build's atlas.bin comes to the page in three parts, each fetched when it
// is needed: start.bin (verses and links, for the first screen), roots.bin
// (where every Hebrew and Greek root stands, for word studies and themes) and
// english.bin (where every English word stands, for search). Each is packed to
// compress well (crates/atlas-cli/src/packed.rs); unpacked, it is an `.atlas`
// container (crates/atlas-core/src/container.rs) whose sections are 8-byte
// aligned, so each becomes a typed array view with no parsing.

import type { Relation } from './forms';
import { fetchRetry } from './fetch';

export interface BookMeta {
  osis: string;
  step: string;
  name: string;
  testament: 'OT' | 'NT';
  genre: string;
  start: number;
  chapters: number[];
}

export interface SourceMeta {
  id: string;
  title: string;
  provides: string;
  license: string;
  attribution: string;
  homepage: string;
  repo: string;
  commit: string;
  note?: string | null;
}

export interface SourceFile {
  path: string;
  sha256: string;
  bytes: number;
}

/** files.json: the checksums of the build's own files and of its sources'
 * files (by source id), which only the Sources shelf and Deep show. */
export interface FileList {
  files: Record<string, { bytes: number; sha256: string }>;
  sources: Record<string, SourceFile[]>;
}

export interface Meta {
  format: number;
  buildId: string;
  counts: Record<string, number>;
  unmapped: Record<string, number>;
  pagerank: { damping: number; iterations: number };
  lexShard: number;
  flags: { aramaic: number; otherEditionsOnly: number; variant: number; significant: number };
  books: BookMeta[];
  sources: SourceMeta[];
  sections: { name: string; type: string; count: number }[];
  /** Theme groups in display order (older builds have none). */
  themeGroups?: { id: string; name: string }[];
  /** Theme ids for the Themes panel's first screen, all shown at Simple. */
  themeFeatured?: string[];
  themeLinks?: ThemeLinkRule;
  themeNear?: ThemeNearRule;
}

export interface Lemmas {
  key: string[];
  word: string[];
  translit: string[];
  gloss: string[];
  /** One character per root: H (Hebrew), A (Aramaic), G (Greek). */
  lang: string;
  count: number[];
  /** Roots whose script does not show their language, by root index (from
   * config/aramaic.json): A, H or AH (Aramaic, Hebrew, Aramaic or Hebrew) for
   * a word kept in that language, as ταλιθα in Greek letters; GA, GH or GAH
   * for a Greek word taken from it, as ἀμήν. */
  origin?: Record<string, string>;
}

export interface Theme {
  id: string;
  name: string;
  blurb: string;
  /** Root indices whose verses make up the theme. */
  roots: number[];
  /** A meta.themeGroups id. */
  group?: string;
  /** 'study': a broad word that shows only at Study and Deep. */
  level?: 'simple' | 'study';
  /** 2 or 3 verses the blurb speaks of, all lit by the theme. */
  keyVerses?: number[];
  /** Themes often linked with this one: [theme index, links, lift], strongest
   *  first (see meta.themeNear). May include Study themes. */
  near?: [number, number, number][];
  /** Roots of senses deliberately left out ("seed: semen"). A theme is never
   *  offered through links on a verse that holds one. */
  left?: number[];
  /** A verse holding any of these roots is not in the theme (Seven and Forty
   *  leave out a digit inside a larger count). */
  skipWith?: number[];
  /** Related words, from the reviewed list in config/theme-related.json:
   *  [root, relation, theme root], the relation being the theme root's tie to
   *  the related root as forms.ts names it ('c': the theme's word comes from
   *  it). A separate reason on a verse's card, never one of the theme's verses. */
  related?: [number, Relation, number][];
  /** A related root that counts only in some verses: [root, the words its
   *  BSB English must be one of (none: any), the verses where it counts]. */
  relatedOnly?: [number, string[], number[]][];
  /** Related roots shown by their gloss, where the alignment gives the wrong English. */
  relatedGloss?: number[];
}

/** meta.themeLinks: the rule for themes reached through a verse's links. */
export interface ThemeLinkRule {
  /** Fewest votes a link needs. */
  votes: number;
  /** How many of the verse's strongest links are read. */
  top: number;
  /** Linked verses that must carry a theme... */
  carriers: number;
  /** ...unless one link has this many votes. */
  soloVotes: number;
  /** Themes lighting more verses than this are never offered. */
  maxThemeSize: number;
}

/** meta.themeNear: the rule behind each theme's `near` list. */
export interface ThemeNearRule {
  votes: number;
  minLinks: number;
  minLift: number;
  max: number;
  /** Distinct verse pairs joined by a link with `votes` or more. */
  pairs: number;
}

export interface Atlas {
  meta: Meta;
  books: BookMeta[];
  /** Verse count. */
  n: number;
  /** First chapter index of each book (len books + 1). */
  bookChapterStart: Uint32Array;
  /** First verse index of each chapter (len chapters + 1). */
  chapterStart: Uint32Array;
  verseBook: Uint8Array;
  /** PageRank normalized so the top verse is 1. */
  rank: Float32Array;
  degree: Uint32Array;
  xOff: Uint32Array;
  xDst: Uint32Array;
  xSpan: Uint16Array;
  xVotes: Int16Array;
  /** Source verse of each edge (derived). */
  xSrc: Uint32Array;
  /** Incoming edges per verse (derived CSR): xInEdge[xInOff[v]..xInOff[v+1]]. */
  xInOff: Uint32Array;
  xInEdge: Uint32Array;
  bookFlow: Uint32Array;
  /** Where each root stands. Empty until needRoots() has resolved. */
  lOff: Uint32Array;
  lVerse: Uint32Array;
  lPos: Uint16Array;
  /** Where each of englishWords stands. All three empty until needEnglish() has resolved. */
  eOff: Uint32Array;
  eVerse: Uint32Array;
  lemmas: Lemmas;
  englishWords: string[];
  themes: Theme[];
  /** Appended to data URLs so a new build is never served from a stale cache. */
  version: string;
}

const CTORS = {
  u8: Uint8Array,
  u16: Uint16Array,
  u32: Uint32Array,
  i16: Int16Array,
  f32: Float32Array,
  i32: Int32Array,
} as const;
type DT = keyof typeof CTORS;
const DT_BY_CODE: DT[] = ['u8', 'u16', 'u32', 'i16', 'f32', 'i32'];

export function readContainer(buf: ArrayBuffer): Map<string, ArrayBufferView> {
  const dv = new DataView(buf);
  const magic = String.fromCharCode(dv.getUint8(0), dv.getUint8(1), dv.getUint8(2), dv.getUint8(3));
  if (magic !== 'ATLS') throw new Error('atlas.bin is not an atlas container');
  if (dv.getUint32(4, true) !== 1) throw new Error(`unsupported atlas.bin version ${dv.getUint32(4, true)}`);
  const n = dv.getUint32(8, true);
  const out = new Map<string, ArrayBufferView>();
  for (let i = 0; i < n; i++) {
    const at = 16 + i * 32;
    let name = '';
    for (let j = 0; j < 16; j++) {
      const c = dv.getUint8(at + j);
      if (!c) break;
      name += String.fromCharCode(c);
    }
    const dt = DT_BY_CODE[dv.getUint32(at + 16, true)];
    const count = dv.getUint32(at + 20, true);
    const offset = dv.getUint32(at + 24, true);
    out.set(name, new CTORS[dt](buf, offset, count));
  }
  return out;
}

async function getJson<T>(url: string): Promise<T> {
  const r = await fetchRetry(url);
  if (!r.ok) throw new Error(`${url}: HTTP ${r.status}`);
  return r.json() as Promise<T>;
}

export const DATA_BASE = `${import.meta.env.BASE_URL}data/`;

/** The plain container a packed part stands for (crates/atlas-cli/src/packed.rs). */
export function unpack(part: ArrayBuffer): ArrayBuffer {
  const p = new Uint8Array(part);
  if (String.fromCharCode(p[0], p[1], p[2], p[3]) !== 'ATLP') throw new Error('not a packed part of the atlas');
  const out = part.slice(0);
  const dv = new DataView(out);
  dv.setUint8(3, 83); // 'ATLS'
  const n = dv.getUint32(8, true);
  for (let i = 0; i < n; i++) {
    const at = 16 + i * 32;
    const size = CTORS[DT_BY_CODE[dv.getUint32(at + 16, true)]].BYTES_PER_ELEMENT;
    const count = dv.getUint32(at + 20, true);
    const offset = dv.getUint32(at + 24, true);
    const rising = dv.getUint32(at + 28, true) === 2;
    dv.setUint32(at + 28, 0, true);
    // The first byte of every number comes first, then every second byte, and so on.
    const [b0, b1, b2, b3] = [0, 1, 2, 3].map((k) => offset + k * count);
    if (size === 2) {
      const to = new Uint16Array(out, offset, count);
      for (let j = 0; j < count; j++) to[j] = p[b0 + j] | (p[b1 + j] << 8);
    } else if (size === 4) {
      const to = new Uint32Array(out, offset, count);
      let last = 0;
      for (let j = 0; j < count; j++) {
        const x = p[b0 + j] | (p[b1 + j] << 8) | (p[b2 + j] << 16) | (p[b3 + j] << 24);
        // A rising list holds each number's difference from the one before.
        to[j] = last = rising ? (last + x) | 0 : x;
      }
    }
  }
  return out;
}

/** A packed part's sections by name. */
async function loadPart(name: string, version: string): Promise<<T extends ArrayBufferView>(section: string) => T> {
  const r = await fetchRetry(`${DATA_BASE}${name}?${version}`);
  if (!r.ok) throw new Error(`${name}: HTTP ${r.status}`);
  const s = readContainer(unpack(await r.arrayBuffer()));
  return <T extends ArrayBufferView>(section: string) => {
    const a = s.get(section);
    if (!a) throw new Error(`${name} has no section ${section}`);
    return a as T;
  };
}

/** Runs `load` once per atlas, and again only after a failure. */
function once(load: (a: Atlas) => Promise<void>): (a: Atlas) => Promise<void> {
  const going = new WeakMap<Atlas, Promise<void>>();
  return (a) => {
    let p = going.get(a);
    if (!p) {
      p = load(a);
      going.set(a, p);
      p.catch(() => going.delete(a));
    }
    return p;
  };
}

/** Fills in lOff, lVerse and lPos: await it before reading them. */
export const needRoots = once(async (a) => {
  const get = await loadPart('roots.bin', a.version);
  Object.assign(a, { lOff: get('l_off'), lVerse: get('l_verse'), lPos: get('l_pos') });
});

/** Fills in englishWords, eOff and eVerse: await it before reading them. */
export const needEnglish = once(async (a) => {
  const [get, englishWords] = await Promise.all([loadPart('english.bin', a.version), getJson<string[]>(`${DATA_BASE}words.json?${a.version}`)]);
  Object.assign(a, { englishWords, eOff: get('e_off'), eVerse: get('e_verse') });
});

const lists = new WeakMap<Atlas, Promise<FileList>>();

/** The build's checksums, fetched the first time something shows one. */
export function loadFiles(a: Atlas): Promise<FileList> {
  let p = lists.get(a);
  if (!p) {
    p = getJson<FileList>(`${DATA_BASE}files.json?${a.version}`);
    lists.set(a, p);
    p.catch(() => lists.delete(a));
  }
  return p;
}

/** The page asks for meta.json before its script has arrived (vite.config.ts,
 * earlyLoads). Used once; if it failed, it is asked for again here. */
async function loadMeta(): Promise<Meta> {
  const early = (globalThis as { atlasMeta?: Promise<Meta | null> }).atlasMeta;
  delete (globalThis as { atlasMeta?: unknown }).atlasMeta;
  return (await early?.catch(() => null)) ?? getJson<Meta>(`${DATA_BASE}meta.json?t=${Date.now()}`);
}

/** The atlas, whole; or, for a page that opens before it needs everything,
 * without the parts turned off here, which needRoots() and needEnglish() bring. */
export async function loadAtlas(onProgress?: (msg: string) => void, { roots = true, english = true } = {}): Promise<Atlas> {
  onProgress?.('Reading the build manifest');
  const meta = await loadMeta();
  const v = `v=${meta.buildId}`;
  onProgress?.('Loading 344,000 cross-references');
  const [get, lemmas, themes] = await Promise.all([
    loadPart('start.bin', v),
    getJson<Lemmas>(`${DATA_BASE}lemmas.json?${v}`),
    getJson<Theme[]>(`${DATA_BASE}themes.json?${v}`),
  ]);
  const xOff = get<Uint32Array>('x_off');
  const n = xOff.length - 1;
  const xSrc = new Uint32Array(xOff[n]);
  for (let vtx = 0; vtx < n; vtx++) xSrc.fill(vtx, xOff[vtx], xOff[vtx + 1]);
  // Reverse index so a verse also lists the passages that point at it.
  const xDst = get<Uint32Array>('x_dst');
  const xInOff = new Uint32Array(n + 1);
  for (let e = 0; e < xDst.length; e++) xInOff[xDst[e] + 1]++;
  for (let i = 0; i < n; i++) xInOff[i + 1] += xInOff[i];
  const cursor = xInOff.slice(0, n);
  const xInEdge = new Uint32Array(xDst.length);
  for (let e = 0; e < xDst.length; e++) xInEdge[cursor[xDst[e]]++] = e;
  const a: Atlas = {
    xInOff,
    xInEdge,
    meta,
    books: meta.books,
    n,
    bookChapterStart: get('vz_bchap'),
    chapterStart: get('vz_chap'),
    verseBook: get('v_book'),
    rank: get('v_rank'),
    degree: get('v_degree'),
    xOff,
    xDst: get('x_dst'),
    xSpan: get('x_span'),
    xVotes: get('x_votes'),
    xSrc,
    bookFlow: get('b_flow'),
    // All zeros: until needRoots() resolves, every root stands nowhere.
    lOff: new Uint32Array(lemmas.key.length + 1),
    lVerse: new Uint32Array(0),
    lPos: new Uint16Array(0),
    eOff: new Uint32Array(1),
    eVerse: new Uint32Array(0),
    lemmas,
    englishWords: [],
    themes,
    version: v,
  };
  await Promise.all([roots && needRoots(a), english && needEnglish(a)]);
  return a;
}

// ---------------------------------------------------------------- references

export interface Loc {
  book: number;
  chapter: number;
  verse: number;
}

/** Largest i with arr[i] <= x. */
function floorIndex(arr: Uint32Array, x: number): number {
  let lo = 0;
  let hi = arr.length - 1;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (arr[mid] <= x) lo = mid;
    else hi = mid - 1;
  }
  return lo;
}

export function locate(a: Atlas, v: number): Loc {
  const c = floorIndex(a.chapterStart, v);
  const b = a.verseBook[v];
  return { book: b, chapter: c - a.bookChapterStart[b] + 1, verse: v - a.chapterStart[c] + 1 };
}

export function verseIndex(a: Atlas, book: number, chapter: number, verse: number): number {
  const c = a.bookChapterStart[book] + chapter - 1;
  return a.chapterStart[c] + verse - 1;
}

export function chapterRange(a: Atlas, book: number, chapter: number): [number, number] {
  const c = a.bookChapterStart[book] + chapter - 1;
  return [a.chapterStart[c], a.chapterStart[c + 1]];
}

/** A book's name before a chapter number: "Psalm 23", not "Psalms 23". */
export function chapterName(b: BookMeta): string {
  return b.osis === 'Ps' ? 'Psalm' : b.name;
}

/** How many passages a verse is linked to: a two-way link counts once, and links
 * readers voted down (zero or fewer net votes) are left out. */
export function linkCount(a: Atlas, v: number): number {
  const seen = new Set<number>();
  for (let e = a.xOff[v]; e < a.xOff[v + 1]; e++) if (a.xVotes[e] > 0) seen.add(a.xDst[e]);
  for (let i = a.xInOff[v]; i < a.xInOff[v + 1]; i++) {
    const e = a.xInEdge[i];
    if (a.xVotes[e] > 0) seen.add(a.xSrc[e]);
  }
  return seen.size;
}

export function label(a: Atlas, v: number, short = false): string {
  const l = locate(a, v);
  const b = a.books[l.book];
  return `${short ? shortName(b) : chapterName(b)} ${l.chapter}:${l.verse}`;
}

export function rangeLabel(a: Atlas, v: number, span: number): string {
  if (span <= 1) return label(a, v);
  const s = locate(a, v);
  const e = locate(a, v + span - 1);
  const b = a.books[s.book];
  if (s.book !== e.book) return `${label(a, v)} – ${label(a, v + span - 1)}`;
  if (s.chapter !== e.chapter) return `${chapterName(b)} ${s.chapter}:${s.verse}–${e.chapter}:${e.verse}`;
  return `${chapterName(b)} ${s.chapter}:${s.verse}–${e.verse}`;
}

export function shortName(b: BookMeta): string {
  return b.osis.replace(/^(\d)/, '$1 ');
}

/** True if a cross-reference joins two verses, in either direction. Links
 * readers voted down (zero or fewer net votes) are left out, as they are on
 * the map and in Connections. */
export function linked(a: Atlas, u: number, v: number): boolean {
  for (let e = a.xOff[u]; e < a.xOff[u + 1]; e++) if (a.xDst[e] === v && a.xVotes[e] > 0) return true;
  for (let e = a.xOff[v]; e < a.xOff[v + 1]; e++) if (a.xDst[e] === u && a.xVotes[e] > 0) return true;
  return false;
}

/** Iterate the edges leaving verse v (strongest first). */
export function edgesFrom(a: Atlas, v: number): [number, number] {
  return [a.xOff[v], a.xOff[v + 1]];
}

/** All verses that contain a root, in canonical order (deduplicated). */
export function versesWithRoot(a: Atlas, root: number): Uint32Array {
  const s = a.lOff[root];
  const e = a.lOff[root + 1];
  const out: number[] = [];
  for (let i = s; i < e; i++) {
    const v = a.lVerse[i];
    if (out[out.length - 1] !== v) out.push(v);
  }
  return Uint32Array.from(out);
}

export const LANG_NAME: Record<string, string> = { H: 'Hebrew', A: 'Aramaic', G: 'Greek' };

const ORIGIN_NAME: Record<string, string> = { A: 'Aramaic', H: 'Hebrew', AH: 'Aramaic or Hebrew' };

/** A root's language in words: "Greek", "Hebrew", "Aramaic, written in Greek
 * letters" (ταλιθα), "Greek, from Hebrew" (ἀμήν). */
export function langName(L: Lemmas, root: number): string {
  const o = L.origin?.[root];
  const from = o && ORIGIN_NAME[o.replace(/^G/, '')];
  if (!o || !from) return LANG_NAME[L.lang[root]];
  if (o.startsWith('G')) return `Greek, from ${from}`;
  return L.lang[root] === 'G' ? `${from}, written in Greek letters` : from;
}
