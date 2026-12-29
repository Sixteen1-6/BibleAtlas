// The reader's own windows, fetched when one opens: practicing a verse by
// heart, and the list of verses and notes.
//
// Practice: the verse is read in full, then a few of its words are hidden, then
// more, until all are. The reader says it out loud and taps a blank to peek.
// Nothing listens and nothing is graded: the reader says whether they had it,
// and that decides the day it comes back (data/mine.ts). The words are always
// the BSB's, whichever translation is open: the NET and the ESV may not be kept.
//
// Several verses in a row can be learned as one. Each is learned by itself and
// then said together with those before it, until the whole can be said; from
// then on the whole comes back as one.

import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'preact/hooks';
import type { ComponentChildren } from 'preact';
import { type Atlas, label, locate, rangeLabel } from '../../data/atlas';
import { coveredBy, highlights, idOfRange, knownFrom, learning, notes, reached, removeHighlight, removeLearning, removeNote, removed, said, startLearning, today, whenDue } from '../../data/mine';
import { type ChapterText, loadChapter } from '../../data/text';
import * as S from '../../state';
import { fromOsis } from '../../url';
import { NOT_LOADED } from '../common';
import { closeExtra, openPanel } from '../extras/open';
import { Removed, WhereKept } from './index';
import { type Open, type Passage, mineOpen, passageOf, practice } from './state';
import { PASSAGE_ROUNDS, cut, hidingOrder, rounds } from './words';

const close = () => (mineOpen.value = null);

function Window({ title, children }: { title: string; children: ComponentChildren }) {
  const box = useRef<HTMLDialogElement>(null);
  useLayoutEffect(() => {
    const d = box.current!;
    const from = document.activeElement as HTMLElement | null;
    d.showModal();
    return () => {
      d.close();
      if (from?.isConnected) from.focus({ preventScroll: true });
    };
  }, []);
  return (
    <dialog
      ref={box}
      class="mine-win"
      aria-labelledby="mine-h"
      onCancel={(e) => (e.preventDefault(), close())}
      onClick={(e) => e.target === box.current && close()}
      // The page's own keys (J, K, /) rest while a window is open.
      onKeyDown={(e) => e.stopPropagation()}
    >
      <div class="mine-head">
        <h2 id="mine-h">{title}</h2>
        <button type="button" class="mine-x" onClick={close} aria-label="Close">
          ×
        </button>
      </div>
      {children}
    </dialog>
  );
}

/** Choosing where a passage ends: the chapter itself, and a tap on the last verse
 *  wanted. A tap above the first verse starts there instead. */
function Choose({ a, text, now, done, cancel }: { a: Atlas; text: ChapterText; now: Passage; done: (p: Passage) => void; cancel: () => void }) {
  const at = locate(a, now.v);
  const start = now.v - at.verse; // the chapter's verse n is start + n
  const [[from, to], setEnds] = useState<[number, number]>([at.verse, at.verse + now.span - 1]);
  const first = useRef<HTMLButtonElement>(null);
  useLayoutEffect(() => {
    first.current?.scrollIntoView({ block: 'start' });
    first.current?.focus({ preventScroll: true });
  }, []);
  const p = { v: start + from, span: to - from + 1 };
  return (
    <div class="mine-body mine-choose">
      <p class="mine-say mine-top">{S.TAP} the last verse you want. Everything up to it is learned as one.</p>
      <div role="group" aria-label="Verses of the chapter">
        {text.verses.map((row, i) => {
          const n = i + 1;
          // A verse the BSB leaves out has nothing to learn.
          if (!row[0]) return null;
          return (
            <button key={n} ref={n === at.verse ? first : undefined} type="button" class="mine-pick" aria-pressed={n >= from && n <= to} onClick={() => setEnds(n < from ? [n, to] : [from, n])}>
              <sup>{n}</sup>
              {cut(text, n)
                .lines.filter((l) => !l.title)
                .map((l) => l.pieces.map((x) => x.text).join(''))
                .join(' ')}
            </button>
          );
        })}
      </div>
      <div class="mine-go mine-foot-go">
        <button type="button" class="mine-main" onClick={() => done(p)}>
          Memorize {rangeLabel(a, p.v, p.span)}
        </button>
        <button type="button" class="mine-second" onClick={cancel}>
          Back
        </button>
      </div>
    </div>
  );
}

