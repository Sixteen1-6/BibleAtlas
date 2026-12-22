// The phone's links map: the map of ui/AtlasMap.tsx turned upright, as in the
// iPhone app. The Bible runs down the screen, Genesis at the top, and every
// link leans out to the right in the same colours. One link at a time is lit
// and read on the card at the foot: slide a thumb down the map, or on the
// round pad, or use the arrows, and the next one lights.
//
// It shows what the wide map shows, in the same order: a road or a guided
// tour, the open verse's links, a theme's or a word's verses, or, with
// nothing chosen, the whole Bible a chapter at a time.

import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'preact/hooks';
import { useSignalEffect } from '@preact/signals';
import { type Atlas, chapterName, label, linkCount, locate, rangeLabel, shortName } from '../../data/atlas';
import { passageAt, passages } from '../../data/layers';
import { forgetRead, readChapters } from '../../data/reading';
import { getVerse, isVerseLoaded } from '../../data/text';
import { tourRoad } from '../../data/tours';
import { atLeast } from '../../depth';
import { ArcField, edgeInstances } from '../../gl/arcs';
import { UPRIGHT_BASELINE, clampView, toScreen, uprightArc, verseX } from '../../gl/layout';
import * as S from '../../state';
import { COLOR_MODES, KIND_COLOR, LEVELS, Legend, roadGold, useSize, verseEdges } from '../AtlasMap';
import { ARC, GENRE, SPECTRUM } from '../colors';
import { NOT_LOADED, OMITTED } from '../common';
import { links } from '../Connections';
import { type LinkKind, kindLinks } from '../mapKinds';
import { DOWNWARD, TUNE, UP } from './icons';
import { follow, lit, showLit } from './state';

interface Stop {
  v: number;
  span: number;
}

interface Shown {
  /** What it is, so the lit stop is kept while it stays the same. */
  key: string;
  title: string;
  /** The line under the title. */
  sub: string;
  stops: Stop[];
  /** The verse every link here starts from, if there is one. */
  from: number | null;
  /** A road's or tour's verses, joined in order. */
  road: boolean;
  /** With a verse open and something else lit, the button to the other of the two. */
  other: string | null;
}

const KIND_WORDS: Record<LinkKind, string> = { fulfil: 'Prophecy and fulfilment', quote: 'Quotation', echo: 'Echo', parallel: 'Told again' };

const pinch = () => (S.TOUCH ? ' Pinch to come closer.' : '');

/** The verse of each chapter with the most links: the whole map's stops. */
const best = new WeakMap<Atlas, Stop[]>();
function chapterStops(a: Atlas): Stop[] {
  let out = best.get(a);
  if (!out) {
    // The links a verse has either way, counted by its rows: near enough to pick one, and quick for all 31,102.
    out = Array.from(a.chapterStart).filter((s) => s < a.n).map((start, c, all) => {
      const end = c + 1 < all.length ? all[c + 1] : a.n;
      let v = start;
      let most = -1;
      for (let u = start; u < end; u++) {
        const n = a.xOff[u + 1] - a.xOff[u] + a.xInOff[u + 1] - a.xInOff[u];
        if (n > most) [most, v] = [n, u];
      }
      return { v, span: 1 };
    });
    best.set(a, out);
  }
  return out;
}

