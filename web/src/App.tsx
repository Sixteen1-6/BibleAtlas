import type { ComponentProps } from 'preact';
import { useEffect, useState } from 'preact/hooks';
import { type Atlas, DATA_BASE, loadAtlas, needEnglish, needRoots } from './data/atlas';
import { loadLayers } from './data/layers';
import { ESV_ENABLED } from './data/esv';
import { type Depth, TAB_DEPTH, atLeast } from './depth';
import { Engine } from './engine/client';
import * as S from './state';
import { borrowForWords, fromOsis, opensStudy, pathFromHash, restoreFromHash, syncHash } from './url';
import { AtlasMap } from './ui/AtlasMap';
import { Phone } from './ui/phone/Phone';
import { openRead } from './ui/phone/state';
import { Connections } from './ui/Connections';
import { DepthControl } from './ui/Depth';
import { Hubs, Paths, Themes } from './ui/Explore';
import { Palette } from './ui/Palette';
import { PanelNav, startPanelNav } from './ui/PanelNav';
import { AskSheet } from './ui/ask/AskSheet';
import { Reader } from './ui/Reader';
import { installPointing } from './ui/pointing';
import { lightTheme } from './ui/ThemeThread';
import { noticeOpen } from './ui/commentary/state';
import { Wheel } from './ui/Wheel';
import { ShareDialog, shareOpen } from './ui/ShareDialog';
import { WordStudy } from './ui/WordStudy';
import { onBackOnline, retry } from './data/fetch';
import { loadChapter } from './data/text';
import { GuideButton, GuideHost } from './ui/guide';
import { OwnAudioButton, OwnAudioHost } from './ui/own-audio';
import { MineButton, MineHost } from './ui/mine';
import { InsightsButton, InsightsHost } from './ui/insights';
import { watch } from './ui/insights/watch';
import { full as playerOpen, windowOpen as ownAudioOpen } from './ui/own-audio/state';

/** The English versions on offer: the ESV only where its server runs. */
const VERSIONS = (ESV_ENABLED ? ['BSB', 'NET', 'ESV'] : ['BSB', 'NET']) as readonly S.Translation[];
const VERSION_NAME: Record<S.Translation, string> = {
  BSB: 'Berean Standard Bible',
  NET: 'NET Bible',
  ESV: 'English Standard Version',
};

const TABS: [S.Tab, string][] = [
  ['connections', 'Links'],
  ['word', 'Word'],
  ['themes', 'Themes'],
  ['paths', 'Paths'],
  ['hubs', 'Top verses'],
  ['sources', 'Sources'],
];

type SourcesType = typeof import('./ui/Sources').Sources;

let sources: Promise<SourcesType> | null = null;

/** The Sources shelf and its dictionary reader, fetched the first time the tab opens. */
function loadSources(): Promise<SourcesType> {
  if (!sources) {
    sources = retry(() => import('./ui/Sources')).then((m) => m.Sources);
    sources.catch(() => (sources = null));
  }
  return sources;
}

function Sources(props: ComponentProps<SourcesType>) {
  const [impl, setImpl] = useState<{ C: SourcesType } | null>(null);
  useEffect(() => {
    let live = true;
    loadSources().then(
      (C) => live && setImpl({ C }),
      () => {},
    );
    return () => {
      live = false;
    };
  }, []);
  return impl ? <impl.C {...props} /> : <p class="panel muted">…</p>;
}

/** Where a first visit opens: a link the Bible makes itself (1 Peter 2:24 quotes it). */
const FIRST_VERSE = 'Isa.53.5';

const THEME_NEXT = { system: 'light', light: 'dark', dark: 'system' } as const;
const THEME_NAME = { system: 'Match device', light: 'Light', dark: 'Dark' } as const;
/** The map switch: a small arc over a line, as the map draws them. */
const MAP_ICON = (
  <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
    <path d="M2 12a6 6 0 0 1 12 0M5 12a3 3 0 0 1 6 0" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" />
    <path d="M1 13.5h14" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" />
  </svg>
);
const DOTS_ICON = (
  <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
    <circle cx="3" cy="8" r="1.5" fill="currentColor" />
    <circle cx="8" cy="8" r="1.5" fill="currentColor" />
    <circle cx="13" cy="8" r="1.5" fill="currentColor" />
  </svg>
);
const SHARE_ICON = (
  <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
    <path d="M8 10V2M5 5l3-3 3 3M3 8v5h10V8" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" />
  </svg>
);

