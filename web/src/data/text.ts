// The text, a chapter at a time, loaded on first use and kept in memory.

import type { VerseAlign } from './align';
import { type Atlas, DATA_BASE, locate } from './atlas';
import { fetchRetry } from './fetch';

/** [surface, transliteration, contextual English, root index (-1 if none), grammar code, flags, note?] */
export type WordRow = [string, string, string, number, string, number, WordNote?];
export interface WordNote {
  /** Source word-type code, e.g. "N(k)O" or "Q(K)". */
  k: string;
  /** Greek editions containing the word. */
  e?: string;
  /** Manuscript / reading notes. */
  v?: string;
}
/** [BSB English, original-language words, which English words came from which original word] */
export type VerseRow = [string, WordRow[], VerseAlign?];
export interface ChapterText {
  book: string;
  chapter: number;
  verses: VerseRow[];
  /** The BSB's poetry lines, by verse number: [start, kind] for each line,
   * the start counted in the verse's BSB text (poetry_lines.rs). */
  lines?: Record<string, [number, number][]>;
}

/** A poetry line's kind (the low three bits; 8 marks a stanza gap before it). */
export const LINE = { line: 1, indent: 2, refrain: 3, prose: 4, title: 5, gap: 8 } as const;

export const FLAG = { aramaic: 1, otherEditions: 2, variant: 4, significant: 8 } as const;

const cache = new Map<string, Promise<ChapterText>>();

/** One chapter (numbered from 1). */
export function loadChapter(a: Atlas, book: number, chapter: number): Promise<ChapterText> {
  const file = `text/${a.books[book].osis}/${chapter}.json`;
  let p = cache.get(file);
  if (!p) {
    p = fetchRetry(`${DATA_BASE}${file}?${a.version}`).then((r) => {
      if (!r.ok) throw new Error(`${file}: HTTP ${r.status}`);
      return r.json() as Promise<ChapterText>;
    });
    p.catch(() => cache.delete(file));
    cache.set(file, p);
  }
  return p;
}

/** Whether a verse's chapter is loaded or on its way. */
export function isVerseLoaded(a: Atlas, v: number): boolean {
  const l = locate(a, v);
  return cache.has(`text/${a.books[l.book].osis}/${l.chapter}.json`);
}

export async function getVerse(a: Atlas, v: number): Promise<VerseRow> {
  const l = locate(a, v);
  return (await loadChapter(a, l.book, l.chapter)).verses[l.verse - 1];
}

export async function getVerses(a: Atlas, vs: ArrayLike<number>): Promise<VerseRow[]> {
  return Promise.all(Array.from(vs, (v) => getVerse(a, v)));
}

/** Root indices used in a verse's base text (not words found only in other editions). */
export function rootsOf(row: VerseRow): Set<number> {
  const s = new Set<number>();
  for (const w of row[1]) if (w[3] >= 0 && !(w[5] & FLAG.otherEditions)) s.add(w[3]);
  return s;
}
