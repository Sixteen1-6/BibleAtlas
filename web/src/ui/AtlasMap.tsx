// The arc map: WebGL field + SVG overlay + influence strip, with pan, zoom,
// hover and selection.

import { useEffect, useMemo, useRef, useState } from 'preact/hooks';
import { useSignal, useSignalEffect } from '@preact/signals';
import { type Atlas, label, linkCount, linked, shortName } from '../data/atlas';
import { passageAt, passages } from '../data/layers';
import { forgetRead, readChapters } from '../data/reading';
import { tourRoad } from '../data/tours';
import { getVerse, isVerseLoaded } from '../data/text';
import { ArcField, edgeInstances } from '../gl/arcs';
import { BASELINE, BOOK_GAP, arcHeight, arcPath, clampView, toScreen, verseAt, verseX, type View } from '../gl/layout';
import { atLeast } from '../depth';
import { onSafariPinch, pinchOf } from '../pinch';
import * as S from '../state';
import { ARC, type ArcColorMode, GENRE, KIND, ROAD_GOLD, SPECTRUM_CSS } from './colors';
import { type LinkKind, kindLinks } from './mapKinds';
import { mapSlot } from './mapSlot';
import { chosenRoad } from './Roads';

/** Edges touching a verse (outgoing and incoming), strongest first. Links readers
 * voted down (zero or fewer votes) are left out, as they are in Connections. */
export function verseEdges(a: Atlas, v: number, limit = 600): Uint32Array {
  const list: number[] = [];
  for (let e = a.xOff[v]; e < a.xOff[v + 1]; e++) if (a.xVotes[e] > 0) list.push(e);
  for (let i = a.xInOff[v]; i < a.xInOff[v + 1]; i++) if (a.xVotes[a.xInEdge[i]] > 0) list.push(a.xInEdge[i]);
  list.sort((x, y) => a.xVotes[y] - a.xVotes[x]);
  return Uint32Array.from(list.slice(0, limit));
}

/** The color of each kind of link drawn over the selection (echoes are dashed). */
export const KIND_COLOR: Record<LinkKind, string> = { fulfil: KIND.fulfil, quote: KIND.quote, echo: KIND.quote, parallel: KIND.parallel };

/** The gold the lit road is drawn in: its own of the three, as on its card in
 *  Many roads, or the lamp's while no road card is chosen (a link's path). */
export function roadGold(): string {
  const i = chosenRoad();
  return i >= 0 ? ROAD_GOLD[i % ROAD_GOLD.length] : ARC.lamp;
}

export function useSize(ref: { current: HTMLElement | null }): { w: number; h: number } {
  const [size, setSize] = useState({ w: 0, h: 0 });
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const ro = new ResizeObserver(() => setSize({ w: el.clientWidth, h: el.clientHeight }));
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  return size;
}

/** How many links to draw, in plain words: the minimum net votes behind each. */
export const LEVELS: [string, number, string][] = [
  ['Strongest', 30, 'Only links with 30 or more net votes'],
  ['More', 8, 'Links with 8 or more net votes'],
  ['All', 1, 'Every link with at least one net vote'],
];

export const COLOR_MODES: [ArcColorMode, string][] = [
  ['spectrum', 'Spectrum'],
  ['reach', 'Reach'],
  ['genre', 'Genre'],
];

export function Legend({ a, mode }: { a: Atlas; mode: ArcColorMode }) {
  if (mode === 'spectrum') {
    return (
      <span class="legend">
        <span>Genesis</span>
        <i class="wide" style={`background:${SPECTRUM_CSS}`} />
        <span>Revelation</span>
      </span>
    );
  }
  if (mode === 'reach') {
    return (
      <span class="legend">
        <span><i style={`background:${ARC.sameBook}`} />same book</span>
        <span><i style={`background:linear-gradient(90deg, ${ARC.near}, ${ARC.far})`} />near to far</span>
        <span><i style={`background:${ARC.testaments}`} />Old ↔ New Testament</span>
      </span>
    );
  }
  const used = Object.keys(GENRE).filter((g) => a.books.some((b) => b.genre === g));
  return (
    <span class="legend">
      {used.map((g) => (
        <span key={g}><i class="dot" style={`background:${GENRE[g].color}`} />{GENRE[g].label}</span>
      ))}
    </span>
  );
}

