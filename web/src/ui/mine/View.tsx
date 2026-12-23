// The reader's own windows, fetched when one opens: practicing a verse by
// heart, and the list of verses and notes.
//
// Practice: the verse is read in full, then a few of its words are hidden, then
// more, until all are. The reader says it out loud and taps a blank to peek.
// Nothing listens and nothing is graded: the reader says whether they had it,
// and that decides the day it comes back (data/mine.ts). The words are always
// the BSB's, whichever translation is open: the NET and the ESV may not be kept.

import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'preact/hooks';
import type { ComponentChildren } from 'preact';
import { type Atlas, label, locate } from '../../data/atlas';
import { highlights, idOf, learning, notes, removeHighlight, removeLearning, removeNote, removed, said, startLearning, today, whenDue } from '../../data/mine';
import { type ChapterText, loadChapter } from '../../data/text';
import * as S from '../../state';
import { fromOsis } from '../../url';
import { NOT_LOADED } from '../common';
import { closeExtra, openPanel } from '../extras/open';
import { Removed, WhereKept } from './index';
import { type Open, mineOpen, practice } from './state';
import { cut, hidingOrder, rounds } from './words';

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

function Practice({ a, open }: { a: Atlas; open: Extract<Open, { page: 'practice' }> }) {
  const { v, next, fromList } = open;
  const id = idOf(a, v);
  const at = locate(a, v);
  const [text, setText] = useState<ChapterText | 'failed' | null>(null);
  // A verse that has come back starts with every word hidden.
  const [round, setRound] = useState(() => ((learning.peek()[id]?.step ?? 0) > 0 ? Infinity : 0));
  const [peeked, setPeeked] = useState<ReadonlySet<number>>(new Set());
  const [checking, setChecking] = useState(false);
  const [back, setBack] = useState<{ day: string; had: boolean } | null>(null);
  const main = useRef<HTMLButtonElement>(null);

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
  useEffect(() => main.current?.focus({ preventScroll: true }), [text, checking, back]);

  const verse = useMemo(() => (text && text !== 'failed' ? cut(text, at.verse) : null), [text]);
  const order = useMemo(() => hidingOrder(verse?.words ?? 0, v), [verse]);
  if (!verse) return <p class="mine-body muted">{text === 'failed' ? NOT_LOADED : '…'}</p>;

  const steps = rounds(verse.words);
  const last = steps.length - 1;
  const now = Math.min(round, last);
  const hidden = new Set(checking || back ? [] : order.slice(0, steps[now]));
  const to = (r: number) => {
    setRound(r);
    setPeeked(new Set());
  };
  const peek = (w: number) => {
    const s = new Set(peeked);
    if (!s.delete(w)) s.add(w);
    setPeeked(s);
  };
  const finish = (had: boolean) => {
    startLearning(id);
    setBack({ day: said(id, had), had });
  };
  const again = () => {
    setBack(null);
    setChecking(false);
    to(0);
  };

  const say = back
    ? `${back.had ? 'Well done.' : 'That is all right. It takes time.'} It comes back ${whenDue(back.day)}.`
    : checking
      ? 'Did you have it?'
      : now === 0
        ? 'Read it out loud, once or twice.'
        : now === last
          ? `Now all of it, out loud. ${S.TAP} a blank if you are stuck.`
          : `Say it out loud. ${S.TAP} a blank to see the word.`;

  return (
    <div class="mine-body">
      <p class="mine-say" aria-live="polite">
        {say}
      </p>
      <blockquote class="mine-verse">
        {verse.lines.map((l, i) => (
          <span key={i} class={`mine-line${l.indent ? ' mine-in' : ''}${l.title ? ' mine-title' : ''}`}>
            {l.pieces.map((p, j) =>
              !hidden.has(p.word) ? (
                <span key={j}>{p.text}</span>
              ) : (
                <button key={j} type="button" class="mine-blank" data-seen={peeked.has(p.word)} onClick={() => peek(p.word)} aria-label={peeked.has(p.word) ? p.text : 'Hidden word'}>
                  {p.text}
                </button>
              ),
            )}
          </span>
        ))}
      </blockquote>
      <p class="mine-credit">Berean Standard Bible</p>
      <div class="mine-dots" role="img" aria-label={`Step ${now + 1} of ${steps.length}`}>
        {steps.map((_, i) => (
          <i key={i} data-on={i <= now} />
        ))}
      </div>
      <div class="mine-go">
        {back ? (
          <>
            {next.length > 0 ? (
              <button ref={main} type="button" class="mine-main" onClick={() => practice(next, fromList)}>
                Next: {label(a, next[0])}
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
            {now === last ? (
              <button ref={main} type="button" class="mine-main" onClick={() => setChecking(true)}>
                Check it
              </button>
            ) : (
              <button
                ref={main}
                type="button"
                class="mine-main"
                onClick={() => {
                  // The first blanks are where learning begins, so just looking keeps nothing.
                  startLearning(id);
                  to(now + 1);
                }}
              >
                {now === 0 ? 'Hide a few words' : now === last - 1 ? 'Hide them all' : 'Hide more words'}
              </button>
            )}
            {now > 0 && (
              <button type="button" class="mine-second" onClick={() => to(now - 1)}>
                Show more words
              </button>
            )}
          </>
        )}
      </div>
    </div>
  );
}

/** Everything the reader keeps, as a plain text file. */
function saveCopy(a: Atlas, verses: [string, number][], own: [string, number][], lit: [string, number][]): void {
  const lines = ['My verses and notes, from Bible Atlas', ''];
  if (verses.length) lines.push('Verses I am memorizing', ...verses.map(([, v]) => label(a, v)), '');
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
  const verses = inOrder(Object.keys(learning.value));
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
            {verses.map(([id, v]) => (
              <li key={id}>
                <button type="button" class="mine-ref" onClick={() => go(v)}>
                  {label(a, v)}
                </button>
                <span class="mine-when">{learning.value[id].due <= today.value ? 'Ready to practice' : `Comes back ${whenDue(learning.value[id].due)}`}</span>
                <span class="mine-acts">
                  <button type="button" class="btn" onClick={() => practice([v], true)} aria-label={`Practice ${label(a, v)}`}>
                    Practice
                  </button>
                  <button type="button" class="mine-link" onClick={() => removeLearning(id)} aria-label={`Take ${label(a, v)} off your list`}>
                    Remove
                  </button>
                </span>
              </li>
            ))}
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
    <Window title={o.page === 'list' ? 'Your verses and notes' : label(a, o.v)}>
      {o.page === 'list' ? <List a={a} /> : <Practice key={o.v} a={a} open={o} />}
    </Window>
  );
}
