// The sky page (/sky/): every verse of the Bible as a star, placed by its
// cross-references, with the people, places, themes and events shining among the
// verses that use them, and everything connected. A page of its own beside
// the main map. It reads the same build output as the map (data/atlas.bin,
// the BSB text shards, the themes, the tours, and the People, Places,
// Quotations and Prophecies extras' files) and stores nothing of its own (the time spent
// here is added to Insights, data/insights.ts).

import '@fontsource/instrument-sans/400.css';
import '@fontsource/instrument-sans/600.css';
import '@fontsource/literata/400.css';
import { render } from 'preact';
import { useEffect, useMemo, useRef, useState } from 'preact/hooks';
import { type Atlas, label, loadAtlas, locate, verseIndex } from '../data/atlas';
import { startClock, used } from '../data/insights';
import { watchPresses } from '../ui/insights/presses';
import { getVerse } from '../data/text';
import { THREAD_VOTES, themeLinksOf } from '../data/thread';
import { onSafariPinch, pinchOf } from '../pinch';
import { GENRE, rgb } from '../ui/colors';
import { type Stars, buildStars } from './layout';
import { KINDS, KIND_COLOR, KIND_LABEL, KIND_PLURAL, type Kind, type Noun, type Nouns, type Step, type Tie, closeness, findPath, loadNouns, placeNouns, sharedVerses, tiesOf } from './nouns';
import { type Camera, type Points, SkyRenderer, project, viewProjection } from './render';
import { STORY_KINDS, type Stories, type StoryKind, THREADS, type ThreadId, type Tour, loadStories } from './stories';
import './sky.css';

// A node is a verse (0 .. n-1) or a name (n + its index in nouns.list).

interface World {
  a: Atlas;
  st: Stars;
  nouns: Nouns;
  stories: Stories;
  pts: Points;
  /** Lower-cased name or label -> node, the name used most often winning. */
  byName: Map<string, number>;
  /** Every name as shown, for the search box's list. */
  names: string[];
}

type Focus =
  | { kind: 'none' }
  | { kind: 'node'; node: number }
  | { kind: 'path'; from: number; to: number }
  | { kind: 'group'; genre: string }
  | { kind: 'tour'; id: string; at: number }
  | { kind: 'thread'; id: ThreadId };

type Show = Record<'verse' | Kind, boolean>;
const SHOW_ALL: Show = { verse: true, person: true, place: true, theme: true, event: true, word: true };

// ------------------------------------------------------------ helpers

/** A verse's links that readers voted up, as [verse, votes], strongest first. */
function linksOf(a: Atlas, v: number): [number, number][] {
  const best = new Map<number, number>();
  const add = (u: number, w: number) => {
    if (u === v || w <= 0) return;
    if ((best.get(u) ?? 0) < w) best.set(u, w);
  };
  for (let e = a.xOff[v]; e < a.xOff[v + 1]; e++) add(a.xDst[e], a.xVotes[e]);
  for (let i = a.xInOff[v]; i < a.xInOff[v + 1]; i++) add(a.xSrc[a.xInEdge[i]], a.xVotes[a.xInEdge[i]]);
  return [...best].sort((p, q) => q[1] - p[1] || p[0] - q[0]);
}

function nodeKind(w: World, node: number): 'verse' | Kind {
  return node < w.a.n ? 'verse' : w.nouns.list[node - w.a.n].kind;
}

function nodeName(w: World, node: number): string {
  return node < w.a.n ? label(w.a, node) : w.nouns.list[node - w.a.n].label;
}

function nodeColor(w: World, node: number): string {
  const k = nodeKind(w, node);
  return k === 'verse' ? '#e9e3d3' : KIND_COLOR[k];
}

/** "John 3:16", "jn 3 16", "1 cor 13", "Genesis 1" -> first verse meant, or null. */
function parseRef(a: Atlas, q: string): number | null {
  const m = /^\s*([1-3]?\s*[a-z][a-z .]*?)\s*(\d+)(?:\s*[:. v]\s*(\d+))?\s*$/i.exec(q);
  if (!m) return null;
  const key = m[1].toLowerCase().replace(/[\s.]/g, '');
  const ch = Number(m[2]);
  const vs = m[3] ? Number(m[3]) : 1;
  let book = a.books.findIndex((b) => b.osis.toLowerCase() === key || b.name.toLowerCase().replace(/\s/g, '') === key);
  if (book < 0) book = a.books.findIndex((b) => b.name.toLowerCase().replace(/\s/g, '').startsWith(key) || b.osis.toLowerCase().startsWith(key));
  if (key === 'psalm') book = a.books.findIndex((b) => b.osis === 'Ps');
  if (book < 0) return null;
  const b = a.books[book];
  if (ch < 1 || ch > b.chapters.length || vs < 1 || vs > b.chapters[ch - 1]) return null;
  return verseIndex(a, book, ch, vs);
}

/** A verse reference or a name, as typed. */
function findNode(w: World, q: string): number | null {
  const t = q.trim();
  if (!t) return null;
  const lower = t.toLowerCase();
  // A name first where one matches exactly ("Job", "Amos" are people too,
  // but "Job 1" is a verse).
  const exact = w.byName.get(lower);
  if (exact !== undefined && !/\d/.test(t)) return exact;
  const v = parseRef(w.a, t);
  if (v !== null) return v;
  if (exact !== undefined) return exact;
  // "stones" for stone.
  const one = lower.endsWith('s') ? w.byName.get(lower.slice(0, -1)) : undefined;
  if (one !== undefined) return one;
  let best: number | null = null;
  for (const [k, node] of w.byName) {
    if (!k.startsWith(lower)) continue;
    if (best === null || w.nouns.list[node - w.a.n].verses.length > w.nouns.list[best - w.a.n].verses.length) best = node;
  }
  return best;
}

function osisOf(a: Atlas, v: number): string {
  const l = locate(a, v);
  return `${a.books[l.book].osis}.${l.chapter}.${l.verse}`;
}

function fromOsis(a: Atlas, s: string): number | null {
  const [b, c, v] = s.split('.');
  const book = a.books.findIndex((x) => x.osis === b);
  const ch = Number(c);
  const vs = Number(v);
  if (book < 0 || !ch || !vs || ch > a.books[book].chapters.length || vs > a.books[book].chapters[ch - 1]) return null;
  return verseIndex(a, book, ch, vs);
}

/** A node in the address: "John.3.16", "person:Abraham", "place:Jerusalem", "theme:light". */
function tokenOf(w: World, node: number): string {
  if (node < w.a.n) return osisOf(w.a, node);
  const x = w.nouns.list[node - w.a.n];
  return `${x.kind}:${encodeURIComponent(x.kind === 'theme' ? x.id! : x.label)}`;
}

function fromToken(w: World, s: string | null): number | null {
  if (!s) return null;
  const at = s.indexOf(':');
  if (at < 0) return fromOsis(w.a, s);
  const kind = s.slice(0, at);
  const val = decodeURIComponent(s.slice(at + 1));
  let i = w.nouns.list.findIndex((x) => x.kind === kind && (kind === 'theme' ? x.id === val : x.label === val));
  // A plain name where several share it: the one named most.
  if (i < 0 && kind !== 'theme')
    w.nouns.list.forEach((x, j) => {
      if (x.kind === kind && x.name === val && (i < 0 || x.verses.length > w.nouns.list[i].verses.length)) i = j;
    });
  return i < 0 ? null : w.a.n + i;
}

function focusFromHash(w: World): Focus {
  const h = new URLSearchParams(location.hash.slice(1));
  const from = fromToken(w, h.get('from'));
  const to = fromToken(w, h.get('to'));
  if (from !== null && to !== null) return { kind: 'path', from, to };
  const tour = w.stories.tours.find((x) => x.id === h.get('tour'));
  if (tour) return { kind: 'tour', id: tour.id, at: Math.max(0, Math.min(tour.steps.length, Number(h.get('at')) || 1) - 1) };
  const thread = h.get('thread');
  if (thread && Object.hasOwn(THREADS, thread)) return { kind: 'thread', id: thread as ThreadId };
  const t = h.get('t');
  const node = fromToken(w, h.get('v') ?? (t ? `theme:${t}` : null));
  if (node !== null) return { kind: 'node', node };
  return { kind: 'none' };
}

