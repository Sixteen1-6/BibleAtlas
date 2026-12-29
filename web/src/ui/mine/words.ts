// A verse cut into its lines, and its lines into words that can be hidden and
// everything between them (spaces and punctuation), which never is.

import { type ChapterText, LINE } from '../../data/text';

export interface Piece {
  text: string;
  /** Which word of the verse this is, or -1 for what lies between words. */
  word: number;
}
export interface Line {
  pieces: Piece[];
  indent: boolean;
  /** A psalm's title: shown, and never hidden. */
  title: boolean;
}
export interface Cut {
  lines: Line[];
  words: number;
}

/** A word with the marks inside it: "Lord’s", "burnt-offering", "144,000". */
const WORD = /[\p{L}\p{N}\p{M}]+(?:[’'-][\p{L}\p{N}\p{M}]+|,\d+)*/gu;

export function cut(t: ChapterText, verse: number): Cut {
  const text = t.verses[verse - 1][0];
  const at = t.lines?.[String(verse)] ?? [[0, 0]];
  let words = 0;
  const lines = at.map(([from, k], i): Line => {
    const s = text.slice(from, at[i + 1]?.[0] ?? text.length).trimEnd();
    const kind = k & 7;
    const title = kind === LINE.title;
    const pieces: Piece[] = [];
    let end = 0;
    for (const m of title ? [] : s.matchAll(WORD)) {
      if (m.index > end) pieces.push({ text: s.slice(end, m.index), word: -1 });
      pieces.push({ text: m[0], word: words++ });
      end = m.index + m[0].length;
    }
    if (end < s.length) pieces.push({ text: s.slice(end), word: -1 });
    return { pieces, indent: kind === LINE.indent || kind === LINE.refrain, title };
  });
  return { lines, words };
}

/** How many words each round hides: a few, half, most, then all. A short verse has fewer rounds. */
export function rounds(words: number): number[] {
  return [...new Set([0, ...[0.2, 0.5, 0.8].map((part) => Math.ceil(words * part)), words])];
}

/** What part of each verse's words the rounds hide when several verses are learned
 *  as one: fewer rounds, since every verse is said again with those before it. */
export const PASSAGE_ROUNDS = [0, 0.5, 1];

/** The order the verse's words are hidden in: scattered, and the same each
 *  time, so that every round keeps the last one's blanks and adds to them. */
export function hidingOrder(words: number, verse: number): number[] {
  const mix = (i: number) => {
    let h = Math.imul(i + 1, 0x9e3779b1) ^ Math.imul(verse + 1, 0x85ebca6b);
    h = Math.imul(h ^ (h >>> 15), 0xc2b2ae35);
    return (h ^ (h >>> 13)) >>> 0;
  };
  return Array.from({ length: words }, (_, i) => i).sort((x, y) => mix(x) - mix(y));
}
