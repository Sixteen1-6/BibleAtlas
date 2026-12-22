// The player bar, the full player (cover, words, controls) and the window
// where recordings are added. Fetched only once a reader has or wants them.

import { computed, useSignal, useSignalEffect } from '@preact/signals';
import type { ComponentChildren } from 'preact';
import { useEffect, useLayoutEffect, useRef, useState } from 'preact/hooks';
import { type Atlas, chapterName, chapterRange } from '../../data/atlas';
import { type Added, type Kept, type Line, OwnAudioError, add, coverOf, forget, kept } from '../../data/own-audio';
import * as S from '../../state';
import * as P from './player';
import { full, hasOwn, now, own, playing, windowOpen } from './state';
import './own-audio.css';

export { prepare } from './player';

async function refresh(): Promise<void> {
  own.value = await kept();
  hasOwn.value = own.value.size > 0;
}
void refresh().then(P.comeBack, () => {});

/** The Listen button: play this chapter from where it was left, or pause it. */
export function listen(book: number, chapter: number): void {
  const n = now.peek();
  if (n?.book === book && n.chapter === chapter) P.toggle();
  else void P.open(book, chapter, P.placeIn(book, chapter));
}

const clock = (s: number) => {
  const t = Math.max(0, Math.round(s));
  const mm = Math.floor(t / 60) % 60;
  const ss = String(t % 60).padStart(2, '0');
  return t >= 3600 ? `${Math.floor(t / 3600)}:${String(mm).padStart(2, '0')}:${ss}` : `${mm}:${ss}`;
};
const size = (n: number) => (n >= 1e9 ? `${(n / 1e9).toFixed(1)} GB` : `${Math.max(1, Math.round(n / 1e6))} MB`);
const count = (n: number, one: string) => `${n.toLocaleString()} ${one}${n === 1 ? '' : 's'}`;

const icon = (path: string, box = 24) => (
  <svg width="24" height="24" viewBox={`0 0 ${box} ${box}`} aria-hidden="true">
    <path d={path} fill="currentColor" />
  </svg>
);
const PLAY = icon('M7 4.6v14.8c0 .8.9 1.3 1.5.8l11.3-7.4c.6-.4.6-1.2 0-1.6L8.5 3.800C7.9 3.3 7 3.8 7 4.600z');
const PAUSE = icon('M6.5 4h3.200c.4 0 .8.4.8.8v14.400c0 .4-.4.8-.8.8H6.500a.8.8 0 0 1-.8-.8V4.800c0-.4.4-.8.8-.8zm7.8 0h3.200c.4 0 .8.4.8.8v14.400c0 .4-.4.8-.8.8h-3.200a.8.8 0 0 1-.8-.8V4.800c0-.4.4-.8.8-.8z');
const PREV = icon('M6 5h2v6.200l9.5-6.100c.5-.3 1.1 0 1.1.6v12.600c0 .6-.6.9-1.1.6L8 12.800V19H6z');
const NEXT = icon('M18 5h-2v6.200L6.5 5.100c-.5-.3-1.1 0-1.1.6v12.600c0 .6.6.9 1.1.6l9.5-6.100V19h2z');

/** A window over the page. Keys pressed in it stay in it. */
function Dialog({ name, label, close, children }: { name: string; label: string; close: () => void; children: ComponentChildren }) {
  const box = useRef<HTMLDialogElement>(null);
  // Before the effects inside it, which measure what is on screen.
  useLayoutEffect(() => {
    const d = box.current;
    if (!d || d.open) return;
    d.showModal();
    // Not its first button, which would show a focus ring nobody asked for.
    d.focus();
  }, []);
  return (
    <dialog
      ref={box}
      class={name}
      tabIndex={-1}
      aria-label={label}
      onClose={close}
      onCancel={(e) => {
        e.preventDefault();
        close();
      }}
      onKeyDown={(e) => e.stopPropagation()}
      onClick={(e) => e.target === box.current && close()}
    >
      {children}
    </dialog>
  );
}

function Cover({ url, name }: { url: string | null; name: string }) {
  return url ? (
    <img src={url} alt="" draggable={false} />
  ) : (
    <span class="oa-nocover" aria-hidden="true">
      {name}
    </span>
  );
}

