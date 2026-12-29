// The index search reads, made once when the server is built.
//
// Indexing three whole Bibles takes seconds, which the first search would wait
// for. "make mcp" writes the finished index beside the server
// (dist/search-index.json, with the id of the data it was made from). Other
// data, or no such file, and the server makes the index itself.

import { readFile, writeFile } from 'node:fs/promises';
import type { Extra } from '../../web/src/data/search';
import { type Ready, type Saved, readIndex } from './ready-read';

const FILE = new URL('search-index.json', import.meta.url);

export async function saveIndex(build: string, x: Extra): Promise<void> {
  const all = Uint32Array.from([...x.index.values()].flatMap((l) => [...l]));
  const saved: Saved = { build, words: [...x.index.keys()], counts: [...x.index.values()].map((l) => l.length), verses: Buffer.from(all.buffer).toString('base64'), apart: [...x.apart] };
  await writeFile(FILE, JSON.stringify(saved));
}

export async function savedIndex(build: string): Promise<Ready | null> {
  try {
    return readIndex(await readFile(FILE, 'utf8'), build);
  } catch {
    return null;
  }
}
