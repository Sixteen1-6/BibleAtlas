// Memorizing out loud, with what the browser has built in. "Hear it" reads a
// passage a phrase at a time in the device's own voice and waits while it is
// said back. "Say it" listens, and each word lights up as it is heard; it
// follows along, never grades, and keeps and records nothing.
//
// Turning speech into words is the browser's work, and where it does that
// differs. Firefox does it on the device, and Chrome and Edge on a computer
// can; there it is asked to. Elsewhere the voice may go to the browser's maker
// (Chrome on Android sends it to Google, and Safari does not say), so the
// reader is told first, and nothing is heard until they agree.

import { signal } from '@preact/signals';
import { playing } from '../own-audio/state';
import { Follower } from './heard';
import type { Phrase } from './phrases';

/** Whether a browser that may send the voice to its maker is used at all, once the reader agrees. */
const MAY_SEND = true;

type How = { langs: string[]; processLocally?: boolean };
interface Result {
  readonly isFinal: boolean;
  readonly 0: { readonly transcript: string };
}
interface Recognizer {
  lang: string;
  continuous: boolean;
  interimResults: boolean;
  processLocally?: boolean;
  onstart: (() => void) | null;
  onresult: ((e: { results: ArrayLike<Result> }) => void) | null;
  onerror: ((e: { error: string }) => void) | null;
  onend: (() => void) | null;
  start(): void;
  stop(): void;
  abort(): void;
}
interface RecognizerType {
  new (): Recognizer;
  available?(how: How): Promise<'available' | 'downloadable' | 'downloading' | 'unavailable'>;
  install?(how: How): Promise<boolean>;
}
const w = window as unknown as { SpeechRecognition?: RecognizerType; webkitSpeechRecognition?: RecognizerType };
const Recognizer = w.SpeechRecognition ?? w.webkitSpeechRecognition;

export const canRead = 'speechSynthesis' in window && 'SpeechSynthesisUtterance' in window;
export const canListen = !!Recognizer && (MAY_SEND || !!Recognizer.available);

/** Who the voice may go to, in words. */
export const MAKER = /SamsungBrowser/.test(navigator.userAgent)
  ? 'an online service'
  : /Edg/.test(navigator.userAgent)
    ? 'Microsoft'
    : /iPhone|iPad|Macintosh.*Version\/[\d.]+ .*Safari/.test(navigator.userAgent)
      ? 'Apple'
      : /Chrome/.test(navigator.userAgent)
        ? 'Google'
        : 'the browser’s maker';

export type Doing = 'nothing' | 'reading' | 'your-turn' | 'opening' | 'listening' | 'finishing' | 'read' | 'said';
export const doing = signal<Doing>('nothing');
/** The phrase being read or to be said back: its first word, and the one after its last. */
export const phrase = signal<readonly [number, number] | null>(null);
export const heard = signal<ReadonlySet<number>>(new Set());
/** Words shown after a pause. */
export const shown = signal<ReadonlySet<number>>(new Set());
export const reached = signal(-1);
export const trouble = signal<string | null>(null);
/** What the reader has to agree to first. */
export const asking = signal<'send' | 'download' | 'downloading' | null>(null);

export const isOn = () => !['nothing', 'read', 'said'].includes(doing.value);

/** Counts what was asked for, so that whatever was stopped meanwhile stays stopped. */
let turn = 0;
let ear: Recognizer | null = null;
let clock = 0;
let awake: { release(): Promise<void> } | null = null;

const wait = (ms: number) => new Promise((r) => window.setTimeout(r, ms));

/** The screen stays on: the reader's hands are not on it. */
async function stayAwake(mine: number): Promise<void> {
  try {
    const lock = await navigator.wakeLock?.request('screen');
    if (mine === turn) awake = lock ?? null;
    else void lock?.release();
  } catch {
    // Refused, to save power: it dims as it always does.
  }
}

/** Their own recording gives way. */
function hush(): void {
  if (playing.peek()) void import('../own-audio/player').then((p) => playing.peek() && p.toggle());
}

function halt(): void {
  turn++;
  window.clearInterval(clock);
  // Only when there is something to stop: some browsers drop what is said right after it.
  if (canRead && (doing.peek() === 'reading' || speechSynthesis.speaking)) speechSynthesis.cancel();
  if (ear) {
    ear.onstart = ear.onresult = ear.onerror = ear.onend = null;
    ear.abort();
    ear = null;
  }
  void awake?.release().catch(() => {});
  awake = null;
  phrase.value = null;
}

