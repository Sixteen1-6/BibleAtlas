// The only place the server reads data. It stands in for the site's download
// function (web/src/data/fetch.ts), so the site's loaders work unchanged.
//
// Only the files listed here can be read: the open texts, links, words, themes,
// people, places and passages told or quoted twice. Everything else in the build (commentary, study notes, dictionaries,
// Ask the Bible's answers) is refused, and so is any address outside the data folder.
// The ESV and the NET are not in the build at all, and nothing here goes online.

import { readFile } from 'node:fs/promises';
import { join } from 'node:path';

const OPEN = [
  /^(meta|lemmas|words|themes|shelf|tours)\.json$/,
  /^(atlas|start|roots|english)\.bin$/,
  /^bsb\.txt$/,
  /^search\/(kjv|asv)\.txt$/,
  /^text\/[1-3]?[A-Za-z]+\/\d+\.json$/,
  /^(text|naves|extras\/parallels|extras\/peshitta)\/[1-3]?[A-Za-z]+\.json$/,
  // Nave's index of subjects, which the site's build keeps beside Ask's files.
  /^ask\/(index|topics\/\d+)\.json$/,
  /^(lex|forms)\/\d+\.json$/,
  /^extras\/(people|journeys|parallels|quotes|readings|prophecies|real-map|peshitta)\.json$/,
  /^extras\/(quotes|readings|prophecies)\/notes\.json$/,
  /^extras\/real-map\/(places|people|events)\.json$/,
];

let root = '';

export function setDataDir(dir: string): void {
  root = dir;
}

export function isOpen(name: string): boolean {
  return OPEN.some((r) => r.test(name));
}

/** Reads "/data/<name>?..." from the data folder, answering as fetch does. */
export async function fetchRetry(url: string): Promise<Response> {
  const name = url.replace(/^\/data\//, '').replace(/\?.*$/, '');
  if (!isOpen(name)) throw new Error(`${name} is not one of the open files this server reads`);
  return new Response(await readFile(join(root, name)));
}
