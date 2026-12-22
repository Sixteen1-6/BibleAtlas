// "Show me around": a tour of everything the app can do, in parts. Each stop
// sets the real page (scene.ts), lights one part of it, and says in plain
// words what it is (stops.ts). The first part is all a newcomer needs, and it
// ends by offering to stop there; the rest is there for whoever wants it, in
// order or from the list of parts. Leaving puts the page back as it was.
//
// It opens by itself once, on a first visit; index.tsx brings it back, and it
// then offers to carry on from where it was left.
//
// A native <dialog> opened with showModal(): it covers the page, which goes
// inert, so a tap on the lit part does nothing by mistake, and the focus stays
// in the card. Escape leaves. The arrow keys step through it.

import { createPortal } from 'preact';
import { useId, useLayoutEffect, useMemo, useRef, useState } from 'preact/hooks';
import type { Atlas } from '../../data/atlas';
import * as S from '../../state';
import { type Stage, openStage } from './scene';
import { type Part, type Stop, buildParts } from './stops';

const NATIVE = typeof HTMLDialogElement === 'function' && typeof HTMLDialogElement.prototype.showModal === 'function';
/** The room left around a lit part, and between it and the card. */
const PAD = 6;
const GAP = 14;
/** The margin the card keeps from the screen's edges. */
const EDGE = 16;
/** How often the lit part is looked for and measured again: text, fonts and
 *  panels arrive after a stop opens, and the light follows them. */
const LOOK_MS = 160;
/** The stop the reader left the guide at, to carry on from. */
const AT_KEY = 'atlas.guide.at';

interface Place {
  part: Part;
  stop: Stop;
  /** The stop's place in its part, from 0. */
  k: number;
}

function savedStop(): string | null {
  try {
    return localStorage.getItem(AT_KEY);
  } catch {
    return null;
  }
}

function saveStop(id: string | null): void {
  try {
    if (id) localStorage.setItem(AT_KEY, id);
    else localStorage.removeItem(AT_KEY);
  } catch {
    // Storage blocked: the guide starts from the beginning next time.
  }
}

type Box = { top: number; left: number; width: number; height: number };
const same = (a: Box | null, b: Box | null) =>
  a === b || (!!a && !!b && Math.abs(a.top - b.top) < 1 && Math.abs(a.left - b.left) < 1 && Math.abs(a.width - b.width) < 1 && Math.abs(a.height - b.height) < 1);

/** The first of `selectors` that is on the page and drawn, and which one it is. */
function find(selectors: readonly string[]): { el: HTMLElement; n: number } | null {
  for (const [n, s] of selectors.entries()) {
    for (const el of document.querySelectorAll<HTMLElement>(s)) {
      const r = el.getBoundingClientRect();
      if (r.width > 0 && r.height > 0) return { el, n };
    }
  }
  return null;
}

/** Bring `el` into the middle of what it scrolls in (or its top to the top,
 *  when it is taller), and return the part of the screen it can be seen in.
 *  Not scrollIntoView, which also scrolls the page's fixed frame and pushes
 *  the header away. */
function reveal(el: HTMLElement): Box {
  let top = 0;
  let left = 0;
  let bottom = window.innerHeight;
  let right = window.innerWidth;
  for (let p = el.parentElement; p; p = p.parentElement) {
    const o = getComputedStyle(p).overflowY;
    if (o !== 'auto' && o !== 'scroll') continue;
    const pr = p.getBoundingClientRect();
    // A bar pinned to the scroller's top (the study panel's tabs) covers what is under it.
    let head = 0;
    for (const c of p.children) {
      const cs = getComputedStyle(c);
      if (cs.position === 'sticky' && c.compareDocumentPosition(el) === Node.DOCUMENT_POSITION_FOLLOWING) head += c.getBoundingClientRect().height;
    }
    const r = el.getBoundingClientRect();
    const room = p.clientHeight - head;
    const want = r.height > room ? pr.top + head + 8 : pr.top + head + (room - r.height) / 2;
    if (p.scrollHeight > p.clientHeight && Math.abs(r.top - want) > 1) p.scrollTop += r.top - want;
    top = Math.max(top, pr.top + head);
    left = Math.max(left, pr.left);
    bottom = Math.min(bottom, pr.bottom);
    right = Math.min(right, pr.right);
  }
  const r = el.getBoundingClientRect();
  const t = Math.max(PAD, top, r.top - PAD);
  const l = Math.max(PAD, left, r.left - PAD);
  return {
    top: t,
    left: l,
    width: Math.min(window.innerWidth - PAD, right, r.right + PAD) - l,
    height: Math.min(window.innerHeight - PAD, bottom, r.bottom + PAD) - t,
  };
}