function focusToHash(w: World, f: Focus): string {
  if (f.kind === 'node') return `#v=${tokenOf(w, f.node)}`;
  if (f.kind === 'path') return `#from=${tokenOf(w, f.from)}&to=${tokenOf(w, f.to)}`;
  if (f.kind === 'tour') return `#tour=${f.id}&at=${f.at + 1}`;
  if (f.kind === 'thread') return `#thread=${f.id}`;
  return '';
}

/** The main map's address for a verse or a theme, on the same site. */
function mapHref(w: World, node: number): string | null {
  const base = import.meta.env.BASE_URL;
  if (node < w.a.n) return `${base}#v=${osisOf(w.a, node)}`;
  const x = w.nouns.list[node - w.a.n];
  if (x.kind === 'theme') return `${base}#t=${encodeURIComponent(x.id!)}`;
  return null;
}

/** How far back the camera stands to see the whole sky: further on a tall,
 *  narrow phone screen. */
function homeDist(): number {
  return 2.2 * Math.max(1, 0.8 / (innerWidth / Math.max(1, innerHeight)));
}

type Line = [number, number, number, [number, number, number]];

function lineData(pts: Points, lines: Line[]): Float32Array {
  const out = new Float32Array(lines.length * 14);
  lines.forEach(([s, d, alpha, c], i) => {
    const o = i * 14;
    for (const [k, v] of [
      [0, s],
      [7, d],
    ] as const) {
      out[o + k] = pts.pos[v * 3];
      out[o + k + 1] = pts.pos[v * 3 + 1];
      out[o + k + 2] = pts.pos[v * 3 + 2];
      out[o + k + 3] = c[0];
      out[o + k + 4] = c[1];
      out[o + k + 5] = c[2];
      out[o + k + 6] = alpha;
    }
  });
  return out;
}

const GOLD = rgb('#ffd27a');
const KIND_RGB: Record<Kind, [number, number, number]> = { person: rgb(KIND_COLOR.person), place: rgb(KIND_COLOR.place), theme: rgb(KIND_COLOR.theme), event: rgb(KIND_COLOR.event), word: rgb(KIND_COLOR.word) };
const THREAD_RGB: Record<ThreadId, [number, number, number]> = { quotes: rgb(THREADS.quotes.color), fulfilled: rgb(THREADS.fulfilled.color) };

/** The nouns that belong most with a name, by the share of verses they have in
 *  common. */
function closestNouns(nouns: Nouns, i: number, ties: Tie[]): Tie[] {
  return ties
    .filter((t) => nouns.list[t.noun].kind === 'word' && t.shared > 0)
    .map((t) => [closeness(nouns, i, t), t] as const)
    .sort((p, q) => q[0] - p[0] || p[1].noun - q[1].noun)
    .slice(0, 12)
    .map((x) => x[1]);
}

// ------------------------------------------------------------ the page

/** A few ways in, for a first look: [from, to or '', what the link says]. */
const TRIES: [string, string, string][] = [
  ['place:Bethlehem', 'Rev.22.16', 'Bethlehem to the Morning Star'],
  ['person:Adam', 'person:Jesus Christ', 'Adam to Jesus'],
  ['person:Abraham', '', 'Abraham'],
  ['theme:light', '', 'Light'],
];

interface LabelItem {
  node: number;
  text: string;
  color: string;
  /** Larger first when names would overlap; 1e6 and over before the books. */
  weight: number;
}