const PlayButton = ({ cls }: { cls: string }) => (
  <button class={cls} onClick={P.toggle} aria-label={playing.value ? 'Pause' : 'Play'}>
    {playing.value ? PAUSE : PLAY}
  </button>
);

function Bar({ a }: { a: Atlas }) {
  const n = now.value!;
  const b = a.books[n.book];
  return (
    <section class="oa-bar" aria-label="Your own audio">
      <span class="oa-gone" style={{ width: `${P.length.value ? (100 * P.at.value) / P.length.value : 0}%` }} />
      <button class="oa-what" onClick={() => (full.value = true)} aria-label={`Open the player: ${chapterName(b)} ${n.chapter}`}>
        <span class="oa-thumb">
          <Cover url={P.cover.value} name={b.name} />
        </span>
        <span class="oa-title">
          <b>
            {chapterName(b)} {n.chapter}
          </b>
          <span>{P.trouble.value ?? (P.length.value ? `${clock(P.at.value)} of ${clock(P.length.value)}` : 'Opening…')}</span>
        </span>
      </button>
      <PlayButton cls="oa-round" />
      <button class="oa-x" onClick={P.close} aria-label="Stop and put the player away">
        ×
      </button>
    </section>
  );
}

/** The line being said: the last one that has begun. */
function lineAt(lines: Line[], t: number): number {
  let lo = 0;
  let hi = lines.length;
  while (lo < hi) {
    const mid = (lo + hi) >> 1;
    if (lines[mid][0] <= t + 0.15) lo = mid + 1;
    else hi = mid;
  }
  return lo - 1;
}

/** The verse being read, when the words say: a heading keeps the verse before it. */
const verseNow = computed(() => {
  const lines = P.words.value;
  for (let i = lineAt(lines, P.at.value); i >= 0; i--) if (lines[i][3]) return lines[i][3]!;
  return 0;
});

/** Lights the verse being read in the chapter's own text, and keeps it in view
 *  until the reader scrolls on their own. One style rule, so nothing in the
 *  reader is drawn again as the reading goes on (as pointing.ts does). */
function ReadAlong({ a }: { a: Atlas }) {
  const v = useSignal(-1);
  const free = useRef(0);
  useSignalEffect(() => {
    const n = now.value;
    const r = S.reading.value;
    const verse = verseNow.value;
    const here = n && verse && n.book === r.book && n.chapter === r.chapter;
    const [from, to] = here ? chapterRange(a, n.book, n.chapter) : [0, 0];
    v.value = here && from + verse - 1 < to ? from + verse - 1 : -1;
  });
  useEffect(() => {
    const hold = (e: Event) => {
      if (e.target instanceof Element && e.target.closest('.reader')) free.current = Date.now() + 8000;
    };
    const events = ['wheel', 'touchmove', 'pointerdown', 'keydown'] as const;
    for (const ev of events) document.addEventListener(ev, hold, { passive: true });
    return () => {
      for (const ev of events) document.removeEventListener(ev, hold);
    };
  }, []);
  useSignalEffect(() => {
    const on = v.value;
    if (on < 0 || !playing.value) return;
    const box = document.querySelector<HTMLElement>('.reader');
    const el = box?.querySelector<HTMLElement>(`.verse[data-v="${on}"]`);
    if (!box || !el || Date.now() < free.current) return;
    const r = el.getBoundingClientRect();
    const b = box.getBoundingClientRect();
    if (r.top >= b.top + 8 && r.bottom <= b.top + b.height * 0.75) return;
    const calm = full.peek() || matchMedia('(prefers-reduced-motion: reduce)').matches;
    box.scrollTo({ top: box.scrollTop + r.top - b.top - b.height * 0.16, behavior: calm ? 'auto' : 'smooth' });
  });
  if (v.value < 0) return null;
  const said = `.verse[data-v="${v.value}"]`;
  // Only the verse being read is filled: a chosen one keeps its edge meanwhile.
  return <style>{`${said}{background:var(--accent-soft)}${said}:not(.sel){box-shadow:inset 3px 0 0 var(--lit-edge)}.verse.sel:not(${said}){background:none}`}</style>;
}

