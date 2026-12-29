// Every view is a link: #v=John.3.16&w=G0026&wv=John.3.16&wp=4&t=lamb&p=Gen.3.15~Rev.12.9&road=2&tab=word
// (wv and wp: the verse and word position a word study was opened from; road:
// which of the roads between the two ends of p is lit, when it is not the first).
// On a phone, pane=study, list or read: which screen is open (ui/phone).
// The Sources shelf: tab=sources&src=easton (a work's card open), and
// tab=sources&read=easton&term=quails (reading a dictionary, at an entry).

import { effect } from '@preact/signals';
import { type Atlas, locate, verseIndex } from './data/atlas';
import { type Depth, TAB_DEPTH, atLeast, deepen, depth } from './depth';
import * as S from './state';
import { extraFromHash, extraToHash } from './ui/extras/open';
import { askFromHash, askToHash } from './ui/ask/ask';
import { insightsFromHash, insightsToHash } from './ui/insights/state';
import { borrowed, ownLevel, screen } from './ui/phone/state';
import { chosenRoad, pickLinkedRoad } from './ui/Roads';

function osis(a: Atlas, v: number): string {
  const l = locate(a, v);
  return `${a.books[l.book].osis}.${l.chapter}.${l.verse}`;
}

export function fromOsis(a: Atlas, s: string): number | null {
  const [b, c, v] = s.split('.');
  const book = a.books.findIndex((x) => x.osis === b);
  const ch = Number(c);
  const vs = Number(v);
  if (book < 0 || !ch || !vs || ch > a.books[book].chapters.length || vs > a.books[book].chapters[ch - 1]) return null;
  return verseIndex(a, book, ch, vs);
}

/** Returns the reader's own level, which the address may have deepened. */
export function restoreFromHash(a: Atlas): Depth {
  const h = new URLSearchParams(location.hash.slice(1));
  const own = ownLevel();
  // A phone's address with the text open: a word or a theme it still names is under it, and asks for no level.
  const text = S.phone.peek() && h.get('pane') === 'read';
  const pane = h.get('pane');
  if (S.phone.peek()) {
    S.mobilePane.value = pane === 'study' || pane === 'list' ? 'study' : 'read';
    S.linksView.value = pane === 'list' ? 'list' : 'map';
  }
  const v = h.get('v');
  if (v) {
    const i = fromOsis(a, v);
    if (i !== null) S.selectVerse(i);
  } else {
    const r = h.get('r');
    const [b, c] = (r ?? '').split('.');
    const book = a.books.findIndex((x) => x.osis === b);
    if (book >= 0 && Number(c) >= 1 && Number(c) <= a.books[book].chapters.length) S.reading.value = { book, chapter: Number(c) };
  }
  const w = h.get('w');
  if (w) {
    const root = a.lemmas.key.indexOf(w);
    if (root >= 0) {
      const wv = h.get('wv');
      const verse = wv ? fromOsis(a, wv) ?? undefined : undefined;
      const wp = Number(h.get('wp'));
      const pos = verse !== undefined && Number.isInteger(wp) && wp >= 0 && h.has('wp') ? wp : undefined;
      S.study.value = { root, verse, pos };
      if (!text) deepen('study');
    }
  } else if (S.phone.peek() && h.get('tab') === 'word') S.study.value = null; // the list of the verse's words
  const t = h.get('t');
  const th = t ? a.themes.find((x) => x.id === t) : undefined;
  if (th) {
    S.theme.value = th.id;
    // A broad word's theme shows from Study on, as it does everywhere else.
    if (th.level === 'study' && !text) deepen('study');
  }
  const tab = h.get('tab') as S.Tab | null;
  if (tab && tab in TAB_DEPTH && !(text && !atLeast(TAB_DEPTH[tab]))) {
    S.tab.value = tab;
    // A shared link opens as deep as the view it points at; the Sources
    // shelf opens at any level.
    if (tab === 'sources') S.sourcesAsked.value = true;
    else deepen(TAB_DEPTH[tab]);
  }
  shelfFromHash(h);
  if (h.has('p')) pickLinkedRoad(Number(h.get('road')));
  extraFromHash(h);
  askFromHash(h);
  insightsFromHash(h);
  borrowForWords(own);
  return own;
}

/** On a phone the words borrow their level for as long as they are open. */
export function borrowForWords(own: Depth): void {
  if (S.phone.peek() && screen.peek() === 'words' && depth.peek() !== own) borrowed(own, depth.peek());
}

const SHELF_ID = /^[a-z0-9-]{1,64}$/;

/** src= (the open card), read= and term= (the dictionary and entry being read).
 * src=easton&term=quails is read as reading that entry too. */
function shelfFromHash(h: URLSearchParams): void {
  const id = (k: string) => {
    const x = h.get(k);
    return x && SHELF_ID.test(x) ? x : null;
  };
  const src = id('src');
  const term = id('term');
  const read = id('read') ?? (term ? src : null);
  S.shelfWork.value = read ?? src;
  S.shelfRead.value = read ? { dict: read, term } : null;
  if (src || read) S.shelfJump.value++;
}

function shelfToHash(h: URLSearchParams): void {
  if (S.tab.value !== 'sources') return;
  const r = S.shelfRead.value;
  if (r) {
    h.set('read', r.dict);
    if (r.term) h.set('term', r.term);
  } else if (S.shelfWork.value) h.set('src', S.shelfWork.value);
}

export function pathFromHash(a: Atlas): [number, number] | null {
  const p = new URLSearchParams(location.hash.slice(1)).get('p');
  if (!p) return null;
  const [x, y] = p.split('~').map((s) => fromOsis(a, s));
  return x !== null && y !== null && x !== undefined && y !== undefined ? [x, y] : null;
}

/** Whether a link points at a study view, which a phone then opens over the text. */
export function opensStudy(h: URLSearchParams): boolean {
  return h.has('t') || h.has('p') || h.has('w') || h.get('tab') === 'sources';
}

/** Keep the address bar in sync, adding a history entry only for a step (S.step). */
export function syncHash(a: Atlas): () => void {
  return effect(() => {
    // The tour shows other places; the address stays on the reader's own.
    if (S.guideOpen.value) return;
    const h = new URLSearchParams();
    const sel = S.selected.value;
    if (sel !== null) h.set('v', osis(a, sel));
    else h.set('r', `${a.books[S.reading.value.book].osis}.${S.reading.value.chapter}`);
    const st = S.study.value;
    if (st) {
      h.set('w', a.lemmas.key[st.root]);
      if (st.verse !== undefined) {
        h.set('wv', osis(a, st.verse));
        if (st.pos !== undefined) h.set('wp', String(st.pos));
      }
    }
    if (S.theme.value) h.set('t', S.theme.value);
    const p = S.path.value;
    if (p) {
      h.set('p', `${osis(a, p.verses[0])}~${osis(a, p.verses[p.verses.length - 1])}`);
      const road = chosenRoad();
      if (road > 0) h.set('road', String(road + 1));
    }
    h.set('tab', S.tab.value);
    // On a phone, the screen open over the text; a link that would open one says when it is the text.
    if (S.phone.value) {
      const over = S.mobilePane.value === 'study';
      if (over) h.set('pane', S.tab.value === 'connections' && S.linksView.value === 'list' ? 'list' : 'study');
      else if (opensStudy(h)) h.set('pane', 'read');
    }
    shelfToHash(h);
    extraToHash(h);
    askToHash(h);
    insightsToHash(h);
    const next = `#${h.toString()}`;
    if (location.hash !== next) S.writeAddress(next);
  });
}
