// The player: one <audio> element for the whole visit, because a phone lets
// an element that was started by a tap go on to the next chapter by itself,
// with the screen locked too.

import { effect, signal } from '@preact/signals';
import { type Line, audioOf, coverOf, keyOf, wordsOf } from '../../data/own-audio';
import { chapterName } from '../../data/atlas';
import * as S from '../../state';
import { full, now, own, playing } from './state';

const AT_KEY = 'atlas.ownAudio.at';
const RATE_KEY = 'atlas.ownAudio.rate';
export const RATES = [0.8, 1, 1.25, 1.5, 1.75, 2];
/** Seconds the back and forward buttons move. */
export const SKIP = 15;

const el = document.createElement('audio');
el.preload = 'auto';

export const at = signal(0);
export const length = signal(0);
export const words = signal<Line[]>([]);
export const cover = signal<string | null>(null);
export const trouble = signal<string | null>(null);
export const rate = signal(1);

function saved<T>(key: string): T | null {
  try {
    return JSON.parse(localStorage.getItem(key) ?? 'null') as T | null;
  } catch {
    return null;
  }
}
function save(key: string, value: unknown): void {
  try {
    localStorage.setItem(key, JSON.stringify(value));
  } catch {
    // Storage blocked: the place is remembered for this visit only.
  }
}

{
  const r = saved<number>(RATE_KEY);
  if (r && RATES.includes(r)) rate.value = r;
}

// ------------------------------------------------------------ loading

interface Ready {
  key: string;
  url: string;
  lines: Line[];
}
/** The chapter in the element, and one made ready ahead of a tap: a phone
 *  starts sound only straight from a tap, so the file should be at hand. */
let loaded: Ready | null = null;
let ahead: Ready | null = null;
let aheadKey = '';
let coverBook = -1;
/** Where to start once the chapter's length is known. */
let startAt = 0;

async function fetchReady(key: string): Promise<Ready | null> {
  const [audio, lines] = await Promise.all([audioOf(key), wordsOf(key)]);
  return audio ? { key, url: URL.createObjectURL(audio), lines: lines ?? [] } : null;
}

/** Get a chapter's file ready before it is asked for. */
export async function prepare(book: number, chapter: number): Promise<void> {
  const key = keyOf(book, chapter);
  if (loaded?.key === key || aheadKey === key || !own.peek().has(key)) return;
  aheadKey = key;
  const got = await fetchReady(key).catch(() => null);
  if (aheadKey !== key) {
    if (got) URL.revokeObjectURL(got.url);
    return;
  }
  if (ahead && ahead !== loaded) URL.revokeObjectURL(ahead.url);
  ahead = got;
  if (!got) aheadKey = '';
}

async function showCover(book: number): Promise<void> {
  if (coverBook === book) return;
  coverBook = book;
  const picture = await coverOf(book).catch(() => undefined);
  if (coverBook !== book) return;
  if (cover.peek()) URL.revokeObjectURL(cover.peek()!);
  cover.value = picture ? URL.createObjectURL(picture) : null;
}

/** A second of nothing, to wake the element inside the tap while the real file is read. */
const HUSH = 'data:audio/wav;base64,UklGRiQAAABXQVZFZm10IBAAAAABAAEAQB8AAEAfAAABAAgAZGF0YQAAAAA=';
let woken = false;

function put(r: Ready): void {
  if (loaded && loaded !== r) URL.revokeObjectURL(loaded.url);
  loaded = r;
  if (ahead === r) {
    ahead = null;
    aheadKey = '';
  }
  el.src = r.url;
  el.defaultPlaybackRate = el.playbackRate = rate.peek();
  words.value = r.lines;
  at.value = startAt;
  length.value = 0;
}

let turn = 0;

/** Put a chapter in the player, from `from` seconds, and start it unless `still`. */
export async function open(book: number, chapter: number, from = 0, still = false): Promise<void> {
  const mine = ++turn;
  const key = keyOf(book, chapter);
  now.value = { book, chapter };
  trouble.value = null;
  startAt = from;
  void showCover(book);
  let r = loaded?.key === key ? loaded : ahead?.key === key ? ahead : null;
  if (!r) {
    if (!still && !woken) {
      el.src = HUSH;
      el.play().catch(() => {});
    }
    r = await fetchReady(key).catch(() => null);
    if (mine !== turn) {
      if (r) URL.revokeObjectURL(r.url);
      return;
    }
    if (!r) {
      trouble.value = 'This chapter could not be read from this device. Add it again to hear it.';
      playing.value = false;
      return;
    }
  }
  if (loaded === r && el.src === r.url) el.currentTime = from;
  else put(r);
  tell();
  if (!still) await start();
  const next = beside(1);
  if (next && mine === turn) void prepare(next.book, next.chapter);
}

async function start(): Promise<void> {
  try {
    await el.play();
    woken = true;
  } catch (e) {
    // Stopped by a newer choice, or the phone wants another tap: show Play.
    if ((e as DOMException).name === 'NotSupportedError') trouble.value = 'This device cannot play this recording. An MP3 or M4A file plays everywhere.';
    playing.value = false;
  }
}

/** The kept chapter before or after the one in the player, in Bible order. */
export function beside(step: 1 | -1): { book: number; chapter: number } | null {
  const n = now.peek();
  if (!n) return null;
  const all = [...own.peek().values()];
  const i = all.findIndex((k) => k.book === n.book && k.chapter === n.chapter);
  return i < 0 ? null : (all[i + step] ?? null);
}

