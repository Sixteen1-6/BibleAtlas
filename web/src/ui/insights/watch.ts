// Tells data/insights.ts what is opened and used. It only watches: the app's
// own state for whatever opens as a panel or a window, and taps for buttons
// that leave no trace in it. No part of the app needs to know it is here.
//
// A button is counted by a name from features.json, never by the words on it:
// some buttons carry a reader's own words. Any button without a name of its
// own is one of the "Other buttons".

import { effect, untracked } from '@preact/signals';
import { type Atlas, locate } from '../../data/atlas';
import { type Feature, count, opened, openedVerse, startClock, used, uses } from '../../data/insights';
import { touring } from '../../data/tours';
import features from '../../data/features.json';
import { ownLevel, pickerOpen } from '../phone/state';
import * as S from '../../state';
import { askOpen } from '../ask/ask';
import { accepted } from '../commentary/state';
import { openPanel } from '../extras/open';
import { mineOpen } from '../mine/state';
import { playing, windowOpen as ownAudioOpen } from '../own-audio/state';
import { shareOpen } from '../ShareDialog';

/** A verse or a chapter counts once it has been open this long, so stepping past it does not. */
const DWELL_MS = 1200;
/** Slower than this to open is "slow". */
const SLOW_MS = 10_000;

/** Buttons that only a tap can tell of. The first that fits is the one; null: counted below already, or no button of ours. */
const TAPS: [selector: string, f: Feature | null][] = [
  ['.mine-win, .in-win, .in-note, .gd', null],
  ['[data-mine="memorize"]', null],
  ['[data-mine="note"]', 'note'],
  ['[data-mine="highlight"]', 'highlight'],
  ['.searchbox, .optsbtn, .guidebtn, .sharebtn, .mine-open, .oa-open, .in-open, .ph-title, .num, [data-x]', null],
  ['.depthseg', 'level'],
  ['.trseg', 'translation'],
  ['.mapstyle, .tabs, .ph-rows', null],
  ['.maptoggle', 'map-hide'],
  ['.viewopts .themebtn, .ph-options .themebtn', 'light-dark'],
  ['.layersmark', 'layers'],
  ['.xc, .ph-item[data-go="links"], .ph-item[data-go="link"]', 'links'],
  ['.ph-item[data-go="map"], .map, .ph-map', 'map'],
  ['.ph-item[data-go="words"]', 'words'],
  ['.ph-item', null],
  ['.refrow, .ph-go', 'link'],
  ['.br-more', 'why'],
  ['.readhead .nav', 'turn'],
];
/** What a tap on the page itself, not on a button, can mean. */
const PRESSED = 'button, a, summary, [role="button"], [role="tab"], .refrow, .map, .ph-map';

/** Runs `then` each time `is` goes from false to true, unless the tour is showing it. */
function whenever(is: () => boolean, then: () => void): void {
  let was = true; // what is already so when the page opens was not asked for just now
  effect(() => {
    const now = is();
    if (now && !was && !S.guideOpen.peek()) untracked(then);
    was = now;
  });
}

/** Counts what `now` names, once it has stayed the same for a moment. */
function settled(now: () => string | null, then: (id: string) => void, last: string | null): void {
  let timer = 0;
  effect(() => {
    const id = S.guideOpen.value ? null : now();
    window.clearTimeout(timer);
    if (id === null || id === last) return;
    timer = window.setTimeout(() => {
      last = id;
      then(id);
    }, DWELL_MS);
  });
}

/** What this tab had open before it was reloaded: opening again is not opening another. */
const SEEN = 'atlas.seen';
function before(): { v: string | null; c: string | null } {
  try {
    return { v: null, c: null, ...(JSON.parse(sessionStorage.getItem(SEEN) ?? '{}') as object) };
  } catch {
    return { v: null, c: null };
  }
}
function remember(seen: { v: string | null; c: string | null }): void {
  try {
    sessionStorage.setItem(SEEN, JSON.stringify(seen));
  } catch {
    // Storage blocked: a reload counts again.
  }
}

