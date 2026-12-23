// Application state as signals: any component reading a signal re-renders
// when it changes, and nothing else does.

import { batch, computed, signal } from '@preact/signals';
import type { Atlas } from './data/atlas';
import type { Engine, PathResult } from './engine/client';
import type { View } from './gl/layout';
import type { ArcColorMode } from './ui/colors';
import { deepen } from './depth';

export type Tab = 'connections' | 'word' | 'themes' | 'paths' | 'hubs' | 'sources';
export type Translation = 'BSB' | 'NET' | 'ESV';

export const atlas = signal<Atlas | null>(null);
/** The places of every Hebrew and Greek root are in (needRoots, data/atlas.ts),
 * which word studies and themes read. They follow the first screen. */
export const rootsReady = signal(false);
export const engine = signal<Engine | null>(null);

/** Selected verse (drives the map focus, the reader highlight and Connections). */
export const selected = signal<number | null>(null);
/** Verse under the pointer on the map. */
export const hovered = signal<number | null>(null);
/** A verse the pointer or keyboard focus rests on in the text or a panel
 *  (or on one of the selected verse's arcs). Lit everywhere else; see ui/pointing.ts. */
export const pointedVerse = signal<number | null>(null);
/** A Hebrew or Greek root the pointer or keyboard focus rests on. */
export const pointedRoot = signal<number | null>(null);
/** Chapter shown in the reader. */
export const reading = signal<{ book: number; chapter: number }>({ book: 42, chapter: 1 });
/** Root shown in Word study, with the occurrence that was clicked. */
export const study = signal<{ root: number; verse?: number; pos?: number } | null>(null);
/** The studied root's family (ui/WordStudy.tsx), underlined in the text when shown. */
export const studyKin = signal<Set<number> | null>(null);
export const tab = signal<Tab>('connections');
export const theme = signal<string | null>(null);
export const path = signal<(PathResult & { ms: number }) | null>(null);

/** Verses marked with ticks on the map (theme, word or search hits). */
export const marks = signal<{ verses: Uint32Array; label: string } | null>(null);
/** Edges drawn bright on the map besides the selection (theme or word links),
 *  in the sky's colors or, with `color`, all in that one color (a theme's thread). */
export const groupEdges = signal<{ edges: Uint32Array; label: string; color?: string } | null>(null);

export const minVotes = signal(8);
export const translation = signal<Translation>('BSB');
/** Show the NET translators' notes under the selected verse (Study and Deep, while reading the NET). */
export const netNotes = signal(false);
export const mapMode = signal<'arcs' | 'wheel'>('arcs');

function stored<T extends string>(key: string, allowed: readonly T[], fallback: T) {
  let initial = fallback;
  try {
    const v = localStorage.getItem(key);
    if (v && (allowed as readonly string[]).includes(v)) initial = v as T;
  } catch {
    // Storage blocked (private window): fall back to the default.
  }
  const s = signal<T>(initial);
  s.subscribe((v) => {
    try {
      localStorage.setItem(key, v);
    } catch {
      // Ignore: the choice just won't be remembered.
    }
  });
  return s;
}

function storedBefore(key: string): boolean {
  try {
    return localStorage.getItem(key) !== null;
  } catch {
    return false;
  }
}

/** How the arcs are colored. Remembered per browser. */
export const arcColor = stored<ArcColorMode>('atlas.arcColor', ['spectrum', 'reach', 'genre'], 'spectrum');
export const view = signal<View>({ scale: 1, offset: 0 });
/** The first-visit card above the reader. Hidden for good once dismissed. */
/** Two translations side by side in the reader, at Study and Deep: the BSB
 *  beside the NET, or beside the ESV while the ESV is read. Remembered per browser. */
export const sideBySide = stored<'on' | 'off'>('atlas.side', ['on', 'off'], 'off');
/** The first-visit guide (ui/guide): 'new' until it is finished or skipped. Read
 *  before `welcome` stores its value, so a returning visitor, whose browser
 *  already holds that value, is not shown it unasked. */
