// The one shared slot for extras in the reader:
// - VerseExtras: under the selected verse, a calm block: the verse's strongest
//   links in the Bible as whole lines (at most two, plus "People ask"), then
//   everything else as short named buttons in two rows, "The words" and
//   "From writers". Every extra that has something to say keeps its place;
//   each button carries its full line as its label and opens the same panel.
// - ChapterExtras: the same under the chapter heading, for extras that have a
//   chapter line. It also hosts the open panel, because it is always mounted.
// Nothing at all shows while data loads, when it fails, or when no extra applies.

import './extras.css';
import { createPortal } from 'preact';
import { useEffect, useErrorBoundary, useLayoutEffect, useRef, useState } from 'preact/hooks';
import type { ComponentChildren } from 'preact';
import { type Atlas, chapterName, label } from '../../data/atlas';
import { deepen } from '../../depth';
import * as S from '../../state';
import { Commentary } from '../commentary/Gate';
import { accepted, askNotice } from '../commentary/state';
import { dataState, ensureData, loadJson } from './data';
import { readerHere } from './first-move';
import { SourceNote, refName, verseHash } from './kit';
import { levelAtLeast } from './level';
import { closeExtra, openExtra, openPanel } from './open';
import { type AnyExtra, EXTRAS, extraById } from './registry';
import { Peek } from './Peek';
import { Shell } from './Sheet';
import { peek, peeks, places, unpeek } from './peek';
import { PAGES, lend } from '../phone/state';
import type { ChapterRef, NoteLine, VerseLink, VerseRef } from './types';

/** Chapter lines shown before "and N more". */
const SHOWN = 2;

/** Extras whose notes appear at the reader's current level. */
function visibleExtras(): AnyExtra[] {
  return EXTRAS.filter((x) => levelAtLeast(x.level ?? 'simple'));
}

function useLoad(a: Atlas, xs: readonly AnyExtra[]): void {
  const key = xs.map((x) => x.id).join(' ');
  useEffect(() => {
    for (const x of xs) ensureData(x, a);
  }, [a, key]);
}

const warned = new Set<string>();
function warnOnce(key: string, msg: string, e?: unknown): void {
  if (!import.meta.env.DEV || warned.has(key)) return;
  warned.add(key);
  console.warn(`[extras] ${msg}`, e ?? '');
}

/** Run an extra's note function; anything empty or thrown counts as "nothing to say". */
function lineFrom(a: Atlas, x: AnyExtra, f: () => NoteLine | null | undefined): NoteLine | null {
  let line: NoteLine | null | undefined;
  try {
    line = f();
  } catch (e) {
    warnOnce(`${x.id}:throw`, `${x.id}: its note threw, so it is hidden.`, e);
    return null;
  }
  if (line === null || line === undefined) return null;
  const parts = typeof line === 'string' ? [line] : line;
  if (!parts.length || !plain(a, parts).trim()) return null;
  if (import.meta.env.DEV) {
    if (plain(a, parts).length > 90) warnOnce(`${x.id}:long`, `${x.id}: keep a note to one short line (under about 70 characters): "${plain(a, parts)}"`);
    if (parts.filter((p) => typeof p !== 'string').length > 3) warnOnce(`${x.id}:links`, `${x.id}: a note should name at most 3 verses.`);
  }
  return line;
}

function plain(a: Atlas, parts: readonly (string | VerseLink)[]): string {
  return parts.map((p) => (typeof p === 'string' ? p : p.text ?? refName(a, p.verse, p.to))).join('');
}

interface Item {
  x: AnyExtra;
  line: NoteLine;
}

/** Whether an extra's panel of this kind shows commentary (types.ts). */
function isCommentary(x: AnyExtra, kind: 'verse' | 'chapter'): boolean {
  return x.commentary === true || (x.commentary === 'verse' && kind === 'verse');
}

