// What a reader keeps for themselves: the verses they are learning by heart,
// their own notes, and the verses they highlighted. All of it lives only in
// this browser (localStorage atlas.learning, atlas.notes and
// atlas.highlights); nothing is sent anywhere. A verse is kept
// by its name ("John.3.16"), never by its words, so no translation's text is
// stored and a rebuilt data file changes nothing.
//
// atlas.learning: { "John.3.16": { "step": 2, "due": "2026-12-25" },
//                   "Ps.23.1-Ps.23.6": { "step": 0, "due": "2026-12-29", "at": 3 } }
// atlas.notes:    { "John.3.16": { "text": "...", "at": "2026-12-22T21:04:05.000Z" } }
// atlas.highlights: { "John.3.16": { "color": "#ffd34d", "at": "2026-12-22T21:04:05.000Z" } }

import { computed, signal } from '@preact/signals';
import { type Atlas, locate } from './atlas';

export interface Learning {
  /** How many times in a row the reader has said it by heart when it came back; 0 while first learning it. */
  step: number;
  /** The day it comes back, in the reader's own time zone: "2026-12-25". */
  due: string;
  /** Several verses being learned as one: how many of them are done, until the whole has been said. */
  at?: number;
}

export interface Note {
  text: string;
  /** When it was last changed. */
  at: string;
}

export interface Highlight {
  /** "#rrggbb", as the reader picked it; the page shows it as a tint (mine.css). */
  color: string;
  at: string;
}

type Kept<T> = Readonly<Record<string, T>>;

/** Days until a verse comes back, by how many times it has been said: the next
 *  day, a few days later, a week later, then once a month. */
const DAYS = [1, 3, 7, 30];

const DAY = /^\d{4}-\d\d-\d\d$/;
const isLearning = (x: unknown): x is Learning => {
  const l = x as Learning | null;
  return typeof l === 'object' && l !== null && Number.isInteger(l.step) && l.step >= 0 && typeof l.due === 'string' && DAY.test(l.due);
};
const isNote = (x: unknown): x is Note => {
  const n = x as Note | null;
  return typeof n === 'object' && n !== null && typeof n.text === 'string' && typeof n.at === 'string';
};

const COLOR = /^#[0-9a-f]{6}$/i;
const isHighlight = (x: unknown): x is Highlight => {
  const h = x as Highlight | null;
  return typeof h === 'object' && h !== null && typeof h.color === 'string' && COLOR.test(h.color) && typeof h.at === 'string';
};

/** False once the browser has refused to keep something (a private window, or no room left). */
export const keeps = signal(true);

/** One kept list: read once, and again whenever another tab of the app changes it. */
function kept<T>(key: string, valid: (x: unknown) => x is T) {
  const read = (): Record<string, T> | null => {
    try {
      const all: unknown = JSON.parse(localStorage.getItem(key) ?? '{}');
      if (typeof all !== 'object' || all === null) return {};
      return Object.fromEntries(Object.entries(all).filter((e): e is [string, T] => valid(e[1])));
    } catch {
      return null;
    }
  };
  const all = signal<Kept<T>>(read() ?? {});
  if (typeof window !== 'undefined')
    window.addEventListener('storage', (e) => {
      if (e.key === key || e.key === null) all.value = read() ?? {};
    });
  /** Change one entry (null takes it out), on top of whatever other tabs have written. */
  const set = (id: string, value: T | null) => {
    const next = { ...((keeps.peek() && read()) || all.peek()) };
    if (value === null) delete next[id];
    else next[id] = value;
    all.value = next;
    try {
      if (Object.keys(next).length) localStorage.setItem(key, JSON.stringify(next));
      else localStorage.removeItem(key);
      keeps.value = true;
    } catch {
      keeps.value = false;
    }
  };
  return { all, set };
}

const learningKept = kept('atlas.learning', isLearning);
const notesKept = kept('atlas.notes', isNote);
const highlightsKept = kept('atlas.highlights', isHighlight);
export const learning = learningKept.all;
export const highlights = highlightsKept.all;
export const notes = notesKept.all;

/** A verse's name as it is kept: "John.3.16". */
export function idOf(a: Atlas, v: number): string {
  const l = locate(a, v);
  return `${a.books[l.book].osis}.${l.chapter}.${l.verse}`;
}

/** The name `span` verses in a row are kept under when learned as one: "Ps.23.1-Ps.23.6". */
export function idOfRange(a: Atlas, v: number, span: number): string {
  return span > 1 ? `${idOf(a, v)}-${idOf(a, v + span - 1)}` : idOf(a, v);
}

/** What a kept name covers. A passage never leaves its chapter. */
function reach(id: string): { chapter: string; from: number; to: number } {
  const [first, last = first] = id.split('-');
  const dot = first.lastIndexOf('.');
  return { chapter: first.slice(0, dot), from: Number(first.slice(dot + 1)), to: Number(last.slice(last.lastIndexOf('.') + 1)) };
}

/** Whether every verse of `inner` is in `outer`, which has more. */
function within(inner: string, outer: string): boolean {
  const i = reach(inner);
  const o = reach(outer);
  return i.chapter === o.chapter && o.from <= i.from && i.to <= o.to && o.to - o.from > i.to - i.from;
}

/** The kept passage a verse or a shorter passage is part of, if there is one:
 *  one already said in full before one still being learned. */
