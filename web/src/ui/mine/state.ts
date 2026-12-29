// Which of the reader's own windows is open: practicing a verse, or the list
// of everything kept. The windows themselves (View.tsx) are fetched when one opens.

import { signal } from '@preact/signals';
import type { Atlas } from '../../data/atlas';
import { fromOsis } from '../../url';

/** One verse, or several in a row learned as one: the first, and how many. */
export interface Passage {
  v: number;
  span: number;
}

/** A kept name as verses, or null when the text has no such verses. */
export function passageOf(a: Atlas, id: string): Passage | null {
  const [first, last = first] = id.split('-');
  const v = fromOsis(a, first);
  const end = fromOsis(a, last);
  return v === null || end === null || end < v ? null : { v, span: end - v + 1 };
}

export type Open =
  | { page: 'list' }
  /** Practicing `now`; `next` are the ones waiting after it. */
  | { page: 'practice'; now: Passage; next: Passage[]; fromList: boolean };

export const mineOpen = signal<Open | null>(null);

export function practice(ps: Passage[], fromList = false): void {
  if (ps.length) mineOpen.value = { page: 'practice', now: ps[0], next: ps.slice(1), fromList };
}
