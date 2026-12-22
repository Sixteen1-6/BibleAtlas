// Sets the page for a stop of the guide, and puts everything back afterwards.
//
// Every stop's scene is applied whole: whatever it does not name goes back to
// the plain state, so Back, Next and a jump to any part all show the same page.
// Nothing here is kept: the level and the map switch are remembered per
// browser, so the reader's own choices are written back at once, and a reload
// in the middle of the guide loses nothing.
//
// Commentary stays behind its notice (ui/commentary): a stop never asks for
// it, and an extra that shows commentary opens only when the reader has
// already finished the notice. Otherwise its button under the verse is lit.

import { batch } from '@preact/signals';
import type { Atlas } from '../../data/atlas';
import { getVerse } from '../../data/text';
import { endTour, loadTours, startTour, touring } from '../../data/tours';
import { type Depth, depth } from '../../depth';
import * as S from '../../state';
import { fromOsis } from '../../url';
import { askOpen, closeAsk } from '../ask/ask';
import { accepted } from '../commentary/state';
import { closeExtra, openPanel } from '../extras/open';
import { extraById } from '../extras/registry';
import { showLit } from '../phone/state';
import { lightTheme } from '../ThemeThread';

export interface Scene {
  /** The level; Simple when left out. */
  depth?: Depth;
  /** The open verse, as in links: "John.3.16". The reader's own when left out. */
  verse?: string;
  /** The study panel's tab; Links when left out. */
  tab?: S.Tab;
  /** On a phone, which side shows; the text when left out. */
  pane?: 'read' | 'study';
  /** On a phone, a verse's links as a list; the map when left out. */
  list?: boolean;
  /** An extra to open under the verse, by id. */
  extra?: string;
  /** A Hebrew or Greek root to study, by Strong's key, as used in the verse. */
  word?: string;
  /** A theme to light. */
  theme?: string;
  /** Follow the first guided tour. */
  tour?: boolean;
  /** Word by word. */
  inter?: boolean;
  /** Words from other editions. */
  editions?: boolean;
  /** The map as a wheel. */
  wheel?: boolean;
  /** Come this many times closer to the open verse on the map. */
  zoom?: number;
  /** Open the "..." menu, where there is one. */
  menu?: boolean;
  /** A control to press once, when it appears. */
  press?: string;
}

/** Where a guide opens when the reader has no verse open. */
const HOME = 'Isa.53.5';

function keepStored(key: string, value: string): void {
  try {
    localStorage.setItem(key, value);
  } catch {
    // Storage blocked: nothing was remembered anyway.
  }
}

/** Everything a scene may change, as the reader had it. */
function snapshot() {
  const reader = document.querySelector('.reader');
  const study = document.querySelector('.study');
  return {
    depth: depth.peek(),
    mapShown: S.mapShown.peek(),
    selected: S.selected.peek(),
    opening: S.openingVerse.peek(),
    reading: S.reading.peek(),
    tab: S.tab.peek(),
    pane: S.mobilePane.peek(),
    links: S.linksView.peek(),
    study: S.study.peek(),
    theme: S.theme.peek(),
    path: S.path.peek(),
    marks: S.marks.peek(),
    group: S.groupEdges.peek(),
    view: S.view.peek(),
    wheel: S.mapMode.peek(),
    wide: S.panelWide.peek(),
    inter: S.interlinear.peek(),
    editions: S.showOtherEditions.peek(),
    asked: S.sourcesAsked.peek(),
    shelfWork: S.shelfWork.peek(),
    shelfRead: S.shelfRead.peek(),
    touring: touring.peek(),
    extra: openPanel.peek(),
    ask: askOpen.peek(),
    /** Whether the reader's text was there yet: on a slow first visit it is not,
     *  and then finding the reader's verse is still the page's own job. */
    drawn: !!reader?.querySelector('.verse'),
    hold: S.holdReaderScroll.peek(),
    readerTop: reader?.scrollTop ?? 0,
    studyTop: study?.scrollTop ?? 0,
  };
}

export interface Stage {
  show(scene: Scene): void;
  restore(): void;
}