export function partOf(id: string): string | undefined {
  const all = Object.keys(learning.value).filter((x) => within(id, x));
  return all.find((x) => learning.value[x].step > 0) ?? all[0];
}

/** The passage that brings a kept verse back in its place. The verse keeps its
 *  own days, and comes back by itself again if the passage is taken out. */
export function coveredBy(id: string): string | undefined {
  const p = partOf(id);
  return p && learning.value[p].step > 0 ? p : undefined;
}

/** How many verses from the start of a passage the reader already has, from
 *  the passage itself or from a shorter one that starts at the same verse. */
export function knownFrom(id: string): number {
  const { from } = reach(id);
  let n = learning.peek()[id]?.at ?? 0;
  for (const [x, l] of Object.entries(learning.peek())) {
    const r = reach(x);
    if (within(x, id) && r.from === from) n = Math.max(n, l.step > 0 ? r.to - r.from + 1 : (l.at ?? 0));
  }
  return n;
}

// ------------------------------------------------------------ days

function dayOf(d: Date): string {
  const two = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}`;
}

/** The day `n` days from now, by the reader's clock. */
function daysAhead(n: number): string {
  const d = new Date();
  return dayOf(new Date(d.getFullYear(), d.getMonth(), d.getDate() + n));
}

/** Today, kept right on a page left open overnight. */
export const today = signal(daysAhead(0));
if (typeof document !== 'undefined')
  for (const ev of ['visibilitychange', 'focus']) window.addEventListener(ev, () => (today.value = daysAhead(0)), true);

/** When a verse comes back, in words: "today", "tomorrow", "in 3 days", "on January 21". */
export function whenDue(due: string): string {
  if (due <= today.value) return 'today';
  const [y, m, d] = due.split('-').map(Number);
  const [ty, tm, td] = today.value.split('-').map(Number);
  const n = Math.round((Date.UTC(y, m - 1, d) - Date.UTC(ty, tm - 1, td)) / 86_400_000);
  if (n === 1) return 'tomorrow';
  if (n < 7) return `in ${n} days`;
  if (n === 7) return 'in a week';
  return `on ${new Date(y, m - 1, d).toLocaleDateString('en-US', { month: 'long', day: 'numeric' })}`;
}

// ------------------------------------------------------------ learning by heart

/** The verses to practice today, the longest waiting first. */
export const dueToday = computed(() =>
  Object.entries(learning.value)
    .filter(([id, l]) => l.due <= today.value && !coveredBy(id))
    .sort(([, x], [, y]) => (x.due < y.due ? -1 : x.due > y.due ? 1 : 0))
    .map(([id]) => id),
);

/** Begin learning a verse. It waits for today until it has been said once. */
export function startLearning(id: string): void {
  if (!learning.peek()[id]) learningKept.set(id, { step: 0, due: daysAhead(0) });
}

/** The first `at` verses of a passage are learned, so practice goes on from there next time. */
export function reached(id: string, at: number): void {
  const was = learning.peek()[id];
  if (was && was.step === 0 && at > (was.at ?? 0)) learningKept.set(id, { ...was, at });
}

/** The reader has said the verse, by heart or not quite. Returns the day it comes back. */
export function said(id: string, byHeart: boolean): string {
  const was = learning.peek()[id] ?? { step: 0, due: daysAhead(0) };
  // Practice ahead of its day is welcome, and leaves the day as it was.
  if (byHeart && was.due > daysAhead(0)) return was.due;
  const step = byHeart ? was.step + 1 : Math.min(was.step, 1);
  const due = daysAhead(byHeart ? DAYS[Math.min(was.step, DAYS.length - 1)] : 1);
  learningKept.set(id, step === 0 && was.at ? { step, due, at: was.at } : { step, due });
  return due;
}

// ------------------------------------------------------------ notes, and taking things out

/** Keep a note as it now reads; an empty one is taken out. */
export function writeNote(id: string, text: string): void {
  notesKept.set(id, text.trim() ? { text, at: new Date().toISOString() } : null);
}

/** What was last taken out, so that it can be put back. */
export const removed = signal<{ kind: 'learning'; id: string; was: Learning } | { kind: 'note'; id: string; was: Note } | { kind: 'highlight'; id: string; was: Highlight } | null>(null);

export function removeLearning(id: string): void {
  const was = learning.peek()[id];
  if (!was) return;
  learningKept.set(id, null);
  removed.value = { kind: 'learning', id, was };
}

export function removeNote(id: string): void {
  const was = notes.peek()[id];
  if (!was) return;
  notesKept.set(id, null);
  removed.value = { kind: 'note', id, was };
}

/** Highlight a verse in a color. */
export function highlight(id: string, color: string): void {
  highlightsKept.set(id, { color, at: new Date().toISOString() });
}

export function removeHighlight(id: string): void {
  const was = highlights.peek()[id];
  if (!was) return;
  highlightsKept.set(id, null);
  removed.value = { kind: 'highlight', id, was };
}

export function putBack(): void {
  const r = removed.peek();
  if (!r) return;
  removed.value = null;
  if (r.kind === 'note') notesKept.set(r.id, r.was);
  else if (r.kind === 'highlight') highlightsKept.set(r.id, r.was);
  else learningKept.set(r.id, r.was);
}

/** Whether there is anything of the reader's own to open. */
export const hasMine = computed(() => [learning, notes, highlights].some((x) => Object.keys(x.value).length > 0));