/** A commentary panel's closed state: its own words, or plain ones. */
function closedState(a: Atlas, x: AnyExtra, o: { kind: 'verse' | 'chapter'; verse: VerseRef | null }, data: unknown): { line: string; button: string; source?: string } {
  try {
    const c = o.kind === 'verse' && o.verse !== null ? x.closed?.(o.verse, data, a) : null;
    if (c) return c;
  } catch (e) {
    warnOnce(`${x.id}:closed`, `${x.id}: its closed() threw.`, e);
  }
  return { line: 'People wrote notes about this passage.', button: 'Show the notes' };
}

/** Move the reader to a verse from a note's link. */
function goTo(v: VerseRef): void {
  if (openPanel.peek()) closeExtra('navigate');
  S.selectVerse(v);
  S.mobilePane.value = 'read';
}

function VerseA({ a, link }: { a: Atlas; link: VerseLink }) {
  return (
    <a
      class="xt-ref"
      href={verseHash(a, link.verse)}
      data-lv={link.verse}
      onClick={(e) => {
        e.stopPropagation();
        // Let a middle click or Ctrl/Cmd-click open a new tab.
        if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
        e.preventDefault();
        goTo(link.verse);
      }}
    >
      {link.text ?? refName(a, link.verse, link.to)}
    </a>
  );
}

function Line({ a, item, kind, at, isOpen }: { a: Atlas; item: Item; kind: 'verse' | 'chapter'; at: VerseRef | ChapterRef; isOpen: boolean }) {
  const { x, line } = item;
  const parts = typeof line === 'string' ? [line] : line;
  const btn = useRef<HTMLButtonElement>(null);
  const canOpen = kind === 'verse' || !!x.ChapterPanel;
  // Commentary opens after the notice, until the reader has finished it once.
  const open = () =>
    isCommentary(x, kind) && !accepted.peek() ? void askNotice().then((ok) => ok && openExtra(x.id, kind, at, btn.current)) : openExtra(x.id, kind, at, btn.current);
  // Marks the line for the notice's code to be fetched ahead of the tap (commentary/Gate.tsx).
  const asks = canOpen && isCommentary(x, kind) && !accepted.value ? '' : undefined;
  const words = plain(a, parts);
  if (!parts.some((p) => typeof p !== 'string')) {
    if (!canOpen) return <p class="xt-line" data-x={x.id}>{words}</p>;
    return (
      <button ref={btn} type="button" class={`xt-line xt-tap${isOpen ? ' xt-on' : ''}`} data-x={x.id} data-cn-ask={asks} onClick={open} aria-haspopup="dialog" aria-expanded={isOpen}>
        <span class="xt-words">{words}</span>
        <span class="xt-chev" aria-hidden="true">
          ›
        </span>
      </button>
    );
  }
  return (
    <div class={`xt-line${canOpen ? ' xt-tap' : ''}${isOpen ? ' xt-on' : ''}`} data-x={x.id} data-cn-ask={asks} onClick={canOpen ? open : undefined}>
      <span class="xt-words">{parts.map((p, i) => (typeof p === 'string' ? p : <VerseA key={i} a={a} link={p} />))}</span>
      {canOpen && (
        <button
          ref={btn}
          type="button"
          class="xt-chev"
          onClick={(e) => {
            e.stopPropagation();
            open();
          }}
          aria-label={`Open ${x.title}: ${words}`}
          aria-haspopup="dialog"
          aria-expanded={isOpen}
        >
          ›
        </button>
      )}
    </div>
  );
}

function Notes({ a, items, kind, at, name }: { a: Atlas; items: Item[]; kind: 'verse' | 'chapter'; at: VerseRef | ChapterRef; name: string }) {
  const [all, setAll] = useState(false);
  const o = openPanel.value;
  const shown = all || items.length <= SHOWN ? items : items.slice(0, SHOWN);
  return (
    <div class={`xt-notes xt-${kind}`} role="group" aria-label={`More about ${name}`}>
      {shown.map((it) => (
        <Line key={it.x.id} a={a} item={it} kind={kind} at={at} isOpen={!!o && o.id === it.x.id && o.kind === kind} />
      ))}
      {items.length > SHOWN && (
        <button type="button" class="xt-more" aria-expanded={all} onClick={() => setAll(!all)}>
          {all ? 'Show less' : `and ${items.length - SHOWN} more`}
        </button>
      )}
    </div>
  );
}

