// Whose work each answer comes from. The credits, licenses and pinned commits
// are read from the build (meta.json and shelf.json), never written here.

import type { Bible } from './atlas';

/** Every dataset the tools draw on, by its sources.json id. */
export const DATASETS = [
  'bsb',
  'bsb-usfm',
  'openbible-xref',
  'tahot',
  'tagnt',
  'strongs',
  'tbesh',
  'tbesg',
  'clear-align',
  'theographic',
  'openbible-geo',
  'naves',
  'dsc-peshitta',
  'kjv',
  'asv',
] as const;
export type Dataset = (typeof DATASETS)[number];

/** Open licenses: public domain, CC BY and CC BY-SA, never with NC or ND terms. */
const OPEN = /^(public domain|CC BY(-SA)?)\b/i;
const CLOSED = /\bN[CD]\b|non-?commercial|no.?deriv/i;

export interface Source {
  title: string;
  by: string;
  license: string;
  citation: string;
  attribution: string;
  url: string;
  copy: string;
}

export type Sources = Record<Dataset, Source>;

/** The credit for each dataset. Fails if one is missing or is not open, so the
 *  server never starts on data it should not give out. */
export function readSources(b: Bible): Sources {
  const out = {} as Sources;
  for (const id of DATASETS) {
    const s = b.a.meta.sources.find((x) => x.id === id);
    const w = b.works.find((x) => x.datasets.includes(id));
    if (!s || !w) throw new Error(`the data has no credit for "${id}"`);
    if (!OPEN.test(s.license) || CLOSED.test(s.license)) throw new Error(`"${id}" is not open data (${s.license})`);
    // Nave's name is on the book; the open license is the table's maker's.
    const by = id === 'naves' ? `${w.by}; table by Brady Stephenson` : w.by;
    out[id] = { title: w.title, by, license: s.license, citation: w.citation, attribution: s.attribution, url: s.homepage, copy: `${s.repo} at commit ${s.commit}` };
  }
  return out;
}

/** Where the project's own lists are kept. */
const ATLAS = 'https://github.com/Sixteen1-6/BibleAtlas';

/** The lines that close every answer. `own` names a list this project made. */
export function credit(s: Sources, used: Partial<Record<Dataset, string>>, own?: string): string {
  // Two files of one work (the BSB's text and its footnotes) are one line.
  const rows = new Map<string, string[]>();
  for (const id of Object.keys(used) as Dataset[]) {
    const work = `${s[id].title}, ${s[id].by}. License: ${s[id].license}. ${s[id].url}`;
    rows.set(work, [...(rows.get(work) ?? []), used[id]!]);
  }
  return ['Sources:', ...(own ? [`- ${own}. ${ATLAS}`] : []), ...[...rows].map(([work, what]) => `- ${what.join('; ')}: ${work}`)].join('\n');
}
