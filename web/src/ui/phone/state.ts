// The phone layout's own state (ui/phone): which screen shows, the way back
// after a link is followed, and turning chapters. The screens are the app's
// own signals underneath: S.mobilePane says whether the text or a screen over
// it shows, S.tab says which screen, and an extra that fills the screen
// (Places, Christian writers) is the open panel of ui/extras/open.ts. So
// everything that opens a panel elsewhere in the app works here unchanged.

import { batch, computed, effect, signal } from '@preact/signals';
import type { Atlas } from '../../data/atlas';
import { type Depth, atLeast, depth } from '../../depth';
import * as S from '../../state';
import { accepted, askNotice } from '../commentary/state';
import { closeExtra, openExtra, openPanel } from '../extras/open';

/** Extras that fill the screen above the bar on a phone, as screens of their own. */
export const PAGES: ReadonlySet<string> = new Set(['real-map', 'journeys', 'voices']);

export type Screen = 'read' | 'links' | 'places' | 'writers' | 'words' | 'more';

/** The screen on show, as the bar lights it. */
export const screen = computed<Screen>(() => {
  const o = openPanel.value;
  if (o?.kind === 'verse' && PAGES.has(o.id)) return o.id === 'voices' ? 'writers' : 'places';
  if (S.mobilePane.value === 'read') return 'read';
  return S.tab.value === 'connections' ? 'links' : S.tab.value === 'word' ? 'words' : 'more';
});

/** The list of books and chapters is open. */
export const pickerOpen = signal(false);

/** Where each map stands, by what it shows (LinksMap.tsx), so coming back finds the same link lit. */
export const lit = signal<{ key: string; i: number }>({ key: '', i: 0 });

/** The verse a link was followed from, for "Back to John 3:16", and the verse it led to. */
export const trail = signal<{ from: number; to: number } | null>(null);
effect(() => {
  // The way back stays while the reader is in the chapter the link led to.
  const t = trail.value;
  const a = S.atlas.value;
  if (!t || !a) return;
  const { book, chapter } = S.reading.value;
  const c = a.bookChapterStart[book] + chapter - 1;
  const end = c + 1 < a.chapterStart.length ? a.chapterStart[c + 1] : a.n;
  if (t.to < a.chapterStart[c] || t.to >= end) trail.value = null;
});

// ------------------------------------------------------------ levels
// Words and Writers live at Study and Deep. Their buttons in the bar open them
// from any level: the level is lent while that screen is open, and the text is
// just as simple as it was when the reader comes back to it.

let lent: { from: Depth; to: Depth } | null = null;

function lend(d: Depth): void {
  if (atLeast(d)) return;
  lent = { from: lent?.from ?? depth.peek(), to: d };
  depth.value = d;
}

effect(() => {
  const reading = S.mobilePane.value === 'read' && !openPanel.value;
  const d = depth.value;
  if (!lent || S.guideOpen.value) return;
  if (d !== lent.to) lent = null; // the reader chose a level meanwhile
  else if (reading) {
    const { from } = lent;
    lent = null;
    depth.value = from;
  }
});

// ------------------------------------------------------------ going places

/** Back to the text. */
export function openRead(): void {
  if (openPanel.peek()) {
    closeExtra('dismiss');
    if (S.mobilePane.peek() === 'read') return;
  }
  // Undoes the step that opened the screen when nothing else has changed, so
  // Back then goes on from there.
  S.stepBack((h) => !['study', 'list'].includes(h.get('pane') ?? ''), () => (S.mobilePane.value = 'read'));
}

/** A screen over the text: the links, the words, or one of the study tabs. */
export function openTab(tab: S.Tab): void {
  if (openPanel.peek()) closeExtra('quiet');
  batch(() => {
    if (tab === 'word') lend('study');
    S.viewMenu.value = false;
    S.linksView.value = 'map';
    S.tab.value = tab;
    S.mobilePane.value = 'study';
  });
}

/** Places or Christian writers, for the open verse. */
export function openPage(id: string, verse: number, from: HTMLElement | null, level: Depth, commentary: boolean): void {
  if (commentary && !accepted.peek()) {
    void askNotice().then((ok) => ok && openPage(id, verse, from, level, false));
    return;
  }
  if (openPanel.peek()?.id === id) return;
  if (openPanel.peek()) closeExtra('quiet');
  batch(() => {
    lend(level);
    S.mobilePane.value = 'read';
    openExtra(id, 'verse', verse, from);
  });
}

/** Read the passage a link leads to, keeping the way back. */
export function follow(from: number | null, to: number): void {
  batch(() => {
    S.selectVerse(to, { openTab: true });
    S.mobilePane.value = 'read';
    trail.value = from === null || from === to ? null : { from, to };
  });
}

/** Back to the verse a link was followed from, and its links. */
export function goBack(): void {
  const t = trail.peek();
  if (!t) return;
  batch(() => {
    trail.value = null;
    S.selectVerse(t.from, { openTab: true });
    S.linksView.value = 'map';
    S.mobilePane.value = 'study';
  });
}

/** The chapter before or after the one being read, or null at the Bible's ends. */
export function chapterBeside(a: Atlas, delta: 1 | -1): { book: number; chapter: number } | null {
  const { book, chapter } = S.reading.value;
  const c = chapter + delta;
  if (c >= 1 && c <= a.books[book].chapters.length) return { book, chapter: c };
  const b = book + delta;
  return b < 0 || b >= a.books.length ? null : { book: b, chapter: delta > 0 ? 1 : a.books[b].chapters.length };
}

/** Open a chapter at its top, with no verse chosen. */
export function openChapter(to: { book: number; chapter: number } | null): void {
  if (!to) return;
  if (openPanel.peek()) closeExtra('quiet');
  batch(() => {
    S.selectVerse(null);
    S.reading.value = to;
    S.mobilePane.value = 'read';
  });
  document.querySelector('.reader')?.scrollTo({ top: 0 });
}
