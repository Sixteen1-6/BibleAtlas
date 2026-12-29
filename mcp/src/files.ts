// The only place the server reads data. It stands in for the site's download
// function (web/src/data/fetch.ts), so the site's loaders work unchanged.
// Only the files listed in open.ts can be read, and nothing here goes online.
// The hosted server has hosted-files.ts in its place.

import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { openName } from './open';

let root = '';

export function setDataDir(dir: string): void {
  root = dir;
}

/** Reads "/data/<name>?..." from the data folder, answering as fetch does. */
export async function fetchRetry(url: string): Promise<Response> {
  return new Response(await readFile(join(root, openName(url))));
}

/** The lines of a text, one per verse. */
export async function readLines(url: string): Promise<string[]> {
  const ls = (await (await fetchRetry(url)).text()).split('\n');
  if (ls[ls.length - 1] === '') ls.pop();
  return ls;
}

/** Where files read a book or a shard at a time are kept once read. */
export function shelf<K, V>(): Map<K, V> {
  return new Map();
}

/** Whether a file is kept for good rather than on a shelf(). */
export const isHeld = (_name: string): boolean => true;