function Sky({ w }: { w: World }) {
  const { a, st, nouns, pts } = w;
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const labelsRef = useRef<HTMLDivElement>(null);
  const rendererRef = useRef<SkyRenderer | null>(null);
  const cam = useRef<Camera>({ target: [0, 0, 0], yaw: 0.6, pitch: 0.75, dist: homeDist() });
  const goal = useRef<Camera | null>(null);
  const dirty = useRef(true);
  const zoomRef = useRef<(k: number) => void>(() => {});
  const closeRef = useRef<() => void>(() => {});
  /** Moves along the tour being followed, or null off a tour. */
  const stepRef = useRef<((by: number) => void) | null>(null);
  const visibleRef = useRef<Uint8Array>(new Uint8Array(pts.n).fill(1));
  // Where the chosen thing sits on screen: beside the card, not under it.
  const shift = useRef<[number, number]>([0, 0]);
  const shiftGoal = useRef<[number, number]>([0, 0]);
  const [focus, setFocus] = useState<Focus>(() => focusFromHash(w));
  const [show, setShow] = useState<Show>(SHOW_ALL);
  const [hover, setHover] = useState<{ node: number; x: number; y: number } | null>(null);
  const [query, setQuery] = useState('');
  const [query2, setQuery2] = useState('');
  const [connecting, setConnecting] = useState(false);
  const [miss, setMiss] = useState(false);
  /** The one panel open at the right, if any: closed until asked for, so the sky stays clear. */
  const [panel, setPanel] = useState<'stories' | 'show' | null>(null);
  const [error, setError] = useState<string | null>(null);

  const path = useMemo(() => (focus.kind === 'path' ? findPath(a, nouns, focus.from, focus.to) : null), [a, nouns, focus]);

  const tour = focus.kind === 'tour' ? w.stories.tours.find((t) => t.id === focus.id)! : null;
  const at = focus.kind === 'tour' ? focus.at : 0;
  const carded = focus.kind !== 'none' && focus.kind !== 'group';

  // What is lit, which lines are drawn and which names are written.
  const view = useMemo(() => {
    const lit: number[] = [];
    const lines: Line[] = [];
    const labels: LabelItem[] = [];
    const add = (node: number, weight: number) => {
      if (!labels.some((l) => l.node === node)) labels.push({ node, text: nodeName(w, node), color: nodeColor(w, node), weight });
    };
    if (focus.kind === 'none') {
      // The books' names, and the names used most.
      const byUse = nouns.list.map((_, i) => i).sort((p, q) => nouns.list[q].verses.length - nouns.list[p].verses.length);
      const names = byUse.filter((i) => nouns.list[i].kind !== 'word').slice(0, 80);
      const common = byUse.filter((i) => nouns.list[i].kind === 'word').slice(0, 40);
      for (const i of [...names, ...common]) add(a.n + i, nouns.list[i].verses.length);
      return { lit: null as number[] | null, lines, labels, books: true };
    }
    if (focus.kind === 'group') {
      for (let v = 0; v < a.n; v++) if (a.books[a.verseBook[v]].genre === focus.genre) lit.push(v);
      return { lit, lines, labels, books: true };
    }
    if (focus.kind === 'thread') {
      for (const [ot, nt, echo] of w.stories.threads[focus.id]) {
        lit.push(ot, nt);
        lines.push([ot, nt, echo ? 0.25 : 0.6, THREAD_RGB[focus.id]]);
      }
      return { lit, lines, labels, books: true };
    }
    if (focus.kind === 'tour') {
      const steps = tour!.steps;
      if (tour!.noun !== undefined) lit.push(a.n + tour!.noun);
      steps.forEach((v, k) => {
        lit.push(v);
        // The way come is bright, the way ahead faint.
        if (k > 0) lines.push([steps[k - 1], v, k <= at ? 1 : 0.22, GOLD]);
        add(v, k === at ? 2e9 : 1e6 - Math.abs(k - at));
      });
      return { lit, lines, labels, books: false };
    }
    if (focus.kind === 'path') {
      lit.push(focus.from, focus.to);
      add(focus.from, 2e9);
      add(focus.to, 2e9);
      for (const s of path ?? []) {
        lit.push(s.to);
        lines.push([s.from, s.to, 1, GOLD]);
        add(s.to, 1e9);
      }
      return { lit, lines, labels, books: false };
    }
    const node = focus.node;
    lit.push(node);
    add(node, 2e9);
    if (node < a.n) {
      const links = linksOf(a, node).slice(0, 60);
      const top = links[0]?.[1] ?? 1;
      for (const [u, votes] of links) {
        lit.push(u);
        lines.push([node, u, 0.25 + 0.75 * (votes / top), GOLD]);
      }
      for (let k = nouns.nounOff[node]; k < nouns.nounOff[node + 1]; k++) {
        const j = nouns.nounAt[k];
        lit.push(a.n + j);
        lines.push([node, a.n + j, 0.8, KIND_RGB[nouns.list[j].kind]]);
        add(a.n + j, nouns.list[j].kind === 'word' ? 1e6 - 1 : 1e6);
      }
      for (const id of ['quotes', 'fulfilled'] as const)
        for (const [u] of threadEnds(w, id, node)) {
          lit.push(u);
          lines.push([node, u, 1, THREAD_RGB[id]]);
        }
      return { lit, lines, labels, books: false };
    }
    const i = node - a.n;
    const x = nouns.list[i];
    const vs = x.verses;
    const stride = Math.max(1, Math.ceil(vs.length / 400));
    for (let k = 0; k < vs.length; k++) {
      lit.push(vs[k]);
      if (k % stride === 0) lines.push([node, vs[k], 0.18, KIND_RGB[x.kind]]);
    }
    const ties = tiesOf(nouns, i);
    closestNouns(nouns, i, ties).forEach((t, r) => {
      lit.push(a.n + t.noun);
      lines.push([node, a.n + t.noun, 0.5, KIND_RGB.word]);
      if (r < 8) add(a.n + t.noun, 1e6 - 1 - r);
    });
    ties
      .filter((t) => nouns.list[t.noun].kind !== 'word')
      .slice(0, 40)
      .forEach((t, r) => {
        lit.push(a.n + t.noun);
        lines.push([node, a.n + t.noun, t.family ? 0.9 : 0.6, GOLD]);
        if (r < 16) add(a.n + t.noun, 1e6 + 100 - r);
      });
    if (x.kind === 'theme' && x.id) {
      const t = a.themes.find((y) => y.id === x.id);
      if (t) for (const e of themeLinksOf(a, t, THREAD_VOTES)) lines.push([a.xSrc[e], a.xDst[e], 0.12, GOLD]);
    }
    return { lit, lines, labels, books: false };
  }, [w, a, nouns, focus, path, tour, at]);

  // The chain a spark runs along: the path's nodes, a tour's last leg, or none.
  const chainRef = useRef<number[] | null>(null);
  chainRef.current = focus.kind === 'path' && path ? [focus.from, ...path.map((s) => s.to)] : tour && at > 0 ? [tour.steps[at - 1], tour.steps[at]] : null;

  const labelItemsRef = useRef<LabelItem[]>([]);
  labelItemsRef.current = view.labels;
  const showBooksRef = useRef(true);
  showBooksRef.current = view.books && show.verse;

  // Keep the address in step, so a view can be shared.
  useEffect(() => {
    const h = focusToHash(w, focus);
    if (h !== location.hash) history.replaceState(null, '', h || location.pathname);
  }, [w, focus]);
  useEffect(() => {
    const on = () => setFocus(focusFromHash(w));
    addEventListener('hashchange', on);
    return () => removeEventListener('hashchange', on);
  }, [w]);

  // Fly toward what was chosen.
  useEffect(() => {
    const phone = innerWidth < 640;
    // The card is at the bottom on a phone and on the left elsewhere.
    shiftGoal.current = !carded ? [0, 0] : phone ? [0, 0.5] : [Math.min(0.22, 320 / innerWidth), 0];
    dirty.current = true;
    const c = cam.current;
    if (focus.kind === 'node' || tour) {
      const v = tour ? tour.steps[at] : (focus as { node: number }).node;
      goal.current = { ...c, target: [pts.pos[v * 3], pts.pos[v * 3 + 1], pts.pos[v * 3 + 2]], dist: Math.min(c.dist, v < a.n ? 0.9 : 1.4) };
      if (tour) {
        // Near enough to tell this step from the ones beside it.
        let leg = 0;
        for (const u of [tour.steps[at - 1], tour.steps[at + 1]])
          if (u !== undefined) leg = Math.max(leg, Math.hypot(pts.pos[u * 3] - pts.pos[v * 3], pts.pos[u * 3 + 1] - pts.pos[v * 3 + 1], pts.pos[u * 3 + 2] - pts.pos[v * 3 + 2]));
        goal.current.dist = Math.max(0.3, Math.min(0.9, leg * 3));
      }
    } else if (focus.kind === 'path' && path) {
      const nodes = [focus.from, ...path.map((s) => s.to)];
      const t: [number, number, number] = [0, 0, 0];
      for (const v of nodes) for (let k = 0; k < 3; k++) t[k] += pts.pos[v * 3 + k] / nodes.length;
      let r = 0;
      for (const v of nodes) r = Math.max(r, Math.hypot(pts.pos[v * 3] - t[0], pts.pos[v * 3 + 1] - t[1], pts.pos[v * 3 + 2] - t[2]));
      goal.current = { ...c, target: t, dist: Math.max(0.6, Math.min(homeDist() * 1.2, r * (innerWidth < 640 ? 4.5 : 3.4))) };
    } else if (focus.kind === 'thread') {
      goal.current = { ...c, target: [0, 0, 0], dist: homeDist() };
    }
  }, [focus, pts, path, a, tour, at]);

  // Set up WebGL once.
  useEffect(() => {
    const canvas = canvasRef.current!;
    try {
      rendererRef.current = new SkyRenderer(canvas, pts);
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
      return;
    }
    let raf = 0;
    const size = () => {
      const dpr = Math.min(devicePixelRatio || 1, 2);
      canvas.width = Math.round(canvas.clientWidth * dpr);
      canvas.height = Math.round(canvas.clientHeight * dpr);
      dirty.current = true;
    };
    const ro = new ResizeObserver(size);
    ro.observe(canvas);
    size();
    const still = matchMedia('(prefers-reduced-motion: reduce)');
    let last = performance.now();
    let idle = 0;
    let dragging = false;
    let sparking = false;

    const bookVerses = (b: number) => a.books[b].chapters.reduce((s, c) => s + c, 0);
    const bookOrder = a.books.map((_, b) => b).sort((p, q) => bookVerses(q) - bookVerses(p));

    // Names over the sky: the chosen thing's first, then larger books and
    // names; a name that would sit on one already placed waits until the
    // reader comes closer.
    const placeLabels = (m: Float32Array) => {
      const box = labelsRef.current;
      if (!box) return;
      const cw = canvas.clientWidth;
      const ch = canvas.clientHeight;
      const kids = box.children as HTMLCollectionOf<HTMLElement>;
      const placed: [number, number, number][] = [];
      const put = (el: HTMLElement | undefined, x: number, y: number, z: number, text: string) => {
        if (!el) return;
        const p = project(m, x, y, z, cw, ch);
        const half = text.length * 3.4 + 4;
        if (!p || p[0] < -50 || p[0] > cw + 50 || p[1] < -20 || p[1] > ch + 20 || placed.some(([px, py, hw]) => Math.abs(px - p[0]) < hw + half && Math.abs(py - p[1]) < 15)) {
          el.style.visibility = 'hidden';
          return;
        }
        placed.push([p[0], p[1], half]);
        el.style.visibility = '';
        el.style.transform = `translate(${p[0].toFixed(1)}px, ${p[1].toFixed(1)}px) translate(-50%, -50%)`;
        el.style.opacity = String(Math.max(0.3, Math.min(1, 1.6 / p[2])));
      };
      const items = labelItemsRef.current;
      const vis = visibleRef.current;
      const order = items.map((_, k) => k).sort((p, q) => items[q].weight - items[p].weight);
      const nodeLabel = (k: number) => {
        const it = items[k];
        const el = kids[a.books.length + k];
        if (!vis[it.node]) {
          if (el) el.style.visibility = 'hidden';
          return;
        }
        put(el, pts.pos[it.node * 3], pts.pos[it.node * 3 + 1], pts.pos[it.node * 3 + 2], it.text);
      };
      for (const k of order) if (items[k].weight >= 1e6) nodeLabel(k);
      for (const b of bookOrder) {
        if (!showBooksRef.current) kids[b].style.visibility = 'hidden';
        else put(kids[b], st.bookCentre[b * 3], st.bookCentre[b * 3 + 1], st.bookCentre[b * 3 + 2], a.books[b].name);
      }
      for (const k of order) if (items[k].weight < 1e6) nodeLabel(k);
    };

    const frame = (now: number) => {
      raf = requestAnimationFrame(frame);
      const dt = Math.min(0.1, (now - last) / 1000);
      last = now;
      const c = cam.current;
      const g = goal.current;
      const sg = shiftGoal.current;
      const sh = shift.current;
      if (Math.abs(sg[0] - sh[0]) + Math.abs(sg[1] - sh[1]) > 1e-4) {
        const k = still.matches ? 1 : 1 - Math.exp(-dt * 4);
        sh[0] += (sg[0] - sh[0]) * k;
        sh[1] += (sg[1] - sh[1]) * k;
        dirty.current = true;
      }
      if (g) {
        const k = still.matches ? 1 : 1 - Math.exp(-dt * 4);
        for (let i = 0; i < 3; i++) c.target[i] += (g.target[i] - c.target[i]) * k;
        // A long flight draws back to see the way, then comes down on the star.
        const left = Math.hypot(g.target[0] - c.target[0], g.target[1] - c.target[1], g.target[2] - c.target[2]);
        c.dist += (Math.max(g.dist, Math.min(homeDist(), g.dist + left * 0.7)) - c.dist) * k;
        if (left < 1e-4 && Math.abs(g.dist - c.dist) < 1e-4) goal.current = null;
        dirty.current = true;
      }
      if (keys.size) {
        fly(dt);
        idle = 0;
      }
      // A slow turn while nobody touches the sky.
      idle += dt;
      if (idle > 4 && !still.matches && !dragging) {
        c.yaw += dt * 0.025;
        dirty.current = true;
      }
      const r = rendererRef.current!;
      // A spark runs along a chain from its first end to its last, and again.
      const chain = chainRef.current;
      if (chain && chain.length > 1 && !still.matches) {
        const segs = chain.length - 1;
        const head = ((now / 1000) * 0.9) % (segs + 0.6);
        const out = new Float32Array(12 * 3);
        for (let k = 0; k < 12; k++) {
          const t = Math.max(0, Math.min(segs, head - k * 0.035));
          const s = Math.min(segs - 1, Math.floor(t));
          const f = t - s;
          const p0 = chain[s] * 3;
          const p1 = chain[s + 1] * 3;
          for (let c = 0; c < 3; c++) out[k * 3 + c] = pts.pos[p0 + c] + (pts.pos[p1 + c] - pts.pos[p0 + c]) * f;
        }
        r.setSparks(out);
        sparking = true;
        dirty.current = true;
      } else if (sparking) {
        r.setSparks(new Float32Array(0));
        sparking = false;
        dirty.current = true;
      }
      if (!dirty.current) return;
      dirty.current = false;
      const dpr = canvas.width / Math.max(1, canvas.clientWidth);
      const m = viewProjection(c, canvas.width / Math.max(1, canvas.height), shift.current[0], shift.current[1]);
      r.draw(m, dpr);
      placeLabels(m);
    };
    raf = requestAnimationFrame(frame);

    // Flying with the keyboard: the arrows or W A S D move over the sky, Q and E
    // turn, R and F tilt, + and - come closer and step back.
    const keys = new Set<string>();
    const FLY = /^(Arrow(Up|Down|Left|Right)|Key[WASDQERF]|Equal|Minus|NumpadAdd|NumpadSubtract)$/;
    const held = (...codes: string[]) => (codes.some((k) => keys.has(k)) ? 1 : 0);
    const fly = (dt: number) => {
      const c = cam.current;
      const ahead = held('ArrowUp', 'KeyW') - held('ArrowDown', 'KeyS');
      const side = held('ArrowRight', 'KeyD') - held('ArrowLeft', 'KeyA');
      if (ahead || side) goal.current = null;
      const step = dt * Math.max(0.08, c.dist) * 0.8;
      c.target[0] += (-Math.sin(c.yaw) * ahead + Math.cos(c.yaw) * side) * step;
      c.target[2] += (-Math.cos(c.yaw) * ahead - Math.sin(c.yaw) * side) * step;
      // Never so far out that the sky is lost.
      const out = Math.hypot(c.target[0], c.target[2]);
      if (out > 1.6) {
        c.target[0] *= 1.6 / out;
        c.target[2] *= 1.6 / out;
      }
      c.yaw += (held('KeyE') - held('KeyQ')) * dt * 1.2;
      c.pitch = Math.max(-1.45, Math.min(1.45, c.pitch + (held('KeyR') - held('KeyF')) * dt));
      const near = held('Equal', 'NumpadAdd') - held('Minus', 'NumpadSubtract');
      if (near) zoom(Math.exp(-near * dt * 1.6));
      dirty.current = true;
    };
    const keydown = (e: KeyboardEvent) => {
      if (e.ctrlKey || e.metaKey || e.altKey || e.defaultPrevented) return;
      const t = e.target as HTMLElement;
      // Typing stays typing, and the arrows still scroll a card.
      if (t instanceof HTMLInputElement && t.type !== 'checkbox') return;
      if (e.key === 'Escape') {
        closeRef.current();
        return;
      }
      const turn = stepRef.current;
      if (turn && (e.code === 'ArrowLeft' || e.code === 'ArrowRight')) {
        e.preventDefault();
        if (!e.repeat) turn(e.code === 'ArrowRight' ? 1 : -1);
        return;
      }
      if (!FLY.test(e.code) || (e.code.startsWith('Arrow') && t.closest?.('.sk-card'))) return;
      e.preventDefault();
      keys.add(e.code);
    };
    const keyup = (e: KeyboardEvent) => keys.delete(e.code);
    const letGo = () => keys.clear();
    addEventListener('keydown', keydown);
    addEventListener('keyup', keyup);
    addEventListener('blur', letGo);

    // Turning, coming closer, choosing.
    let moved = 0;
    let lastX = 0;
    let lastY = 0;
    const pointers = new Map<number, [number, number]>();
    let pinch = 0;
    const down = (e: PointerEvent) => {
      canvas.setPointerCapture(e.pointerId);
      pointers.set(e.pointerId, [e.clientX, e.clientY]);
      dragging = true;
      moved = 0;
      lastX = e.clientX;
      lastY = e.clientY;
      idle = 0;
      if (pointers.size === 2) {
        const [p, q] = [...pointers.values()];
        pinch = Math.hypot(p[0] - q[0], p[1] - q[1]);
      }
    };
    const move = (e: PointerEvent) => {
      if (!dragging) {
        hoverAt(e.clientX, e.clientY);
        return;
      }
      pointers.set(e.pointerId, [e.clientX, e.clientY]);
      idle = 0;
      if (pointers.size === 2) {
        const [p, q] = [...pointers.values()];
        const d = Math.hypot(p[0] - q[0], p[1] - q[1]);
        if (pinch > 0) zoom(pinch / d);
        pinch = d;
        moved += 10;
        return;
      }
      const dx = e.clientX - lastX;
      const dy = e.clientY - lastY;
      lastX = e.clientX;
      lastY = e.clientY;
      moved += Math.abs(dx) + Math.abs(dy);
      const c = cam.current;
      c.yaw -= dx * 0.005;
      c.pitch = Math.max(-1.45, Math.min(1.45, c.pitch + dy * 0.005));
      dirty.current = true;
    };
    const up = (e: PointerEvent) => {
      pointers.delete(e.pointerId);
      if (pointers.size > 0) return;
      dragging = false;
      if (moved < 6) {
        const v = pick(e.clientX, e.clientY, e.pointerType === 'touch' ? 26 : 14);
        setPanel(null);
        setFocus(v === null ? { kind: 'none' } : { kind: 'node', node: v });
      }
    };
    const zoom = (k: number) => {
      const c = cam.current;
      const g = goal.current;
      c.dist = Math.max(0.04, Math.min(6, c.dist * k));
      if (g) g.dist = c.dist;
      dirty.current = true;
    };
    const wheel = (e: WheelEvent) => {
      e.preventDefault();
      idle = 0;
      const pinched = pinchOf(e);
      zoom(pinched !== null ? 1 / pinched : Math.exp(e.deltaY * (e.deltaMode === 1 ? 0.05 : 0.0015)));
    };
    const pick = (cx: number, cy: number, radius: number): number | null => {
      const rect = canvas.getBoundingClientRect();
      const x = cx - rect.left;
      const y = cy - rect.top;
      const m = viewProjection(cam.current, canvas.width / Math.max(1, canvas.height), shift.current[0], shift.current[1]);
      const vis = visibleRef.current;
      let best: number | null = null;
      let bestScore = Infinity;
      for (let v = 0; v < pts.n; v++) {
        if (!vis[v]) continue;
        const p = project(m, pts.pos[v * 3], pts.pos[v * 3 + 1], pts.pos[v * 3 + 2], rect.width, rect.height);
        if (!p) continue;
        const d = Math.hypot(p[0] - x, p[1] - y);
        if (d > radius) continue;
        // Brighter, nearer stars and names win a close call.
        const score = d - pts.size[v] * 0.8 - pts.ring[v] * 4 + p[2] * 2;
        if (score < bestScore) {
          bestScore = score;
          best = v;
        }
      }
      return best;
    };
    let hoverRaf = 0;
    const hoverAt = (cx: number, cy: number) => {
      cancelAnimationFrame(hoverRaf);
      hoverRaf = requestAnimationFrame(() => {
        const v = pick(cx, cy, 10);
        setHover(v === null ? null : { node: v, x: cx, y: cy });
      });
    };
    const leave = () => setHover(null);
    canvas.addEventListener('pointerdown', down);
    canvas.addEventListener('pointermove', move);
    canvas.addEventListener('pointerup', up);
    canvas.addEventListener('pointercancel', up);
    canvas.addEventListener('pointerleave', leave);
    canvas.addEventListener('wheel', wheel, { passive: false });
    const stopPinch = onSafariPinch(canvas, (factor) => {
      idle = 0;
      zoom(1 / factor);
    });
    zoomRef.current = zoom;
    return () => {
      cancelAnimationFrame(raf);
      ro.disconnect();
      removeEventListener('keydown', keydown);
      removeEventListener('keyup', keyup);
      removeEventListener('blur', letGo);
      canvas.removeEventListener('pointerdown', down);
      canvas.removeEventListener('pointermove', move);
      canvas.removeEventListener('pointerup', up);
      canvas.removeEventListener('pointercancel', up);
      canvas.removeEventListener('pointerleave', leave);
      canvas.removeEventListener('wheel', wheel);
      stopPinch();
    };
  }, [a, st, pts]);

  // Which kinds are shown (a chosen thing and what it lights always show),
  // what is lit, and the lines.
  useEffect(() => {
    const vis = new Uint8Array(pts.n);
    for (let v = 0; v < a.n; v++) vis[v] = show.verse ? 1 : 0;
    nouns.list.forEach((x, i) => (vis[a.n + i] = show[x.kind] ? 1 : 0));
    if (view.lit) for (const v of view.lit) vis[v] = 1;
    visibleRef.current = vis;
    const r = rendererRef.current;
    if (!r) return;
    r.setVisible(Float32Array.from(vis));
    if (view.lit) {
      const f = new Float32Array(pts.n);
      for (const v of view.lit) f[v] = 1;
      r.setLit(f);
    } else r.setLit(null);
    r.setLines(lineData(pts, view.lines));
    dirty.current = true;
  }, [view, show, pts, a, nouns, error]);

  const choose = (node: number) => setFocus({ kind: 'node', node });

  const search = (e: Event) => {
    e.preventDefault();
    const from = findNode(w, query);
    if (from === null) {
      setMiss(true);
      return;
    }
    if (connecting) {
      const to = findNode(w, query2);
      if (to === null) {
        setMiss(true);
        return;
      }
      setFocus({ kind: 'path', from, to });
    } else choose(from);
    setMiss(false);
  };

  const reset = () => {
    setFocus({ kind: 'none' });
    goal.current = { target: [0, 0, 0], yaw: cam.current.yaw, pitch: cam.current.pitch, dist: homeDist() };
  };

  const goTo = (to: number) => {
    if (tour && to >= 0 && to < tour.steps.length) setFocus({ kind: 'tour', id: tour.id, at: to });
  };
  closeRef.current = () => (panel ? setPanel(null) : focus.kind !== 'none' && reset());
  stepRef.current = tour ? (by) => goTo(at + by) : null;

  // Thousands of names: made once, so choosing a light does not walk them again.
  const nameList = useMemo(
    () => (
      <datalist id="sk-names">
        {w.names.map((n) => (
          <option key={n} value={n} />
        ))}
      </datalist>
    ),
    [w],
  );

  const startConnect = (node: number) => {
    setConnecting(true);
    setQuery(nodeName(w, node));
    setQuery2('');
    setMiss(false);
    requestAnimationFrame(() => document.getElementById('sk-to')?.focus());
  };

  if (error) {
    return (
      <div class="sk-error">
        <p>{error}</p>
        <a href={import.meta.env.BASE_URL}>Open the map instead</a>
      </div>
    );
  }

  return (
    <>
      <canvas ref={canvasRef} class="sk-canvas" aria-label="Every verse of the Bible as a star, with its people, places, themes, events and words. Drag to turn, scroll to come closer, tap a light to open it. The arrow keys fly." />
      <div ref={labelsRef} class="sk-labels" aria-hidden="true">
        {a.books.map((b) => (
          <span key={b.osis} class="sk-book">
            {b.name}
          </span>
        ))}
        {view.labels.map((l) => (
          <span key={l.node} style={{ color: l.color }}>
            {l.text}
          </span>
        ))}
      </div>

      <header class="sk-head">
        <a class="sk-back" href={import.meta.env.BASE_URL}>
          ← Bible Atlas
        </a>
        <h1>Every verse a star</h1>
        {focus.kind === 'none' && <p class="sk-sub">
          {a.n.toLocaleString()} verses, each drawn toward the verses it is linked to, with {nouns.list.length.toLocaleString()} people, places, themes, events and words shining among them. Everything here is connected.
        </p>}
        <form class="sk-search" onSubmit={search} role="search">
          <input
            value={query}
            list="sk-names"
            placeholder={connecting ? 'From (Abraham, Isaiah 53:5)' : 'A verse, a name, a word'}
            aria-label={connecting ? 'From' : 'Find a verse, person, place, theme, event or word'}
            onInput={(e) => {
              setQuery((e.target as HTMLInputElement).value);
              setMiss(false);
            }}
          />
          {connecting && (
            <input
              id="sk-to"
              value={query2}
              list="sk-names"
              placeholder="To (Bethlehem, John 3:16)"
              aria-label="To"
              onInput={(e) => {
                setQuery2((e.target as HTMLInputElement).value);
                setMiss(false);
              }}
            />
          )}
          <button type="submit">{connecting ? 'Connect' : 'Find'}</button>
        </form>
        {nameList}
        <button class="sk-link" type="button" onClick={() => setConnecting(!connecting)} aria-pressed={connecting}>
          {connecting ? 'Find one thing instead' : 'How are two things connected?'}
        </button>
        {focus.kind === 'none' && (
          <p class="sk-try">
            Try{' '}
            {TRIES.map(([from, to, text]) => {
              const f = fromToken(w, from);
              const t = to ? fromToken(w, to) : null;
              if (f === null || (to && t === null)) return null;
              return (
                <button key={text} class="sk-link" type="button" onClick={() => setFocus(t !== null ? { kind: 'path', from: f, to: t } : { kind: 'node', node: f })}>
                  {text}
                </button>
              );
            })}
          </p>
        )}
        {miss && <p class="sk-miss">Try a reference like Isaiah 53:5, or a name from the list.</p>}
      </header>

      <div class={`sk-tools${carded ? ' sk-under-card' : ''}`}>
        <button class="sk-tool sk-stories" aria-expanded={panel === 'stories'} onClick={() => setPanel(panel === 'stories' ? null : 'stories')}>
          Stories
        </button>
        <button class="sk-tool" aria-expanded={panel === 'show'} onClick={() => setPanel(panel === 'show' ? null : 'show')}>
          Show
        </button>
      </div>
      {panel === 'stories' && (
        <StoriesPanel
          w={w}
          tour={tour}
          thread={focus.kind === 'thread' ? focus.id : null}
          onTour={(t) => {
            setPanel(null);
            setFocus({ kind: 'tour', id: t.id, at: 0 });
          }}
          onThread={(id) => {
            setPanel(null);
            setFocus({ kind: 'thread', id });
          }}
          onClose={() => setPanel(null)}
        />
      )}
      {panel === 'show' && (
        <section class="sk-panel sk-panel-show" aria-label="What the sky shows">
          <button class="sk-x" aria-label="Close" onClick={() => setPanel(null)}>
            ×
          </button>
          <p class="sk-gh">Show</p>
          <div class="sk-kinds">
            {(['verse', ...KINDS] as const).map((k) => (
              <label key={k} class="sk-show">
                <input type="checkbox" checked={show[k]} onChange={() => setShow({ ...show, [k]: !show[k] })} />
                <i class={k === 'verse' ? 'sk-dot' : 'sk-dot sk-ring'} style={{ color: k === 'verse' ? '#e9e3d3' : KIND_COLOR[k] }} />
                {k === 'verse' ? 'Verses' : KIND_PLURAL[k]}
              </label>
            ))}
          </div>
          <p class="sk-gh">Light a part of the Bible</p>
          <div class="sk-list">
            {Object.entries(GENRE).map(([id, g]) => {
              const on = focus.kind === 'group' && focus.genre === id;
              return (
                <button key={id} class={on ? 'on' : ''} aria-pressed={on} onClick={() => setFocus(on ? { kind: 'none' } : { kind: 'group', genre: id })}>
                  <i style={{ background: g.color }} />
                  {g.label}
                </button>
              );
            })}
          </div>
        </section>
      )}

      <div class="sk-zoom">
        <button aria-label="Come closer" onClick={() => zoomRef.current(0.75)}>
          +
        </button>
        <button aria-label="Step back" onClick={() => zoomRef.current(1 / 0.75)}>
          −
        </button>
        <button aria-label="See the whole sky" onClick={reset}>
          ⌂
        </button>
      </div>

      {focus.kind === 'none' && !panel && <p class="sk-hint">Drag to turn. Scroll or pinch to come closer. Tap a light to open it.<span class="sk-keys"> The arrow keys fly.</span></p>}

      {focus.kind === 'node' && focus.node < a.n && <VerseCard w={w} v={focus.node} onPick={choose} onConnect={startConnect} onClose={reset} />}
      {focus.kind === 'node' && focus.node >= a.n && <NounCard w={w} node={focus.node} onPick={choose} onFollow={(t) => setFocus({ kind: 'tour', id: t.id, at: 0 })} onConnect={startConnect} onClose={reset} />}
      {focus.kind === 'path' && <PathCard w={w} from={focus.from} to={focus.to} steps={path} onPick={choose} onClose={reset} />}
      {tour && <TourCard w={w} tour={tour} at={at} onGo={goTo} onPick={choose} onMore={() => setPanel('stories')} onClose={reset} />}
      {focus.kind === 'thread' && <ThreadCard w={w} id={focus.id} onPick={choose} onClose={reset} />}
      {focus.kind === 'group' && (
        <div class="sk-card sk-group-card">
          <button class="sk-x" aria-label="Close" onClick={reset}>
            ×
          </button>
          <h2>{GENRE[focus.genre].label}</h2>
          <p class="sk-meta">
            {view.lit?.length.toLocaleString()} verses in{' '}
            {a.books
              .filter((b) => b.genre === focus.genre)
              .map((b) => b.name)
              .join(', ')}
          </p>
        </div>
      )}

      {hover && !(focus.kind === 'node' && focus.node === hover.node) && (
        <div class="sk-tip" style={{ left: `${hover.x + 14}px`, top: `${hover.y + 14}px`, color: nodeColor(w, hover.node) }}>
          {nodeName(w, hover.node)}
        </div>
      )}

      <footer class="sk-foot">
        Text: Berean Standard Bible. Names: Theographic (CC BY-SA 4.0), OpenBible.info (CC BY 4.0). Words: STEPBible (CC BY 4.0).{' '}
        <a href={`${import.meta.env.BASE_URL}#tab=sources`}>All sources</a>
      </footer>
    </>
  );
}