function Words() {
  const box = useRef<HTMLDivElement>(null);
  const line = useSignal(lineAt(P.words.peek(), P.at.peek()));
  /** Until when the reader's own scrolling is left alone. */
  const free = useRef(0);
  useSignalEffect(() => {
    line.value = lineAt(P.words.value, P.at.value);
  });
  const lines = P.words.value;
  const cur = line.value;
  const first = useRef(true);
  useEffect(() => {
    const el = box.current?.querySelector<HTMLElement>('[aria-current]');
    if (!box.current || !el || Date.now() < free.current) return;
    const calm = first.current || matchMedia('(prefers-reduced-motion: reduce)').matches;
    first.current = false;
    box.current.scrollTo({ top: el.offsetTop - box.current.clientHeight * 0.38, behavior: calm ? 'auto' : 'smooth' });
  }, [cur, lines]);
  useEffect(() => {
    first.current = true;
    if (cur < 0) box.current?.scrollTo({ top: 0 });
  }, [lines]);
  const hold = () => (free.current = Date.now() + 5000);
  return (
    <div class="oa-words" ref={box} onWheel={hold} onTouchMove={hold}>
      {lines.map((l, i) => (
        <button
          key={i}
          class={i < cur ? 'said' : undefined}
          aria-current={i === cur ? 'true' : undefined}
          onClick={() => {
            free.current = 0;
            P.seek(l[0]);
          }}
        >
          {l[3] && l[3] !== lines[i - 1]?.[3] ? <sup>{l[3]}</sup> : null}
          {l[2]}
        </button>
      ))}
    </div>
  );
}

function Full({ a }: { a: Atlas }) {
  const n = now.value!;
  const b = a.books[n.book];
  const has = P.words.value.length > 0;
  const [big, setBig] = useState(false);
  const large = big || !has;
  const before = P.beside(-1);
  const after = P.beside(1);
  const close = () => (full.value = false);
  const total = P.length.value;
  return (
    <Dialog name="oa-full" label={`${chapterName(b)} ${n.chapter}, your own audio`} close={close}>
      <div class="oa-in" data-large={large}>
        <button class="oa-down" onClick={close} aria-label="Close the player">
          <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true">
            <path d="M5 9l7 7 7-7" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" />
          </svg>
        </button>
        <div class="oa-head">
          <button class="oa-cover" disabled={!has} onClick={() => setBig(!big)} aria-label={large ? 'Show the words' : 'Show the cover larger'}>
            <Cover url={P.cover.value} name={b.name} />
          </button>
          <div class="oa-name">
            <h2>
              {chapterName(b)} {n.chapter}
            </h2>
            <button
              class="oa-read"
              onClick={() => {
                S.reading.value = { book: n.book, chapter: n.chapter };
                S.mobilePane.value = 'read';
                close();
              }}
            >
              Open the chapter ›
            </button>
          </div>
        </div>
        {!large && <Words />}
        {P.trouble.value && <p class="oa-trouble">{P.trouble.value}</p>}
        <div class="oa-foot">
          <input
            type="range"
            min={0}
            max={total || 1}
            step={1}
            value={P.at.value}
            disabled={!total}
            style={{ '--gone': `${total ? (100 * P.at.value) / total : 0}%` }}
            onInput={(e) => P.seek(Number(e.currentTarget.value))}
            aria-label="Place in the chapter"
            aria-valuetext={`${clock(P.at.value)} of ${clock(total)}`}
          />
          <div class="oa-times">
            <span>{clock(P.at.value)}</span>
            <span>{total ? clock(total) : ''}</span>
          </div>
          <div class="oa-keys">
            <button class="oa-rate" onClick={() => P.setRate(P.RATES[(P.RATES.indexOf(P.rate.value) + 1) % P.RATES.length])} aria-label={`Speed: ${P.rate.value} times. Tap to change`}>
              {P.rate.value}×
            </button>
            <button onClick={() => P.move(-1)} disabled={!before} aria-label="Chapter before">
              {PREV}
            </button>
            <PlayButton cls="oa-big" />
            <button onClick={() => P.move(1)} disabled={!after} aria-label="Next chapter">
              {NEXT}
            </button>
            <button class="oa-rate" onClick={() => P.seek(P.at.value - P.SKIP)} aria-label={`Back ${P.SKIP} seconds`}>
              −{P.SKIP}s
            </button>
          </div>
        </div>
      </div>
    </Dialog>
  );
}