let watching = false;

export function watch(a: Atlas): void {
  if (watching) return;
  watching = true;
  const chapter = () => `${a.books[S.reading.value.book].osis}.${S.reading.value.chapter}`;
  startClock({
    place: () => (S.guideOpen.peek() ? null : untracked(chapter)),
    about: () => [`l.${ownLevel()}`, `b.${S.translation.peek()}`],
    listening: () => playing.peek(),
  });
  opened(performance.now() > SLOW_MS ? 'slow' : 'ok');

  const seen = before();
  settled(
    () => {
      const v = S.selected.value;
      // The verse a first visit opens on was not chosen by the reader.
      if (v === null || v === S.openingVerse.value) return null;
      const l = locate(a, v);
      return `${a.books[l.book].osis}.${l.chapter}.${l.verse}`;
    },
    (id) => {
      openedVerse(id);
      seen.v = id;
      remember(seen);
    },
    seen.v,
  );
  settled(
    chapter,
    (id) => {
      count(`c.${id}`);
      seen.c = id;
      remember(seen);
    },
    seen.c,
  );
  settled(() => S.theme.value, (id) => (used('theme'), count(`h.${id}`)), S.theme.peek());
  const root = () => (S.study.value ? a.lemmas.key[S.study.value.root] : null);
  settled(root, (key) => (used('word'), count(`w.${key}`)), untracked(root));

  whenever(() => S.paletteOpen.value, () => used('search'));
  // Only that it was asked, never what, nor which answer opened.
  whenever(() => askOpen.value !== null, () => used('ask'));
  whenever(() => shareOpen.value, () => used('share'));
  whenever(() => mineOpen.value?.page === 'list', () => used('mine'));
  whenever(() => mineOpen.value?.page === 'practice', () => used('memorize'));
  whenever(() => ownAudioOpen.value, () => used('own-audio'));
  whenever(() => playing.value, () => used('listen'));
  whenever(() => accepted.value, () => used('commentary'));
  whenever(() => touring.value !== null, () => used('tour'));
  whenever(() => pickerOpen.value, () => used('books'));
  whenever(() => S.path.value !== null && touring.value === null, () => used('path'));
  whenever(() => S.tab.value === 'themes', () => used('themes'));
  whenever(() => S.tab.value === 'hubs', () => used('hubs'));
  whenever(() => S.tab.value === 'sources', () => used('sources'));
  whenever(() => S.mapMode.value === 'wheel', () => used('wheel'));
  whenever(() => S.interlinear.value, () => used('word-by-word'));
  whenever(() => S.sideBySide.value === 'on', () => used('side-by-side'));
  let panel = openPanel.peek()?.id;
  effect(() => {
    const id = openPanel.value?.id;
    if (id && id !== panel && !S.guideOpen.peek() && `x-${id}` in features) used(`x-${id}` as Feature);
    panel = id;
  });
  let tour = S.guideOpen.peek();
  effect(() => {
    // The tour that a first visit opens by itself was not asked for.
    if (S.guideOpen.value && !tour && S.guide.peek() === 'done') used('guide');
    tour = S.guideOpen.value;
  });

  document.addEventListener(
    'click',
    (e) => {
      const el = (e.target as Element | null)?.closest?.(PRESSED);
      if (!el || S.guideOpen.peek()) return;
      const hit = TAPS.find(([selector]) => el.closest(selector));
      if (!hit) {
        // A button without a name here may still open something counted above, as a word opens its study.
        const were = uses;
        window.setTimeout(() => uses === were && used('other'), DWELL_MS + 300);
      }
      if (hit?.[1]) used(hit[1]);
    },
    { capture: true, passive: true },
  );
  addEventListener('error', (e) => {
    // The app's own errors, not a browser add-on's.
    if (e.filename?.startsWith(location.origin)) opened('error');
  });
}