const THEME_ICON = {
  system: (
    <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
      <circle cx="8" cy="8" r="6" fill="none" stroke="currentColor" stroke-width="1.5" />
      <path d="M8 2a6 6 0 0 1 0 12z" fill="currentColor" />
    </svg>
  ),
  light: (
    <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
      <circle cx="8" cy="8" r="3.2" fill="currentColor" />
      <path d="M8 1v2M8 13v2M1 8h2M13 8h2M3 3l1.4 1.4M11.6 11.6 13 13M3 13l1.4-1.4M11.6 4.4 13 3" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" />
    </svg>
  ),
  dark: (
    <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
      <path d="M13.5 10.2A6 6 0 0 1 5.8 2.5a6 6 0 1 0 7.7 7.7z" fill="currentColor" />
    </svg>
  ),
};

/** What the first screen does not wait for: once its chapter is in, where every
 * Hebrew and Greek root stands (word studies, themes), then, when the page is
 * quiet, the index search uses. Both are asked for sooner by whatever needs them. */
async function bringTheRest(atlas: Atlas): Promise<void> {
  const { book, chapter } = S.reading.peek();
  await loadChapter(atlas, book, chapter).catch(() => {});
  try {
    await needRoots(atlas);
  } catch {
    const stop = onBackOnline(() => {
      stop();
      void bringTheRest(atlas);
    });
    return;
  }
  S.rootsReady.value = true;
  if ((navigator as { connection?: { saveData?: boolean } }).connection?.saveData) return;
  setTimeout(() => needEnglish(atlas).catch(() => {}), 1000);
}

/** Whether a phone opens the address's study view over the text. Asked before
 *  the address is written again, which says which screen is open. */
function opensOver(): boolean {
  const h = new URLSearchParams(location.hash.slice(1));
  return !h.has('pane') && opensStudy(h);
}

/** After restoreFromHash: light a linked theme's thread, find a linked path,
 *  and on a phone (`over`) open the study view the link points at. */
async function followLink(atlas: Atlas, eng: Engine, p: [number, number] | null, over: boolean, own: Depth): Promise<void> {
  if (over) {
    S.mobilePane.value = 'study';
    borrowForWords(own);
  }
  const t = S.theme.value;
  if (t) await lightTheme(atlas, t, 'thread', { keepSelection: true });
  if (p) {
    try {
      const res = await eng.path(p[0], p[1], 1);
      if (res) S.path.value = { ...res, ms: eng.lastMs };
    } catch (e) {
      // The map and reader still work; Paths shows its own notice.
      console.warn('Could not restore the linked path', e);
    }
  }
}

