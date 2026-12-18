// The sky page (/sky/): every verse of the Bible as a star, placed by its
// cross-references, on a page of its own beside the main map. It reads the
// same build output as the map (data/atlas.bin, the BSB text shards and the
// themes) and stores nothing of its own.

import '@fontsource/instrument-sans/400.css';
import '@fontsource/instrument-sans/600.css';
import '@fontsource/literata/400.css';
import { render } from 'preact';
import { useEffect, useMemo, useRef, useState } from 'preact/hooks';
import { type Atlas, type Theme, label, loadAtlas, locate, verseIndex } from '../data/atlas';
import { getVerse } from '../data/text';
import { THREAD_VOTES, themeLinksOf, themeVerses } from '../data/thread';
import { GENRE, rgb } from '../ui/colors';
import { type Stars, buildStars } from './layout';
import { type Camera, SkyRenderer, project, viewProjection } from './render';
import './sky.css';

// ------------------------------------------------------------ what is lit

type Focus =
  | { kind: 'none' }
  | { kind: 'verse'; v: number }
  | { kind: 'theme'; id: string }
  | { kind: 'group'; genre: string };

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

const GOLD = rgb('#ffd27a');

function lineData(st: Stars, pairs: [number, number, number][]): Float32Array {
  const out = new Float32Array(pairs.length * 14);
  pairs.forEach(([s, d, alpha], i) => {
    const o = i * 14;
    for (const [k, v] of [
      [0, s],
      [7, d],
    ] as const) {
      out[o + k] = st.pos[v * 3];
      out[o + k + 1] = st.pos[v * 3 + 1];
      out[o + k + 2] = st.pos[v * 3 + 2];
      out[o + k + 3] = GOLD[0];
      out[o + k + 4] = GOLD[1];
      out[o + k + 5] = GOLD[2];
      out[o + k + 6] = alpha;
    }
  });
  return out;
}

function themeOf(a: Atlas, id: string): Theme | undefined {
  return a.themes.find((t) => t.id === id);
}

// ------------------------------------------------------------ references

/** "John 3:16", "jn 3 16", "1 cor 13", "Genesis 1" → first verse meant, or null. */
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

function focusFromHash(a: Atlas): Focus {
  const h = new URLSearchParams(location.hash.slice(1));
  const v = h.get('v');
  if (v) {
    const i = fromOsis(a, v);
    if (i !== null) return { kind: 'verse', v: i };
  }
  const t = h.get('t');
  if (t && themeOf(a, t)) return { kind: 'theme', id: t };
  return { kind: 'none' };
}

function focusToHash(a: Atlas, f: Focus): string {
  if (f.kind === 'verse') return `#v=${osisOf(a, f.v)}`;
  if (f.kind === 'theme') return `#t=${encodeURIComponent(f.id)}`;
  return '';
}

/** The main map's address for a verse, on the same site. */
function mapHref(a: Atlas, v: number): string {
  return `${import.meta.env.BASE_URL}#v=${osisOf(a, v)}`;
}

// ------------------------------------------------------------ the page

/** How far back the camera stands to see the whole sky: further on a tall,
 *  narrow phone screen. */
function homeDist(): number {
  return 2.2 * Math.max(1, 0.8 / (innerWidth / Math.max(1, innerHeight)));
}

