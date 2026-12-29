// What gets counted, and where it goes. Two tallies are kept side by side:
//
// - The reader's own, in this browser only (localStorage atlas.insights): their
//   time, and the verses, chapters and parts of the app they opened. It is
//   never sent anywhere, and Insights shows it to them without an account.
// - Everyone's, sent to the counts server (server/counts) when a page is left:
//   how many times each thing was opened, with nothing that says who. The page
//   itself works out whether it is a new visit, so no number for the device or
//   the person is ever made or sent. It starts only once the notice has been
//   on the screen, and stops for good at the reader's word.
//
// Both use the same names for things, and only names on the server's lists:
//   v.John.3.16 verse opened     c.John.3 chapter opened   t.John.3 seconds there
//   f.search    feature used     h.lamb   theme opened     w.G0026  word studied
//   k.share     button pressed (ui/insights/presses.ts)
//   s.visits, s.secs ...         in all
// Nothing a reader types is ever a name: a question or a search is counted as
// "asked" or "searched", and that is all.
//
// Without VITE_COUNTS (the server's address) only the reader's own is kept.

import { computed, signal } from '@preact/signals';
import type features from './features.json';

export type Feature = keyof typeof features;

/** The counts server's address, or '' where there is none. */
export const COUNTS: string = (import.meta.env.VITE_COUNTS ?? '').replace(/\/+$/, '');

export interface Own {
  /** The day the first of it was kept. */
  since: string;
  /** When the reader was last here, in ms. */
  last: number;
  n: Record<string, number>;
  /** Each day's seconds and visits. */
  days: Record<string, [secs: number, visits: number]>;
  /** The verses opened last, the latest first, with when. */
  recent: [id: string, at: number][];
}

const OWN = 'atlas.insights';
const OWN_OFF = 'atlas.insightsOff';
const SHARE = 'atlas.counted';
const VISIT = 'atlas.countedVisit';

/** Away this long, and coming back is another visit. */
const GAP_MS = 30 * 60_000;
/** Nothing touched for this long, and the clock stops: long enough to read a screen of text. */
const IDLE_MS = 2 * 60_000;
const TICK_MS = 5_000;
const KEEP_MS = 20_000;
const SEND_MS = 5 * 60_000;
const RECENT = 30;
/** More than this in one message is sent in parts. */
const MOST_KEYS = 500;

function get(key: string): string | null {
  try {
    return localStorage.getItem(key);
  } catch {
    return null;
  }
}

/** False when this browser keeps nothing (a private window, or no room left). */
function put(key: string, value: string | null): boolean {
  try {
    if (value === null) localStorage.removeItem(key);
    else localStorage.setItem(key, value);
    return true;
  } catch {
    return false;
  }
}