/** Go to the chapter before or after; the text follows if it was on this one. */
export function move(step: 1 | -1, still = false): void {
  const from = now.peek();
  const to = beside(step);
  if (!from || !to) return;
  const r = S.reading.peek();
  if (r.book === from.book && r.chapter === from.chapter) {
    S.reading.value = { book: to.book, chapter: to.chapter };
    document.querySelector('.reader')?.scrollTo({ top: 0 });
  }
  void open(to.book, to.chapter, 0, still);
}

export function toggle(): void {
  if (el.paused) void start();
  else el.pause();
}

export function seek(to: number): void {
  const t = Math.max(0, Math.min(to, (length.peek() || to) - 0.1));
  el.currentTime = t;
  at.value = t;
}

export function setRate(r: number): void {
  rate.value = r;
  el.defaultPlaybackRate = el.playbackRate = r;
  save(RATE_KEY, r);
}

/** Where the reader left off in a chapter, if they were partway. */
export function placeIn(book: number, chapter: number): number {
  const p = saved<{ key: string; t: number }>(AT_KEY);
  return p && p.key === keyOf(book, chapter) && p.t > 5 ? p.t : 0;
}

/** The last chapter played, paused where it was left. */
export function comeBack(): void {
  const p = saved<{ key: string; t: number }>(AT_KEY);
  const k = p && own.peek().get(p.key);
  if (k && !now.peek()) void open(k.book, k.chapter, p.t, true);
}

function keepPlace(): void {
  const n = now.peek();
  if (n) save(AT_KEY, { key: keyOf(n.book, n.chapter), t: Math.floor(el.currentTime) });
}

/** Stop and put the player away. */
export function close(): void {
  turn++;
  el.pause();
  el.removeAttribute('src');
  el.load();
  if (loaded) URL.revokeObjectURL(loaded.url);
  loaded = null;
  now.value = null;
  full.value = false;
  playing.value = false;
  words.value = [];
  try {
    localStorage.removeItem(AT_KEY);
  } catch {
    // Nothing was kept.
  }
  if ('mediaSession' in navigator) navigator.mediaSession.metadata = null;
}

// ------------------------------------------------------------ the element

let keptAt = 0;
const ours = () => loaded !== null && el.src === loaded.url;
el.addEventListener('loadedmetadata', () => {
  if (!ours()) return;
  length.value = Number.isFinite(el.duration) ? el.duration : 0;
  if (startAt > 0 && startAt < length.peek() - 3) el.currentTime = startAt;
  startAt = 0;
  position();
});
el.addEventListener('timeupdate', () => {
  if (!ours() || startAt > 0) return;
  at.value = el.currentTime;
  if (Math.abs(el.currentTime - keptAt) > 5) {
    keptAt = el.currentTime;
    keepPlace();
  }
});
el.addEventListener('play', () => ours() && (playing.value = true));
el.addEventListener('playing', () => ours() && (playing.value = true));
el.addEventListener('pause', () => {
  if (!ours()) return;
  playing.value = false;
  if (!el.ended) keepPlace();
});
el.addEventListener('seeked', position);
el.addEventListener('ratechange', position);
el.addEventListener('ended', () => {
  if (!ours()) return;
  if (beside(1)) move(1);
  else {
    playing.value = false;
    seek(0);
    keepPlace();
  }
});
el.addEventListener('error', () => {
  if (ours()) trouble.value = 'This device cannot play this recording. An MP3 or M4A file plays everywhere.';
});

// ------------------------------------------------------------ the lock screen, headphones and car

function position(): void {
  if (!('mediaSession' in navigator) || !length.peek()) return;
  try {
    navigator.mediaSession.setPositionState({ duration: length.peek(), position: Math.min(el.currentTime, length.peek()), playbackRate: el.playbackRate });
  } catch {
    // An older browser: the lock screen shows no position.
  }
}

function tell(): void {
  const n = now.peek();
  const a = S.atlas.peek();
  if (!('mediaSession' in navigator) || !n || !a) return;
  const b = a.books[n.book];
  const art = cover.peek();
  navigator.mediaSession.metadata = new MediaMetadata({
    title: `${chapterName(b)} ${n.chapter}`,
    artist: b.testament === 'OT' ? 'Old Testament' : 'New Testament',
    album: b.name,
    artwork: art ? [{ src: art, sizes: '900x900', type: 'image/jpeg' }] : [{ src: `${import.meta.env.BASE_URL}icons/icon-512.png`, sizes: '512x512', type: 'image/png' }],
  });
}

if ('mediaSession' in navigator) {
  const on = (action: MediaSessionAction, run: MediaSessionActionHandler) => {
    try {
      navigator.mediaSession.setActionHandler(action, run);
    } catch {
      // This browser has no such button.
    }
  };
  on('play', () => void start());
  on('pause', () => el.pause());
  on('nexttrack', () => move(1));
  // As a music player does: back to the start first, then to the chapter before.
  on('previoustrack', () => (el.currentTime > 5 || !beside(-1) ? seek(0) : move(-1)));
  on('seekto', (d) => d.seekTime !== undefined && seek(d.seekTime));
  effect(() => {
    void cover.value;
    if (now.value) tell();
  });
  effect(() => {
    navigator.mediaSession.playbackState = !now.value ? 'none' : playing.value ? 'playing' : 'paused';
  });
}