function Sky({ a, st }: { a: Atlas; st: Stars }) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const labelsRef = useRef<HTMLDivElement>(null);
  const rendererRef = useRef<SkyRenderer | null>(null);
  const cam = useRef<Camera>({ target: [0, 0, 0], yaw: 0.6, pitch: 0.75, dist: homeDist() });
  const goal = useRef<Camera | null>(null);
  const dirty = useRef(true);
  const [focus, setFocus] = useState<Focus>(() => focusFromHash(a));
  const [hover, setHover] = useState<{ v: number; x: number; y: number } | null>(null);
  const [query, setQuery] = useState('');
  const [miss, setMiss] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const themes = useMemo(() => a.themes.filter((t) => t.level !== 'study').sort((p, q) => p.name.localeCompare(q.name)), [a]);

  // What is lit and which lines are drawn, for the current focus.
  const lit = useMemo(() => {
    if (focus.kind === 'none') return { stars: null as number[] | null, lines: [] as [number, number, number][] };
    if (focus.kind === 'verse') {
      const links = linksOf(a, focus.v).slice(0, 60);
      const top = links[0]?.[1] ?? 1;
      return {
        stars: [focus.v, ...links.map(([u]) => u)],
        lines: links.map(([u, w]): [number, number, number] => [focus.v, u, 0.25 + 0.75 * (w / top)]),
      };
    }
    if (focus.kind === 'theme') {
      const t = themeOf(a, focus.id);
      if (!t) return { stars: null, lines: [] };
      const vs = themeVerses(a, t);
      const es = themeLinksOf(a, t, THREAD_VOTES);
      return { stars: Array.from(vs), lines: Array.from(es, (e): [number, number, number] => [a.xSrc[e], a.xDst[e], 0.22]) };
    }
    const vs: number[] = [];
    for (let v = 0; v < a.n; v++) if (a.books[a.verseBook[v]].genre === focus.genre) vs.push(v);
    return { stars: vs, lines: [] };
  }, [a, focus]);

  // Keep the address in step, so a view can be shared.
  useEffect(() => {
    const h = focusToHash(a, focus);
    if (h !== location.hash) history.replaceState(null, '', h || location.pathname);
  }, [a, focus]);
  useEffect(() => {
    const on = () => setFocus(focusFromHash(a));
    addEventListener('hashchange', on);
    return () => removeEventListener('hashchange', on);
  }, [a]);

  // Fly toward a verse when one is chosen.
  useEffect(() => {
    if (focus.kind !== 'verse') return;
    const v = focus.v;
    const c = cam.current;
    goal.current = { ...c, target: [st.pos[v * 3], st.pos[v * 3 + 1], st.pos[v * 3 + 2]], dist: Math.min(c.dist, 0.9) };
    dirty.current = true;
  }, [focus, st]);

  // Set up WebGL once.
  useEffect(() => {
    const canvas = canvasRef.current!;
    try {
      rendererRef.current = new SkyRenderer(canvas, st);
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
    const frame = (now: number) => {
      raf = requestAnimationFrame(frame);
      const dt = Math.min(0.1, (now - last) / 1000);
      last = now;
      const c = cam.current;
      const g = goal.current;
      if (g) {
        const k = still.matches ? 1 : 1 - Math.exp(-dt * 4);
        for (let i = 0; i < 3; i++) c.target[i] += (g.target[i] - c.target[i]) * k;
        c.dist += (g.dist - c.dist) * k;
        if (Math.hypot(g.target[0] - c.target[0], g.target[1] - c.target[1], g.target[2] - c.target[2]) < 1e-4 && Math.abs(g.dist - c.dist) < 1e-4) goal.current = null;
        dirty.current = true;
      }
      // A slow turn while nobody touches the sky.
      idle += dt;
      if (idle > 4 && !still.matches && !dragging) {
        c.yaw += dt * 0.025;
        dirty.current = true;
      }
      if (!dirty.current) return;
      dirty.current = false;
      const r = rendererRef.current!;
      const dpr = canvas.width / Math.max(1, canvas.clientWidth);
      const m = viewProjection(c, canvas.width / Math.max(1, canvas.height));
      r.draw(m, dpr);
      placeLabels(m);
    };
    raf = requestAnimationFrame(frame);

    // Book names over the sky.
    const verses = (b: number) => a.books[b].chapters.reduce((s, c) => s + c, 0);
    const bookOrder = a.books.map((_, b) => b).sort((p, q) => verses(q) - verses(p));
    const placeLabels = (m: Float32Array) => {
      const box = labelsRef.current;
      if (!box) return;
      const w = canvas.clientWidth;
      const h = canvas.clientHeight;
      const kids = box.children as HTMLCollectionOf<HTMLElement>;
      // Larger books first; a name that would sit on one already placed waits
      // until the reader comes closer.
      const placed: [number, number, number][] = [];
      for (const b of bookOrder) {
        const el = kids[b];
        const p = project(m, st.bookCentre[b * 3], st.bookCentre[b * 3 + 1], st.bookCentre[b * 3 + 2], w, h);
        const half = a.books[b].name.length * 3.4 + 4;
        if (!p || p[0] < -50 || p[0] > w + 50 || p[1] < -20 || p[1] > h + 20 || placed.some(([x, y, hw]) => Math.abs(x - p[0]) < hw + half && Math.abs(y - p[1]) < 15)) {
          el.style.visibility = 'hidden';
          continue;
        }
        placed.push([p[0], p[1], half]);
        el.style.visibility = '';
        el.style.transform = `translate(${p[0].toFixed(1)}px, ${p[1].toFixed(1)}px) translate(-50%, -50%)`;
        el.style.opacity = String(Math.max(0.25, Math.min(1, 1.6 / p[2])));
      }
    };

    // Turning, coming closer, choosing.
    let dragging = false;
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
        setFocus(v === null ? { kind: 'none' } : { kind: 'verse', v });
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
      zoom(Math.exp(e.deltaY * (e.deltaMode === 1 ? 0.05 : 0.0015)));
    };
    const pick = (cx: number, cy: number, radius: number): number | null => {
      const rect = canvas.getBoundingClientRect();
      const x = cx - rect.left;
      const y = cy - rect.top;
      const m = viewProjection(cam.current, canvas.width / Math.max(1, canvas.height));
      let best: number | null = null;
      let bestScore = Infinity;
      for (let v = 0; v < st.n; v++) {
        const p = project(m, st.pos[v * 3], st.pos[v * 3 + 1], st.pos[v * 3 + 2], rect.width, rect.height);
        if (!p) continue;
        const d = Math.hypot(p[0] - x, p[1] - y);
        if (d > radius) continue;
        // Brighter and nearer stars win a close call.
        const score = d - st.size[v] * 0.8 + p[2] * 2;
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
        setHover(v === null ? null : { v, x: cx, y: cy });
      });
    };
    const leave = () => setHover(null);
    canvas.addEventListener('pointerdown', down);
    canvas.addEventListener('pointermove', move);
    canvas.addEventListener('pointerup', up);
    canvas.addEventListener('pointercancel', up);
    canvas.addEventListener('pointerleave', leave);
    canvas.addEventListener('wheel', wheel, { passive: false });
    zoomRef.current = zoom;
    return () => {
      cancelAnimationFrame(raf);
      ro.disconnect();
      canvas.removeEventListener('pointerdown', down);
      canvas.removeEventListener('pointermove', move);
      canvas.removeEventListener('pointerup', up);
      canvas.removeEventListener('pointercancel', up);
      canvas.removeEventListener('pointerleave', leave);
      canvas.removeEventListener('wheel', wheel);
    };
  }, [a, st]);
  const zoomRef = useRef<(k: number) => void>(() => {});

  // Push what is lit to the GPU.
  useEffect(() => {
    const r = rendererRef.current;
    if (!r) return;
    if (lit.stars) {
      const f = new Float32Array(st.n);
      for (const v of lit.stars) f[v] = 1;
      r.setLit(f);
    } else r.setLit(null);
    r.setLines(lineData(st, lit.lines));
    dirty.current = true;
  }, [lit, st, error]);

  const search = (e: Event) => {
    e.preventDefault();
    const q = query.trim();
    if (!q) return;
    const v = parseRef(a, q);
    if (v !== null) {
      setFocus({ kind: 'verse', v });
      setMiss(false);
      return;
    }
    const lower = q.toLowerCase();
    const t = themes.find((x) => x.name.toLowerCase() === lower) ?? themes.find((x) => x.name.toLowerCase().startsWith(lower));
    if (t) {
      setFocus({ kind: 'theme', id: t.id });
      setMiss(false);
      return;
    }
    setMiss(true);
  };

  const reset = () => {
    setFocus({ kind: 'none' });
    goal.current = { target: [0, 0, 0], yaw: cam.current.yaw, pitch: cam.current.pitch, dist: homeDist() };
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
      <canvas ref={canvasRef} class="sk-canvas" aria-label="Every verse of the Bible as a star. Drag to turn, scroll to come closer, tap a star to read it." />
      <div ref={labelsRef} class={`sk-labels${focus.kind === 'none' ? '' : ' sk-labels-dim'}`} aria-hidden="true">
        {a.books.map((b) => (
          <span key={b.osis}>{b.name}</span>
        ))}
      </div>

      <header class="sk-head">
        <a class="sk-back" href={import.meta.env.BASE_URL}>
          ← Bible Atlas
        </a>
        <h1>Every verse a star</h1>
        <p class="sk-sub">
          {a.n.toLocaleString()} verses. The Old Testament winds out on one arm and the New on the other. Each verse is drawn toward the verses it is linked to, so passages that speak to each other shine together.
        </p>
        <form class="sk-search" onSubmit={search} role="search">
          <input
            value={query}
            list="sk-themes"
            placeholder="A verse (John 3:16) or a theme (Light)"
            aria-label="Find a verse or a theme"
            onInput={(e) => {
              setQuery((e.target as HTMLInputElement).value);
              setMiss(false);
            }}
          />
          <datalist id="sk-themes">
            {themes.map((t) => (
              <option key={t.id} value={t.name} />
            ))}
          </datalist>
          <button type="submit">Find</button>
        </form>
        {miss && <p class="sk-miss">Try a reference like Isaiah 53:5, or a theme from the list.</p>}
      </header>

      <nav class={`sk-groups${focus.kind === 'verse' || focus.kind === 'theme' ? ' sk-under-card' : ''}`} aria-label="Light one part of the Bible">
        {Object.entries(GENRE).map(([id, g]) => {
          const on = focus.kind === 'group' && focus.genre === id;
          return (
            <button key={id} class={on ? 'on' : ''} aria-pressed={on} onClick={() => setFocus(on ? { kind: 'none' } : { kind: 'group', genre: id })}>
              <i style={{ background: g.color }} />
              {g.label}
            </button>
          );
        })}
      </nav>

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

      {focus.kind === 'none' && <p class="sk-hint">Drag to turn. Scroll or pinch to come closer. Tap a star to read it.</p>}

      {focus.kind === 'verse' && <VerseCard a={a} v={focus.v} onPick={(v) => setFocus({ kind: 'verse', v })} onClose={reset} />}
      {focus.kind === 'theme' && (
        <ThemeCard a={a} t={themeOf(a, focus.id)!} count={lit.stars?.length ?? 0} links={lit.lines.length} onPick={(v) => setFocus({ kind: 'verse', v })} onClose={reset} />
      )}
      {focus.kind === 'group' && (
        <div class="sk-card sk-group-card">
          <button class="sk-x" aria-label="Close" onClick={reset}>
            ×
          </button>
          <h2>{GENRE[focus.genre].label}</h2>
          <p class="sk-meta">
            {lit.stars?.length.toLocaleString()} verses in{' '}
            {a.books
              .filter((b) => b.genre === focus.genre)
              .map((b) => b.name)
              .join(', ')}
          </p>
        </div>
      )}

      {hover && focus.kind !== 'verse' && (
        <div class="sk-tip" style={{ left: `${hover.x + 14}px`, top: `${hover.y + 14}px` }}>
          {label(a, hover.v)}
        </div>
      )}

      <footer class="sk-foot">
        Bible text: Berean Standard Bible. Links: the map's own cross-references, <a href={`${import.meta.env.BASE_URL}#tab=sources`}>sources here</a>.
      </footer>
    </>
  );
}