function shownNow(a: Atlas): Shown {
  const one = (v: number): Stop => ({ v, span: 1 });
  const v = S.selected.value;
  const m = S.marks.value;
  const g = S.groupEdges.value;
  const p = S.path.value ?? tourRoad.value;
  const onLit = v === null || showLit.value;
  const back = v === null ? null : label(a, v, true);
  if (p && onLit) {
    const tour = 'tour' in p;
    const last = p.verses[p.verses.length - 1];
    return {
      key: `p${p.verses.join('.')}`,
      title: `${label(a, p.verses[0], true)} to ${label(a, last, true)}`,
      sub: tour ? `A guided tour of ${p.verses.length} verses.` : `${p.verses.length - 1} ${p.verses.length === 2 ? 'link joins' : 'links join'} them, one step at a time.`,
      stops: Array.from(p.verses, one),
      from: null,
      road: true,
      other: back,
    };
  }
  if (v !== null && !(onLit && (m || g))) {
    const list = links(a, v)
      .filter((l) => l.votes > 0)
      .sort((x, y) => x.v - y.v);
    return {
      key: `v${v}`,
      title: label(a, v),
      sub: list.length > 1 ? `${list.length} linked verses. Slide your thumb to light each one.` : list.length ? 'One linked verse.' : 'No other verse has been linked to this one yet.',
      stops: list,
      from: v,
      road: false,
      other: S.path.value ? 'The path' : p ? 'The tour' : m || g ? 'What is lit' : null,
    };
  }
  if (m || g) {
    let verses = m ? Array.from(m.verses) : [];
    if (g && (g.color || !m)) {
      // A theme's thread, or lit links with no ticks: the verses they join.
      const ends = new Set<number>();
      for (const e of g.edges) ends.add(a.xSrc[e]).add(a.xDst[e]);
      verses = [...ends];
    }
    verses.sort((x, y) => x - y);
    const theme = a.themes.find((t) => t.id === S.theme.value);
    const root = /^root:(\d+)$/.exec(m?.label ?? '')?.[1];
    const said = m && !/^[a-z]+:/.test(m.label) ? m.label : null;
    const title = theme && m?.label === `theme:${theme.id}` ? theme.name : root ? a.lemmas.gloss[Number(root)].replace(/`/g, '') : (said ?? theme?.name ?? 'Lit on the map');
    return { key: `g${title}${verses.length}`, title, sub: `${verses.length.toLocaleString()} verses, from first to last.`, stops: verses.map(one), from: null, road: false, other: back };
  }
  return { key: 'all', title: 'The whole Bible', sub: `Every link, from Genesis to Revelation. Slide to see each chapter.${pinch()}`, stops: chapterStops(a), from: null, road: false, other: null };
}

/** Where the spectrum stands at a place in the Bible (as the shader mixes it). */
function hue(x: number): string {
  const f = Math.min(1, Math.max(0, x)) * (SPECTRUM.length - 1);
  const i = Math.min(Math.floor(f), SPECTRUM.length - 2);
  return `color-mix(in srgb, ${SPECTRUM[i + 1]} ${Math.round((f - i) * 100)}%, ${SPECTRUM[i]})`;
}

/** Names down the left of the line: the groups of books, or the books once
 *  they are far enough apart, each kept clear of the one above. */
function names(a: Atlas, y: (v: number) => number, top: number, bottom: number): { y: number; text: string; group: boolean; g: string }[] {
  const end = (i: number) => (i + 1 < a.books.length ? a.books[i + 1].start - 1 : a.n - 1);
  const tall = (i: number) => y(end(i)) - y(a.books[i].start) > 17;
  const out: { y: number; text: string; group: boolean; g: string }[] = [];
  for (let i = 0; i < a.books.length; i++) {
    const g = a.books[i].genre;
    const word = GENRE[g].short ?? GENRE[g].label;
    let j = i;
    const alone = tall(i) && y(a.n - 1) - y(0) > (bottom - top) * 1.6;
    if (!alone) while (j + 1 < a.books.length && (GENRE[a.books[j + 1].genre].short ?? GENRE[a.books[j + 1].genre].label) === word && !(tall(j + 1) && y(a.n - 1) - y(0) > (bottom - top) * 1.6)) j++;
    const y0 = Math.max(top, y(a.books[i].start));
    const y1 = Math.min(bottom, y(end(j)));
    if (y1 >= y0) out.push({ y: (y0 + y1) / 2, text: alone ? shortName(a.books[i]) : word, group: !alone, g });
    i = j;
  }
  // Room for each: push down past the one above, then back up from the foot.
  const GAP = 15;
  for (let i = 1; i < out.length; i++) out[i].y = Math.max(out[i].y, out[i - 1].y + GAP);
  let limit = bottom + 4;
  for (let i = out.length - 1; i >= 0; i--) {
    out[i].y = Math.min(out[i].y, limit);
    limit = out[i].y - GAP;
  }
  return out.filter((n) => n.y >= top - 6);
}

/** A passage's words, up to three verses of them, a moment after the thumb rests on it. */
function useWords(a: Atlas, at: Stop | undefined): string {
  const [got, setGot] = useState<{ v: number; text: string } | null>(null);
  useEffect(() => {
    if (!at) return;
    let live = true;
    const vs = Array.from({ length: Math.min(3, Math.max(1, at.span)) }, (_, i) => at.v + i).filter((v) => v < a.n);
    const load = () =>
      Promise.all(vs.map((v) => getVerse(a, v))).then(
        (rows) => live && setGot({ v: at.v, text: rows.map((r) => r[0]).filter(Boolean).join(' ') || OMITTED }),
        () => live && setGot({ v: at.v, text: NOT_LOADED }),
      );
    const wait = vs.every((v) => isVerseLoaded(a, v)) ? 0 : 140;
    const t = wait ? window.setTimeout(load, wait) : (void load(), 0);
    return () => {
      live = false;
      window.clearTimeout(t);
    };
  }, [a, at?.v, at?.span]);
  return got && got.v === at?.v ? got.text : '';
}

export function LinksMap({ a }: { a: Atlas }) {
  const shown = shownNow(a);
  const { stops } = shown;
  const at = lit.value.key === shown.key ? Math.min(lit.value.i, stops.length - 1) : shown.road && 'at' in (S.path.value ?? tourRoad.value ?? {}) ? (tourRoad.value?.at ?? 0) : 0;
  const here: Stop | undefined = stops[at];
  const words = useWords(a, here);
  const [tune, setTune] = useState(false);

  const sky = useRef<HTMLDivElement>(null);
  const run = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const field = useRef<ArcField | null>(null);
  const tries = useRef(0);
  const [gen, setGen] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const { w, h } = useSize(sky);
  const [band, setBand] = useState({ top: 0, len: 1 });
  const xs = useMemo(() => verseX(a), [a]);
  const view = S.view.value;
  const line = w * (1 - UPRIGHT_BASELINE);
  const y = (v: number) => band.top + toScreen(xs[v], view, band.len);

  // The stretch of sky between the title and the card that the Bible runs down.
  const measure = () => {
    const s = sky.current?.getBoundingClientRect();
    const r = run.current?.getBoundingClientRect();
    if (!s || !r) return;
    const next = { top: r.top - s.top + 12, len: Math.max(80, r.height - 24) };
    setBand((b) => (Math.abs(b.top - next.top) < 0.5 && Math.abs(b.len - next.len) < 0.5 ? b : next));
  };
  useLayoutEffect(measure, [w, h, tune, shown.key]);
  useEffect(() => {
    const ro = new ResizeObserver(measure);
    if (run.current) ro.observe(run.current);
    return () => ro.disconnect();
  }, []);

  useEffect(() => {
    if (!canvas.current) return;
    const again = () => tries.current++ < 3 && setGen((g) => g + 1);
    try {
      const f = new ArcField(canvas.current, edgeInstances(a, xs), () => again() || setError('The map stopped drawing.'), true);
      f.setOptions({ minVotes: S.minVotes.value, colorMode: S.arcColor.value });
      f.resize();
      f.setRun(band.top, band.len);
      f.setView(S.view.value);
      field.current = f;
      setError(null);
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
  useEffect(() => {
    const f = field.current;
    if (!f) return;
    f.resize();
    f.setRun(band.top, band.len);
    f.request(true);
  }, [w, h, band, gen]);
  // The signals are read first: the field may not be there yet.
  useSignalEffect(() => {
    const now = S.view.value;
    field.current?.setView(now);
  });
  useSignalEffect(() => {
    const now = { minVotes: S.minVotes.value, colorMode: S.arcColor.value };
    field.current?.setOptions(now);
  });
  // Close on some other stretch of the Bible: something new is seen whole.
  useEffect(() => {
    const now = S.view.peek();
    const seen = (v: number) => xs[v] >= now.offset && xs[v] <= now.offset + 1 / now.scale;
    if (now.scale > 1.01 && !(shown.from !== null && seen(shown.from)) && !(here && seen(here.v))) S.view.value = { scale: 1, offset: 0 };
  }, [shown.key]);

  // What is drawn bright: as on the wide map, or the lit chapter's verse on the whole map.
  const p = shown.road ? (S.path.value ?? tourRoad.value) : null;
  const group = S.groupEdges.value;
  const lone = shown.key === 'all' && lit.value.key === 'all' ? here?.v : undefined;
  useEffect(() => {
    const f = field.current;
    if (!f) return;
    let edges: Uint32Array | null = null;
    let tint: string | null = null;
    if (p) {
      edges = Uint32Array.from(p.edges);
      tint = roadGold();
    } else if (shown.from !== null) edges = verseEdges(a, shown.from);
    else if (group) {
      edges = group.edges;
      tint = group.color ?? null;
    } else if (lone !== undefined) edges = verseEdges(a, lone);
    f.setFocus(edges?.length ? edgeInstances(a, xs, edges) : null, tint);
    f.setDim(edges?.length ? (edges.length > 2000 ? 0.55 : 0.4) : 1);
  }, [a, xs, gen, p, shown.from, group, lone]);

  // ------------------------------------------------------------ moving

  const go = (i: number) => {
    const n = Math.min(stops.length - 1, Math.max(0, i));
    if (n < 0) return;
    if (lit.peek().key !== shown.key || lit.peek().i !== n) lit.value = { key: shown.key, i: n };
    // Zoomed in, the map follows the lit link.
    const now = S.view.peek();
    if (now.scale > 1.01) {
      const x = (xs[stops[n].v] - now.offset) * now.scale;
      if (x < 0.02 || x > 0.98) S.view.value = clampView({ scale: now.scale, offset: xs[stops[n].v] - 0.5 / now.scale });
    }
  };
  /** The stop nearest a height on the screen. */
  const near = (py: number) => {
    const x = S.view.peek().offset + (py - band.top) / (S.view.peek().scale * band.len);
    let lo = 0;
    let hi = stops.length - 1;
    if (shown.road) return stops.reduce((b, s, i) => (Math.abs(xs[s.v] - x) < Math.abs(xs[stops[b].v] - x) ? i : b), 0);
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if (xs[stops[mid].v] < x) lo = mid + 1;
      else hi = mid;
    }
    return lo > 0 && x - xs[stops[lo - 1].v] < xs[stops[lo].v] - x ? lo - 1 : lo;
  };

  const touches = useRef(new Map<number, number>());
  const grip = useRef<{ gap: number; mid: number; view: typeof view } | null>(null);
  const skyY = (e: PointerEvent) => e.clientY - sky.current!.getBoundingClientRect().top;
  const onMap = {
    onPointerDown: (e: PointerEvent) => {
      (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
      touches.current.set(e.pointerId, skyY(e));
      if (touches.current.size === 2) {
        const [p1, p2] = [...touches.current.values()];
        grip.current = { gap: Math.max(24, Math.abs(p1 - p2)), mid: (p1 + p2) / 2, view: S.view.peek() };
      } else if (touches.current.size === 1) go(near(skyY(e)));
    },
    onPointerMove: (e: PointerEvent) => {
      if (!touches.current.has(e.pointerId)) return;
      touches.current.set(e.pointerId, skyY(e));
      const g = grip.current;
      if (g && touches.current.size === 2) {
        const [p1, p2] = [...touches.current.values()];
        const scale = Math.min(400, Math.max(1, (g.view.scale * Math.max(24, Math.abs(p1 - p2))) / g.gap));
        const held = g.view.offset + (g.mid - band.top) / (g.view.scale * band.len);
        S.view.value = clampView({ scale, offset: held - ((p1 + p2) / 2 - band.top) / (scale * band.len) });
      } else if (!g) go(near(skyY(e)));
    },
    onPointerUp: (e: PointerEvent) => {
      touches.current.delete(e.pointerId);
      if (!touches.current.size) grip.current = null;
    },
    onPointerCancel: (e: PointerEvent) => {
      touches.current.delete(e.pointerId);
      if (!touches.current.size) grip.current = null;
    },
  };

  // The round pad: a short slide steps through a few links, and a long list goes by faster.
  const pad = useRef<{ id: number; y: number; i: number } | null>(null);
  const [slide, setSlide] = useState(0);
  const step = Math.min(22, Math.max(1.5, 240 / Math.max(1, stops.length)));
  const onPad = {
    onPointerDown: (e: PointerEvent) => {
      (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
      pad.current = { id: e.pointerId, y: e.clientY, i: at };
      if (lit.peek().key !== shown.key) go(at);
    },
    onPointerMove: (e: PointerEvent) => {
      const d = pad.current;
      if (!d || d.id !== e.pointerId) return;
      const dy = e.clientY - d.y;
      setSlide(Math.max(-60, Math.min(60, dy)));
      go(d.i + Math.trunc(dy / step));
    },
    onPointerUp: () => ((pad.current = null), setSlide(0)),
    onPointerCancel: () => ((pad.current = null), setSlide(0)),
    onKeyDown: (e: KeyboardEvent) => {
      const d = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1, PageDown: 10, PageUp: -10, Home: -stops.length, End: stops.length }[e.key];
      if (d === undefined) return;
      e.preventDefault();
      go(at + d);
    },
  };

  /** Put out what is lit. An open verse stays open, and its own links show. */
  const clear = () => {
    if (S.selected.peek() === null) return S.clearAll();
    showLit.value = false;
    S.path.value = null;
    S.marks.value = null;
    S.groupEdges.value = null;
    S.theme.value = null;
  };

  // ------------------------------------------------------------ the drawing over the sky

  const foot = band.top + band.len;
  const inside = (yy: number) => yy > band.top - 8 && yy < foot + 8;
  const kinds = shown.from !== null ? kindLinks(a, shown.from) : [];
  const kindOf = new Map(kinds.map((k) => [k.to, k.kind]));
  const kind = here && kindOf.get(here.v);
  const passage = shown.from !== null ? passageAt(passages.value, shown.from) : null;
  const unseen = new Set<number>();
  for (const l of passage?.layers ?? []) for (const r of l.refs) if (!r.arc && (r.s < passage!.v || r.s > passage!.end)) unseen.add(r.s);
  const gold = p ? roadGold() : ARC.lamp;
  const bend = (y0: number, y1: number) => uprightArc(y0, y1, w, band.len);
  const lamp = here && (shown.from !== null ? (kind ? KIND_COLOR[kind] : S.arcColor.value === 'spectrum' ? hue(Math.min(xs[shown.from], xs[here.v])) : ARC.lamp) : gold);
  const read = atLeast('study') ? [...readChapters.value].filter((c) => c < a.chapterStart.length) : [];
  const hereY = here ? y(here.v) : 0;
  const fromY = shown.from !== null ? y(shown.from) : 0;
  const tag = here ? label(a, here.v, true) : '';
  const fromTag = shown.from !== null ? label(a, shown.from, true) : '';
  const tagW = tag.length * 7.4 + 18;
  // The open verse's name and the lit link's stay apart where the two are close.
  const near2 = shown.from !== null && Math.abs(hereY - fromY) < 26;
  const tagY = near2 ? fromY + (hereY >= fromY || fromY - 27 < band.top ? 27 : -27) : hereY;

  // Only links with at least one net vote are ever drawn (ui/AtlasMap.tsx).
  const drawable = a.meta.counts.crossReferencesPositive ?? a.xDst.length;

  const l = here && locate(a, here.v);
  const chapter = l ? `${chapterName(a.books[l.book])} ${l.chapter}` : '';

  return (
    <div class="ph-map">
      <div class="ph-sky" ref={sky}>
        <canvas key={gen} class="arcs" ref={canvas} role="img" aria-label="The links on a map of the whole Bible, Genesis at the top and Revelation at the bottom" />
        <svg class="ph-over" width={w} height={h} aria-hidden="true">
          {names(a, y, band.top, foot).map((n) => (
            <text key={n.text + n.y} class={n.group ? 'ph-group' : 'ph-book'} x={line - 13} y={n.y + 4} text-anchor="end" style={`fill:color-mix(in srgb, ${GENRE[n.g].color} 55%, #f3eee2)`}>
              {n.text}
            </text>
          ))}
          {a.books.map((b, i) => {
            const y0 = Math.max(band.top, y(b.start));
            const y1 = Math.min(foot, y(i + 1 < a.books.length ? a.books[i + 1].start - 1 : a.n - 1));
            return y1 < y0 ? null : <rect key={b.osis} x={line - 1.5} y={y0} width={3} height={Math.max(1, y1 - y0)} rx={1.5} fill={GENRE[b.genre].color} />;
          })}
          {read.map((c) => {
            const y0 = Math.max(band.top, y(a.chapterStart[c]));
            const y1 = Math.min(foot, y((c + 1 < a.chapterStart.length ? a.chapterStart[c + 1] : a.n) - 1));
            return y1 < y0 ? null : <rect key={`r${c}`} x={line - 6} y={y0} width={2.5} height={Math.max(1, y1 - y0)} fill={ARC.lamp} opacity={0.85} />;
          })}
          {(shown.key === 'all' ? [] : stops).map((s) => {
            const yy = y(s.v);
            return inside(yy) ? <circle key={s.v} cx={line} cy={yy} r={shown.road ? 4 : stops.length > 150 ? 1.6 : 2.4} fill={gold} /> : null;
          })}
          {kinds.map(({ to, kind }) => (
            <path key={`k${to}`} class={`ph-kind ${kind}`} d={bend(fromY, y(to))} stroke={KIND_COLOR[kind]} />
          ))}
          {[...unseen].map((u) => (
            <path key={`l${u}`} class="ph-kind echo" d={bend(fromY, y(u))} stroke={ARC.lamp} opacity={0.7} />
          ))}
          {p && !('tour' in p) &&
            stops.slice(1).map((s, i) => <path key={`p${s.v}`} class="ph-road" d={bend(y(stops[i].v), y(s.v))} stroke={gold} opacity={i === at - 1 || i === at ? 1 : 0.55} />)}
          {here && shown.from !== null && <path class="ph-lit" d={bend(fromY, hereY)} stroke={lamp} />}
          {shown.from !== null && inside(fromY) && (
            <g>
              <circle cx={line} cy={fromY} r={6} fill={ARC.lamp} />
              <rect x={line + 12} y={fromY - 12} width={fromTag.length * 7.4 + 18} height={24} rx={12} fill={ARC.lamp} />
              <text class="ph-tag" x={line + 21} y={fromY + 4.5} fill="#1b1606">
                {fromTag}
              </text>
            </g>
          )}
          {here && (shown.key !== 'all' || lone !== undefined) && inside(hereY) && (
            <g>
              <circle cx={line} cy={hereY} r={5} fill={lamp} stroke="#fff" stroke-width={1.5} />
              <rect x={line + 12} y={tagY - 12} width={tagW} height={24} rx={12} fill="rgba(9, 12, 28, 0.86)" stroke={lamp} />
              <text class="ph-tag" x={line + 21} y={tagY + 4.5} fill="#f3eee2">
                {tag}
              </text>
            </g>
          )}
        </svg>
      </div>
      <header class="ph-maphead">
        <div>
          <h1>{shown.title}</h1>
          <p>{shown.sub}</p>
        </div>
        <span class="ph-maptools">
          {shown.from !== null && (
            <button type="button" class="ph-chip" onClick={() => (S.linksView.value = 'list')}>
              List
            </button>
          )}
          {S.anythingLit.value && shown.from === null && !(p && 'tour' in p) && (
            <button type="button" class="ph-chip" onClick={clear}>
              Clear
            </button>
          )}
          {atLeast('study') && (
            <button type="button" class="ph-chip ph-tune" aria-expanded={tune} onClick={() => setTune(!tune)} aria-label="How many links to draw">
              {TUNE}
            </button>
          )}
        </span>
        {tune && atLeast('study') && (
          <div class="ph-tunes">
            <div class="seg votes" role="group" aria-label="How many links to draw">
              {LEVELS.map(([name, n, why]) => (
                <button key={name} type="button" aria-pressed={S.minVotes.value === n} title={why} onClick={() => (S.minVotes.value = n)}>
                  {name}
                </button>
              ))}
            </div>
            {atLeast('deep') && (
              <div class="seg colors" role="group" aria-label="Arc colors">
                {COLOR_MODES.map(([m, name]) => (
                  <button key={m} type="button" aria-pressed={S.arcColor.value === m} onClick={() => (S.arcColor.value = m)}>
                    {name}
                  </button>
                ))}
              </div>
            )}
            {atLeast('deep') && <Legend a={a} mode={S.arcColor.value} />}
            <p class="ph-counts">
              {S.visibleEdges.value.toLocaleString()} of {drawable.toLocaleString()} links shown
              {atLeast('deep') && a.xDst.length > drawable && `, ${(a.xDst.length - drawable).toLocaleString()} voted down`}
              {read.length > 0 && (
                <>
                  {' · '}
                  {read.length.toLocaleString()} {read.length === 1 ? 'chapter' : 'chapters'} read{' '}
                  <button type="button" onClick={() => confirm('Forget the chapters you have read in this browser?') && forgetRead()}>
                    Forget
                  </button>
                </>
              )}
            </p>
          </div>
        )}
      </header>
      <div class="ph-run" ref={run} {...onMap}>
        <span class="ph-chips" onPointerDown={(e) => e.stopPropagation()}>
          {shown.other && (
            <button type="button" class="ph-chip" onClick={() => (showLit.value = !showLit.peek())}>
              {shown.other}
            </button>
          )}
          {view.scale > 1.01 && (
            <button type="button" class="ph-chip" onClick={() => (S.view.value = { scale: 1, offset: 0 })}>
              Whole Bible
            </button>
          )}
        </span>
        {error && (
          <p class="ph-error" role="alert">
            The map could not start.{' '}
            <button type="button" onPointerDown={(e) => e.stopPropagation()} onClick={() => ((tries.current = 0), setError(null), setGen((g) => g + 1))}>
              Try again
            </button>
          </p>
        )}
      </div>
      {stops.length > 1 && (
        <div
          class="ph-pad"
          role="slider"
          tabIndex={0}
          aria-label="Slide to light each one"
          aria-orientation="vertical"
          aria-valuemin={1}
          aria-valuemax={stops.length}
          aria-valuenow={at + 1}
          aria-valuetext={here ? rangeLabel(a, here.v, here.span) : ''}
          style={slide ? `transform:translateY(${slide}px)` : undefined}
          {...onPad}
        >
          {UP}
          {DOWNWARD}
        </div>
      )}
      <section class="ph-card" aria-label="The lit verse">
        {here ? (
          <>
            <p class="ph-cardhead">
              <b>{rangeLabel(a, here.v, here.span)}</b>
              <span>
                {shown.key === 'all'
                  ? `${linkCount(a, here.v).toLocaleString()} links`
                  : `${kind ? `${KIND_WORDS[kind]} · ` : ''}${(at + 1).toLocaleString()} of ${stops.length.toLocaleString()}`}
              </span>
            </p>
            <p class="ph-words" aria-live="polite">
              {words}
            </p>
            <div class="ph-cardfoot">
              <button type="button" class="ph-go" onClick={() => follow(shown.from, here.v)}>
                Read {chapter}
              </button>
              {stops.length > 1 && (
                <>
                  <button type="button" class="ph-round" disabled={at === 0} onClick={() => go(at - 1)} aria-label="The one before">
                    {UP}
                  </button>
                  <button type="button" class="ph-round" disabled={at === stops.length - 1} onClick={() => go(at + 1)} aria-label="The next one">
                    {DOWNWARD}
                  </button>
                </>
              )}
            </div>
          </>
        ) : (
          <p class="ph-words">{shown.sub}</p>
        )}
      </section>
    </div>
  );
}