function useVerseText(a: Atlas, v: number | null): string | null {
  const [text, setText] = useState<{ v: number; t: string } | null>(null);
  useEffect(() => {
    if (v === null) return;
    let live = true;
    getVerse(a, v)
      .then((row) => live && setText({ v, t: row[0] }))
      .catch(() => live && setText({ v, t: '' }));
    return () => {
      live = false;
    };
  }, [a, v]);
  return v !== null && text && text.v === v ? text.t : null;
}

function Chip({ w, node, note, onPick }: { w: World; node: number; note?: string; onPick: (n: number) => void }) {
  const k = nodeKind(w, node);
  return (
    <li>
      <button onClick={() => onPick(node)}>
        {k !== 'verse' && <i class="sk-dot sk-ring" style={{ color: KIND_COLOR[k] }} />}
        {nodeName(w, node)}
        {note && <span class="sk-note"> {note}</span>}
      </button>
    </li>
  );
}

/** The verses a thread joins this one to: [verse, 1 for an echo, whether that
 *  verse is the older one]. */
function threadEnds(w: World, id: ThreadId, v: number): [number, number, boolean][] {
  const out: [number, number, boolean][] = [];
  for (const [ot, nt, echo] of w.stories.threads[id]) {
    if (nt === v) out.push([ot, echo, true]);
    else if (ot === v) out.push([nt, echo, false]);
  }
  return out;
}