/** Where the card goes: beside the lit part where it fits (under, over, left,
 *  right), else at the foot of the screen; in the middle when nothing is lit. */
function place(hole: Box | null, w: number, h: number): { top: number; left: number } {
  const vw = window.innerWidth;
  const vh = window.innerHeight;
  if (!hole) return { top: Math.max(EDGE, (vh - h) / 2), left: (vw - w) / 2 };
  const fit = (x: number, size: number, all: number) => Math.min(Math.max(EDGE, x), Math.max(EDGE, all - EDGE - size));
  const left = fit(hole.left + hole.width / 2 - w / 2, w, vw);
  const below = hole.top + hole.height + GAP;
  if (below + h <= vh - EDGE) return { top: below, left };
  const above = hole.top - GAP - h;
  if (above >= EDGE) return { top: above, left };
  const top = fit(hole.top + hole.height / 2 - h / 2, h, vh);
  if (hole.left - GAP - w >= EDGE) return { top, left: hole.left - GAP - w };
  if (hole.left + hole.width + GAP + w <= vw - EDGE) return { top, left: hole.left + hole.width + GAP };
  return { top: Math.max(EDGE, vh - EDGE - h), left };
}

const ART = (
  <svg class="gd-art" viewBox="0 0 120 54" aria-hidden="true">
    <path class="gd-arc a1" d="M14 48a46 44 0 0 1 92 0" />
    <path class="gd-arc a2" d="M34 48a20 20 0 0 1 40 0" />
    <path class="gd-arc a3" d="M60 48a17 17 0 0 1 34 0" />
    <path class="gd-base" d="M6 48h108" />
    <circle class="gd-dot" cx="14" cy="48" r="2.6" />
    <circle class="gd-dot" cx="106" cy="48" r="2.6" />
  </svg>
);

/** A few stars joined up, for the stop about the star page. */
const STARS = (
  <svg class="gd-art" viewBox="0 0 120 54" aria-hidden="true">
    <path class="gd-arc a1" d="M12 40 36 16 62 30 88 10 108 34" />
    <path class="gd-arc a3" d="M62 30 74 46" />
    {[
      [12, 40, 2.4],
      [36, 16, 3.2],
      [62, 30, 2.6],
      [88, 10, 3.6],
      [108, 34, 2.4],
      [74, 46, 2.2],
      [22, 8, 1.2],
      [50, 6, 1.4],
      [98, 48, 1.3],
      [44, 44, 1.2],
    ].map(([x, y, r]) => (
      <circle key={`${x}.${y}`} class="gd-dot" cx={x} cy={y} r={r} />
    ))}
  </svg>
);

const CLOSE = (
  <svg width="14" height="14" viewBox="0 0 14 14" aria-hidden="true">
    <path d="M2 2l10 10M12 2 2 12" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" />
  </svg>
);