/** Whole lines kept under the selected verse, before the named buttons. */
const LEAD = 2;

/** The rows of named buttons under the selected verse. An extra not named
 * here goes to "From writers" when it shows commentary, else to "The words". */
type Group = 'bible' | 'words' | 'writers';
const GROUP: Record<string, Group> = {
  quotes: 'bible',
  prophecies: 'bible',
  parallels: 'bible',
  themes: 'bible',
  tours: 'bible',
  'real-map': 'bible',
  journeys: 'bible',
  people: 'bible',
  ask: 'bible',
  wordplay: 'words',
  aramaic: 'words',
  grammar: 'words',
  peshitta: 'words',
  figures: 'words',
  structure: 'words',
  seen: 'words',
  patterns: 'words',
  'hard-verses': 'writers',
  'hard-passages': 'writers',
  notes: 'writers',
  dictionary: 'writers',
  customs: 'writers',
  voices: 'writers',
};
const GROUP_NAME: Record<Group, string> = { bible: 'In the Bible', words: 'The words', writers: 'From writers' };

/** Short button names; anything else uses its extra's title. */
const SHORT: Record<string, string> = {
  quotes: 'Quotations',
  prophecies: 'Prophecy',
  parallels: 'Parallels',
  tours: 'Guided tour',
  'real-map': 'Places',
  aramaic: 'Aramaic',
  peshitta: 'Syriac',
  'hard-verses': 'Often asked',
  dictionary: 'Old dictionaries',
  customs: 'Bible times',
};

function groupOf(x: AnyExtra): Group {
  return GROUP[x.id] ?? (x.commentary === true ? 'writers' : 'words');
}

/** One named button: the extra's short name, with its full line as its title. */
function Chip({ a, item, at, isOpen }: { a: Atlas; item: Item; at: VerseRef; isOpen: boolean }) {
  const { x, line } = item;
  const btn = useRef<HTMLButtonElement>(null);
  const parts = typeof line === 'string' ? [line] : line;
  const words = plain(a, parts);
  const open = () => (isCommentary(x, 'verse') && !accepted.peek() ? void askNotice().then((ok) => ok && openExtra(x.id, 'verse', at, btn.current)) : openExtra(x.id, 'verse', at, btn.current));
  const asks = isCommentary(x, 'verse') && !accepted.value ? '' : undefined;
  const name = x.id === 'notes' && /^A study note/.test(words) ? 'Study note' : (SHORT[x.id] ?? x.title);
  return (
    <button ref={btn} type="button" class={`xt-chip${isOpen ? ' xt-on' : ''}`} data-x={x.id} data-cn-ask={asks} onClick={open} title={words} aria-haspopup="dialog" aria-expanded={isOpen}>
      {name}
    </button>
  );
}