/** One stretch of a passage to say: a verse by itself, or all of them up to it. */
interface Stage {
  from: number;
  to: number;
}

/** Each verse by itself, and after each the passage so far; the last of these is the whole. */
function stagesOf(verses: number): Stage[] {
  const all: Stage[] = [];
  for (let k = 0; k < verses; k++) {
    all.push({ from: k, to: k });
    if (k > 0) all.push({ from: 0, to: k });
  }
  return all;
}

function Practice({ a, open }: { a: Atlas; open: Extract<Open, { page: 'practice' }> }) {
  const { now: passage, next, fromList } = open;
  const id = idOfRange(a, passage.v, passage.span);
  const at = locate(a, passage.v);
  const [text, setText] = useState<ChapterText | 'failed' | null>(null);
  // What has come back starts as a whole, with every word hidden.
  const [review] = useState(() => (learning.peek()[id]?.step ?? 0) > 0);
  const [known] = useState(() => (passage.span > 1 ? knownFrom(id) : 0));
  /** Which stage, and which round of it; null until the reader has moved on from where it opened. */
  const [place, setPlace] = useState<{ stage: number; round: number } | null>(null);
  const [peeked, setPeeked] = useState<ReadonlySet<string>>(new Set());
  const [checking, setChecking] = useState(false);
  const [back, setBack] = useState<{ day: string; had: boolean } | null>(null);
  const [choosing, setChoosing] = useState(false);
  const main = useRef<HTMLButtonElement>(null);
  const body = useRef<HTMLDivElement>(null);

  useEffect(() => {
    let live = true;
    loadChapter(a, at.book, at.chapter).then(
      (t) => live && setText(t),
      () => live && setText('failed'),
    );
    return () => {
      live = false;
    };
  }, []);
  // The next thing to press keeps the focus as the buttons change.
  useEffect(() => main.current?.focus({ preventScroll: true }), [text, checking, back, place, choosing]);
  // Every new stretch is read from its top.
  useEffect(() => body.current?.scrollTo(0, 0), [place?.stage, checking, back]);

  const verses = useMemo(
    () =>
      text && text !== 'failed'
        ? Array.from({ length: passage.span }, (_, i) => ({ n: at.verse + i, ...cut(text, at.verse + i) }))
            .filter((x) => x.words > 0)
            .map((x) => ({ ...x, order: hidingOrder(x.words, passage.v + x.n - at.verse) }))
        : [],
    [text],
  );
  if (!text || text === 'failed' || !verses.length) return <p class="mine-body muted">{text === 'failed' ? NOT_LOADED : '…'}</p>;
  if (choosing)
    return (
      <Choose
        a={a}
        text={text}
        now={passage}
        cancel={() => setChoosing(false)}
        done={(p) => {
          if (p.v === passage.v && p.span === passage.span) setChoosing(false);
          else practice([p], fromList);
        }}
      />
    );

  const one = verses.length === 1;
  const stages = stagesOf(verses.length);
  const end = stages.length - 1;
  /** How many words of each verse every round of a stage hides. */
  const roundsOf = (s: number): number[][] => {
    const part = verses.slice(stages[s].from, stages[s].to + 1);
    return one ? rounds(part[0].words).map((n) => [n]) : PASSAGE_ROUNDS.map((share) => part.map((x) => Math.ceil(x.words * share)));
  };
  // Verses that belong together are said from memory at once; a new one is read first.
  const opening = (s: number) => ({ stage: s, round: stages[s].from === stages[s].to ? 0 : roundsOf(s).length - 1 });
  // Kept places count the passage's verses, some of which the BSB may leave out.
  const learned = verses.filter((x) => x.n < at.verse + known).length;
  const begin = review ? { stage: end, round: roundsOf(end).length - 1 } : opening(learned >= verses.length ? end : stages.findIndex((s) => s.from === learned && s.to === learned));
  const { stage, round } = place ?? begin;
  const { from, to } = stages[stage];
  const part = verses.slice(from, to + 1);
  const steps = roundsOf(stage);
  const last = steps.length - 1;
  const alone = from === to;

  const move = (p: { stage: number; round: number }) => {
    // The first blanks are where learning begins, so just looking keeps nothing.
    if (p.round > 0 || p.stage > stage) startLearning(id);
    setPlace(p);
    setPeeked(new Set());
  };
  const onward = () => {
    move(opening(stage + 1));
    // The verse is learned once it has been joined to those before it.
    if (!one && (from === 0 || !alone)) reached(id, verses[to].n - at.verse + 1);
  };
  const peek = (w: string) => {
    const s = new Set(peeked);
    if (!s.delete(w)) s.add(w);
    setPeeked(s);
  };
  const finish = (had: boolean) => {
    startLearning(id);
    if (!one) reached(id, passage.span);
    setBack({ day: said(id, had), had });
  };
  const again = () => {
    setBack(null);
    setChecking(false);
    move({ stage: end, round: 0 });
  };

  const upTo = (k: number) => `verses ${verses[0].n} ${k === 1 ? 'and' : 'to'} ${verses[k].n}`;
  const which = one ? '' : alone ? `Verse ${verses[to].n}. ` : '';
  const say = back
    ? `${back.had ? 'Well done.' : 'That is all right. It takes time.'} It comes back ${whenDue(back.day)}.`
    : checking
      ? 'Did you have it?'
      : round === 0
        ? `${!place && learned > 0 && alone ? `You have ${learned === 1 ? `verse ${verses[0].n}` : upTo(learned - 1)} already. ` : ''}${which}Read it out loud, once or twice.`
        : round < last
          ? `${which}Say it out loud. ${S.TAP} a blank to see the word.`
          : `${stage === end ? 'Now all of it' : alone ? `Now all of verse ${verses[to].n}` : `Now ${upTo(to)} together`}, out loud. ${S.TAP} a blank if you are stuck.`;

  return (
    <div class="mine-body" ref={body}>
      <p class="mine-say" aria-live="polite">
        {say}
      </p>
      <blockquote class="mine-verse">
        {part.map((x, k) => {
          const hidden = new Set(checking || back ? [] : x.order.slice(0, steps[round][k]));
          return x.lines.map((l, i) => (
            <span key={`${x.n}.${i}`} class={`mine-line${l.indent ? ' mine-in' : ''}${l.title ? ' mine-title' : ''}`}>
              {!one && !l.title && !x.lines.slice(0, i).some((y) => !y.title) && <sup class="mine-n">{x.n}</sup>}
              {l.pieces.map((p, j) => {
                const w = `${x.n}.${p.word}`;
                return !hidden.has(p.word) ? (
                  <span key={j}>{p.text}</span>
                ) : (
                  <button key={j} type="button" class="mine-blank" data-seen={peeked.has(w)} onClick={() => peek(w)} aria-label={peeked.has(w) ? p.text : 'Hidden word'}>
                    {p.text}
                  </button>
                );
              })}
            </span>
          ));
        })}
      </blockquote>
      <p class="mine-credit">Berean Standard Bible</p>
      {!place && !checking && !back && !next.length && (
        <button type="button" class="mine-link mine-more" onClick={() => setChoosing(true)}>
          {passage.span > 1 ? 'Change the verses' : 'Add more verses'}
        </button>
      )}
      {one ? (
        <div class="mine-dots" role="img" aria-label={`Step ${round + 1} of ${steps.length}`}>
          {steps.map((_, i) => (
            <i key={i} data-on={i <= round} />
          ))}
        </div>
      ) : (
        <div class="mine-bar" role="img" aria-label={alone ? `Verse ${to + 1} of ${verses.length}` : `The first ${to + 1} of ${verses.length} verses together`}>
          <i style={{ width: `${back ? 100 : ((stage + (round + 1) / steps.length) / stages.length) * 100}%` }} />
        </div>
      )}
      <div class="mine-go">
        {back ? (
          <>
            {next.length > 0 ? (
              <button ref={main} type="button" class="mine-main" onClick={() => practice(next, fromList)}>
                Next: {rangeLabel(a, next[0].v, next[0].span)}
              </button>
            ) : (
              <button ref={main} type="button" class="mine-main" onClick={fromList ? () => (mineOpen.value = { page: 'list' }) : close}>
                Done
              </button>
            )}
            <button type="button" class="mine-second" onClick={again}>
              Practice again
            </button>
          </>
        ) : checking ? (
          <>
            <button ref={main} type="button" class="mine-main" onClick={() => finish(true)}>
              I had it
            </button>
            <button type="button" class="mine-second" onClick={() => finish(false)}>
              Not yet
            </button>
          </>
        ) : (
          <>
            {round < last ? (
              <button ref={main} type="button" class="mine-main" onClick={() => move({ stage, round: round + 1 })}>
                {round === last - 1 ? 'Hide them all' : round > 0 ? 'Hide more words' : one ? 'Hide a few words' : 'Hide half the words'}
              </button>
            ) : stage === end ? (
              <button ref={main} type="button" class="mine-main" onClick={() => setChecking(true)}>
                Check it
              </button>
            ) : (
              <button ref={main} type="button" class="mine-main" onClick={onward}>
                {alone && to > 0 ? `Say ${upTo(to)} together` : `Next: verse ${verses[to + 1].n}`}
              </button>
            )}
            {round > 0 ? (
              <button type="button" class="mine-second" onClick={() => move({ stage, round: round - 1 })}>
                Show more words
              </button>
            ) : (
              place &&
              alone &&
              stage > 0 && (
                <button type="button" class="mine-second" onClick={() => move({ stage: stage - 1, round: roundsOf(stage - 1).length - 1 })}>
                  Back
                </button>
              )
            )}
          </>
        )}
      </div>
    </div>
  );
}