// ------------------------------------------------------------ the window

/** An iPhone or iPad with the site open in Safari rather than as an app. */
const IN_SAFARI = /iPhone|iPad|iPod/.test(navigator.userAgent) && !matchMedia('(display-mode: standalone)').matches && !(navigator as { standalone?: boolean }).standalone;
/** Pictures are left out on a phone, where asking for them brings up the photo library first. */
const ACCEPT = `.zip,.mp3,.m4a,.m4b,.aac,.wav,.flac,.ogg,.opus,.vtt,.srt,audio/*,application/zip${S.TOUCH ? '' : ',.jpg,.jpeg,.png,.webp'}`;

function Thumb({ book, name }: { book: number; name: string }) {
  const [url, setUrl] = useState<string | null>(null);
  useEffect(() => {
    let mine: string | null = null;
    let live = true;
    void coverOf(book).then((p) => {
      if (p && live) setUrl((mine = URL.createObjectURL(p)));
    });
    return () => {
      live = false;
      if (mine) URL.revokeObjectURL(mine);
    };
  }, [book]);
  return (
    <span class="oa-thumb">
      <Cover url={url} name={name} />
    </span>
  );
}

function told(got: Added): string {
  const what = [got.chapters && count(got.chapters, 'chapter'), got.words && `words for ${got.words.toLocaleString()}`].filter(Boolean).join(', ');
  return what ? `Added ${what}.` : got.covers ? 'Added the picture.' : 'Nothing in those files could be used.';
}

