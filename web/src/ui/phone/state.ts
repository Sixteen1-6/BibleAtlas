// The phone layout's own state (ui/phone): which screen shows, the way back
// after a link is followed, and turning chapters. The screens are the app's
// own signals underneath: S.mobilePane says whether the text or a screen over
// it shows, S.tab says which screen, and an extra that fills the screen
// (Places, Christian writers) is the open panel of ui/extras/open.ts. So
// everything that opens a panel elsewhere in the app works here unchanged.

import { batch, computed, effect, signal } from '@preact/signals';
import type { Atlas } from '../../data/atlas';
import { goTo, tourRoad, touring } from '../../data/tours';
import { type Depth, atLeast, depth, rememberDepth } from '../../depth';
import * as S from '../../state';
import { accepted, askNotice } from '../commentary/state';
import { closeExtra, closeForScreen, openExtra, openPanel } from '../extras/open';
import { peeks, unpeek } from '../extras/peek';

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

/** What the map shows when a verse is open and something else is lit too (a
 *  road, a tour, a theme, a person's verses): the lit thing, or the verse's own links. */
export const showLit = signal(false);

/** Something was lit from the text and the reader has not seen it on the map
 *  yet: the text then offers the way there. Moving on in the Bible drops it. */
export const newlyLit = signal(false);
let wasLit: string | null = null;
effect(() => {
  const now = (S.marks.value ?? S.groupEdges.value)?.label ?? null;
  if (now !== wasLit) newlyLit.value = now !== null && S.phone.peek() && !S.guideOpen.peek();
  wasLit = now;
});
let wasIn = '';
effect(() => {
  const { book, chapter } = S.reading.value;
  if (wasIn !== `${book}.${chapter}`) newlyLit.value = false;
  wasIn = `${book}.${chapter}`;
});

/** Where a link was followed from, for "Back to John 3:16" or "Back to the
 *  map", and the verse it led to. */
interface Trail {
  /** The verse whose links were on the map, or null for anything else on it. */
  from: number | null;
  to: number;
  /** The map as it was: the open verse, the road, and which of them it showed. */
  open: number | null;
  path: typeof S.path.value;
  lit: boolean;
}
export const trail = signal<Trail | null>(null);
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
// from any level: the level is lent while that screen is open, and everything
// else is just as simple as it was. The level the browser remembers is the
// reader's own all along, so a reload does not keep the borrowed one.

let lent: { from: Depth; to: Depth; screen: Screen } | null = null;

/** Lend `d` to the screen now open; call it after opening the screen. */
export function lend(d: Depth): void {
  if (!atLeast(d)) borrowed(depth.peek(), d);
}

/** The level the reader chose, whatever a screen has borrowed. */
export function ownLevel(): Depth {
  return lent?.from ?? depth.peek();
}

/** The screen now open runs at `to`, and the reader's own level is `from`. */
export function borrowed(from: Depth, to: Depth): void {
  const own = lent?.from ?? from;
  lent = { from: own, to, screen: screen.peek() };
  depth.value = to;
  // Once depth has written itself down, at the end of the change.
  queueMicrotask(() => lent && rememberDepth(own));
}

effect(() => {
  const at = screen.value;
  const d = depth.value;
  if (!lent || S.guideOpen.value) return;
  if (d !== lent.to) lent = null; // the reader chose a level meanwhile
  else if (at !== lent.screen) {
    const { from } = lent;
    lent = null;
    depth.value = from;
  }
});

// ------------------------------------------------------------ the layout changing
// Turning a tablet, or widening a window, swaps one layout for the other. The
// text is drawn afresh, so it goes back to the verse that was at its top.

/** The verse at the top of the text, kept up a moment after each scroll: once
 *  the layout has changed, the old text has already moved. */
let topVerse: string | null = null;
let looking = 0;
if (typeof document !== 'undefined')
  document.addEventListener(
    'scroll',
    (e) => {
      const box = e.target as HTMLElement;
      if (!box.classList?.contains('reader')) return;
      window.clearTimeout(looking);
      looking = window.setTimeout(() => {
        const top = box.getBoundingClientRect().top;
        const first = box.scrollTop < 8 ? undefined : [...box.querySelectorAll<HTMLElement>('.verse')].find((el) => el.getBoundingClientRect().bottom > top + 8);
        topVerse = first?.dataset.v ?? null;
      }, 160);
    },
    { capture: true, passive: true },
  );

