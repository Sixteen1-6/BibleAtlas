// "Your own audio": the small part every visit loads. It only knows whether
// this device keeps any recordings; the rest (index.tsx) is fetched when it
// does, or when the reader opens the window, so a first visit loads nothing.

import { signal } from '@preact/signals';
import type { Kept } from '../../data/own-audio';

const KEY = 'atlas.ownAudio';

function flag(): boolean {
  try {
    return localStorage.getItem(KEY) === 'yes';
  } catch {
    return false;
  }
}

/** Whether recordings were ever added on this device. */
export const hasOwn = signal(flag());
hasOwn.subscribe((v) => {
  try {
    if (v) localStorage.setItem(KEY, 'yes');
    else localStorage.removeItem(KEY);
  } catch {
    // Storage blocked: nothing can be kept here anyway.
  }
});

/** The chapters kept on this device, by keyOf(book, chapter), in Bible order. */
export const own = signal<ReadonlyMap<string, Kept>>(new Map());
/** The window for adding and removing recordings. */
export const windowOpen = signal(false);
/** The chapter in the player, playing or paused. */
export const now = signal<{ book: number; chapter: number } | null>(null);
export const playing = signal(false);
/** The player over the whole screen, with the cover and the words. */
export const full = signal(false);