function useVerseText(a: Atlas, v: number): string | null {
  const [text, setText] = useState<{ v: number; t: string } | null>(null);
  useEffect(() => {
    let live = true;
    getVerse(a, v)
      .then((row) => live && setText({ v, t: row[0] }))
      .catch(() => live && setText({ v, t: '' }));
    return () => {
      live = false;
    };
  }, [a, v]);
  return text && text.v === v ? text.t : null;
}

function VerseCard({ a, v, onPick, onClose }: { a: Atlas; v: number; onPick: (v: number) => void; onClose: () => void }) {
  const text = useVerseText(a, v);
  const links = useMemo(() => linksOf(a, v), [a, v]);
  return (
    <div class="sk-card" aria-live="polite">
      <button class="sk-x" aria-label="Close" onClick={onClose}>
        ×
      </button>
      <h2>{label(a, v)}</h2>
      <p class="sk-verse">{text ?? '…'}</p>
      {links.length > 0 && (
        <>
          <p class="sk-meta">
            Linked to {links.length.toLocaleString()} {links.length === 1 ? 'passage' : 'passages'}.{' '}
            {links.length > 60 ? 'The gold lines show the strongest 60.' : 'The gold lines show them all.'}
          </p>
          <ul class="sk-links">
            {links.slice(0, 8).map(([u]) => (
              <li key={u}>
                <button onClick={() => onPick(u)}>{label(a, u)}</button>
              </li>
            ))}
          </ul>
        </>
      )}
      <a class="sk-open" href={mapHref(a, v)}>
        Open on the map
      </a>
    </div>
  );
}