function OwnWindow({ a }: { a: Atlas }) {
  const pick = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState<{ done: number; total: number } | null>(null);
  const [note, setNote] = useState<{ text: string; bad?: boolean; skipped?: string[] } | null>(null);
  const [sure, setSure] = useState<number | 'all' | null>(null);
  const [round, setRound] = useState(0);
  const all = [...own.value.values()];
  const books = new Map<number, Kept[]>();
  for (const k of all) books.set(k.book, [...(books.get(k.book) ?? []), k]);
  const close = () => {
    if (!busy) windowOpen.value = false;
  };

  const take = async (files: File[]) => {
    if (!files.length || busy) return;
    setNote(null);
    setSure(null);
    setBusy({ done: 0, total: 0 });
    try {
      // Ask the browser not to clear these files when the device runs low.
      void navigator.storage?.persist?.().catch(() => false);
      const got = await add(a, files, (done, total) => setBusy({ done, total }));
      setNote({ text: told(got), skipped: got.skipped });
    } catch (e) {
      setNote({ text: e instanceof OwnAudioError ? e.message : 'Those files could not be read just now. Try again.', bad: true });
      if (!(e instanceof OwnAudioError)) console.warn('Own audio', e);
    }
    await refresh().catch(() => {});
    setRound((r) => r + 1);
    setBusy(null);
  };
  const drop = async (which: number | 'all') => {
    const n = now.peek();
    if (n && (which === 'all' || n.book === which)) P.close();
    await forget(which === 'all' ? null : which, all);
    await refresh();
    setSure(null);
    setNote(null);
    // The button that was pressed is gone: keep the focus in the window.
    document.querySelector<HTMLElement>('.oa-window')?.focus();
  };

  return (
    <Dialog name="oa-window" label="Your own audio" close={close}>
      <div class="oa-in" onDragOver={(e) => e.preventDefault()} onDrop={(e) => (e.preventDefault(), void take([...(e.dataTransfer?.files ?? [])]))}>
        <div class="oa-top">
          <h2>Your own audio</h2>
          <button class="oa-x" onClick={close} disabled={!!busy} aria-label="Close">
            ×
          </button>
        </div>
        <p>Do you have a recording of the Bible? Add it here to listen beside the text, with its words if you have them.</p>
        <p class="oa-quiet">Your files stay on this device. They are never sent anywhere, and no one else can see or hear them.</p>
        {IN_SAFARI && (
          <p class="oa-tip">
            On an iPhone, add Bible Atlas to your Home Screen first (Share, then Add to Home Screen) and add your audio there. The iPhone keeps that app’s files apart from Safari’s, and Safari can clear
            files of sites you have not opened for a while.
          </p>
        )}
        <input ref={pick} type="file" multiple hidden accept={ACCEPT} onChange={(e) => (void take([...(e.currentTarget.files ?? [])]), (e.currentTarget.value = ''))} />
        <button class="oa-go" disabled={!!busy} onClick={() => pick.current?.click()}>
          {busy ? (busy.total ? `Adding ${Math.min(busy.done + 1, busy.total)} of ${busy.total}…` : 'Reading the files…') : all.length ? 'Add more files' : 'Add files'}
        </button>
        {busy && <progress max={busy.total || 1} value={busy.total ? busy.done : undefined} />}
        {busy && <p class="oa-quiet">Keep this open until it is done.</p>}
        <div role="status">
          {note && <p class={note.bad ? 'oa-trouble' : 'oa-good'}>{note.text}</p>}
          {!!note?.skipped?.length && (
            <details>
              <summary>{count(note.skipped.length, 'file')} left out</summary>
              <p class="oa-quiet">Name each recording by its book and chapter, such as John 3.mp3. Left out: {note.skipped.slice(0, 20).join(', ')}{note.skipped.length > 20 ? ' and more' : ''}.</p>
            </details>
          )}
        </div>
        <details open={!all.length}>
          <summary>How to name the files</summary>
          <ul>
            <li>
              <b>Audio:</b> the book and chapter, such as John 3.mp3 or John 3.m4a.
            </li>
            <li>
              <b>Words:</b> a caption file with the same name, such as John 3.vtt or John 3.srt. The lines light up as they are read. With the verse above each time, such as 3:16, the verse lights up in the chapter too.
            </li>
            <li>
              <b>Picture:</b> cover.jpg.
            </li>
            <li>A zip of these for each book is easiest on a phone.</li>
          </ul>
          <p class="oa-quiet">Add recordings you own or may use.</p>
        </details>
        {!!all.length && (
          <>
            <ul class="oa-books">
              {[...books].map(([book, chapters]) => (
                <li key={`${book}:${round}`}>
                  <button
                    class="oa-what"
                    onClick={() => {
                      S.reading.value = { book, chapter: chapters[0].chapter };
                      S.mobilePane.value = 'read';
                      windowOpen.value = false;
                      listen(book, chapters[0].chapter);
                    }}
                    aria-label={`Listen to ${a.books[book].name}`}
                  >
                    <Thumb book={book} name={a.books[book].name} />
                    <span class="oa-title">
                      <b>{a.books[book].name}</b>
                      <span>
                        {chapters.length === a.books[book].chapters.length ? count(chapters.length, 'chapter') : `${chapters.length} of ${a.books[book].chapters.length} chapters`}
                        {chapters.every((c) => c.words) ? ', with words' : chapters.some((c) => c.words) ? ', some with words' : ''}
                      </span>
                    </span>
                  </button>
                  {sure === book ? (
                    <button class="oa-sure" onClick={() => void drop(book)}>
                      Remove {a.books[book].name}?
                    </button>
                  ) : (
                    <button class="oa-x" disabled={!!busy} onClick={() => setSure(book)} aria-label={`Remove ${a.books[book].name} from this device`}>
                      ×
                    </button>
                  )}
                </li>
              ))}
            </ul>
            <p class="oa-quiet oa-sum">
              {count(all.length, 'chapter')}, {size(all.reduce((n, k) => n + k.bytes, 0))} on this device.{' '}
              {sure === 'all' ? (
                <button class="oa-sure" onClick={() => void drop('all')}>
                  Yes, remove all of it
                </button>
              ) : (
                <button class="oa-link" disabled={!!busy} onClick={() => setSure('all')}>
                  Remove all
                </button>
              )}
            </p>
          </>
        )}
      </div>
    </Dialog>
  );
}

export function OwnAudio({ a }: { a: Atlas }) {
  return (
    <>
      {now.value && <Bar a={a} />}
      {now.value && <ReadAlong a={a} />}
      {now.value && full.value && <Full a={a} />}
      {windowOpen.value && <OwnWindow a={a} />}
    </>
  );
}