let wasPhone = S.phone.peek();
effect(() => {
  const now = S.phone.value;
  if (now === wasPhone) return;
  wasPhone = now;
  pickerOpen.value = false;
  S.panelWide.value = false;
  const old = document.querySelector('.reader');
  const v = topVerse;
  if (!old || v === null) return;
  if (S.selected.peek() !== null) S.holdReaderScroll.value = S.selected.peek();
  // The new text comes in and settles over a moment, so the place is found again until it has.
  let tries = 0;
  const settle = () => {
    const box = document.querySelector('.reader');
    const el = box !== old && box?.querySelector(`[data-v="${v}"]`);
    if (el) box!.scrollTop += el.getBoundingClientRect().top - box!.getBoundingClientRect().top - 8;
    if (++tries < 16 && S.phone.peek() === now) window.setTimeout(settle, 50);
  };
  requestAnimationFrame(settle);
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
  const here = new URLSearchParams(location.hash.slice(1));
  const same = (h: URLSearchParams) => h.get('v') === here.get('v') && h.get('r') === here.get('r');
  S.stepBack((h) => !['study', 'list'].includes(h.get('pane') ?? '') && same(h), () => (S.mobilePane.value = 'read'));
}

/** A screen over the text: the links, the words, or one of the study tabs.
 *  `lit`: the map shows what is lit on it, not the open verse's own links. */
export function openTab(tab: S.Tab, lit = false): void {
  const make = openPanel.peek() && closeForScreen() ? S.stepInPlace : batch;
  make(() => {
    S.viewMenu.value = false;
    S.linksView.value = 'map';
    showLit.value = lit;
    if (lit) newlyLit.value = false;
    S.tab.value = tab;
    S.mobilePane.value = 'study';
    if (tab === 'word') lend('study');
  });
}

/** What was just lit, on the map. */
export function openLit(): void {
  // From another screen it is a step of its own, so Back returns there.
  if (S.mobilePane.peek() === 'study') S.step(() => openTab('connections', true));
  else openTab('connections', true);
}

/** Places or Christian writers, for the open verse. */
export function openPage(id: string, verse: number, from: HTMLElement | null, level: Depth, commentary: boolean): void {
  if (commentary && !accepted.peek()) {
    void askNotice().then((ok) => ok && openPage(id, verse, from, level, false));
    return;
  }
  if (openPanel.peek()?.id === id) {
    // Already here, perhaps looking at another verse from it: back to its own.
    if (peeks.peek().length) unpeek();
    return;
  }
  // One of these screens takes the other's place, and its step.
  if (openPanel.peek() && peeks.peek().length) closeExtra('quiet');
  batch(() => {
    S.mobilePane.value = 'read';
    openExtra(id, 'verse', verse, from);
    lend(level);
  });
}

/** Read the passage a link leads to, keeping the way back. */
export function follow(from: number | null, to: number): void {
  const t = touring.peek();
  const stop = tourRoad.peek() && from === null ? (t?.tour.steps.indexOf(to) ?? -1) : -1;
  const was: Trail = { from, to, open: S.selected.peek(), path: S.path.peek(), lit: from === null };
  batch(() => {
    // A stop of the tour being followed: the tour goes on from there.
    if (stop >= 0) goTo(stop);
    else S.selectVerse(to, { openTab: true });
    S.mobilePane.value = 'read';
    trail.value = stop >= 0 || from === to ? null : was;
  });
}

/** Back to the map a link was followed from. */
export function goBack(): void {
  const t = trail.peek();
  if (!t) return;
  // The text's own address first, so that Read from the map is this verse's.
  batch(() => {
    trail.value = null;
    S.selectVerse(t.open, { openTab: true });
    S.path.value = t.path;
  });
  openTab('connections', t.lit);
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
