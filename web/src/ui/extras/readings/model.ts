// The data behind Two readings, as crates/atlas-cli/src/extra_readings.rs writes it.

import type { Atlas } from '../../../data/atlas';
import { loadJson } from '../data';
import { readerHere } from '../first-move';
import type { VerseRef } from '../types';

/** What the other texts do: read otherwise, add words, or leave words out. */
export const READS = 0;
export const ADDS = 1;
export const LACKS = 2;
/** On a line: a footnote given whole, as printed, since the build does not read it into parts. */
const PRINTED = 3;

/** [verse, what they do, who (an index of WHO), the words when short or null for
 * a verse only they have, how many footnotes] */
type Line = [VerseRef, number, number, string | null, number];

interface LinesFile {
  format: 1;
  lines: Line[];
}

export type Data = Map<VerseRef, Line>;

export interface Other {
  /** READS, ADDS or LACKS */
  k: number;
  who: string[];
  /** The wording, or more than one the footnote offers; none for a whole verse or passage. */
  q: string[];
  /** The verse the words make, when this Bible leaves that verse out. */
  n: number | null;
  /** Where words they leave out stand in the verse. */
  m: [number, number] | null;
  /** The passage they leave out. */
  p: [VerseRef, VerseRef] | null;
}

export interface Note {
  /** The verse the footnote is on. */
  on: VerseRef;
  /** Where in the verse it stands, if the verse still reads as it did. */
  at: number | null;
  /** The texts this Bible follows here, when the footnote names them. */
  follows: string[];
  /** It is close to them, not the same. */
  near: boolean;
  /** The footnote calls this Bible's wording a probable reading. */
  likely: boolean;
  /** None in a footnote given as printed. */
  others: Other[];
  foot: string;
  /** With a footnote given as printed: its short names and what each stands for. */
  names?: [string, string][];
}

export interface NotesFile {
  format: 1;
  notes: Record<string, Note[]>;
}

export async function load(a: Atlas): Promise<Data> {
  await readerHere('readings');
  const file = await loadJson<LinesFile>(a, 'extras/readings.json');
  return new Map(file.lines.map((l) => [l[0], l]));
}

const WHO: readonly (readonly [string, boolean])[] = [
  ['Some copies', true],
  ['An old translation', false],
  ['The Hebrew text', false],
  ['Most copies', true],
];
const DOES: readonly (readonly [many: string, one: string])[] = [
  ['read', 'reads'],
  ['add', 'adds'],
  ['leave out', 'leaves out'],
];
const LONG = ['other words here', 'more words here', 'some of these words'];

export function lineOf([, kind, by, words, n]: Line): string {
  if (kind === PRINTED) return `Old copies and translations differ ${n > 1 ? `in ${n} places` : 'here'}`;
  const [who, many] = WHO[by];
  const what = words === null ? (kind === LACKS ? 'this passage' : 'this verse') : words ? `“${words}”` : LONG[kind];
  return `${who} ${DOES[kind][many ? 0 : 1]} ${what}${n > 1 ? ` and ${n - 1} more` : ''}`;
}
