// Opens the built data once, and reads references with the Rust engine.

import wasm from '../../web/src/engine/atlas.wasm';
import { type Atlas, DATA_BASE, chapterName, chapterRange, loadAtlas, locate, rangeLabel } from '../../web/src/data/atlas';
import { buildExtra, type Extra } from '../../web/src/data/search';
import { fetchRetry } from './files';

interface Engine {
  memory: WebAssembly.Memory;
  atlas_alloc(len: number): number;
  atlas_free(ptr: number, len: number): void;
  atlas_out_ptr(): number;
  atlas_load(ptr: number, len: number): number;
  atlas_parse_ref(ptr: number, len: number): number;
}

/** What the server needs of a Sources shelf card (web/src/data/shelf.ts, `Work`). */
export interface Work {
  title: string;
  by: string;
  license: string;
  citation: string;
  datasets: string[];
}

export interface Bible {
  a: Atlas;
  /** The BSB, one line per verse. */
  bsb: string[];
  works: Work[];
  engine: Engine;
  /** The KJV and ASV wording search also reads, indexed on the first search. */
  extra(): Promise<Extra>;
}

/** Something the caller can put right, said in plain words. */
export class Ask extends Error {}

async function lines(name: string): Promise<string[]> {
  const ls = (await (await fetchRetry(`${DATA_BASE}${name}`)).text()).split('\n');
  if (ls[ls.length - 1] === '') ls.pop();
  return ls;
}

function withBytes<T>(x: Engine, bytes: Uint8Array, f: (ptr: number, len: number) => T): T {
  const ptr = x.atlas_alloc(bytes.length);
  new Uint8Array(x.memory.buffer, ptr, bytes.length).set(bytes);
  try {
    return f(ptr, bytes.length);
  } finally {
    x.atlas_free(ptr, bytes.length);
  }
}

export async function openBible(): Promise<Bible> {
  const [a, bsb, shelf, bin] = await Promise.all([
    loadAtlas(),
    lines('bsb.txt'),
    fetchRetry(`${DATA_BASE}shelf.json`).then((r) => r.json() as Promise<{ works: Work[] }>),
    fetchRetry(`${DATA_BASE}atlas.bin`).then((r) => r.arrayBuffer()),
  ]);
  const { instance } = await WebAssembly.instantiate(wasm, {});
  const engine = instance.exports as unknown as Engine;
  const n = withBytes(engine, new Uint8Array(bin), (p, l) => engine.atlas_load(p, l));
  if (n !== a.n || bsb.length !== a.n) throw new Error(`the data does not fit together: ${n} verses in the engine, ${a.n} in atlas.bin, ${bsb.length} in bsb.txt`);
  let extra: Promise<Extra> | null = null;
  return {
    a,
    bsb,
    works: shelf.works,
    engine,
    extra: () => (extra ??= Promise.all([lines('search/kjv.txt'), lines('search/asv.txt')]).then((t) => buildExtra(['KJV', 'ASV'], t, bsb))),
  };
}

// ---------------------------------------------------------------- references

/** First and last verse, both included. */
export type Range = [number, number];

function parseOne(b: Bible, text: string): Range | null {
  const x = b.engine;
  if (withBytes(x, new TextEncoder().encode(text), (p, l) => x.atlas_parse_ref(p, l)) !== 2) return null;
  const out = new Uint32Array(x.memory.buffer, x.atlas_out_ptr(), 2);
  return [out[0], out[1]];
}

/** Reads one or more references: "John 3:16", "Psalm 23", "Matthew 5:3-12",
 *  and lists such as "John 3:16, 18; 4:1; Romans 8:28". The engine reads only
 *  the first of a list, so the list is taken apart here. */
export function parseRefs(b: Bible, text: string): Range[] {
  const out: Range[] = [];
  let sep = ';';
  for (const piece of text.split(/([,;])/)) {
    if (piece === ',' || piece === ';') {
      sep = piece;
      continue;
    }
    let part = piece.trim();
    if (!part) continue;
    const prev = out[out.length - 1];
    if (prev && !/\p{L}/u.test(part)) {
      // Numbers alone go on from the reference before.
      const at = locate(b.a, prev[1]);
      const [first, end] = chapterRange(b.a, at.book, at.chapter);
      const wholeChapter = prev[1] === end - 1 && prev[0] <= first;
      const verse = sep === ',' && !/[:.]/.test(part) && !wholeChapter;
      part = `${b.a.books[at.book].name} ${verse ? `${at.chapter}:` : ''}${part}`;
    }
    const r = parseOne(b, part);
    if (!r) throw new Ask(`"${part}" is not a reference I can find in the Bible. Write it like "John 3:16", "Psalm 23" or "Matthew 5:3-12".`);
    out.push(r);
  }
  if (!out.length) throw new Ask('Give a reference, like "John 3:16".');
  return out;
}

/** A part of the Bible to stay within: a reference, or a testament. */
export function parseWithin(b: Bible, text: string): Range[] {
  const nt = b.a.books.find((k) => k.testament === 'NT')!.start;
  const t = text.trim().toLowerCase();
  if (/^(ot|(the )?old testament)$/.test(t)) return [[0, nt - 1]];
  if (/^(nt|(the )?new testament)$/.test(t)) return [[nt, b.a.n - 1]];
  return parseRefs(b, text);
}

/** "John 3:16-18", "Psalm 23", "Jude". */
export function rangeName(a: Atlas, [from, to]: Range): string {
  const s = locate(a, from);
  const e = locate(a, to);
  if (s.book === e.book && s.verse === 1 && to === chapterRange(a, e.book, e.chapter)[1] - 1) {
    const k = a.books[s.book];
    if (s.chapter === 1 && e.chapter === k.chapters.length) return k.name;
    return s.chapter === e.chapter ? `${chapterName(k)} ${s.chapter}` : `${k.name} ${s.chapter}–${e.chapter}`;
  }
  return rangeLabel(a, from, to - from + 1);
}

/** The atlas with its word lists cut down to some verses, so a search inside
 *  one book ranks and counts only that book. */
export function narrow(a: Atlas, extra: Extra, ranges: Range[]): { a: Atlas; extra: Extra } {
  const inside = (v: number) => ranges.some(([f, t]) => v >= f && v <= t);
  const eOff = new Uint32Array(a.eOff.length);
  const eVerse = new Uint32Array(a.eVerse.length);
  let n = 0;
  for (let w = 0; w + 1 < a.eOff.length; w++) {
    for (let p = a.eOff[w]; p < a.eOff[w + 1]; p++) if (inside(a.eVerse[p])) eVerse[n++] = a.eVerse[p];
    eOff[w + 1] = n;
  }
  const index = new Map<string, Uint32Array>();
  for (const [w, vs] of extra.index) index.set(w, vs.filter(inside));
  return { a: { ...a, eOff, eVerse: eVerse.subarray(0, n) }, extra: { ...extra, index } };
}
