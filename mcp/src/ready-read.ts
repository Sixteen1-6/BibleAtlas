// The finished search index as "make mcp" writes it (ready.ts), read back. The
// hosted server reads it too, from its own bundle.

import type { Extra } from '../../web/src/data/search';

export type Ready = Pick<Extra, 'index' | 'apart'>;

export interface Saved {
  build: string;
  words: string[];
  /** How many verses each word has. */
  counts: number[];
  /** Every word's verses one after another, as 32-bit numbers in base64. */
  verses: string;
  apart: string[];
}

/** The index, or null if it was made from other data. */
export function readIndex(file: string, build: string): Ready | null {
  const s = JSON.parse(file) as Saved;
  if (s.build !== build) return null;
  const all = new Uint32Array(Uint8Array.from(Buffer.from(s.verses, 'base64')).buffer);
  const index = new Map<string, Uint32Array>();
  let at = 0;
  s.words.forEach((w, i) => index.set(w, all.subarray(at, (at += s.counts[i]))));
  return { index, apart: new Set(s.apart) };
}
