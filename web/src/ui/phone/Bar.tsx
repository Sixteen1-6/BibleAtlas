// The bar at the foot of the phone's screen. With a verse open it is the
// verse's: Read, its Links, its Places (only when it names any), what Writers
// said, and its Words. With no verse open it turns the chapters.

import { useEffect } from 'preact/hooks';
import type { ComponentChildren } from 'preact';
import { type Atlas, chapterName, linkCount, shortName } from '../../data/atlas';
import * as S from '../../state';
import { ASKS } from '../commentary/Gate';
import { accepted } from '../commentary/state';
import { dataState, ensureData } from '../extras/data';
import type { Data as Places } from '../extras/real-map/model';
import { extraById } from '../extras/registry';
import { type Data as Voices, worksOn, writersOn } from '../extras/voices/model';
import { LEFT, LINKS, PLACE, READ, RIGHT, THEMES, WORDS, WRITERS } from './icons';
import { type Screen, chapterBeside, openChapter, openPage, openRead, openTab, screen } from './state';

function ready<D>(id: string): D | 'none' | null {
  const x = extraById(id);
  const s = x && dataState(x);
  return s?.state === 'ready' ? (s.data as D) : s?.state === 'failed' ? 'none' : null;
}

interface ItemProps {
  name: string;
  icon: ComponentChildren;
  n?: number;
  on: boolean;
  /** What it does, for screen readers, when the name alone is not enough. */
  about?: string;
  asks?: boolean;
  onClick: (el: HTMLElement) => void;
}

function Item({ name, icon, n, on, about, asks, onClick }: ItemProps) {
  return (
    <button type="button" class="ph-item" data-go={name.toLowerCase()} aria-current={on ? 'page' : undefined} aria-label={about} onClick={(e) => onClick(e.currentTarget as HTMLElement)} {...(asks ? ASKS : {})}>
      {n === undefined ? icon : <b class={n > 999 ? 'ph-long' : undefined}>{n.toLocaleString()}</b>}
      <span>{name}</span>
    </button>
  );
}

function VerseBar({ a, v, on }: { a: Atlas; v: number; on: Screen }) {
  // The small indexes of who wrote on each verse and where it takes place.
  // Both wait for the reader's first move, so a first visit fetches nothing more.
  useEffect(() => {
    for (const id of ['real-map', 'voices']) {
      const x = extraById(id);
      if (x) ensureData(x, a);
    }
  }, [a, v]);
  const places = ready<Places>('real-map');
  const voices = ready<Voices>('voices');
  const named = places && places !== 'none' ? new Set((places.byVerse.get(v) ?? []).map((m) => m.place)).size : 0;
  const works = voices && voices !== 'none' ? worksOn(voices, v) : null;
  const writers = works && voices && voices !== 'none' ? writersOn(voices, v, works).length : undefined;
  const linked = linkCount(a, v);
  // A verse that is a stop on a journey opens on the journey.
  const journeys = ready<Map<number, unknown>>('journeys');
  const onJourney = !!journeys && journeys !== 'none' && journeys.has(v);
  return (
    <>
      <Item name="Read" icon={READ} on={on === 'read'} onClick={openRead} />
      {linked > 0 && <Item name={linked === 1 ? 'Link' : 'Links'} icon={LINKS} n={linked} on={on === 'links'} onClick={() => openTab('connections')} />}
      {named > 0 && <Item name={named === 1 ? 'Place' : 'Places'} icon={PLACE} n={named} on={on === 'places'} onClick={(el) => openPage(onJourney ? 'journeys' : 'real-map', v, el, onJourney ? 'study' : 'simple', false)} />}
      {writers !== 0 && voices !== 'none' && (
        <Item
          name={writers === 1 ? 'Writer' : 'Writers'}
          icon={WRITERS}
          n={writers}
          on={on === 'writers'}
          about={`${writers ?? ''} Christian ${writers === 1 ? 'writer' : 'writers'} on this verse`.trim()}
          asks={!accepted.value}
          onClick={(el) => openPage('voices', v, el, 'deep', true)}
        />
      )}
      <Item name="Words" icon={WORDS} on={on === 'words'} about="The Hebrew or Greek words of this verse" onClick={() => openWords()} />
    </>
  );
}

/** The list of the verse's words, from wherever the reader is. */
function openWords(): void {
  S.study.value = null;
  openTab('word');
}

function ChapterBar({ a, on }: { a: Atlas; on: Screen }) {
  const before = chapterBeside(a, -1);
  const after = chapterBeside(a, 1);
  const name = (c: { book: number; chapter: number }) => `${chapterName(a.books[c.book])} ${c.chapter}`;
  const short = (c: { book: number; chapter: number }) => `${shortName(a.books[c.book])} ${c.chapter}`;
  return (
    <>
      {on === 'read' ? (
        <button type="button" class="ph-item ph-turn" disabled={!before} onClick={() => openChapter(before)} aria-label={before ? `Back to ${name(before)}` : 'The Bible starts here'}>
          {LEFT}
          <span>{before ? short(before) : ''}</span>
        </button>
      ) : (
        <Item name="Read" icon={READ} on={false} onClick={openRead} />
      )}
      <Item name="Map" icon={LINKS} on={on === 'links'} about="Every link on one map" onClick={() => openTab('connections')} />
      <Item name="Themes" icon={THEMES} on={on === 'more' && S.tab.value === 'themes'} onClick={() => openTab('themes')} />
      {on === 'read' && (
        <button type="button" class="ph-item ph-turn" disabled={!after} onClick={() => openChapter(after)} aria-label={after ? `On to ${name(after)}` : 'The Bible ends here'}>
          {RIGHT}
          <span>{after ? short(after) : ''}</span>
        </button>
      )}
    </>
  );
}

export function Bar({ a }: { a: Atlas }) {
  const v = S.selected.value;
  const on = screen.value;
  return (
    <nav class="ph-bar" aria-label={v === null ? 'The Bible' : 'This verse'}>
      {v === null ? <ChapterBar a={a} on={on} /> : <VerseBar a={a} v={v} on={on} />}
    </nav>
  );
}
