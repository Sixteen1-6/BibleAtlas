// The index search reads, made once when the server is built.
//
// Indexing three whole Bibles takes seconds, which the first search would wait
// for. "make mcp" writes the finished index beside the server
// (dist/search-index.json, with the id of the data it was made from). Other
// data, or no such file, and the server makes the index itself.

import { readFile, writeFile } from 'node:fs/promises';
import type { Extra } from '../../web/src/data/search';

const FILE = new URL('search-index.json', import.meta.url);

interface Saved {
  build: string;
  words: string[];
  /** How many verses each word has. */
  counts: number[];
  /** Every word's verses one after another, as 32-bit numbers in base64. */
  verses: string;
  apart: string[];
}

export async function saveIndex(build: string, x: Extra): Promise<void> {
  const all = Uint32Array.from([...x.index.values()].flatMap((l) => [...l]));
  const saved: Saved = { build, words: [...x.index.keys()], counts: [...x.index.values()].map((l) => l.length), verses: Buffer.from(all.buffer).toString('base64'), apart: [...x.apart] };
  await writeFile(FILE, JSON.stringify(saved));
}

export async function savedIndex(build: string): Promise<Pick<Extra, 'index' | 'apart'> | null> {
  let s: Saved;
  try {
    s = JSON.parse(await readFile(FILE, 'utf8'));
  } catch {
    return null;
  }
  if (s.build !== build) return null;
  const all = new Uint32Array(Uint8Array.from(Buffer.from(s.verses, 'base64')).buffer);
  const index = new Map<string, Uint32Array>();
  let at = 0;
  s.words.forEach((w, i) => index.set(w, all.subarray(at, (at += s.counts[i]))));
  return { index, apart: new Set(s.apart) };
}