export function AtlasMap({ a }: { a: Atlas }) {
  const wrap = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const strip = useRef<HTMLCanvasElement>(null);
  const field = useRef<ArcField | null>(null);
  const [error, setError] = useState<string | null>(null);
  // Each start of the map gets a fresh canvas: a phone that lost the WebGL
  // context and will not give it back gets a new one (gl/arcs.ts).
  const [gen, setGen] = useState(0);
  const started = useSignal(0);
  const restarts = useRef(0);
  const { w, h } = useSize(wrap);
  const xs = useMemo(() => verseX(a), [a]);
  const view = S.view.value;
  const [tip, setTip] = useState<{ v: number; x: number; y: number; text?: string; from?: number; votes?: number } | null>(null);

  // --- WebGL setup -------------------------------------------------------
  useEffect(() => {
    if (!canvas.current) return;
    // A few fresh starts by themselves; after that, the reader's "Try again".
    const again = () => restarts.current++ < 3 && setGen((g) => g + 1);
    try {
      const f = new ArcField(canvas.current, edgeInstances(a, xs), () => again() || setError('The map stopped drawing.'));
      f.setOptions({ minVotes: S.minVotes.value, colorMode: S.arcColor.value });
      f.resize();
      f.setView(S.view.value);
      field.current = f;
      setError(null);
      started.value++;
      return () => {
        if (field.current === f) field.current = null;
        f.dispose();
      };
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
      const t = setTimeout(again, 1500);
      return () => clearTimeout(t);
    }
  }, [a, xs, gen]);

  // The overlay slot other panels draw over the map in.
  useEffect(() => {
    const el = wrap.current;
    mapSlot.value = el;
    return () => {
      if (mapSlot.peek() === el) mapSlot.value = null;
    };
  }, []);

  useEffect(() => {
    field.current?.resize();
    field.current?.request(true);
  }, [w, h]);

  useSignalEffect(() => {
    field.current?.setView(S.view.value);
  });
  useSignalEffect(() => {
    field.current?.setOptions({ minVotes: S.minVotes.value, colorMode: S.arcColor.value });
  });

  // --- Focus: what is drawn bright --------------------------------------------
  useSignalEffect(() => {
    void started.value; // a new field needs its focus too
    const f = field.current;
    if (!f) return;
    const hv = S.hovered.value;
    // A tour is drawn as a road is, while the reader is on its step (data/tours.ts).
    const p = S.path.value ?? tourRoad.value;
    const sel = S.selected.value;
    const group = S.groupEdges.value;
    let edges: Uint32Array | null = null;
    // A road keeps its own gold and a theme's thread the lamp's; a verse's links keep the sky's colors.
    let tint: string | null = null;
    if (hv !== null) edges = verseEdges(a, hv);
    else if (p) {
      edges = Uint32Array.from(p.edges);
      tint = roadGold();
    } else if (sel !== null) edges = verseEdges(a, sel);
    else if (group) {
      edges = group.edges;
      tint = group.color ?? null;
    }
    f.setFocus(edges && edges.length ? edgeInstances(a, xs, edges) : null, tint);
    f.setDim(edges ? (edges.length > 2000 ? 0.55 : 0.4) : 1);
  });

  // --- Influence strip: how central each stretch of verses is ------------------
  useEffect(() => {
    const c = strip.current;
    if (!c || !w) return;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    c.width = Math.round(w * dpr);
    c.height = Math.round(8 * dpr);
    const ctx = c.getContext('2d')!;
    const cols = new Float32Array(c.width);
    for (let v = 0; v < a.n; v++) {
      const x = Math.floor(toScreen(xs[v], view, w) * dpr);
      if (x >= 0 && x < cols.length && a.rank[v] > cols[x]) cols[x] = a.rank[v];
    }
    ctx.clearRect(0, 0, c.width, c.height);
    for (let x = 0; x < cols.length; x++) {
      if (!cols[x]) continue;
      ctx.fillStyle = `rgba(255, 210, 122, ${Math.min(0.9, Math.pow(cols[x], 0.6)).toFixed(3)})`;
      ctx.fillRect(x, 0, 1, c.height);
    }
  }, [a, xs, view, w]);

  // --- Interaction -------------------------------------------------------
  interface Drag {
    x: number;
    view: View;
    moved: boolean;
    pointers: Map<number, number>;
    pinch?: { d: number; view: View; mid: number };
  }
  const drag = useRef<Drag | null>(null);

  const setView = (v: View) => {
    S.view.value = clampView(v);
  };

  const zoomAround = (px: number, factor: number, from: View = S.view.value) => {
    const xn = from.offset + px / (from.scale * w);
    const scale = Math.min(Math.max(from.scale * factor, 1), 4000);
    setView({ scale, offset: xn - px / (scale * w) });
  };

  const localX = (e: MouseEvent) => e.clientX - wrap.current!.getBoundingClientRect().left;
  const localY = (e: PointerEvent) => e.clientY - wrap.current!.getBoundingClientRect().top;

  /** The selected verse's arc nearest a point in the sky, if one passes within reach.
   * Near the baseline every arc crowds into its two ends, so a point there only
   * counts if the arc has risen clear of the baseline at that x. */
  const arcAt = (x: number, y: number, touch: boolean): { v: number; e: number } | null => {
    const sel = S.selected.value;
    const reach = touch ? 22 : 10;
    const base = h * BASELINE;
    if (sel === null || S.path.value || tourRoad.value || y > base - reach - 2) return null;
    const x0 = toScreen(xs[sel], S.view.value, w);
    let best: { v: number; e: number } | null = null;
    let bestD = reach;
    for (const e of verseEdges(a, sel)) {
      const u = a.xSrc[e] === sel ? a.xDst[e] : a.xSrc[e];
      const x1 = toScreen(xs[u], S.view.value, w);
      if (x < Math.min(x0, x1) || x > Math.max(x0, x1) || x1 === x0) continue;
      const t = (x - x0) / (x1 - x0);
      const rise = arcHeight(x0, x1, h, w) * Math.sin(Math.PI * t);
      if (rise < 2 * reach) continue;
      const d = Math.abs(y - (base - rise));
      if (d < bestD) {
        bestD = d;
        best = { v: u, e };
      }
    }
    return best;
  };

  /** The verse under a point of the baseline, or the nearest one within a few
   * pixels that has links: a verse with none would open on nothing (Nehemiah
   * 10:27). Null when there is none that close. */
  const linkedAt = (x: number, touch: boolean): number | null => {
    const v = verseAt(xs, x, S.view.value, w);
    if (linkCount(a, v) > 0) return v;
    const reach = touch ? 16 : 8;
    const off = (u: number) => (u >= 0 && u < a.n ? Math.abs(toScreen(xs[u], S.view.value, w) - x) : Infinity);
    for (let k = 1; off(v - k) <= reach || off(v + k) <= reach; k++) {
      const found = [v - k, v + k].filter((u) => off(u) <= reach && linkCount(a, u) > 0).sort((p, q) => off(p) - off(q));
      if (found.length) return found[0];
    }
    return null;
  };

  const onPointerDown = (e: PointerEvent) => {
    (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
    const d: Drag = drag.current ?? { x: localX(e), view: S.view.value, moved: false, pointers: new Map() };
    d.pointers.set(e.pointerId, localX(e));
    if (d.pointers.size === 2) {
      const [p1, p2] = [...d.pointers.values()];
      d.pinch = { d: Math.abs(p1 - p2), view: S.view.value, mid: (p1 + p2) / 2 };
    }
    drag.current = d;
  };

  const hoverTimer = useRef(0);
  /** The far end of the arc under the pointer, so its text is fetched once. */
  const hoverArc = useRef<number | null>(null);
  const onPointerMove = (e: PointerEvent) => {
    const x = localX(e);
    const d = drag.current;
    if (d) {
      d.pointers.set(e.pointerId, x);
      if (d.pinch && d.pointers.size === 2) {
        const [p1, p2] = [...d.pointers.values()];
        const dist = Math.max(10, Math.abs(p1 - p2));
        zoomAround(d.pinch.mid, dist / Math.max(10, d.pinch.d), d.pinch.view);
        d.moved = true;
        return;
      }
      if (Math.abs(x - d.x) > 4) d.moved = true;
      if (d.moved) {
        setView({ scale: d.view.scale, offset: d.view.offset - (x - d.x) / (d.view.scale * w) });
        S.hovered.value = null;
        S.pointedVerse.value = null;
        setTip(null);
        return;
      }
    }
    if (e.pointerType === 'touch') return;
    // With a verse selected, the sky shows its arcs: name the one under the pointer.
    if (S.selected.value !== null && !S.path.value && !tourRoad.value && localY(e) < h * BASELINE - 12) {
      const hit = arcAt(x, localY(e), false);
      S.hovered.value = null;
      // The arc's far end lights in the panel and the text too.
      if (S.pointedVerse.peek() !== (hit?.v ?? null)) S.pointedVerse.value = hit?.v ?? null;
      const y = localY(e);
      if (!hit) {
        hoverArc.current = null;
        window.clearTimeout(hoverTimer.current);
        setTip(null);
        return;
      }
      const sel = S.selected.value;
      if (hoverArc.current === hit.v) {
        setTip((t) => (t ? { ...t, x, y } : t));
        return;
      }
      hoverArc.current = hit.v;
      setTip({ v: hit.v, x, y, from: sel, votes: a.xVotes[hit.e] });
      window.clearTimeout(hoverTimer.current);
      const show = () => getVerse(a, hit.v).then((row) => setTip((t) => (t && t.v === hit.v && t.from === sel ? { ...t, text: row[0] } : t)));
      if (isVerseLoaded(a, hit.v)) show();
      else hoverTimer.current = window.setTimeout(show, 120);
      return;
    }
    hoverArc.current = null;
    if (S.pointedVerse.peek() !== null) S.pointedVerse.value = null;
    const v = linkedAt(x, false);
    if (v === null) {
      if (S.hovered.value !== null) S.hovered.value = null;
      window.clearTimeout(hoverTimer.current);
      setTip(null);
      return;
    }
    if (S.hovered.value !== v) {
      S.hovered.value = v;
      const y = e.clientY - wrap.current!.getBoundingClientRect().top;
      setTip({ v, x, y });
      window.clearTimeout(hoverTimer.current);
      const show = () => getVerse(a, v).then((row) => setTip((t) => (t && t.v === v ? { ...t, text: row[0] } : t)));
      if (isVerseLoaded(a, v)) show();
      else hoverTimer.current = window.setTimeout(show, 120);
    } else {
      const y = e.clientY - wrap.current!.getBoundingClientRect().top;
      setTip((t) => (t ? { ...t, x, y } : t));
    }
  };

  const onPointerUp = (e: PointerEvent) => {
    const d = drag.current;
    if (!d) return;
    d.pointers.delete(e.pointerId);
    if (d.pointers.size === 0) {
      if (!d.moved) {
        // A tap on one of the selected verse's arcs follows it to the other end.
        const hit = arcAt(localX(e), localY(e), e.pointerType === 'touch');
        const v = hit ? hit.v : linkedAt(localX(e), e.pointerType === 'touch');
        // On a phone the tap opens the study panel on the verse's links (the
        // Links tab has a line for its themes); beside the map, an open
        // Themes tab stays and shows the verse's themes. A tap where no verse
        // nearby has links keeps the selection as it is.
        if (v !== null) {
          S.selectVerse(v, { openTab: S.phoneLayout() ? true : undefined });
          S.mobilePane.value = 'study';
        }
        setTip(null);
      }
      drag.current = null;
    }
  };

  const onLeave = () => {
    hoverArc.current = null;
    S.hovered.value = null;
    S.pointedVerse.value = null;
    setTip(null);
    window.clearTimeout(hoverTimer.current);
  };

  const onWheel = (e: WheelEvent) => {
    e.preventDefault();
    const pinched = pinchOf(e);
    if (pinched !== null) {
      zoomAround(localX(e), pinched);
      return;
    }
    const dy = e.deltaMode === 1 ? e.deltaY * 16 : e.deltaY;
    if (Math.abs(e.deltaX) > Math.abs(dy)) {
      const v = S.view.value;
      setView({ scale: v.scale, offset: v.offset + e.deltaX / (v.scale * w) });
    } else zoomAround(localX(e), Math.exp(-dy * 0.0015));
  };

  useEffect(() => {
    const el = wrap.current;
    if (!el) return;
    el.addEventListener('wheel', onWheel, { passive: false });
    const stop = onSafariPinch(el, (factor, e) => zoomAround(localX(e), factor));
    return () => {
      el.removeEventListener('wheel', onWheel);
      stop();
    };
  });

  const onKey = (e: KeyboardEvent) => {
    const sel = S.selected.value;
    if (e.key === 'ArrowRight' && sel !== null) S.selectVerse(Math.min(a.n - 1, sel + 1));
    else if (e.key === 'ArrowLeft' && sel !== null) S.selectVerse(Math.max(0, sel - 1));
    else if (e.key === '+' || e.key === '=') zoomAround(w / 2, 1.5);
    else if (e.key === '-') zoomAround(w / 2, 1 / 1.5);
    else if (e.key === '0') setView({ scale: 1, offset: 0 });
    else return;
    e.preventDefault();
  };

  // --- Overlay ------------------------------------------------------------
  const base = h * BASELINE;
  const sx = (v: number) => toScreen(xs[v], view, w);
  const verseW = (view.scale * w) / (a.n + BOOK_GAP * (a.books.length - 1));

  const bookBands = a.books.map((b, i) => {
    const end = i + 1 < a.books.length ? a.books[i + 1].start - 1 : a.n - 1;
    const x0 = sx(b.start) - verseW / 2;
    const x1 = sx(end) + verseW / 2;
    if (x1 < 0 || x0 > w) return null;
    const width = x1 - x0;
    const sel = S.selected.value;
    const on = sel !== null && a.verseBook[sel] === i;
    const name = width > 90 ? b.name : width > 26 ? shortName(b) : '';
    const cx = Math.min(Math.max((Math.max(x0, 0) + Math.min(x1, w)) / 2, 14), w - 14);
    const chapters: preact.JSX.Element[] = [];
    const cw = width / b.chapters.length;
    if (cw > 7) {
      let v = b.start;
      b.chapters.forEach((n, ci) => {
        const x = sx(v) - verseW / 2;
        if (x > -20 && x < w + 20) {
          chapters.push(<line key={`t${ci}`} x1={x} x2={x} y1={base + 2} y2={base + (cw > 22 ? 9 : 6)} stroke="rgba(241,236,223,0.3)" />);
          if (cw > 22 && (cw > 40 || (ci + 1) % 5 === 0 || ci === 0)) {
            chapters.push(
              <text key={`n${ci}`} class="chaplabel" x={x + 3} y={base + 18}>
                {ci + 1}
              </text>,
            );
          }
        }
        v += n;
      });
    }
    return (
      <g key={b.osis}>
        <rect x={x0} y={base + 1} width={Math.max(1, width)} height={3} fill={GENRE[b.genre].color} opacity={on ? 1 : 0.75} rx={1} />
        {chapters}
        {name && (
          <text class={`booklabel${on ? ' on' : ''}`} x={cx} y={base + (cw > 22 ? 34 : 22)} text-anchor="middle">
            {name}
          </text>
        )}
      </g>
    );
  });

  // Where book names no longer fit, name the run of books instead (Law, Gospels...).
  // A run too narrow for its name tries a shorter one, joined with the next run
  // when they share it (Daniel and the twelve minor prophets become "Prophets").
  const groupLabels: preact.JSX.Element[] = [];
  {
    const bookEnd = (k: number) => (k + 1 < a.books.length ? a.books[k + 1].start - 1 : a.n - 1);
    const named = (k: number) => sx(bookEnd(k)) - sx(a.books[k].start) + verseW > 26;
    const runs: { i: number; j: number; g: string }[] = [];
    for (let i = 0; i < a.books.length; i++) {
      if (named(i)) continue;
      const g = a.books[i].genre;
      let j = i;
      while (j + 1 < a.books.length && a.books[j + 1].genre === g && !named(j + 1)) j++;
      runs.push({ i, j, g });
      i = j;
    }
    const span = (i: number, j: number) => [Math.max(sx(a.books[i].start) - verseW / 2, 0), Math.min(sx(bookEnd(j)) + verseW / 2, w)];
    // Where a named book's label sits, as drawn in bookBands, so group labels keep clear of it.
    const labelEdges = (k: number) => {
      const [x0, x1] = [sx(a.books[k].start) - verseW / 2, sx(bookEnd(k)) + verseW / 2];
      const name = x1 - x0 > 90 ? a.books[k].name : shortName(a.books[k]);
      const cx = Math.min(Math.max((Math.max(x0, 0) + Math.min(x1, w)) / 2, 14), w - 14);
      return [cx - name.length * 3.2, cx + name.length * 3.2];
    };
    let lastRight = 0;
    let last: { j: number; short?: string } | null = null;
    for (let k = 0; k < runs.length; k++) {
      const { i, g } = runs[k];
      let j = runs[k].j;
      let [x0, x1] = span(i, j);
      let text = GENRE[g].label;
      const short = GENRE[g].short;
      const width = (t: string) => t.length * 7;
      if (width(text) > x1 - x0 + 12 && short) {
        text = short;
        while (k + 1 < runs.length && runs[k + 1].i === j + 1 && GENRE[runs[k + 1].g].short === short) j = runs[++k].j;
        [x0, x1] = span(i, j);
        // "Paul's letters" right before it already says "letters".
        if (last && last.short === short && last.j + 1 === i) continue;
      }
      const tw = width(text);
      const lo = Math.max(lastRight, i > 0 && named(i - 1) ? labelEdges(i - 1)[1] : 0) + 8;
      const hi = Math.min(w, j + 1 < a.books.length && named(j + 1) ? labelEdges(j + 1)[0] : w) - 8;
      const cx = Math.min(Math.max((x0 + x1) / 2, lo + tw / 2), hi - tw / 2);
      if (x1 <= x0 || tw > x1 - x0 + 12 || cx - tw / 2 < lo - 0.5 || cx < x0 || cx > x1) continue;
      last = { j, short };
      lastRight = cx + tw / 2;
      groupLabels.push(
        <text key={`g${i}`} class="grouplabel" x={cx} y={base + 22} text-anchor="middle">
          {text}
        </text>,
      );
    }
  }

  // Selected verse and its strongest neighbors.
  const selV = S.selected.value;
  const p: (typeof S.path.value & {}) | (NonNullable<typeof tourRoad.value>) | null = S.path.value ?? tourRoad.value;
  let selection: preact.JSX.Element | null = null;
  if (selV !== null && !p) {
    const x = sx(selV);
    const top = verseEdges(a, selV, 14);
    const placed: number[] = [x];
    // Quotations, echoes and parallels in their own colors (not on a first
    // visit's opening screen, which stays as calm as it was). They are named
    // before the strongest cross-references, which they usually are too.
    const kinds = w > 0 && S.openingVerse.value !== selV ? kindLinks(a, selV) : [];
    const kindOf = new Map(kinds.map((k) => [k.to, k.kind]));
    const labels = [...kinds.map((k) => k.to), ...Array.from(top).map((e) => (a.xSrc[e] === selV ? a.xDst[e] : a.xSrc[e]))]
      .filter((u, i, arr) => arr.indexOf(u) === i)
      .map((u) => {
        const ux = sx(u);
        if (ux < 0 || ux > w || placed.some((px) => Math.abs(px - ux) < 64)) return null;
        placed.push(ux);
        const kind = kindOf.get(u);
        const color = kind ? KIND_COLOR[kind] : ARC.lamp;
        return (
          <g key={u}>
            <circle cx={ux} cy={base} r={2.5} fill={color} />
            <text class="nodelabel" x={Math.min(Math.max(ux, 32), w - 32)} y={base - 8} text-anchor="middle" style={`font-weight:500;font-size:10.5px${kind ? `;fill:${color}` : ''}`}>
              {label(a, u, true)}
            </text>
          </g>
        );
      });
    // An arc to a verse a few pixels away would be invisible: its colored dot marks it.
    const kindArcs = kinds.map(({ to, kind }) => {
      const ux = sx(to);
      return (
        <g key={`k${to}`} class={`kindarc ${kind}`} style={`--kind:${KIND_COLOR[kind]}`}>
          {Math.abs(ux - x) >= 6 && <path d={arcPath(x, ux, h, w)} />}
          <circle cx={ux} cy={base} r={2.5} />
        </g>
      );
    });
    // Links a layer of meaning makes that no cross-reference covers: drawn dashed.
    // (Not while the map is hidden, as on a phone showing the text: it has no size to draw in.)
    const passage = w > 0 ? passageAt(passages.value, selV) : null;
    const unseen = new Map<number, number>();
    for (const l of passage?.layers ?? []) {
      for (const r of l.refs) if (!r.arc && (r.s < passage!.v || r.s > passage!.end)) unseen.set(r.s, sx(r.s));
    }
    selection = (
      <g>
        {kindArcs}
        {[...unseen].map(([u, ux]) => (
          <g key={`l${u}`}>
            <path class="layerarc" d={arcPath(x, ux, h, w)} />
            <circle cx={ux} cy={base} r={2.5} fill={ARC.lamp} />
          </g>
        ))}
        <line x1={x} x2={x} y1={base} y2={base + 40} stroke="rgba(255,210,122,0.5)" stroke-dasharray="2 3" />
        <circle cx={x} cy={base} r={4} fill={ARC.lamp} />
        <text class="nodelabel" x={Math.min(Math.max(x, 50), w - 50)} y={base + 52} text-anchor="middle" style="fill:var(--lamp)">
          {label(a, selV)}
        </text>
        {labels}
      </g>
    );
  }

  // Connection path, drawn as animated arcs.
  let pathLayer: preact.JSX.Element | null = null;
  if (p) {
    const pts = p.verses.map(sx);
    const gold = roadGold();
    pathLayer = (
      <g style={`--road:${gold}`}>
        {/* A tour's steps need not link one to the next: only the links among them are drawn, in the sky. */}
        {!('tour' in p) &&
          pts.slice(1).map((x1, i) => {
          const x0 = pts[i];
          const len = Math.PI * (Math.abs(x1 - x0) / 2 + arcHeight(x0, x1, h, w)) / 2 + 10;
          return <path key={`${p.verses[i]}-${p.verses[i + 1]}`} class="patharc" d={arcPath(x0, x1, h, w)} style={`--len:${len.toFixed(0)};animation-delay:${i * 0.5}s`} />;
        })}
        {p.verses.map((v, i) => {
          // On a tour, every step is a point and only the one being read is named.
          const here = !('tour' in p) || p.at === i;
          return (
            <g key={v}>
              <circle cx={pts[i]} cy={base} r={'tour' in p && here ? 6 : 4.5} fill={gold} opacity={here ? 1 : 0.7} />
              {here && (
                <text class="nodelabel" x={Math.min(Math.max(pts[i], 44), w - 44)} y={base + 48 + ('tour' in p ? 0 : (i % 2) * 14)} text-anchor="middle">
                  {label(a, v, true)}
                </text>
              )}
            </g>
          );
        })}
      </g>
    );
  }

  // Chapters read (data/reading.ts), from Study up: a soft gold line on the
  // baseline under each run of read chapters.
  const read = readChapters.value;
  let readLayer: preact.JSX.Element | null = null;
  if (read.size && atLeast('study') && w > 0) {
    let d = '';
    const cs = [...read].filter((c) => c < a.chapterStart.length).sort((x, y) => x - y);
    for (let i = 0; i < cs.length; ) {
      let j = i;
      while (j + 1 < cs.length && cs[j + 1] === cs[j] + 1) j++;
      const first = a.chapterStart[cs[i]];
      const last = cs[j] + 1 < a.chapterStart.length ? a.chapterStart[cs[j] + 1] - 1 : a.n - 1;
      const x0 = Math.max(sx(first) - verseW / 2, 0);
      const x1 = Math.min(sx(last) + verseW / 2, w);
      if (x1 > x0) d += `M${x0.toFixed(1)},${base - 4}H${Math.max(x1, x0 + 1).toFixed(1)}`;
      i = j + 1;
    }
    readLayer = <path class="readline" d={d} stroke={ARC.lamp} stroke-width={3} opacity={0.85} />;
  }

  // Ticks for theme, word or search hits.
  const m = S.marks.value;
  let marksLayer: preact.JSX.Element | null = null;
  if (m) {
    let d = '';
    let last = -10;
    for (const v of m.verses) {
      const x = sx(v);
      if (x < 0 || x > w || x - last < 0.8) continue;
      last = x;
      d += `M${x.toFixed(1)},${base - 1}v-9`;
    }
    marksLayer = <path d={d} stroke={ARC.lamp} stroke-width={1} opacity={0.9} />;
  }

  const hv = S.hovered.value;
  const hoverLine = hv !== null ? <line x1={sx(hv)} x2={sx(hv)} y1={base - 14} y2={base + 6} stroke={ARC.lamp} stroke-width={1.5} /> : null;

  // A verse pointed at in the text or a panel: its arc to the selected verse
  // when the two are linked, else a mark where it sits on the baseline (unless
  // a row previewing it on the map already marks it there).
  const pv = S.pointedVerse.value;
  let pointLayer: preact.JSX.Element | null = null;
  if (pv !== null && w > 0) {
    const px = sx(pv);
    // An arc to a verse a few pixels away would be invisible: mark the spot instead.
    if (selV !== null && pv !== selV && !p && Math.abs(px - sx(selV)) >= 6 && linked(a, selV, pv)) {
      // The map's own arc hover already draws this one.
      if (!(tip?.from === selV && tip.v === pv)) {
        pointLayer = (
          <g>
            <path class="pointarc" d={arcPath(sx(selV), px, h, w)} />
            <circle cx={px} cy={base} r={3.5} fill={ARC.lamp} />
          </g>
        );
      }
    } else if (pv !== selV && pv !== hv) {
      pointLayer = <line x1={px} x2={px} y1={base - 14} y2={base + 6} stroke={ARC.lamp} stroke-width={1.5} opacity={0.75} />;
    }
  }

  const n = S.visibleEdges.value;
  const group = S.groupEdges.value;
  // Only links with at least one net vote are ever drawn; the rest were voted down on OpenBible.info.
  const drawable = a.meta.counts.crossReferencesPositive ?? a.xDst.length;
  const votedDown = a.xDst.length - drawable;

  return (
    <div class="map" ref={wrap} tabIndex={0} aria-label="Cross-reference map. Arrow keys move the selection, plus and minus zoom, 0 resets." onKeyDown={onKey}>
      <canvas key={gen} class="arcs" ref={canvas} onPointerDown={onPointerDown} onPointerMove={onPointerMove} onPointerUp={onPointerUp} onPointerCancel={onPointerUp} onPointerLeave={onLeave} />
      <svg class="overlay" width={w} height={h} aria-hidden="true">
        {bookBands}
        {readLayer}
        {groupLabels}
        {marksLayer}
        {selection}
        {pathLayer}
        {hoverLine}
        {pointLayer}
        {tip?.from !== undefined && tip.from === selV && !p && <path class="hoverarc" d={arcPath(sx(tip.from), sx(tip.v), h, w)} />}
      </svg>
      <canvas class="strip" ref={strip} style={`top:${h - 10}px`} aria-hidden="true" />
      {/* Simple shows only the sky; Study adds how many links to draw; Deep adds how to color them. */}
      {atLeast('study') && (
        <div class="hud">
          <span>
            <strong>{n.toLocaleString()}</strong> of {drawable.toLocaleString()} links shown
            {group ? ` · ${group.label}` : ''}
            {read.size > 0 && (
              <span class="readcount" title="Chapters you have had open for half a minute, kept only in this browser. They show as a gold line along the bottom of the map.">
                {' '}
                · {read.size.toLocaleString()} {read.size === 1 ? 'chapter' : 'chapters'} read{' '}
                <button type="button" class="linkbtn" onClick={() => confirm('Forget the chapters you have read in this browser?') && forgetRead()}>
                  Forget
                </button>
              </span>
            )}
            {atLeast('deep') && votedDown > 0 && <span class="down"> · {votedDown.toLocaleString()} voted down, not shown</span>}
          </span>
          <div class="votes">
            <span>Show</span>
            <div class="seg mini" role="group" aria-label="How many links to draw">
              {LEVELS.map(([name, n, why]) => (
                <button key={name} aria-pressed={S.minVotes.value === n} title={why} onClick={() => (S.minVotes.value = n)}>
                  {name}
                </button>
              ))}
            </div>
          </div>
          {atLeast('deep') && (
            <>
              <div class="seg mini colors" role="group" aria-label="Arc colors">
                {COLOR_MODES.map(([m, name]) => (
                  <button key={m} aria-pressed={S.arcColor.value === m} onClick={() => (S.arcColor.value = m)}>
                    {name}
                  </button>
                ))}
              </div>
              <Legend a={a} mode={S.arcColor.value} />
            </>
          )}
        </div>
      )}
      <div class="zoomhint">
        {view.scale > 1.01 ? `${view.scale.toFixed(view.scale < 10 ? 1 : 0)}×` : S.TOUCH ? 'Pinch to zoom' : 'Scroll to zoom'}
        {view.scale > 1.01 && <button onClick={() => setView({ scale: 1, offset: 0 })}>Reset</button>}
        {S.anythingLit.value && (
          <button class="clear" onClick={() => S.clearAll()} title="Clear the selection (Esc)">
            Clear
          </button>
        )}
      </div>
      {tip && (tip.from === undefined || (tip.from === selV && !p)) && (
        <div class="tip" style={`left:${Math.min(tip.x + 14, w - 350)}px;top:${Math.min(tip.y + 14, h - 110)}px`}>
          {tip.from !== undefined ? (
            <b>
              {label(a, tip.from)} ↔ {label(a, tip.v)} · {tip.votes} {tip.votes === 1 ? 'vote' : 'votes'}. Click to go there.
            </b>
          ) : (
            <b>
              {label(a, tip.v)} · {linkCount(a, tip.v).toLocaleString()} {linkCount(a, tip.v) === 1 ? 'link' : 'links'}
            </b>
          )}
          {tip.text && <p>{tip.text.length > 160 ? tip.text.slice(0, 157) + '…' : tip.text}</p>}
        </div>
      )}
      {error && (
        <div class="tip" style="left:12px;top:44px;pointer-events:auto" role="alert">
          <b>The map could not start</b>
          <p>{error}</p>
          <button
            type="button"
            class="godeeper"
            style="margin-top:6px"
            onClick={() => {
              restarts.current = 0;
              setError(null);
              setGen((g) => g + 1);
            }}
          >
            Try again
          </button>
        </div>
      )}
    </div>
  );
}