export function dayOf(ms: number): string {
  const d = new Date(ms);
  const two = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}`;
}

// ------------------------------------------------------------ the reader's own

const none = (): Own => ({ since: dayOf(Date.now()), last: 0, n: {}, days: {}, recent: [] });

function readOwn(): Own | null {
  try {
    const x = JSON.parse(get(OWN) ?? 'null') as Own | null;
    return x && typeof x.n === 'object' && x.n && typeof x.days === 'object' && x.days && Array.isArray(x.recent) ? x : null;
  } catch {
    return null;
  }
}

/** Kept so far. Null until there is something. */
export const own = signal<Own | null>(readOwn());
/** Whether the reader's own history is kept. */
export const keeping = signal(get(OWN_OFF) === null);

/** Counted since the last write: added on top of what other tabs have written. */
let fresh: Own = none();
let lastHere = own.peek()?.last ?? 0;

function keep(): void {
  if (!keeping.peek() || (!Object.keys(fresh.n).length && !fresh.recent.length && !Object.keys(fresh.days).length)) return;
  const all = readOwn() ?? { ...none(), since: fresh.since };
  for (const [k, n] of Object.entries(fresh.n)) all.n[k] = (all.n[k] ?? 0) + n;
  for (const [d, [secs, visits]] of Object.entries(fresh.days)) {
    const was = all.days[d] ?? [0, 0];
    all.days[d] = [was[0] + secs, was[1] + visits];
  }
  all.recent = [...fresh.recent, ...all.recent].filter(([id], i, list) => list.findIndex(([x]) => x === id) === i).slice(0, RECENT);
  all.last = Math.max(all.last, lastHere);
  if (put(OWN, JSON.stringify(all))) {
    fresh = none();
    own.value = all;
  } else own.value = all; // shown for this visit, and tried again
}

/** Bring what is shown up to this moment. */
export function upToDate(): void {
  tick();
  keep();
}

export function forgetOwn(): void {
  fresh = none();
  own.value = null;
  lastHere = 0;
  put(OWN, null);
}

/** Keep the reader's own history from now on, or stop and take away what is kept. */
export function setKeeping(on: boolean): void {
  put(OWN_OFF, on ? null : 'yes');
  keeping.value = on;
  if (!on) forgetOwn();
}

// ------------------------------------------------------------ everyone's

/** Browsers can be told to ask every site not to track or share; that counts as a no. */
const asksNot = typeof navigator !== 'undefined' && ((navigator as { globalPrivacyControl?: boolean }).globalPrivacyControl === true || navigator.doNotTrack === '1');

/** A search engine's reader, or a test, not a person. */
const robot = typeof navigator !== 'undefined' && (navigator.webdriver || /bot|crawl|spider|slurp|preview|lighthouse/i.test(navigator.userAgent));

type Sharing = 'new' | 'on' | 'off';
function stored(): Sharing {
  const v = get(SHARE);
  return v === 'on' || v === 'off' ? v : asksNot ? 'off' : 'new';
}
/** 'new' until the reader has answered the notice. */
export const sharing = signal<Sharing>(stored());
/** The notice has been on the screen in this page. */
const noticed = signal(false);
/** Whether this page's counts are added to everyone's. */
export const counted = computed(() => COUNTS !== '' && !robot && (sharing.value === 'on' || (sharing.value === 'new' && noticed.value)));
/** Whether the notice still has to be shown. */
export const noticeDue = computed(() => COUNTS !== '' && !robot && sharing.value === 'new');

let toSend: Record<string, number> = {};
/** This device's last counted visit, so that the page can tell a new one. */
let visit: { day: string; last: number } | null = (() => {
  try {
    const v = JSON.parse(get(VISIT) ?? 'null') as { day: string; last: number } | null;
    return v && typeof v.day === 'string' && typeof v.last === 'number' ? v : null;
  } catch {
    return null;
  }
})();

export function noticeShown(): void {
  noticed.value = true;
  here(Date.now());
}

export function setSharing(on: boolean): void {
  sharing.value = on ? 'on' : 'off';
  put(SHARE, sharing.peek());
  if (on) here(Date.now());
  else {
    toSend = {};
    visit = null;
    put(VISIT, null);
  }
}

/** `leaving`: the page may be gone in a moment, so its last counts go by way of the service worker, which stays. */
function send(leaving = false): void {
  const keys = Object.keys(toSend);
  if (!counted.peek() || !keys.length || navigator.onLine === false) return;
  // Plain text needs no question asked first (CORS), and keepalive lets it finish after the page has gone.
  const how: RequestInit = { method: 'POST', mode: 'no-cors', keepalive: true, credentials: 'omit', referrerPolicy: 'origin' };
  const worker = leaving ? navigator.serviceWorker?.controller : null;
  for (let i = 0; i < keys.length; i += MOST_KEYS) {
    const part = Object.fromEntries(keys.slice(i, i + MOST_KEYS).map((k) => [k, toSend[k]]));
    const body = JSON.stringify(part);
    if (worker) worker.postMessage({ type: 'COUNTS', url: `${COUNTS}/`, how, body });
    else
      fetch(`${COUNTS}/`, { ...how, body }).catch(() => {
        if (counted.peek()) for (const [k, n] of Object.entries(part)) toSend[k] = (toSend[k] ?? 0) + n;
      });
  }
  toSend = {};
}

/** Where people come from, as one of a few well-known names; any other site is just "other". */
const FROM: [RegExp, string][] = [
  [/(^|\.)google\./, 'google'],
  [/(^|\.)bing\.com$/, 'bing'],
  [/(^|\.)duckduckgo\.com$/, 'duckduckgo'],
  [/(^|\.)yahoo\./, 'yahoo'],
  [/(^|\.)(facebook\.com|fb\.com|messenger\.com)$/, 'facebook'],
  [/(^|\.)instagram\.com$/, 'instagram'],
  [/(^|\.)(twitter\.com|x\.com|t\.co)$/, 'x'],
  [/(^|\.)(reddit\.com|redd\.it)$/, 'reddit'],
  [/(^|\.)(youtube\.com|youtu\.be)$/, 'youtube'],
  [/(^|\.)whatsapp\.com$/, 'whatsapp'],
  [/(^|\.)github\.(com|io)$/, 'github'],
];
function cameFrom(): string {
  let host = '';
  try {
    host = document.referrer ? new URL(document.referrer).hostname : '';
  } catch {
    // Not an address: as if there were none.
  }
  if (!host || host === location.hostname) return 'none';
  return FROM.find(([re]) => re.test(host))?.[1] ?? 'other';
}

function browser(): string {
  const ua = navigator.userAgent;
  if (/SamsungBrowser/.test(ua)) return 'samsung';
  if (/Edg/.test(ua)) return 'edge';
  if (/Firefox|FxiOS/.test(ua)) return 'firefox';
  if (/Chrome|CriOS/.test(ua)) return 'chrome';
  return /Safari/.test(ua) ? 'safari' : 'other';
}

function device(): string {
  if (!matchMedia('(pointer: coarse)').matches) return 'computer';
  return Math.min(screen.width, screen.height) < 600 ? 'phone' : 'tablet';
}

// ------------------------------------------------------------ counting

/** Count something: in the reader's own history, and in everyone's. */
export function count(key: string, n = 1): void {
  if (keeping.peek()) fresh.n[key] = (fresh.n[key] ?? 0) + n;
  if (counted.peek()) toSend[key] = (toSend[key] ?? 0) + n;
}

export function used(f: Feature): void {
  count(`f.${f}`);
}

/** A verse opened, by its name ("John.3.16"). */
export function openedVerse(id: string): void {
  count(`v.${id}`);
  if (keeping.peek()) fresh.recent.unshift([id, Date.now()]);
}

/** How the page opened, for everyone's counts only. */
export function opened(how: 'ok' | 'slow' | 'error'): void {
  if (counted.peek()) toSend[`p.${how}`] = 1;
}

interface Page {
  /** The chapter on the screen ("John.3"), or null. */
  place: () => string | null;
  /** The level and translation, as names to count a visit under. */
  about: () => string[];
  /** The reader's own recording is playing. */
  listening: () => boolean;
}
let page: Page = { place: () => null, about: () => [], listening: () => false };

let lastInput = 0;
let lastTick = 0;
/** Part of a second not yet counted. */
let rest = 0;
let restListening = 0;
let started = false;

/** The reader is here: is it a new visit? */
function here(now: number): void {
  const day = dayOf(now);
  if (keeping.peek()) {
    if (now - lastHere > GAP_MS) {
      fresh.n['s.visits'] = (fresh.n['s.visits'] ?? 0) + 1;
      (fresh.days[day] ??= [0, 0])[1]++;
    }
    lastHere = now;
  }
  if (!started || !counted.peek()) return;
  const add = (k: string) => (toSend[k] = (toSend[k] ?? 0) + 1);
  if (!visit || now - visit.last > GAP_MS) {
    // A browser that keeps nothing would be new every time, so it is not called new.
    const first = !visit && put(VISIT, JSON.stringify({ day, last: now }));
    add('s.visits');
    if (first) add('s.new');
    if (visit?.day !== day) add('s.devices');
    for (const k of [`d.${device()}`, `a.${browser()}`, `r.${cameFrom()}`, `o.${new Date(now).getHours()}`, ...page.about()]) add(k);
  } else if (visit.day !== day) add('s.devices');
  visit = { day, last: now };
}

/** `leaving`: the page was on the screen until this moment. */
function tick(leaving = false): void {
  if (!started) return;
  const now = Date.now();
  const gone = Math.max(0, now - lastTick);
  lastTick = now;
  if (page.listening()) {
    // Playing goes on with the screen off, where a browser wakes the page only now and then.
    restListening += Math.min(gone, 90_000);
    const secs = Math.floor(restListening / 1000);
    restListening -= secs * 1000;
    if (secs) count('s.listen', secs);
  }
  if ((document.visibilityState !== 'visible' && !leaving) || now - lastInput > IDLE_MS) return;
  here(now);
  rest += Math.min(gone, 2 * TICK_MS);
  const secs = Math.floor(rest / 1000);
  rest -= secs * 1000;
  if (!secs) return;
  count('s.secs', secs);
  const at = page.place();
  if (at) count(`t.${at}`, secs);
  if (keeping.peek()) (fresh.days[dayOf(now)] ??= [0, 0])[0] += secs;
}

/** Start the clock for this page. */
export function startClock(p: Page): void {
  if (started) return;
  page = p;
  started = true;
  lastInput = lastTick = Date.now();
  here(lastTick);
  const touched = () => {
    const now = Date.now();
    // Back after a pause: the pause itself is not time spent here.
    if (now - lastInput > IDLE_MS) lastTick = now;
    lastInput = now;
  };
  for (const e of ['pointerdown', 'pointermove', 'keydown', 'wheel', 'scroll', 'touchstart']) addEventListener(e, touched, { passive: true, capture: true });
  setInterval(() => tick(), TICK_MS);
  setInterval(keep, KEEP_MS);
  setInterval(() => {
    keepVisit();
    send();
  }, SEND_MS);
  const leave = (leaving: boolean) => {
    tick(leaving);
    keep();
    keepVisit();
    send(true);
  };
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') {
      touched();
      if (!page.listening()) lastTick = Date.now();
    } else leave(true);
  });
  addEventListener('pagehide', () => leave(false));
  // Another tab of the app added to it, cleared it, or changed the reader's choice.
  addEventListener('storage', (e: StorageEvent) => {
    if (e.key === OWN || e.key === null) own.value = readOwn();
    if (e.key === OWN_OFF || e.key === null) keeping.value = get(OWN_OFF) === null;
    if (e.key === SHARE || e.key === null) sharing.value = stored();
  });
}

function keepVisit(): void {
  if (visit && counted.peek()) put(VISIT, JSON.stringify(visit));
}
