// Which of the reader's own windows is open: practicing a verse, or the list
// of everything kept. The windows themselves (View.tsx) are fetched when one opens.

import { signal } from '@preact/signals';

export type Open =
  | { page: 'list' }
  /** Practicing `v`; `next` are the verses waiting after it. */
  | { page: 'practice'; v: number; next: number[]; fromList: boolean };

export const mineOpen = signal<Open | null>(null);

export function practice(vs: number[], fromList = false): void {
  if (vs.length) mineOpen.value = { page: 'practice', v: vs[0], next: vs.slice(1), fromList };
}