const THREAD_WORDS: Record<ThreadId, [older: string, newer: string]> = {
  quotes: ['Quotes', 'Quoted in'],
  fulfilled: ['Says this was written before', 'The New Testament points back to it'],
};

function ThreadChips({ w, id, v, onPick }: { w: World; id: ThreadId; v: number; onPick: (n: number) => void }) {
  const ends = threadEnds(w, id, v);
  return (
    <>
      {[true, false].map((older) => {
        const list = ends.filter((e) => e[2] === older);
        if (!list.length) return null;
        return (
          <div key={String(older)}>
            <p class="sk-meta">
              <i class="sk-dot" style={{ color: THREADS[id].color }} />
              {THREAD_WORDS[id][older ? 0 : 1]}
            </p>
            <ul class="sk-links">
              {list.map(([u, echo]) => (
                <Chip key={u} w={w} node={u} note={echo ? 'echo' : undefined} onPick={onPick} />
              ))}
            </ul>
          </div>
        );
      })}
    </>
  );
}

/** A thread across the whole Bible: what its lines are, and ways into it. */
function ThreadCard({ w, id, onPick, onClose }: { w: World; id: ThreadId; onPick: (n: number) => void; onClose: () => void }) {
  const pairs = w.stories.threads[id];
  const most = useMemo(() => {
    const by = new Map<number, number>();
    for (const [ot, , echo] of pairs) if (!echo) by.set(ot, (by.get(ot) ?? 0) + 1);
    return [...by].sort((p, q) => q[1] - p[1] || p[0] - q[0]).slice(0, 12);
  }, [pairs]);
  const echoes = pairs.filter((p) => p[2]).length;
  return (
    <div class="sk-card" aria-live="polite">
      <button class="sk-x" aria-label="Close" onClick={onClose}>
        ×
      </button>
      <h2>{THREADS[id].title}</h2>
      <p class="sk-meta">
        {THREADS[id].about}
        {echoes > 0 ? ` ${(pairs.length - echoes).toLocaleString()} quotations, and ${echoes.toLocaleString()} echoes drawn fainter.` : ` ${pairs.length} of them.`}
      </p>
      {id === 'quotes' ? (
        <>
          <p class="sk-meta">Quoted most often</p>
          <ul class="sk-links">
            {most.map(([v, n]) => (
              <Chip key={v} w={w} node={v} note={`${n} times`} onPick={onPick} />
            ))}
          </ul>
        </>
      ) : (
        <ul class="sk-pairs">
          {pairs.map(([ot, nt]) => (
            <li key={`${ot}-${nt}`}>
              <button class="sk-link" onClick={() => onPick(ot)}>
                {label(w.a, ot)}
              </button>
              <span aria-hidden="true"> → </span>
              <button class="sk-link" onClick={() => onPick(nt)}>
                {label(w.a, nt)}
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

/** Every story to fly through, a kind at a time so the list stays short. */
function StoriesPanel({ w, tour, thread, onTour, onThread, onClose }: { w: World; tour: Tour | null; thread: ThreadId | null; onTour: (t: Tour) => void; onThread: (id: ThreadId) => void; onClose: () => void }) {
  const [kind, setKind] = useState<StoryKind>(tour?.kind ?? 'theme');
  const threads = (Object.keys(THREADS) as ThreadId[]).filter((id) => w.stories.threads[id].length);
  return (
    <section class="sk-panel" aria-label="Stories to fly through">
      <button class="sk-x" aria-label="Close" onClick={onClose}>
        ×
      </button>
      <h2>Fly through a story</h2>
      <div class="sk-tabs" role="group" aria-label="Kinds of story">
        {(Object.keys(STORY_KINDS) as StoryKind[]).map((k) => (
          <button key={k} class={k === kind ? 'on' : ''} aria-pressed={k === kind} onClick={() => setKind(k)}>
            {STORY_KINDS[k]}
          </button>
        ))}
      </div>
      <div class="sk-list" key={kind}>
        {w.stories.tours
          .filter((t) => t.kind === kind)
          .map((t) => (
            <button key={t.id} class={t === tour ? 'on' : ''} onClick={() => onTour(t)}>
              <span>{t.title}</span>
              <span class="sk-note">{t.steps.length}</span>
            </button>
          ))}
        {kind === 'theme' && threads.length > 0 && <p class="sk-gh">Light them all at once</p>}
        {kind === 'theme' &&
          threads.map((id) => (
            <button key={id} class={id === thread ? 'on' : ''} onClick={() => onThread(id)}>
              <i style={{ background: THREADS[id].color }} />
              <span>{THREADS[id].title}</span>
            </button>
          ))}
      </div>
    </section>
  );
}

/** One step of a tour: its verse, and the way on. Playing moves on by itself
 *  once there has been time to read. */
function TourCard({ w, tour, at, onGo, onPick, onMore, onClose }: { w: World; tour: Tour; at: number; onGo: (at: number) => void; onPick: (n: number) => void; onMore: () => void; onClose: () => void }) {
  const v = tour.steps[at];
  const text = useVerseText(w.a, v);
  const last = at === tour.steps.length - 1;
  const [playing, setPlaying] = useState(false);
  useEffect(() => setPlaying(false), [tour]);
  const go = useRef(onGo);
  go.current = onGo;
  useEffect(() => {
    if (!playing || text === null) return;
    if (last) {
      setPlaying(false);
      return;
    }
    const t = setTimeout(() => go.current(at + 1), 3000 + text.length * 55);
    return () => clearTimeout(t);
  }, [playing, at, text, last]);
  // The next verse is fetched ahead, so it is there when the flight lands.
  useEffect(() => {
    if (!last) getVerse(w.a, tour.steps[at + 1]).catch(() => {});
  }, [w, tour, at, last]);
  return (
    <div class="sk-card sk-tour" aria-live="polite">
      <button class="sk-x" aria-label="Close" onClick={onClose}>
        ×
      </button>
      <p class="sk-kind">
        {tour.title} · {at + 1} of {tour.steps.length}
      </p>
      <h2>{tour.names ? tour.names[at] : label(w.a, v)}</h2>
      {tour.names && <p class="sk-meta">Told from {label(w.a, v)}</p>}
      <p class="sk-verse">{text ?? '…'}</p>
      <div class="sk-bar" aria-hidden="true">
        <i style={{ width: `${((at + 1) / tour.steps.length) * 100}%` }} />
      </div>
      <p class="sk-actions sk-steps">
        <button disabled={at === 0} onClick={() => onGo(at - 1)}>
          Back
        </button>
        <button class="sk-next" onClick={() => onGo(last ? 0 : at + 1)}>
          {last ? 'Start again' : 'Next'}
        </button>
        {!last && (
          <button aria-pressed={playing} onClick={() => setPlaying(!playing)}>
            {playing ? 'Pause' : 'Play'}
          </button>
        )}
        {last && (
          <button onClick={onMore}>
            More stories
          </button>
        )}
        <button class="sk-link" onClick={() => onPick(v)}>
          What it is linked to
        </button>
      </p>
    </div>
  );
}

function VerseCard({ w, v, onPick, onConnect, onClose }: { w: World; v: number; onPick: (n: number) => void; onConnect: (n: number) => void; onClose: () => void }) {
  const { a, nouns } = w;
  const text = useVerseText(a, v);
  const links = useMemo(() => linksOf(a, v), [a, v]);
  const all = Array.from(nouns.nounAt.subarray(nouns.nounOff[v], nouns.nounOff[v + 1]));
  const named = all.filter((i) => nouns.list[i].kind !== 'word').map((i) => a.n + i);
  const common = all.filter((i) => nouns.list[i].kind === 'word').map((i) => a.n + i);
  const href = mapHref(w, v);
  return (
    <div class="sk-card" aria-live="polite">
      <button class="sk-x" aria-label="Close" onClick={onClose}>
        ×
      </button>
      <h2>{label(a, v)}</h2>
      <p class="sk-verse">{text ?? '…'}</p>
      {named.length > 0 && (
        <>
          <p class="sk-meta">In this verse</p>
          <ul class="sk-links">
            {named.map((n) => (
              <Chip key={n} w={w} node={n} onPick={onPick} />
            ))}
          </ul>
        </>
      )}
      {common.length > 0 && (
        <>
          <p class="sk-meta">Its words</p>
          <ul class="sk-links">
            {common.map((n) => (
              <Chip key={n} w={w} node={n} onPick={onPick} />
            ))}
          </ul>
        </>
      )}
      <ThreadChips w={w} id="fulfilled" v={v} onPick={onPick} />
      <ThreadChips w={w} id="quotes" v={v} onPick={onPick} />
      {links.length > 0 && (
        <>
          <p class="sk-meta">
            Linked to {links.length.toLocaleString()} {links.length === 1 ? 'passage' : 'passages'}.{' '}
            {links.length > 60 ? 'The gold lines show the strongest 60.' : 'The gold lines show them all.'}
          </p>
          <ul class="sk-links">
            {links.slice(0, 8).map(([u]) => (
              <Chip key={u} w={w} node={u} onPick={onPick} />
            ))}
          </ul>
        </>
      )}
      <p class="sk-actions">
        <button class="sk-link" onClick={() => onConnect(v)}>
          Connect to…
        </button>
        {href && (
          <a class="sk-open" href={href}>
            Open on the map
          </a>
        )}
      </p>
    </div>
  );
}

type Family = NonNullable<Noun['family']>;
const FAMILY_ORDER: [keyof Family, string][] = [
  ['father', 'Father'],
  ['mother', 'Mother'],
  ['partners', 'Married to'],
  ['siblings', 'Brothers and sisters'],
  ['children', 'Children'],
];

function NounCard({ w, node, onPick, onFollow, onConnect, onClose }: { w: World; node: number; onFollow: (t: Tour) => void; onPick: (n: number) => void; onConnect: (n: number) => void; onClose: () => void }) {
  const { a, nouns } = w;
  const i = node - a.n;
  const x = nouns.list[i];
  const ties = useMemo(() => tiesOf(nouns, i), [nouns, i]);
  const theme = x.kind === 'theme' ? a.themes.find((t) => t.id === x.id) : undefined;
  const [open, setOpen] = useState<number | null>(null);
  useEffect(() => setOpen(null), [node]);
  const walks = w.stories.tours.filter((t) => t.noun === i);
  const byKind = (k: Kind) => k === 'word' ? closestNouns(nouns, i, ties) : ties.filter((t) => nouns.list[t.noun].kind === k && t.shared > 0).slice(0, 10);
  const href = mapHref(w, node);
  const verses = theme?.keyVerses?.length ? theme.keyVerses : Array.from(x.verses.slice(0, 6));
  return (
    <div class="sk-card" aria-live="polite">
      <button class="sk-x" aria-label="Close" onClick={onClose}>
        ×
      </button>
      <p class="sk-kind" style={{ color: KIND_COLOR[x.kind] }}>
        {KIND_LABEL[x.kind]}
      </p>
      <h2>{x.label}</h2>
      {theme?.blurb && <p class="sk-verse sk-blurb">{theme.blurb}</p>}
      {x.kind === 'event' && <StepText w={w} node={x.verses[0]} />}
      {walks.map((t) => (
        <button key={t.id} class="sk-follow" onClick={() => onFollow(t)}>
          Follow {t.title} <span class="sk-note">{t.steps.length} {t.names ? 'events' : 'verses'}</span>
        </button>
      ))}
      <p class="sk-meta">
        {x.kind === 'event' ? `Told from ${label(a, x.verses[0])}. ` : ''}
        {x.kind === 'event' ? '' : x.kind === 'theme' ? `${x.verses.length.toLocaleString()} verses use its words.` : `${x.kind === 'word' ? 'Used' : 'Named'} in ${x.verses.length.toLocaleString()} ${x.verses.length === 1 ? 'verse' : 'verses'}.`}{x.kind === 'event' ? 'Gold lines run to what that verse names.' : ' Faint lines run to those verses, gold lines to what it shares them with.'}
      </p>
      {x.roots && <Words a={a} roots={x.roots} />}
      {x.family &&
        FAMILY_ORDER.map(([key, title]) =>
          x.family![key].length ? (
            <div key={key}>
              <p class="sk-meta">{title}</p>
              <ul class="sk-links">
                {x.family![key].slice(0, 12).map((j) => (
                  <Chip key={j} w={w} node={a.n + j} onPick={onPick} />
                ))}
              </ul>
            </div>
          ) : null,
        )}
      {x.said?.map(([v, whom, words]) => (
        <p key={v} class="sk-meta">
          {label(a, v)} says of {whom}, “{words}.”
        </p>
      ))}
      {KINDS.map((k) => {
        const list = byKind(k);
        if (!list.length) return null;
        return (
          <div key={k}>
            <p class="sk-meta">{KIND_PLURAL[k]} in the same {x.verses.length === 1 ? 'verse' : 'verses'}</p>
            <ul class="sk-links">
              {list.map((t) => (
                <li key={t.noun}>
                  <button onClick={() => setOpen(open === t.noun ? null : t.noun)} aria-expanded={open === t.noun}>
                    <i class="sk-dot sk-ring" style={{ color: KIND_COLOR[k] }} />
                    {nouns.list[t.noun].label}
                    <span class="sk-note"> {t.shared}</span>
                  </button>
                </li>
              ))}
            </ul>
            {open !== null && list.some((t) => t.noun === open) && <Shared w={w} i={i} j={open} onPick={onPick} />}
          </div>
        );
      })}
      <p class="sk-meta">{theme?.keyVerses?.length ? 'Key verses' : x.kind === 'event' ? 'Its verse' : 'First verses'}</p>
      <ul class="sk-links">
        {verses.map((v) => (
          <Chip key={v} w={w} node={v} onPick={onPick} />
        ))}
      </ul>
      <p class="sk-actions">
        <button class="sk-link" onClick={() => onConnect(node)}>
          Connect to…
        </button>
        {href && (
          <a class="sk-open" href={href}>
            Open on the map
          </a>
        )}
      </p>
    </div>
  );
}

/** The Hebrew, Aramaic and Greek words behind a noun, most used first. */
function Words({ a, roots }: { a: Atlas; roots: number[] }) {
  const L = a.lemmas;
  const top = [...roots].sort((p, q) => L.count[q] - L.count[p]);
  return (
    <>
      <p class="sk-meta">In the original languages</p>
      <ul class="sk-words">
        {top.slice(0, 8).map((r) => (
          <li key={r}>
            <span lang={L.lang[r] === 'G' ? 'grc' : L.lang[r] === 'A' ? 'arc' : 'he'}>{L.word[r]}</span> {L.translit[r]}{' '}
            <span class="sk-note">
              {L.lang[r] === 'G' ? 'Greek' : L.lang[r] === 'A' ? 'Aramaic' : 'Hebrew'}, {L.count[r].toLocaleString()} {L.count[r] === 1 ? 'time' : 'times'}
            </span>
          </li>
        ))}
      </ul>
      {top.length > 8 && <p class="sk-meta">and {top.length - 8} more</p>}
    </>
  );
}

/** The verses two names share, under the chip that opened them. */
function Shared({ w, i, j, onPick }: { w: World; i: number; j: number; onPick: (n: number) => void }) {
  const vs = useMemo(() => sharedVerses(w.nouns, i, j), [w, i, j]);
  return (
    <div class="sk-shared">
      <p class="sk-meta">
        {w.nouns.list[i].label} and {w.nouns.list[j].label} share {vs.length.toLocaleString()} {vs.length === 1 ? 'verse' : 'verses'}.{' '}
        <button class="sk-link" onClick={() => onPick(w.a.n + j)}>
          Go to {w.nouns.list[j].label}
        </button>
      </p>
      <ul class="sk-links">
        {vs.slice(0, 12).map((v) => (
          <Chip key={v} w={w} node={v} onPick={onPick} />
        ))}
      </ul>
    </div>
  );
}

function StepText({ w, node }: { w: World; node: number }) {
  const text = useVerseText(w.a, node < w.a.n ? node : null);
  if (node >= w.a.n) return null;
  return <p class="sk-step-verse">{text ?? '…'}</p>;
}

function PathCard({ w, from, to, steps, onPick, onClose }: { w: World; from: number; to: number; steps: Step[] | null; onPick: (n: number) => void; onClose: () => void }) {
  const how = (s: Step): string => {
    if (s.how === 'named' && nodeKind(w, s.from) === 'event') return 'is told from';
    if (s.how === 'names' && nodeKind(w, s.to) === 'event') return 'begins the telling of';
    if (s.how === 'named' && nodeKind(w, s.from) === 'word') return 'is used in';
    if (s.how === 'names' && nodeKind(w, s.to) === 'word') return 'uses the word';
    if (s.how === 'named') return nodeKind(w, s.from) === 'theme' ? 'its words are in' : 'is named in';
    if (s.how === 'names') return nodeKind(w, s.to) === 'theme' ? 'uses the words of' : 'names';
    if (s.how === 'linked') return 'is linked to';
    if (s.family === 'child') return 'is the parent of';
    if (s.family === 'married to') return 'is married to';
    if (s.family === 'brother or sister') return 'is the brother or sister of';
    return `is the child of`;
  };
  return (
    <div class="sk-card" aria-live="polite">
      <button class="sk-x" aria-label="Close" onClick={onClose}>
        ×
      </button>
      <h2>
        {nodeName(w, from)} to {nodeName(w, to)}
      </h2>
      {from === to ? (
        <p class="sk-meta">That is the same thing.</p>
      ) : !steps ? (
        <p class="sk-meta">No chain joins these two through names, verses and links.</p>
      ) : (
        <>
          <p class="sk-meta">
            {steps.length} {steps.length === 1 ? 'step' : 'steps'}, through the verses that name them and the links between verses.
          </p>
          <ol class="sk-path">
            <li>
              <ul class="sk-links">
                <Chip w={w} node={from} onPick={onPick} />
              </ul>
              <StepText w={w} node={from} />
            </li>
            {steps.map((s) => (
              <li key={`${s.from}-${s.to}`}>
                <span class="sk-how">{how(s)}</span>
                <ul class="sk-links">
                  <Chip w={w} node={s.to} onPick={onPick} />
                </ul>
                <StepText w={w} node={s.to} />
              </li>
            ))}
          </ol>
        </>
      )}
    </div>
  );
}

// ------------------------------------------------------------ start

function makeWorld(a: Atlas, nouns: Nouns, stories: Stories): World {
  const st = buildStars(a);
  const np = placeNouns(st, nouns);
  const total = a.n + nouns.list.length;
  const pos = new Float32Array(total * 3);
  pos.set(st.pos);
  pos.set(np.pos, a.n * 3);
  const color = new Float32Array(total * 3);
  color.set(st.color);
  color.set(np.color, a.n * 3);
  const size = new Float32Array(total);
  size.set(st.size);
  size.set(np.size, a.n);
  const ring = new Float32Array(total);
  ring.fill(1, a.n);
  const byName = new Map<string, number>();
  const taken = new Set<string>();
  nouns.list.forEach((x, i) => {
    for (const key of [x.label.toLowerCase(), x.name.toLowerCase()]) {
      const prev = byName.get(key);
      // A person, place, theme or event keeps its name; the noun of the same
      // name ("light") is found as "light (word)".
      if (x.kind === 'word' && prev !== undefined && nouns.list[prev - a.n].kind !== 'word') {
        byName.set(`${key} (word)`, a.n + i);
        taken.add(`${x.label} (word)`);
        continue;
      }
      if (prev === undefined || nouns.list[prev - a.n].verses.length < x.verses.length) byName.set(key, a.n + i);
    }
  });
  const names = [...new Set([...nouns.list.map((x) => x.label), ...taken])].sort((p, q) => p.localeCompare(q));
  return { a, st, nouns, stories, pts: { n: total, pos, color, size, ring }, byName, names };
}

const root = document.getElementById('sky')!;
const note = document.getElementById('sky-loading');
loadAtlas((msg) => {
  if (note) note.textContent = `${msg}…`;
}, { english: false })
  .then(async (a) => {
    if (note) note.textContent = 'Gathering the people, places, themes, events and words…';
    const nouns = await loadNouns(a);
    const stories = await loadStories(a, nouns);
    if (note) note.textContent = 'Placing every star…';
    // Let the note paint before the layout's few hundred milliseconds of work.
    await new Promise((r) => setTimeout(r, 30));
    const w = makeWorld(a, nouns, stories);
    note?.remove();
    render(<Sky w={w} />, root);
    startClock({ place: () => null, about: () => [], listening: () => false });
    used('sky');
    watchPresses();
  })
  .catch((e) => {
    if (note) note.textContent = `The sky could not load: ${e instanceof Error ? e.message : String(e)}`;
  });