function ThemeCard(props: { a: Atlas; t: Theme; count: number; links: number; onPick: (v: number) => void; onClose: () => void }) {
  const { a, t } = props;
  return (
    <div class="sk-card">
      <button class="sk-x" aria-label="Close" onClick={props.onClose}>
        ×
      </button>
      <h2>{t.name}</h2>
      {t.blurb && <p class="sk-verse sk-blurb">{t.blurb}</p>}
      <p class="sk-meta">
        {props.count.toLocaleString()} verses use its words, joined by {props.links.toLocaleString()} strong links.
      </p>
      {t.keyVerses && t.keyVerses.length > 0 && (
        <ul class="sk-links">
          {t.keyVerses.map((u) => (
            <li key={u}>
              <button onClick={() => props.onPick(u)}>{label(a, u)}</button>
            </li>
          ))}
        </ul>
      )}
      <a class="sk-open" href={`${import.meta.env.BASE_URL}#t=${encodeURIComponent(t.id)}`}>
        Open on the map
      </a>
    </div>
  );
}

// ------------------------------------------------------------ start

const root = document.getElementById('sky')!;
const note = document.getElementById('sky-loading');
loadAtlas((msg) => {
  if (note) note.textContent = `${msg}…`;
})
  .then((a) => {
    if (note) note.textContent = 'Placing every star…';
    // Let the note paint before the layout's few hundred milliseconds of work.
    setTimeout(() => {
      const st = buildStars(a);
      note?.remove();
      render(<Sky a={a} st={st} />, root);
    }, 30);
  })
  .catch((e) => {
    if (note) note.textContent = `The sky could not load: ${e instanceof Error ? e.message : String(e)}`;
  });