/** The block under the selected verse: a few whole lines, then rows of names. */
function VerseNotes({ a, items, at }: { a: Atlas; items: Item[]; at: VerseRef }) {
  const o = openPanel.value;
  const isOpen = (x: AnyExtra) => !!o && o.id === x.id && o.kind === 'verse';
  // "People ask" is how the reader reaches Ask the Bible, so it always keeps its line.
  const bible = items.filter((it) => groupOf(it.x) === 'bible');
  const lead = [...bible.filter((it) => it.x.id !== 'ask').slice(0, LEAD), ...bible.filter((it) => it.x.id === 'ask')];
  const rows: [Group, Item[]][] = (['bible', 'words', 'writers'] as const).map((g) => [g, items.filter((it) => groupOf(it.x) === g && !lead.includes(it))]);
  const named = rows.filter(([, its]) => its.length);
  return (
    <div class="xt-notes xt-verse" role="group" aria-label={`More about ${label(a, at)}`}>
      {lead.map((it) => (
        <Line key={it.x.id} a={a} item={it} kind="verse" at={at} isOpen={isOpen(it.x)} />
      ))}
      {named.length > 0 && (
        <div class={`xt-groups${lead.length ? '' : ' xt-alone'}`}>
          {named.map(([g, its]) => (
            <div class="xt-group" key={g} role="group" aria-label={GROUP_NAME[g]}>
              <span class="xt-gname" aria-hidden="true">
                {GROUP_NAME[g]}
              </span>
              <span class="xt-chips">
                {its.map((it) => (
                  <Chip key={it.x.id} a={a} item={it} at={at} isOpen={isOpen(it.x)} />
                ))}
              </span>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

/** A verse's lines show this long before what is behind them is fetched, so a
 * reader stepping through verses fetches nothing for the ones passed by. */
const WARM_AFTER_MS = 350;
/** Files fetched ahead at one time, so the reader's own taps are not kept waiting. */
const WARM_AT_ONCE = 3;

/** Fetch ahead what the panels behind the lines on screen will need (Extra.warm). */
function useWarm(a: Atlas, items: readonly Item[], verse: VerseRef): void {
  const open = accepted.value;
  const key = items.map((it) => it.x.id).join(' ');
  useEffect(() => {
    // Not for a reader who asked their browser to save data.
    if ((navigator as { connection?: { saveData?: boolean } }).connection?.saveData) return;
    let live = true;
    const timer = setTimeout(async () => {
      await readerHere('');
      const todo: (() => Promise<unknown>)[] = [];
      for (const { x } of items) {
        const s = dataState(x);
        if (!x.warm || s?.state !== 'ready' || (isCommentary(x, 'verse') && !open)) continue;
        for (const w of x.warm(verse, s.data, a)) todo.push(typeof w === 'string' ? () => loadJson(a, w) : w);
      }
      const next = async (): Promise<void> => {
        while (live && todo.length) await todo.shift()!().catch(() => {});
      };
      for (let i = 0; i < WARM_AT_ONCE; i++) void next();
    }, WARM_AFTER_MS);
    return () => {
      live = false;
      clearTimeout(timer);
    };
  }, [a, verse, key, open]);
}

/** The quiet block under the selected verse. Renders nothing when no extra applies. */
export function VerseExtras({ a, verse }: { a: Atlas; verse: VerseRef }) {
  const xs = visibleExtras();
  useLoad(a, xs);
  const items: Item[] = [];
  for (const x of xs) {
    const s = dataState(x);
    if (s?.state !== 'ready') continue;
    const line = lineFrom(a, x, () => x.note(verse, s.data));
    if (line) items.push({ x, line });
  }
  useWarm(a, items, verse);
  if (!items.length) return null;
  return <VerseNotes key={verse} a={a} items={items} at={verse} />;
}

/** The quiet block under the chapter heading, plus the host for open panels. */
export function ChapterExtras({ a, book, chapter }: { a: Atlas; book: number; chapter: number }) {
  const xs = visibleExtras().filter((x) => x.chapterNote);
  useLoad(a, xs);
  const at: ChapterRef = { book, chapter };
  const items: Item[] = [];
  for (const x of xs) {
    const s = dataState(x);
    if (s?.state !== 'ready') continue;
    const line = lineFrom(a, x, () => x.chapterNote!(at, s.data));
    if (line) items.push({ x, line });
  }
  return (
    <>
      {items.length > 0 && <Notes key={`${book}.${chapter}`} a={a} items={items} kind="chapter" at={at} name={`${chapterName(a.books[book])} ${chapter}`} />}
      <PanelHost a={a} />
    </>
  );
}

function Guard({ id, children }: { id: string; children: ComponentChildren }) {
  const [error] = useErrorBoundary((e) => warnOnce(`${id}:panel`, `${id}: its Panel threw.`, e));
  if (error) return <p class="xt-lead">Sorry, this could not be shown right now.</p>;
  return <>{children}</>;
}

const dismiss = () => closeExtra('dismiss');
/** Take the reader to a verse, closing the panel (Back brings it back). */
const go = (v: VerseRef) => {
  // Keep this entry (the panel, and any look) as it is, so Back returns here:
  // the reader's new verse is written onto a fresh entry above it.
  try {
    history.pushState(null, '', location.href);
  } catch {
    // No history: Back goes where it would have.
  }
  closeExtra('navigate');
  S.selectVerse(v);
  S.mobilePane.value = 'read';
};
/** A verse named inside a panel opens a look at it there (peek.ts). */
const navigate = (v: VerseRef) => peek(v);

/** Keeps each look's scroll place: a new look starts at the top, and Back
 * returns to where the reader was (peek.ts saves it on the way in). */
function useScrollPlaces(depth: number): void {
  const last = useRef(depth);
  useLayoutEffect(() => {
    const body = document.querySelector<HTMLElement>('.xt-panel .xt-body');
    if (!body || last.current === depth) return;
    body.scrollTop = depth > last.current ? 0 : (places[depth] ?? 0);
    last.current = depth;
  }, [depth]);
}

/** Renders the open panel, if any, into the page (outside the reader, so the
 * reader being hidden on phones does not hide it). */
function PanelHost({ a }: { a: Atlas }) {
  const o = openPanel.value;
  const x = o ? extraById(o.id) : undefined;
  const visible = !!x && levelAtLeast(x.level ?? 'simple');
  const s = x ? dataState(x) : undefined;
  const ready = s?.state === 'ready';

  // Does the panel still apply to its verse or chapter?
  let applies = false;
  if (o && x && ready) {
    if (o.kind === 'verse') applies = o.verse !== null && lineFrom(a, x, () => x.note(o.verse!, s.data)) !== null;
    else applies = !!x.ChapterPanel && !!x.chapterNote && o.chapter !== null && lineFrom(a, x, () => x.chapterNote!(o.chapter!, s.data)) !== null;
  }

  useEffect(() => {
    if (!o) return;
    // An unknown id (an old link, a feature that was renamed): drop it.
    if (!x) return closeExtra('dismiss');
    // A shared link opens as deep as the panel it points at; a reader who
    // switches to a lighter level sees the panel go with its note.
    if (!visible) return !o.fromLink ? closeExtra('dismiss') : S.phone.peek() && PAGES.has(o.id) ? lend(x.level ?? 'simple') : deepen(x.level ?? 'simple');
    ensureData(x, a);
    if (s?.state === 'failed' || (ready && !applies)) closeExtra('dismiss');
  }, [o, x, visible, s, ready, applies, a]);

  const looks = peeks.value;
  useScrollPlaces(o && x && visible && ready && applies ? looks.length : 0);
  if (!o || !x || !visible || !ready || !applies) return null;
  const looking = looks.length ? looks[looks.length - 1] : null;
  const title = x.title;
  const at = o.kind === 'verse' ? label(a, o.verse!) : `${chapterName(a.books[o.chapter!.book])} ${o.chapter!.chapter}`;
  const P = x.Panel;
  const C = x.ChapterPanel;
  const body =
    o.kind === 'verse' ? (
      <P a={a} data={s.data} verse={o.verse!} close={dismiss} navigate={navigate} />
    ) : (
      C && <C a={a} data={s.data} chapter={o.chapter!} close={dismiss} navigate={navigate} />
    );
  // Commentary opened by a link (or brought back by Back) waits, closed, for
  // the reader to ask: one line and a button that opens the notice.
  const gate = isCommentary(x, o.kind) ? closedState(a, x, o, s.data) : null;
  return createPortal(
    <Shell key={`${o.id}.${o.kind}`} title={title} at={looking === null ? at : `${label(a, looking)}, from ${at}`} onDismiss={dismiss} onBack={looking === null ? dismiss : unpeek} backTitle={looking === null ? 'Back to the side panel' : `Back to ${looks.length > 1 ? label(a, looks[looks.length - 2]) : `${title}, ${at}`}`} tall={x.tall} page={o.kind === 'verse' && PAGES.has(o.id)}>
      {looking !== null && <Peek key={`${looks.length}.${looking}`} a={a} verse={looking} go={go} />}
      <div hidden={looking !== null}>
      <Guard id={x.id}>
        {gate ? (
          <Commentary line={gate.line} button={gate.button}>
            {body}
          </Commentary>
        ) : (
          body
        )}
        {gate?.source && !accepted.value && <SourceNote>{gate.source}</SourceNote>}
      </Guard>
      </div>
    </Shell>,
    document.body,
  );
}
