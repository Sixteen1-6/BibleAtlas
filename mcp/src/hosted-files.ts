// The hosted server's data, in place of files.ts and ready.ts. build.mjs swaps
// them, so everything else is the same code on Cloudflare as on a computer.
//
// The files most answers need are packed into the server ("held"), and are read
// while it starts. The rest, a chapter or a shard at a time, are static files
// beside it that only the server can open (wrangler.jsonc, run_worker_first).
//
// Two rules of Cloudflare's shape this:
// - A server has 128 MB of memory and may live for days, and the whole text
//   word by word would not fit. So a file that is not held is kept only for
//   the call that read it.
// - A call must never wait for a download another call began: if that call is
//   cut off, the wait never ends. Keeping such files per call settles that too.

import { AsyncLocalStorage } from 'node:async_hooks';
import { env } from 'cloudflare:workers';
import { files } from 'atlas:held';
import { openName } from './open';
import { type Ready, readIndex } from './ready-read';

export const isHeld = (name: string): boolean => name in files;

/** A held file's bytes, taken out of the bundle: every one is read once and
 *  then kept as what was made of it, so its bytes need not stay in memory. */
function take(name: string): ArrayBuffer {
  if (files[name].detached) throw new Error(`${name} was read twice`);
  return files[name].transfer();
}

const decode = (bytes: ArrayBuffer | Uint8Array) => new TextDecoder().decode(bytes);

/** What build.mjs makes for the server itself: Strong's dictionaries and the footnotes. */
export const ownFile = (name: string): unknown => JSON.parse(decode(take(`${name}.json`)));

/** Reads "/data/<name>?...", answering as fetch does. */
export async function fetchRetry(url: string): Promise<Response> {
  const name = openName(url);
  if (isHeld(name)) {
    // The loaders use only these four.
    return { ok: true, text: async () => decode(take(name)), json: async () => JSON.parse(decode(take(name))), arrayBuffer: async () => take(name) } as Response;
  }
  const r = await env.ASSETS.fetch(`https://assets.local/${name}`);
  if (!r.ok) throw new Error(`${name}: HTTP ${r.status}`);
  return r;
}

/** The lines of a text, one per verse. Each is made on its own: a whole Bible
 *  with one curly quote in it takes twice the memory. */
export async function readLines(url: string): Promise<string[]> {
  const bytes = new Uint8Array(take(openName(url)));
  const out: string[] = [];
  for (let at = 0; at < bytes.length; ) {
    const end = bytes.indexOf(10, at);
    const to = end < 0 ? bytes.length : end;
    out.push(decode(bytes.subarray(at, to)));
    at = to + 1;
  }
  return out;
}

const calls = new AsyncLocalStorage<Map<object, Map<unknown, unknown>>>();

/** Runs one request with shelves of its own. */
export const oneCall = <T>(f: () => T): T => calls.run(new Map(), f);

/** A Map that is empty at the start of every request. */
class Shelf<K, V> extends Map<K, V> {
  private mine(): Map<K, V> {
    const all = calls.getStore();
    if (!all) throw new Error('a file that is not held was read outside a request');
    let m = all.get(this) as Map<K, V> | undefined;
    if (!m) all.set(this, (m = new Map()));
    return m;
  }
  override get(k: K): V | undefined {
    return this.mine().get(k);
  }
  override has(k: K): boolean {
    return this.mine().has(k);
  }
  override set(k: K, v: V): this {
    this.mine().set(k, v);
    return this;
  }
  override delete(k: K): boolean {
    return this.mine().delete(k);
  }
}

export function shelf<K, V>(): Map<K, V> {
  return new Shelf();
}

export async function savedIndex(build: string): Promise<Ready | null> {
  const ready = readIndex(decode(take('search-index.json')), build);
  if (!ready) throw new Error('the search index was made from other data');
  return ready;
}