export function Guide({ a, onClose }: { a: Atlas; onClose: () => void }) {
  // The two layouts have stops of their own.
  const phone = S.phone.value;
  const parts = useMemo(buildParts, [phone]);
  const all = useMemo<Place[]>(() => parts.flatMap((part) => part.stops.map((stop, k) => ({ part, stop, k }))), [parts]);
  /** The stop on screen, or the welcome, or the list of parts. */
  const [at, setAt] = useState<number | 'hello' | 'parts'>('hello');
  /** Where the list of parts was opened from, to go back to. */
  const [from, setFrom] = useState<number | 'hello'>('hello');
  const [resume] = useState(() => all.findIndex((p) => p.stop.id === savedStop()));
  const [hole, setHole] = useState<Box | null>(null);
  /** Which of the stop's choices is lit (data-lit, for checking the tour). */
  const [lit, setLit] = useState(0);
  const [pos, setPos] = useState<{ top: number; left: number } | null>(null);
  const box = useRef<HTMLDialogElement>(null);
  const card = useRef<HTMLDivElement>(null);
  const head = useRef<HTMLHeadingElement>(null);
  const done = useRef(false);
  const stage = useRef<Stage | null>(null);
  const id = useId();

  // The screen was turned and the layout changed: the same stop, as the other layout has it.
  const kept = useRef({ all, id: '' });
  if (kept.current.all !== all) {
    const was = kept.current.id;
    kept.current.all = all;
    if (typeof at === 'number') {
      const same = all.findIndex((p) => p.stop.id === was);
      setAt(same >= 0 ? same : Math.min(at, all.length - 1));
    }
  }
  const here = typeof at === 'number' ? (all[at] ?? null) : null;
  if (here) kept.current.id = here.stop.id;
  const last = at === all.length - 1;
  /** The end of the first part, where a newcomer may well stop. */
  const pause = here !== null && here.part === parts[0] && here.k === here.part.stops.length - 1;

  const finish = () => {
    if (done.current) return;
    done.current = true;
    stage.current?.restore();
    onClose();
  };
  const go = (to: number) => {
    if (to < 0) setAt('hello');
    else if (to >= all.length) {
      saveStop(null);
      finish();
    } else setAt(to);
  };
  const openParts = () => {
    if (at !== 'parts') setFrom(at);
    setAt('parts');
  };
  // The key and close handlers below are set once and call the latest of these.
  const now = useRef({ finish, go, at });
  now.current = { finish, go, at };

  // Open it as a modal; any way out (Escape, a phone's Back) leaves the guide.
  useLayoutEffect(() => {
    stage.current = openStage(a);
    const dlg = box.current!;
    const onCancel = (e: Event) => {
      e.preventDefault();
      now.current.finish();
    };
    const onEnd = () => now.current.finish();
    dlg.addEventListener('cancel', onCancel);
    dlg.addEventListener('close', onEnd);
    try {
      if (NATIVE) dlg.showModal();
      else dlg.setAttribute('open', '');
    } catch {
      dlg.setAttribute('open', '');
    }
    // Keys are the guide's while it is open. First of all listeners, so a
    // panel a stop has opened does not take Escape for itself.
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Tab' || e.key === 'Enter' || e.key === ' ') return;
      e.stopImmediatePropagation();
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      const { finish, go, at } = now.current;
      if (e.key === 'Escape') {
        e.preventDefault();
        finish();
      } else if (e.key === 'ArrowRight' && at !== 'parts') {
        e.preventDefault();
        go(at === 'hello' ? 0 : at + 1);
      } else if (e.key === 'ArrowLeft' && typeof at === 'number') {
        e.preventDefault();
        go(at - 1);
      }
    };
    window.addEventListener('keydown', onKey, true);
    return () => {
      done.current = true;
      window.removeEventListener('keydown', onKey, true);
      dlg.removeEventListener('cancel', onCancel);
      dlg.removeEventListener('close', onEnd);
      if (NATIVE && dlg.open) dlg.close();
    };
  }, []);

  // Each stop: set the page, then find its part, light it and follow it.
  useLayoutEffect(() => {
    if (here) {
      stage.current?.show(here.stop.scene ?? {});
      saveStop(here.stop.id);
    }
    head.current?.focus({ preventScroll: true });
    card.current?.scrollTo?.({ top: 0 });
    let press = here?.stop.scene?.press;
    const look = () => {
      if (done.current) return;
      const button = press && document.querySelector<HTMLElement>(press);
      if (button) {
        press = undefined;
        button.click();
      }
      const found = here?.stop.light ? find(here.stop.light) : null;
      const seen = found ? reveal(found.el) : null;
      setLit(found?.n ?? 0);
      const h = seen && seen.width > 0 && seen.height > 0 ? seen : null;
      setHole((was) => (same(was, h) ? was : h));
      const c = card.current;
      if (!c) return;
      const p = place(h, c.offsetWidth, c.offsetHeight);
      setPos((was) => (was && Math.abs(was.top - p.top) < 1 && Math.abs(was.left - p.left) < 1 ? was : p));
    };
    look();
    const frame = requestAnimationFrame(look);
    const timer = window.setInterval(look, LOOK_MS);
    window.addEventListener('resize', look);
    return () => {
      cancelAnimationFrame(frame);
      window.clearInterval(timer);
      window.removeEventListener('resize', look);
    };
  }, [at, phone]);

  const onEnter = (e: KeyboardEvent) => {
    if (e.key !== 'Enter' || (e.target as HTMLElement)?.closest?.('button, a') || at === 'parts') return;
    e.preventDefault();
    go(at === 'hello' ? 0 : at + 1);
  };

  const title = at === 'hello' ? 'Welcome to Bible Atlas' : at === 'parts' ? 'Everything in the tour' : here!.stop.title;

  return createPortal(
    <dialog ref={box} class="gd" aria-labelledby={`${id}-t`} aria-describedby={`${id}-b`} onKeyDown={onEnter}>
      {hole ? (
        <div class="gd-hole" data-lit={lit} style={`top:${hole.top}px;left:${hole.left}px;width:${hole.width}px;height:${hole.height}px`} aria-hidden="true" />
      ) : (
        <div class="gd-veil" aria-hidden="true" />
      )}
      <div ref={card} class={`gd-card${pos ? '' : ' gd-measuring'}`} style={pos ? `top:${pos.top}px;left:${pos.left}px` : undefined} data-step={here?.stop.id ?? at}>
        <button type="button" class="gd-x" onClick={finish} aria-label="Leave the tour" title="Leave the tour (Esc)">
          {CLOSE}
        </button>
        {at === 'hello' && ART}
        {here?.stop.id === 'sky' && STARS}
        {here && (
          <>
            <p class="gd-part">{here.part.name}</p>
            <p class="gd-count" aria-hidden="true">
              {here.part.stops.map((s, k) => (
                <i key={s.id} class={k === here.k ? 'on' : k < here.k ? 'past' : undefined} />
              ))}
            </p>
          </>
        )}
        <h2 id={`${id}-t`} ref={head} tabIndex={-1}>
          {title}
          {here && (
            <span class="gd-sr">
              {' '}
              (step {here.k + 1} of {here.part.stops.length} in {here.part.name})
            </span>
          )}
        </h2>
        {at === 'hello' && (
          <p id={`${id}-b`} class="gd-body">
            The Bible often points to itself: one passage quotes, echoes or answers another. {phone ? 'Bible Atlas' : 'This map'} draws each of those links as an arc. The basics take a minute, and you can go
            on from there to see everything the app can do.
          </p>
        )}
        {here && (
          <p id={`${id}-b`} class="gd-body">
            {here.stop.body}
          </p>
        )}
        {here?.stop.link && (
          <p class="gd-link">
            <a href={here.stop.link.href} target="_blank" rel="noopener">
              {here.stop.link.label} ›
            </a>
          </p>
        )}
        {at === 'parts' && (
          <ol class="gd-parts" id={`${id}-b`}>
            {parts.map((p) => {
              const first = all.findIndex((x) => x.part === p);
              const on = typeof from === 'number' && all[from].part === p;
              return (
                <li key={p.id}>
                  <button type="button" class={on ? 'on' : undefined} aria-current={on ? 'step' : undefined} onClick={() => setAt(first)}>
                    <b>{p.name}</b>
                    <span>{p.about}</span>
                  </button>
                </li>
              );
            })}
          </ol>
        )}
        <div class="gd-foot">
          {at === 'parts' ? (
            <button type="button" class="gd-back" onClick={() => setAt(from)}>
              Back
            </button>
          ) : (
            <button type="button" class="gd-all" onClick={openParts}>
              All parts
            </button>
          )}
          <span class="gd-gap" />
          {at === 'hello' && resume > 0 && (
            <button type="button" class="gd-back" onClick={() => go(resume)} title={`Carry on from “${all[resume].stop.title}”`}>
              Carry on
            </button>
          )}
          {here && !pause && (
            <button type="button" class="gd-back" onClick={() => go((at as number) - 1)}>
              Back
            </button>
          )}
          {pause && (
            <button type="button" class="gd-back" onClick={finish}>
              Start reading
            </button>
          )}
          {at !== 'parts' && (
            <button type="button" class="gd-next" onClick={() => go(at === 'hello' ? 0 : at + 1)}>
              {at === 'hello' ? (resume > 0 ? 'Start again' : 'Show me around') : last ? 'Start reading' : pause ? 'Keep going' : 'Next'}
            </button>
          )}
        </div>
      </div>
    </dialog>,
    document.body,
  );
}