export function App() {
  const [progress, setProgress] = useState('Starting');
  const [error, setError] = useState<string | null>(null);
  const a = S.atlas.value;

  useEffect(installPointing, []);

  useEffect(() => {
    let stop: (() => void) | undefined;
    loadAtlas(setProgress, { roots: false, english: false })
      .then(async (atlas) => {
        S.atlas.value = atlas;
        void loadLayers(atlas);
        const eng = new Engine(`${DATA_BASE}atlas.bin?${atlas.version}`);
        S.engine.value = eng;
        // Read everything from the link before the address bar starts syncing.
        const linked = location.hash.length > 1;
        const own = restoreFromHash(atlas);
        if (!linked && S.welcome.value === 'show') {
          const first = fromOsis(atlas, FIRST_VERSE);
          if (first !== null) {
            S.holdReaderScroll.value = first;
            S.openingVerse.value = first;
            S.selectVerse(first);
          }
        }
        void bringTheRest(atlas);
        const p = pathFromHash(atlas);
        const over = opensOver();
        stop = syncHash(atlas);
        await followLink(atlas, eng, p, over, own);
        startPanelNav();
        // On its own, so that nothing wrong with the counting can stop the page.
        queueMicrotask(() => watch(atlas));
        // A link pasted into the same tab only changes the hash; follow it.
        window.addEventListener('hashchange', () => {
          const target = pathFromHash(atlas);
          const over = opensOver();
          const own = restoreFromHash(atlas);
          void followLink(atlas, eng, target, over, own);
        });
      })
      .catch((e: Error) => setError(e.message));
    return () => stop?.();
  }, []);

  // A new tab starts at its top, wherever the last one was scrolled to.
  const tabNow = S.tab.value;
  useEffect(() => {
    const study = document.querySelector('.study');
    if (study) study.scrollTop = 0;
    // On a narrow tab row (phones, at Deep), keep the open tab in sight.
    const row = document.querySelector<HTMLElement>('.tabs');
    const on = row?.querySelector<HTMLElement>('[aria-selected="true"]');
    if (row && on && (on.offsetLeft < row.scrollLeft || on.offsetLeft + on.offsetWidth > row.scrollLeft + row.clientWidth)) row.scrollLeft = on.offsetLeft - 10;
  }, [tabNow]);

  // The phone's view menu closes on any tap outside it.
  useEffect(() => {
    const away = (e: PointerEvent) => {
      if (S.viewMenu.peek() && !(e.target as HTMLElement)?.closest?.('.viewopts, .optsbtn, .ph-menu')) S.viewMenu.value = false;
    };
    window.addEventListener('pointerdown', away);
    return () => window.removeEventListener('pointerdown', away);
  }, []);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (playerOpen.value || ownAudioOpen.value) return; // a window over the page has the keys
      const typing = (e.target as HTMLElement)?.closest?.('input, textarea');
      if ((e.key === 'k' && (e.metaKey || e.ctrlKey)) || (e.key === '/' && !typing)) {
        e.preventDefault();
        S.paletteOpen.value = true;
      } else if ((e.key === 'j' || e.key === 'k') && !typing && !e.metaKey && !e.ctrlKey && !e.altKey && !S.paletteOpen.value && !noticeOpen.value && !(e.target as HTMLElement)?.closest?.('[role="dialog"], select, [contenteditable]')) {
        // J and K step to the next and previous verse; the map and the text follow.
        const at = S.atlas.peek();
        if (!at) return;
        e.preventDefault();
        const sel = S.selected.peek();
        const { book, chapter } = S.reading.peek();
        const first = at.chapterStart[at.bookChapterStart[book] + chapter - 1];
        const next = sel === null ? first : e.key === 'j' ? Math.min(at.n - 1, sel + 1) : Math.max(0, sel - 1);
        S.selectVerse(next);
      } else if (e.key === 'Escape' && S.viewMenu.value) {
        S.viewMenu.value = false;
      } else if (e.key === 'Escape' && S.panelWide.value && !S.paletteOpen.value) {
        S.panelWide.value = false;
      } else if (e.key === 'Escape' && !S.paletteOpen.value && S.phone.peek() && S.mobilePane.peek() === 'study') {
        openRead(); // on a phone, the open screen closes first
      } else if (e.key === 'Escape' && !S.paletteOpen.value) {
        S.clearAll();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  if (error) {
    return (
      <div class="loading">
        <div>
          <h1 style="font-family:var(--font-read)">The data did not load</h1>
          <p>{error}</p>
          <p>If you are running from source, build the data first: make data</p>
        </div>
      </div>
    );
  }
  if (!a) {
    return (
      <div class="loading">
        <div>
          <h1 style="font-family:var(--font-read);font-weight:600">Bible Atlas</h1>
          <p>{progress}…</p>
        </div>
      </div>
    );
  }

  // The Sources shelf shows at any level when it was asked for.
  const asked = S.tab.value === 'sources' && S.sourcesAsked.value;
  const tab = atLeast(TAB_DEPTH[S.tab.value]) || asked ? S.tab.value : 'connections';
  const wheel = S.mapMode.value === 'wheel' && atLeast('study');
  const tabs = TABS.filter(([id]) => atLeast(TAB_DEPTH[id]) || (id === 'sources' && asked));
  const options = (
    <>
      <div class="seg trseg" role="group" aria-label="English translation">
        {VERSIONS.map((t) => (
          <button key={t} aria-pressed={S.translation.value === t} onClick={() => (S.translation.value = t)} title={VERSION_NAME[t]}>
            {t}
          </button>
        ))}
      </div>
      <button
        class="iconbtn themebtn"
        onClick={() => (S.pageTheme.value = THEME_NEXT[S.pageTheme.value])}
        title={`Theme: ${S.pageTheme.value}. Click to change.`}
        aria-label={`Page theme: ${S.pageTheme.value}`}
      >
        {THEME_ICON[S.pageTheme.value]}
        <span class="optlabel">{THEME_NAME[S.pageTheme.value]}</span>
      </button>
      {(S.phone.value || !S.panelWide.value) && (
        <button
          class="iconbtn themebtn sharebtn"
          onClick={() => {
            S.viewMenu.value = false;
            shareOpen.value = true;
          }}
          title="Share the selected verse, with its links on the map, as a picture"
          aria-label="Share as a picture"
        >
          {SHARE_ICON}
          <span class="optlabel">Share as a picture</span>
        </button>
      )}
      <MineButton />
      <OwnAudioButton />
      <InsightsButton />
      {atLeast('study') && (
        <div class="seg mapstyle" role="group" aria-label="Map style">
          <button aria-pressed={!wheel} onClick={() => (S.mapMode.value = 'arcs')}>
            Arcs
          </button>
          <button aria-pressed={wheel} onClick={() => (S.mapMode.value = 'wheel')}>
            Wheel
          </button>
        </div>
      )}
      <GuideButton />
    </>
  );
  const panel = (
    <>
      {tab === 'connections' && <Connections a={a} />}
      {(tab === 'word' || tab === 'themes') && !S.rootsReady.value && <p class="panel muted">Loading…</p>}
      {tab === 'word' && S.rootsReady.value && <WordStudy a={a} />}
      {tab === 'themes' && S.rootsReady.value && <Themes a={a} />}
      {tab === 'paths' && <Paths a={a} />}
      {tab === 'hubs' && <Hubs a={a} />}
      {tab === 'sources' && <Sources a={a} />}
    </>
  );
  // What sits over either layout.
  const over = (
    <>
      {S.paletteOpen.value && <Palette a={a} />}
      <AskSheet a={a} />
      {shareOpen.value && <ShareDialog a={a} />}
      <MineHost a={a} />
      <InsightsHost a={a} />
      <GuideHost a={a} />
    </>
  );
  // Both layouts share this one place, so turning a phone does not restart the tour or close search.
  const page = S.phone.value ? (
    <Phone a={a} tab={tab} tabs={tabs} panel={panel} options={options} />
  ) : (
    <div class="app" data-map={S.mapShown.value === 'hide' || S.panelWide.value ? 'hide' : 'show'}>
      <header class="topbar">
        <div class="brand">
          Bible Atlas<small>{a.meta.counts.crossReferences.toLocaleString()} links<span> · Hebrew, Aramaic and Greek</span></small>
        </div>
        <button class="searchbox" onClick={() => (S.paletteOpen.value = true)}>
          <span class="ph">Search a verse, phrase or Hebrew/Greek word</span> <kbd>/</kbd>
        </button>
        <span class="spacer" />
        <DepthControl />
        <button
          class="iconbtn maptoggle"
          aria-pressed={S.mapShown.value === 'show'}
          onClick={() => (S.mapShown.value = S.mapShown.value === 'show' ? 'hide' : 'show')}
          title={S.mapShown.value === 'show' ? 'Hide the map to give the text more room' : 'Show the map'}
        >
          {MAP_ICON}
          <span class="long">{S.mapShown.value === 'show' ? 'Hide map' : 'Show map'}</span>
          <span class="short">Map</span>
        </button>
        <button
          class="iconbtn optsbtn"
          aria-expanded={S.viewMenu.value}
          aria-controls="viewopts"
          onClick={() => (S.viewMenu.value = !S.viewMenu.value)}
          title="Translation, light or dark, map style"
          aria-label="View options"
        >
          {DOTS_ICON}
        </button>
        <div class="viewopts" id="viewopts" data-open={S.viewMenu.value}>
          {options}
        </div>
      </header>
      {S.mapShown.value === 'hide' || S.panelWide.value ? null : !wheel ? (
        <AtlasMap a={a} />
      ) : (
        <div class="map">
          <Wheel a={a} />
        </div>
      )}
      <main class="work" data-pane={S.mobilePane.value} data-wide={S.panelWide.value}>
        <Reader a={a} />
        <aside class="study">
          <PanelNav a={a} />
          <div class="tabs" role="tablist">
            {tabs.map(([id, name]) => (
              <button key={id} role="tab" aria-selected={tab === id} onClick={() => (S.tab.value = id)}>
                {name}
              </button>
            ))}
          </div>
          {panel}
        </aside>
        <OwnAudioHost a={a} />
      </main>
    </div>
  );
  return (
    <>
      {page}
      {over}
    </>
  );
}