export const guide = stored<'new' | 'done'>('atlas.guide', ['new', 'done'], storedBefore('atlas.welcome') ? 'done' : 'new');
export const guideOpen = signal(false);
export const welcome = stored<'show' | 'hidden'>('atlas.welcome', ['show', 'hidden'], 'show');
export const interlinear = signal(false);
export const showOtherEditions = signal(false);
export const paletteOpen = signal(false);
/** A verse whose selection should not scroll the reader (the first-visit default). */
export const holdReaderScroll = signal<number | null>(null);
/** The verse a first visit opens on, until the reader picks any verse: while
 *  it shows, the map keeps its first screen as calm as it has always been. */
export const openingVerse = signal<number | null>(null);
selected.subscribe((v) => {
  if (v !== openingVerse.peek()) openingVerse.value = null;
});
export const mobilePane = signal<'read' | 'study'>('read');
/** Whether the map shows above the reader. Hiding it gives the text the whole
 *  screen, which matters most on a phone. Remembered per browser. */
export const mapShown = stored<'show' | 'hide'>('atlas.map', ['show', 'hide'], 'show');
/** The side panel opened over the whole page (ui/PanelNav.tsx). */
export const panelWide = signal(false);
/** On a phone, the menu holding the translation, page theme and map style. */
export const viewMenu = signal(false);

/** The phone layout (styles.css @media (max-width: 900px)), where the map
 *  and reader take turns with the study panel instead of sitting beside it. */
export function phoneLayout(): boolean {
  return typeof matchMedia === 'function' && matchMedia('(max-width: 900px)').matches;
}

/** The same, live: on a phone the page is laid out like the iPhone app
 *  (ui/phone), and a phone turned on its side or a window made wider follows. */
export const phone = signal(phoneLayout());
if (typeof matchMedia === 'function') {
  const narrow = matchMedia('(max-width: 900px)');
  narrow.addEventListener?.('change', () => (phone.value = narrow.matches));
}
/** On a phone, a verse's links as the upright map or as the full list. */
export const linksView = signal<'map' | 'list'>('map');

/** Touch screens tap and pinch; mice click and scroll. */
export const TOUCH = typeof matchMedia === 'function' && matchMedia('(pointer: coarse)').matches;
/** "Tap" or "Click", for instructions. */
export const TAP = TOUCH ? 'Tap' : 'Click';

/** How many cross-references pass the current vote filter. */
export const visibleEdges = computed(() => {
  const a = atlas.value;
  if (!a) return 0;
  const m = minVotes.value;
  let c = 0;
  for (let i = 0; i < a.xVotes.length; i++) if (a.xVotes[i] >= m) c++;
  return c;
});

// ------------------------------------------------------------ URL state
// Every view is linkable: #v=John.3.16&w=G0026&t=lamb&p=Gen.3.15~Rev.12.9

/** Select a verse (or none) and show its chapter in the reader. `openTab`:
 *  true always shows Links (for anything that means "this verse's links");
 *  false never changes the tab; left out, the Themes tab stays open, so that
 *  it can show the verse's themes, and any other tab gives way to Links. */
export function selectVerse(v: number | null, opts: { scroll?: boolean; openTab?: boolean } = {}): void {
  const a = atlas.value;
  if (holdReaderScroll.peek() !== v) holdReaderScroll.value = null;
  selected.value = v;
  path.value = null;
  if (v !== null && a) {
    const b = a.verseBook[v];
    let c = 0;
    // Chapter of v: largest chapter start <= v within the book.
    for (let i = a.bookChapterStart[b]; i < a.bookChapterStart[b + 1]; i++) if (a.chapterStart[i] <= v) c = i;
    reading.value = { book: b, chapter: c - a.bookChapterStart[b] + 1 };
    if (opts.openTab === true || (opts.openTab === undefined && tab.peek() !== 'themes')) tab.value = 'connections';
  }
}

/** Back to the plain map: no selection, path, theme or highlighted words. */
export function clearAll(): void {
  selected.value = null;
  path.value = null;
  marks.value = null;
  groupEdges.value = null;
  theme.value = null;
}

/** True while anything is highlighted on the map, so there is something to clear. */
export const anythingLit = computed(() => selected.value !== null || path.value !== null || marks.value !== null || groupEdges.value !== null);

