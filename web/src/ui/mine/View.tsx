// The reader's own windows, fetched when one opens: practicing a verse by
// heart, and the list of verses and notes.
//
// Practice: the verse is read in full, then a few of its words are hidden, then
// more, until all are. The reader says it out loud and taps a blank to peek.
// It can be read out and listened to (aloud.ts), but nothing is graded: the
// reader says whether they had it, and that decides the day it comes back (data/mine.ts). The words are always
// the BSB's, whichever translation is open: the NET and the ESV may not be kept.
//
// Several verses in a row can be learned as one. They are all on the screen
// together, words are hidden across all of them, and they come back as one.

import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'preact/hooks';
import { type Atlas, label, locate, rangeLabel } from '../../data/atlas';
import { coveredBy, highlights, idOfRange, learning, notes, removeHighlight, removeLearning, removeNote, removed, said, startLearning, today, whenDue } from '../../data/mine';
import { type ChapterText, loadChapter } from '../../data/text';
import * as S from '../../state';
import { fromOsis } from '../../url';
import { NOT_LOADED } from '../common';
import { Window } from '../Window';
import { closeExtra, openPanel } from '../extras/open';
import { Removed, WhereKept } from './index';
import { type Open, type Passage, mineOpen, passageOf, practice } from './state';
import * as A from './aloud';
import { phrases, wordsOf } from './phrases';
import { SHARES, cut, hidingOrder, rounds } from './words';

const close = () => (mineOpen.value = null);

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

const SPEAKER = (
  <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
    <path d="M2 6h2.6L8 3v10L4.6 10H2zM10.5 5.8a3 3 0 0 1 0 4.4M12.5 3.8a6 6 0 0 1 0 8.4" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round" />
  </svg>
);
const MIC = (
  <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
    <path d="M8 1.8a2 2 0 0 1 2 2v3.7a2 2 0 0 1-4 0V3.8a2 2 0 0 1 2-2zM3.7 7.5a4.3 4.3 0 0 0 8.6 0M8 11.8v2.4" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round" />
  </svg>
);

/** What the reader agrees to before the first time the browser listens. */
function Ask() {
  const what = A.asking.value;
  return (
    <div class="mine-ask" role="group" aria-label="Before it listens">
      <p>
        {what === 'send' ? (
          <>
            To follow along, this browser turns your voice into words, and may send it to {A.MAKER} to do that. Bible Atlas keeps nothing you say.
          </>
        ) : (
          <>To follow along on this device, the browser first downloads its English speech file, once. Your voice then stays here, and Bible Atlas keeps nothing you say.</>
        )}
      </p>
      <div class="mine-go">
        <button type="button" class="mine-main" disabled={what === 'downloading'} onClick={() => void A.agree()}>
          {what === 'send' ? 'Go on and listen' : what === 'download' ? 'Download it' : 'Downloading…'}
        </button>
        <button type="button" class="mine-second" onClick={A.clear}>
          Not now
        </button>
      </div>
    </div>
  );
}