/** Stop, as if nothing had been read or said. */
export function clear(): void {
  halt();
  doing.value = 'nothing';
  heard.value = new Set();
  shown.value = new Set();
  reached.value = -1;
  trouble.value = null;
  asking.value = null;
}

// ------------------------------------------------------------ hear it

/** An English voice kept on the device, in the reader's own English where there is one. */
function voice(): SpeechSynthesisVoice | undefined {
  const mine = navigator.language.startsWith('en') ? navigator.language : 'en-US';
  const score = (v: SpeechSynthesisVoice) => (v.localService ? 4 : 0) + (v.lang.replace('_', '-') === mine ? 2 : 0) + (v.default ? 1 : 0);
  return speechSynthesis
    .getVoices()
    .filter((v) => v.lang.startsWith('en'))
    .sort((x, y) => score(y) - score(x))[0];
}

/** Read this out. True once it is said, false when this browser could not. */
function say(text: string): Promise<boolean> {
  return new Promise((done) => {
    const u = new SpeechSynthesisUtterance(text);
    const v = voice();
    if (v) u.voice = v;
    u.lang = v?.lang ?? 'en-US';
    u.rate = 0.9;
    // Browsers have been known never to say that they are done.
    const late = window.setTimeout(() => done(true), 6000 + text.length * 200);
    const end = (ok: boolean) => (window.clearTimeout(late), done(ok));
    u.onend = () => end(true);
    u.onerror = (e) => end(e.error === 'canceled' || e.error === 'interrupted');
    speechSynthesis.speak(u);
  });
}

/** Read the passage a phrase at a time, and wait after each while it is said back. */
export async function read(all: Phrase[]): Promise<void> {
  clear();
  hush();
  const mine = turn;
  doing.value = 'reading';
  void stayAwake(mine);
  for (const p of all) {
    phrase.value = [p.from, p.to];
    doing.value = 'reading';
    const began = performance.now();
    const ok = await say(p.spoken);
    if (mine !== turn) return;
    if (!ok) {
      clear();
      trouble.value = 'This browser could not read it out.';
      return;
    }
    doing.value = 'your-turn';
    // A little longer than it took to read.
    await wait((performance.now() - began) * 1.3 + 1200);
    if (mine !== turn) return;
  }
  halt();
  doing.value = 'read';
}

// ------------------------------------------------------------ say it

const AGREED = 'atlas.listen';
let agreed = (() => {
  try {
    return localStorage.getItem(AGREED) === 'yes';
  } catch {
    return false;
  }
})();
const LOCAL: How = { langs: ['en-US'], processLocally: true };

/** What was asked for, kept while the reader is asked about it. */
let asked: { words: string[]; helps: boolean } | null = null;

/** Listen while `words` are said. With `helps`, a pause shows the next word. */
export async function listen(words: string[], helps: boolean): Promise<void> {
  clear();
  if (!Recognizer) return;
  asked = { words, helps };
  if (Recognizer.available) {
    const mine = turn;
    doing.value = 'opening';
    const at = await Recognizer.available(LOCAL).catch(() => 'unavailable' as const);
    if (mine !== turn) return;
    if (at === 'available') return open(true);
    doing.value = 'nothing';
    if (at !== 'unavailable' && Recognizer.install) {
      asking.value = 'download';
      return;
    }
  }
  if (!MAY_SEND) trouble.value = 'This browser cannot listen on this device.';
  else if (agreed) open(false);
  else asking.value = 'send';
}

/** The reader agreed to what was asked. */
export async function agree(): Promise<void> {
  if (asking.peek() === 'download') {
    asking.value = 'downloading';
    const mine = turn;
    const ok = await Recognizer!.install!(LOCAL).catch(() => false);
    if (mine !== turn) return;
    asking.value = null;
    if (ok) open(true);
    else if (MAY_SEND && !agreed) asking.value = 'send';
    else if (MAY_SEND) open(false);
    else trouble.value = 'The download did not work. Try again later.';
    return;
  }
  agreed = true;
  try {
    localStorage.setItem(AGREED, 'yes');
  } catch {
    // Storage blocked: asked again next time.
  }
  asking.value = null;
  open(false);
}