/** Everything the reader keeps, as a plain text file. */
function saveCopy(a: Atlas, verses: [string, Passage][], own: [string, number][], lit: [string, number][]): void {
  const lines = ['My verses and notes, from Bible Atlas', ''];
  if (verses.length) lines.push('Verses I am memorizing', ...verses.map(([, p]) => rangeLabel(a, p.v, p.span)), '');
  if (lit.length) lines.push('Verses I highlighted', ...lit.map(([, v]) => label(a, v)), '');
  if (own.length) lines.push('My notes', '');
  for (const [id, v] of own) lines.push(label(a, v), notes.peek()[id].text.trim(), '');
  const url = URL.createObjectURL(new Blob([lines.join('\r\n')], { type: 'text/plain;charset=utf-8' }));
  const link = document.createElement('a');
  link.href = url;
  link.download = 'my-verses-and-notes.txt';
  link.click();
  window.setTimeout(() => URL.revokeObjectURL(url), 10_000);
}

function List({ a }: { a: Atlas }) {
  /** Kept names as verses, in Bible order. */
  const inOrder = (ids: string[]) =>
    ids
      .map((id): [string, number | null] => [id, fromOsis(a, id)])
      .filter((x): x is [string, number] => x[1] !== null)
      .sort((x, y) => x[1] - y[1]);
  const verses = Object.keys(learning.value)
    .map((id): [string, Passage | null] => [id, passageOf(a, id)])
    .filter((x): x is [string, Passage] => x[1] !== null)
    .sort(([, x], [, y]) => x.v - y.v || x.span - y.span);
  const when = (id: string): string => {
    const over = coveredBy(id);
    const whole = over && passageOf(a, over);
    if (whole) return `Part of ${rangeLabel(a, whole.v, whole.span)}`;
    const l = learning.value[id];
    return l.due <= today.value ? 'Ready to practice' : `Comes back ${whenDue(l.due)}`;
  };
  const own = inOrder(Object.keys(notes.value));
  const lit = inOrder(Object.keys(highlights.value));
  const go = (v: number) => {
    close();
    if (openPanel.peek()) closeExtra('navigate');
    S.selectVerse(v);
    S.mobilePane.value = 'read';
  };
  return (
    <div class="mine-body">
      {verses.length > 0 && (
        <section>
          <h3>Verses you are memorizing</h3>
          <ul class="mine-list">
            {verses.map(([id, p]) => {
              const name = rangeLabel(a, p.v, p.span);
              return (
              <li key={id}>
                <button type="button" class="mine-ref" onClick={() => go(p.v)}>
                  {name}
                </button>
                <span class="mine-when">{when(id)}</span>
                <span class="mine-acts">
                  <button type="button" class="btn" onClick={() => practice([p], true)} aria-label={`Practice ${name}`}>
                    Practice
                  </button>
                  <button type="button" class="mine-link" onClick={() => removeLearning(id)} aria-label={`Take ${name} off your list`}>
                    Remove
                  </button>
                </span>
              </li>
              );
            })}
          </ul>
        </section>
      )}
      <Removed kind="learning" />
      {own.length > 0 && (
        <section>
          <h3>Your notes</h3>
          <ul class="mine-list">
            {own.map(([id, v]) => (
              <li key={id}>
                <button type="button" class="mine-ref" onClick={() => go(v)}>
                  {label(a, v)}
                </button>
                <span class="mine-acts">
                  <button type="button" class="mine-link" onClick={() => removeNote(id)} aria-label={`Delete your note on ${label(a, v)}`}>
                    Delete
                  </button>
                </span>
                <p class="mine-text">{notes.value[id].text}</p>
              </li>
            ))}
          </ul>
        </section>
      )}
      <Removed kind="note" />
      {lit.length > 0 && (
        <section>
          <h3>Your highlights</h3>
          <ul class="mine-list">
            {lit.map(([id, v]) => (
              <li key={id}>
                <button type="button" class="mine-ref" onClick={() => go(v)}>
                  <span class="mine-lit" style={{ '--hl': highlights.value[id].color }}>
                    {label(a, v)}
                  </span>
                </button>
                <span class="mine-acts">
                  <button type="button" class="mine-link" onClick={() => removeHighlight(id)} aria-label={`Take the highlight off ${label(a, v)}`}>
                    Remove
                  </button>
                </span>
              </li>
            ))}
          </ul>
        </section>
      )}
      <Removed kind="highlight" />
      {verses.length + own.length + lit.length > 0 ? (
        <div class="mine-foot">
          <p>
            <WhereKept /> Clearing the browser’s data deletes them, so save a copy of anything you want to keep.
          </p>
          <button type="button" class="btn" onClick={() => saveCopy(a, verses, own, lit)}>
            Save a copy
          </button>
        </div>
      ) : (
        !removed.value && <p class="muted">Nothing is kept here now.</p>
      )}
    </div>
  );
}

export function Mine({ a }: { a: Atlas }) {
  const o = mineOpen.value;
  if (!o) return null;
  return (
    <Window title={o.page === 'list' ? 'Your verses and notes' : rangeLabel(a, o.now.v, o.now.span)}>
      {o.page === 'list' ? <List a={a} /> : <Practice key={`${o.now.v}+${o.now.span}`} a={a} open={o} />}
    </Window>
  );
}