function Practice({ a, open }: { a: Atlas; open: Extract<Open, { page: 'practice' }> }) {
  const { now: passage, next, fromList } = open;
  const id = idOfRange(a, passage.v, passage.span);
  const at = locate(a, passage.v);
  const [text, setText] = useState<ChapterText | 'failed' | null>(null);
  // What has come back starts with every word hidden.
  const [round, setRound] = useState(() => ((learning.peek()[id]?.step ?? 0) > 0 ? Infinity : 0));
  /** Nothing pressed yet, so the verses may still be chosen. */
  const [fresh, setFresh] = useState(true);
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
  useEffect(() => main.current?.focus({ preventScroll: true }), [text, checking, back, choosing]);
  // Each round is said from the top.
  useEffect(() => body.current?.scrollTo(0, 0), [round, checking, back]);

  const verses = useMemo(
    () =>
      text && text !== 'failed'
        ? Array.from({ length: passage.span }, (_, i) => ({ n: at.verse + i, ...cut(text, at.verse + i) }))
            .filter((x) => x.words > 0)
            .map((x) => ({ ...x, order: hidingOrder(x.words, passage.v + x.n - at.verse) }))
        : [],
    [text],
  );
  const lines = useMemo(() => verses.flatMap((x) => x.lines), [verses]);
  /** The passage's number of each verse's first word. */
  const firsts = useMemo(() => verses.map((_, i) => verses.slice(0, i).reduce((n, x) => n + x.words, 0)), [verses]);
  // Reading and listening end with the window.
  useEffect(() => A.clear, []);
  const doing = A.doing.value;
  const lit = A.phrase.value;
  const place = lit ? lit[0] : doing === 'listening' ? A.reached.value : -1;
  // The words being read or said stay in sight.
  useEffect(() => {
    if (place < 0) return;
    const box = body.current?.getBoundingClientRect();
    const word = body.current?.querySelector(`[data-w="${place}"]`);
    const at = word?.getBoundingClientRect();
    if (box && at && (at.top < box.top + 60 || at.bottom > box.bottom - 190)) word!.scrollIntoView({ block: 'center', behavior: 'smooth' });
  }, [place]);
  // From memory, saying it to the end is what "Check it" is for.
  const whole = useRef(false);
  useEffect(() => {
    if (doing === 'said' && whole.current) setChecking(true);
  }, [doing]);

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

  /** How many words of each verse every round hides. */
  const steps = verses.length === 1 ? rounds(verses[0].words).map((n) => [n]) : SHARES.map((share) => verses.map((x) => Math.ceil(x.words * share)));
  const last = steps.length - 1;
  const now = Math.min(round, last);
  const to = (n: number) => {
    A.clear();
    // The first blanks are where learning begins, so just looking keeps nothing.
    if (n > 0) startLearning(id);
    setFresh(false);
    setRound(n);
    setPeeked(new Set());
  };
  const peek = (w: string) => {
    const s = new Set(peeked);
    if (!s.delete(w)) s.add(w);
    setPeeked(s);
  };
  const finish = (had: boolean) => {
    A.clear();
    startLearning(id);
    setBack({ day: said(id, had), had });
  };
  const again = () => {
    A.clear();
    setBack(null);
    setChecking(false);
    to(0);
  };

  const on = A.isOn();
  const speak = () => {
    setFresh(false);
    whole.current = now === last;
    void A.listen(wordsOf(lines), now === last);
  };
  /** What is being read or heard, before anything the round has to say. */
  const aloud =
    A.trouble.value ??
    (doing === 'reading'
      ? 'Listen.'
      : doing === 'your-turn'
        ? 'Now you say it.'
        : doing === 'opening'
          ? 'Getting ready to listen.'
          : doing === 'listening' || doing === 'finishing'
            ? now === last
              ? 'Say it out loud. Pause, and the next word shows.'
              : 'Say it out loud. Each word lights up when heard.'
            : doing === 'said' && !checking
              ? 'You said it. Say it again, or go on.'
              : null);

  const say = back
    ? `${back.had ? 'Well done.' : 'That is all right. It takes time.'} It comes back ${whenDue(back.day)}.`
    : checking
      ? 'Did you have it?'
      : (aloud ??
        (now === 0
          ? 'Read it out loud, once or twice.'
          : now === last
            ? `Now all of it, out loud. ${S.TAP} a blank if you are stuck.`
            : `Say it out loud. ${S.TAP} a blank to see the word.`));

  return (
    <div class="mine-body" ref={body}>
      <p class="mine-say mine-top" aria-live="polite">
        {say}
      </p>
      <blockquote class="mine-verse">
        {verses.map((x, k) => {
          const hidden = new Set(checking || back ? [] : x.order.slice(0, steps[now][k]));
          return x.lines.map((l, i) => (
            <span key={`${x.n}.${i}`} class={`mine-line${l.indent ? ' mine-in' : ''}${l.title ? ' mine-title' : ''}`}>
              {verses.length > 1 && !l.title && !x.lines.slice(0, i).some((y) => !y.title) && <sup class="mine-n">{x.n}</sup>}
              {l.pieces.map((p, j) => {
                const w = `${x.n}.${p.word}`;
                if (p.word < 0) return <span key={j}>{p.text}</span>;
                const all = firsts[k] + p.word;
                const spoken = !back && (A.heard.value.has(all) || (lit !== null && all >= lit[0] && all < lit[1]));
                const seen = peeked.has(w) || spoken || A.shown.value.has(all);
                return !hidden.has(p.word) ? (
                  <span key={j} data-w={all} class={spoken ? 'mine-heard' : undefined}>
                    {p.text}
                  </span>
                ) : (
                  <button key={j} type="button" class="mine-blank" data-w={all} data-seen={seen} data-heard={spoken} onClick={() => peek(w)} aria-label={seen ? p.text : 'Hidden word'}>
                    {p.text}
                  </button>
                );
              })}
            </span>
          ));
        })}
      </blockquote>
      <p class="mine-credit">Berean Standard Bible</p>
      {fresh && !on && !checking && !back && !next.length && (
        <button type="button" class="mine-link mine-more" onClick={() => setChoosing(true)}>
          {passage.span > 1 ? 'Change the verses' : 'Add more verses'}
        </button>
      )}
      <div class="mine-foot-go">
        <div class="mine-tools">
          {A.canRead && !on && !checking && !back && !A.asking.value && (
            <button type="button" class="mine-tool" data-aloud="hear" onClick={() => void A.read(phrases(lines))} title="The device reads it a phrase at a time, and waits while you say it back">
              {SPEAKER} Hear it
            </button>
          )}
          <div class="mine-dots" role="img" aria-label={`Step ${now + 1} of ${steps.length}`}>
            {steps.map((_, i) => (
              <i key={i} data-on={i <= now} />
            ))}
          </div>
          {A.canListen && !on && !checking && !back && !A.asking.value && (
            <button type="button" class="mine-tool" data-aloud="say" onClick={speak} title="The words light up as you say them">
              {MIC} Say it
            </button>
          )}
        </div>
        {A.asking.value ? (
          <Ask />
        ) : (
          <div class="mine-go">
            {on ? (
              <>
                {doing === 'reading' || doing === 'your-turn' ? (
                  <button type="button" class="mine-main" onClick={A.clear}>
                    Stop
                  </button>
                ) : (
                  <>
                    <button type="button" class="mine-main" disabled={doing !== 'listening'} onClick={A.finish}>
                      I said it
                    </button>
                    <button type="button" class="mine-second" onClick={A.clear}>
                      Stop
                    </button>
                  </>
                )}
              </>
            ) : back ? (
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
                {now < last ? (
                  <button ref={main} type="button" class="mine-main" onClick={() => to(now + 1)}>
                    {now === 0 ? 'Hide a few words' : now === last - 1 ? 'Hide them all' : 'Hide more words'}
                  </button>
                ) : (
                  <button ref={main} type="button" class="mine-main" onClick={() => setChecking(true)}>
                    Check it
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
    <Window close={close} title={o.page === 'list' ? 'Your verses and notes' : rangeLabel(a, o.now.v, o.now.span)}>
      {o.page === 'list' ? <List a={a} /> : <Practice key={`${o.now.v}+${o.now.span}`} a={a} open={o} />}
    </Window>
  );
}
