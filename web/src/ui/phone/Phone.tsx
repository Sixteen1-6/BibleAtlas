// The phone layout: the website laid out like the iPhone app, on screens 900
// pixels wide and narrower (S.phone). One thing fills the screen at a time and
// the bar at the foot changes what it is. App.tsx draws this instead of its
// wide layout and hands over its own controls and panels, so both show the
// same things and there is one of each.
//
// The text stays on the page under the other screens, out of sight and out of
// reach: it keeps the reader's place, and it holds the extras' open panel.

import './phone.css';
import type { ComponentChildren } from 'preact';
import { useEffect, useRef } from 'preact/hooks';
import { type Atlas, label } from '../../data/atlas';
import { FLAG } from '../../data/text';
import { atLeast } from '../../depth';
import * as S from '../../state';
import { OwnAudioHost } from '../own-audio';
import { PanelNav } from '../PanelNav';
import { Reader } from '../Reader';
import { Wheel } from '../Wheel';
import { NOT_LOADED, useVerseLoad } from '../common';
import { Bar } from './Bar';
import { LinksMap } from './LinksMap';
import { BackPill, Picker, ReadHead, useSwipe } from './Read';
import { CLOSE, RIGHT } from './icons';
import { openTab, pickerOpen, screen } from './state';

export interface PhoneProps {
  a: Atlas;
  /** The study tab on show, and the tabs this level has. */
  tab: S.Tab;
  tabs: [S.Tab, string][];
  /** The panel of the tab on show. */
  panel: ComponentChildren;
  /** Translation, light and dark, sharing, own audio, the map's style, the tour. */
  options: ComponentChildren;
}

/** Every original word of the open verse, in order, each a tap from its study. */
function VerseWords({ a, v }: { a: Atlas; v: number }) {
  const { row, failed } = useVerseLoad(a, v);
  const hebrew = a.books[a.verseBook[v]].testament === 'OT';
  if (!row) return <p class="panel muted">{failed ? NOT_LOADED : '…'}</p>;
  return (
    <div class="panel ph-wordlist">
      <h2>{label(a, v)}</h2>
      <p class="ph-verse">{row[0]}</p>
      <p class="muted">
        The {hebrew ? 'Hebrew' : 'Greek'} words of this verse, in their own order. {S.TAP} one to see what it means and everywhere the Bible uses it.
      </p>
      <ol>
        {row[1].map((w, i) =>
          w[5] & FLAG.otherEditions ? null : (
            <li key={i}>
              <button type="button" disabled={w[3] < 0} data-lr={w[3] >= 0 ? w[3] : undefined} onClick={() => S.openRoot(w[3], v, i)}>
                <span class={`ph-o ${hebrew ? 'he' : 'gr'}`} lang={hebrew ? 'hbo' : 'grc'}>
                  {w[0]}
                </span>
                <span class="ph-g">
                  {w[2]}
                  <i>{w[1]}</i>
                </span>
                {RIGHT}
              </button>
            </li>
          ),
        )}
      </ol>
    </div>
  );
}

function Study({ a, tab, tabs, panel }: Omit<PhoneProps, 'options'>) {
  const v = S.selected.value;
  const words = tab === 'word' && S.study.value === null && v !== null;
  const row = tabs.filter(([id]) => id !== 'connections' && id !== 'word');
  // What the panels light on the map is a tap away, as the map is not in sight here.
  const onMap = tab !== 'connections' && (S.path.value !== null || S.groupEdges.value !== null || S.marks.value !== null);
  return (
    <>
      <aside class="study">
        {tab === 'connections' && v !== null && (
          <div class="ph-views">
            <h1>{label(a, v)}</h1>
            <button type="button" class="ph-chip" onClick={() => (S.linksView.value = 'map')}>
              Map
            </button>
          </div>
        )}
        <PanelNav a={a} />
        {tab !== 'connections' && tab !== 'word' && row.length > 1 && (
          <div class="tabs" role="tablist">
            {row.map(([id, name]) => (
              <button key={id} role="tab" aria-selected={tab === id} onClick={() => (S.tab.value = id)}>
                {name}
              </button>
            ))}
          </div>
        )}
        {tab === 'word' && !words && v !== null && (
          <button type="button" class="ph-allwords" onClick={() => (S.study.value = null)}>
            ‹ All the words of {label(a, v)}
          </button>
        )}
        {words ? <VerseWords a={a} v={v} /> : panel}
      </aside>
      {onMap && (
        <button
          type="button"
          class="ph-pill"
          onClick={() => {
            // The open verse's own links would show instead of what was lit.
            if (S.path.peek() === null) S.selected.value = null;
            openTab('connections');
          }}
        >
          See it on the map
        </button>
      )}
    </>
  );
}