// ------------------------------------------------------------ the Sources shelf

/** The open card on the Sources shelf, by work id (config/shelf.json). */
export const shelfWork = signal<string | null>(null);
/** The dictionary being read on the shelf, and its open entry's slug. */
export const shelfRead = signal<{ dict: string; term: string | null } | null>(null);
/** The Sources tab was asked for (an "All sources" link, or a link to it), so
 * it shows even below its level. Cleared when the reader leaves the tab. */
export const sourcesAsked = signal(false);
/** Bumped to bring the open card into view. */
export const shelfJump = signal(0);
tab.subscribe((t) => {
  if (t !== 'sources') sourcesAsked.value = false;
});

/** Open the Sources shelf at any level: on a work's card when `work` is given,
 * or reading a dictionary entry when `term` is given too. Back returns to
 * where the reader was. */
export function openSources(work?: string | null, term?: string | null): void {
  step(() => {
    if (work && term) {
      shelfRead.value = { dict: work, term };
    } else {
      shelfRead.value = null;
      shelfWork.value = work ?? null;
    }
    tab.value = 'sources';
    sourcesAsked.value = true;
    mobilePane.value = 'study';
    shelfJump.value++;
  });
}

// Steps Back can undo: opening the shelf, a dictionary or an entry adds a
// history entry, so Back (and a phone's back gesture) returns to the list,
// then the shelf, then where the reader was. url.ts writes the address, and
// App.tsx follows it back on hashchange.

/** Set while `step` runs. */
let stepping = false;
/** Set while a phone's screen takes the place of an extra's panel, which had added an entry. */
let reusing = false;
/** The history entries steps added, the latest last: the address each was
 * taken from, and the one it made. */
const steps: { from: string; to: string }[] = [];

/** Make a change, all at once, as a step Back can undo. */
export function step(change: () => void): void {
  stepping = true;
  try {
    batch(change);
  } finally {
    stepping = false;
  }
}

/** Make a change in the current history entry, which something that has just
 * closed had added, as the step that Back can undo. */
export function stepInPlace(change: () => void): void {
  reusing = true;
  try {
    batch(change);
  } finally {
    reusing = false;
  }
}

/** An address with a screen open over the text on a phone (url.ts). */
const OVER_TEXT = /[#&]pane=(study|list)/;

/** url.ts, syncHash: write a new address over the current one, or as a new
 * history entry during a step. */
export function writeAddress(next: string): void {
  // On a phone each screen opened over the text is a step too, so Back returns to the text.
  const opens = phone.peek() && OVER_TEXT.test(next) && !OVER_TEXT.test(location.hash);
  if (!stepping && !opens) {
    history.replaceState(null, '', next);
    return;
  }
  steps.push({ from: location.hash, to: next });
  if (reusing) {
    history.replaceState(history.state, '', next);
    return;
  }
  history.pushState(history.state, '', next);
}

/** Undo the last step with Back when the reader is still where it took them
 * and it was taken from an address `from` accepts, so Back afterwards goes on
 * from there. Otherwise make `change` in place. */
export function stepBack(from: (h: URLSearchParams) => boolean, change: () => void): void {
  const top = steps[steps.length - 1];
  if (top && top.to === location.hash && from(new URLSearchParams(top.from.slice(1)))) history.back();
  else change();
}

if (typeof window !== 'undefined') {
  // Back (or Forward) left the entry a step made: forget the step.
  window.addEventListener('popstate', () => {
    while (steps.length && steps[steps.length - 1].to !== location.hash) steps.pop();
  });
}

export function openRoot(root: number, verse?: number, pos?: number): void {
  // Word studies live at Study; asking for one is asking to go that deep.
  deepen('study');
  study.value = { root, verse, pos };
  tab.value = 'word';
  mobilePane.value = 'study';
}

/** Page theme: follow the system, or force light or dark. Remembered per browser. */
export const pageTheme = stored<'system' | 'light' | 'dark'>('atlas.theme', ['system', 'light', 'dark'], 'system');
pageTheme.subscribe((t) => {
  if (t === 'system') delete document.documentElement.dataset.theme;
  else document.documentElement.dataset.theme = t;
});