const TROUBLE: Record<string, string> = {
  'not-allowed': 'The microphone is off for this site. You can allow it in the browser’s settings.',
  'service-not-allowed': 'This browser would not listen. Check that the microphone is allowed, and on an iPhone that Dictation is on.',
  'audio-capture': 'No microphone was found.',
  network: 'This browser could not reach the service it listens with.',
  'language-not-supported': 'This browser cannot listen in English.',
};
/** Milliseconds: after the last word, a pause that shows the next, the longer one before the first, and with no help. */
const END = 1300;
const PAUSE = 4000;
const FIRST = 7000;
const QUIET = 15_000;

function open(local: boolean): void {
  const { words, helps } = asked!;
  halt();
  hush();
  const mine = turn;
  const follow = new Follower(words);
  doing.value = 'opening';
  void stayAwake(mine);
  /** What earlier turns of the browser's listening made out: it stops by itself after a pause, and is begun again. */
  let before = '';
  let text = '';
  let changed = performance.now();
  let ended = 0;
  let alone = 0;
  let quick = 0;
  let far = -1;

  const fail = (why: string) => {
    clear();
    trouble.value = why;
  };
  const hear = (all: string) => {
    const f = follow.find(all);
    if (f.onIt || f.reached > far || [...f.words].some((x) => !heard.peek().has(x))) {
      changed = performance.now();
      alone = 0;
    }
    far = Math.max(far, f.reached);
    heard.value = f.words;
    reached.value = f.reached;
    ended = f.over ? ended || performance.now() : 0;
  };
  const begin = () => {
    const r = new Recognizer!();
    ear = r;
    r.lang = 'en-US';
    r.continuous = true;
    r.interimResults = true;
    if (local) r.processLocally = true;
    const began = performance.now();
    r.onstart = () => {
      if (doing.peek() !== 'opening') return;
      doing.value = 'listening';
      changed = performance.now();
    };
    r.onresult = (e) => {
      let now = '';
      let last = '';
      for (let i = 0; i < e.results.length; i++) {
        const t = e.results[i][0].transcript.trim();
        // Chrome on Android gives each result again with the next words added.
        if (last && t.toLowerCase().startsWith(last.toLowerCase())) now = now.slice(0, now.length - last.length);
        else if (now) now += ' ';
        now += t;
        last = t;
      }
      text = now;
      // The last words may differ from the ones heard so far: the newest is the truest.
      hear(`${before} ${text}`);
    };
    r.onerror = (e) => {
      if (e.error === 'no-speech' || e.error === 'aborted') return;
      fail(TROUBLE[e.error] ?? 'This browser stopped listening.');
    };
    r.onend = () => {
      if (mine !== turn) return;
      if (doing.peek() === 'finishing') return done();
      before = `${before} ${text}`.trim();
      text = '';
      quick = performance.now() - began < 400 ? quick + 1 : 0;
      if (quick > 3) return fail('This browser stopped listening.');
      window.setTimeout(() => mine === turn && doing.peek() !== 'finishing' && begin(), 80);
    };
    try {
      r.start();
    } catch {
      fail('This browser would not listen.');
    }
  };
  begin();

  // It never listens longer than a minute, and three seconds more for each word.
  const most = performance.now() + 60_000 + 3000 * words.length;
  clock = window.setInterval(() => {
    if (doing.peek() !== 'listening') return;
    const t = performance.now();
    const still = t - changed;
    if (t > most || (ended && t - ended > END && still > END)) return finish();
    if (ended) return;
    if (helps && still > (far < 0 && !alone ? FIRST : PAUSE)) {
      // Three words that did not help: the reader has gone.
      if (alone === 3) return finish();
      alone++;
      changed = t;
      let next = reached.peek() + 1;
      while (next < words.length && (heard.peek().has(next) || shown.peek().has(next))) next++;
      if (next < words.length) shown.value = new Set([...shown.peek(), next]);
    } else if (!helps && still > QUIET) finish();
  }, 200);
}

function done(): void {
  halt();
  if (heard.peek().size) doing.value = 'said';
  else {
    clear();
    trouble.value = 'Nothing was heard. Check that the microphone is on, and say it again.';
  }
}

/** The reader has said it. The last words may not have been made out yet. */
export function finish(): void {
  if (doing.peek() === 'opening') return clear();
  if (doing.peek() !== 'listening' || !ear) return;
  doing.value = 'finishing';
  const mine = turn;
  ear.stop();
  // A browser that never says that it is done.
  window.setTimeout(() => mine === turn && done(), 1500);
}

// It never listens or reads on while the page is away.
document.addEventListener('visibilitychange', () => {
  if (document.hidden && isOn()) clear();
});