const ABOUT: Partial<Record<S.Tab, string>> = {
  themes: 'One idea, followed through the whole Bible',
  paths: 'How any two verses are joined',
  hubs: 'The verses with the most links',
  sources: 'Every work the app uses',
};

function Menu({ tabs, options }: Pick<PhoneProps, 'tabs' | 'options'>) {
  const box = useRef<HTMLDialogElement>(null);
  const close = () => (S.viewMenu.value = false);
  useEffect(() => {
    const d = box.current!;
    // The tour lights parts of this menu from a window of its own, above it.
    if (S.guideOpen.peek()) d.show();
    else d.showModal();
    return () => d.close();
  }, []);
  return (
    <dialog class="ph-sheet ph-menu" ref={box} aria-label="Everything else" onCancel={(e) => (e.preventDefault(), close())} onClick={(e) => e.target === box.current && close()}>
      <div class="ph-sheethead">
        <h2>Everything else</h2>
        <button type="button" class="ph-icon" onClick={close} aria-label="Close">
          {CLOSE}
        </button>
      </div>
      <div class="ph-sheetbody">
        <div class="ph-rows">
          {tabs
            .filter(([id]) => ABOUT[id])
            .map(([id, name]) => (
              <button key={id} type="button" onClick={() => openTab(id)}>
                <b>{name}</b>
                <span>{ABOUT[id]}</span>
              </button>
            ))}
          <button type="button" onClick={() => (S.clearAll(), openTab('connections'))}>
            <b>The whole map</b>
            <span>Every link from Genesis to Revelation</span>
          </button>
        </div>
        <div class="ph-options">{options}</div>
      </div>
    </dialog>
  );
}

export function Phone({ a, tab, tabs, panel, options }: PhoneProps) {
  const reading = S.mobilePane.value === 'read';
  const wheel = S.mapMode.value === 'wheel' && atLeast('study');
  const map = tab === 'connections' && S.linksView.value === 'map';
  const swipe = useSwipe(a);
  const over = useRef<HTMLDivElement>(null);

  // Opening the text puts the screen over it away, and coming back finds the map afresh.
  useEffect(() => {
    if (reading) S.linksView.value = 'map';
  }, [reading]);

  return (
    <div class="app ph" data-screen={screen.value}>
      <div class="ph-stage">
        <div class="ph-read" inert={!reading} data-under={!reading} {...swipe}>
          <ReadHead a={a} />
          <Reader a={a} />
          <BackPill a={a} />
        </div>
        {!reading && (
          <div class="ph-screen" ref={over} data-sky={map}>
            {!map ? (
              <Study a={a} tab={tab} tabs={tabs} panel={panel} />
            ) : wheel ? (
              <div class="map ph-wheel">
                <Wheel a={a} />
                {S.selected.value !== null && (
                  <button type="button" class="ph-chip ph-wheellist" onClick={() => (S.linksView.value = 'list')}>
                    List
                  </button>
                )}
              </div>
            ) : (
              <LinksMap a={a} />
            )}
          </div>
        )}
        <OwnAudioHost a={a} />
      </div>
      <Bar a={a} />
      {S.viewMenu.value && <Menu tabs={tabs} options={options} />}
      {pickerOpen.value && <Picker a={a} />}
    </div>
  );
}