export function openStage(a: Atlas): Stage {
  const was = snapshot();
  /** Rises with every scene, so a slow load never lands on a later one. */
  let turn = 0;
  closeExtra('quiet');
  closeAsk('quiet');

  const show = (s: Scene) => {
    const now = ++turn;
    const v = fromOsis(a, s.verse ?? '') ?? was.selected ?? fromOsis(a, HOME);
    const x = s.extra ? extraById(s.extra) : undefined;
    batch(() => {
      S.paletteOpen.value = false;
      S.panelWide.value = false;
      S.mapShown.value = 'show';
      if (touring.peek() && !s.tour) endTour();
      depth.value = s.depth ?? 'simple';
      S.interlinear.value = !!s.inter;
      S.showOtherEditions.value = !!s.editions;
      S.mapMode.value = s.wheel ? 'wheel' : 'arcs';
      S.viewMenu.value = !!s.menu;
      S.theme.value = null;
      S.marks.value = null;
      S.groupEdges.value = null;
      S.path.value = null;
      S.hovered.value = null;
      S.pointedVerse.value = null;
      if (!s.word) S.study.value = null;
      if (S.selected.peek() !== v || openPanel.peek()) {
        closeExtra('quiet');
        S.selectVerse(v, { openTab: false });
      }
      S.tab.value = s.tab ?? 'connections';
      S.shelfWork.value = null;
      S.shelfRead.value = null;
      S.mobilePane.value = s.pane ?? 'read';
      S.linksView.value = s.list ? 'list' : 'map';
      showLit.value = false;
      if (s.zoom && v !== null) {
        const scale = s.zoom;
        S.view.value = { scale, offset: Math.min(Math.max(0, v / a.n - 0.5 / scale), 1 - 1 / scale) };
      } else S.view.value = { scale: 1, offset: 0 };
    });
    // After the batch, which is when both signals write themselves down.
    keepStored('atlas.depth', was.depth);
    keepStored('atlas.map', was.mapShown);

    if (x && v !== null && (!x.commentary || accepted.peek()))
      openPanel.value = { id: x.id, kind: 'verse', verse: v, chapter: null, fromLink: true };
    if (s.theme) void lightTheme(a, s.theme, 'thread', { keepSelection: true });
    if (s.word) {
      const root = a.lemmas.key.indexOf(s.word);
      if (root >= 0 && v !== null) {
        S.study.value = { root, verse: v };
        // The word as this verse uses it, once the verse's words are in.
        getVerse(a, v).then(
          (row) => {
            const pos = row[1].findIndex((w) => w[3] === root);
            if (now === turn && pos >= 0) S.study.value = { root, verse: v, pos };
          },
          () => {},
        );
      }
    }
    if (s.tour)
      loadTours(a).then(
        (ts) => {
          if (now !== turn || !ts.length) return;
          startTour(ts[0]);
          S.mobilePane.value = 'read';
        },
        () => {},
      );
  };

  const restore = () => {
    turn++;
    closeExtra('quiet');
    batch(() => {
      S.viewMenu.value = false;
      S.hovered.value = null;
      S.selected.value = was.selected;
      S.reading.value = was.reading;
      S.study.value = was.study;
      S.theme.value = was.theme;
      S.path.value = was.path;
      S.marks.value = was.marks;
      S.groupEdges.value = was.group;
      S.view.value = was.view;
      S.mapMode.value = was.wheel;
      S.mapShown.value = was.mapShown;
      S.panelWide.value = was.wide;
      S.interlinear.value = was.inter;
      S.showOtherEditions.value = was.editions;
      S.tab.value = was.tab;
      S.sourcesAsked.value = was.asked;
      S.shelfWork.value = was.shelfWork;
      S.shelfRead.value = was.shelfRead;
      S.mobilePane.value = was.pane;
      S.linksView.value = was.links;
      touring.value = was.touring;
      depth.value = was.depth;
    });
    S.openingVerse.value = was.opening;
    if (was.extra) openPanel.value = { ...was.extra, fromLink: true };
    if (was.ask) askOpen.value = was.ask;
    // Back to where the reader was reading, once the text is there again.
    let tries = 0;
    const settle = () => {
      const reader = document.querySelector('.reader');
      const study = document.querySelector('.study');
      if (reader && was.drawn) reader.scrollTop = was.readerTop;
      if (study) study.scrollTop = was.studyTop;
      if (++tries < 12 && reader && was.drawn && Math.abs(reader.scrollTop - was.readerTop) > 2) window.setTimeout(settle, 120);
    };
    S.holdReaderScroll.value = was.drawn ? was.selected : was.hold;
    requestAnimationFrame(settle);
  };

  return { show, restore };
}
