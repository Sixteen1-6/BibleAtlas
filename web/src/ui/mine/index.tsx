// The reader's own things on the page: the quiet row under an open verse
// (Memorize, Add a note, Highlight), the note itself, the line at the top on a day a
// verse comes back, and the button that lists it all. That button and that
// line exist only once there is something behind them. data/mine.ts keeps
// everything, in this browser only.

import './mine.css';
import { useEffect, useLayoutEffect, useRef, useState } from 'preact/hooks';
import { type Atlas, label, rangeLabel } from '../../data/atlas';
import { coveredBy, dueToday, hasMine, highlight, highlights, idOf, keeps, learning, notes, partOf, putBack, removeHighlight, removeNote, removed, today, writeNote } from '../../data/mine';
import * as S from '../../state';
import { type Passage, mineOpen, passageOf, practice } from './state';

type View = typeof import('./View');
let loading: Promise<View> | null = null;
let view: View | null = null;

function load(): Promise<View> {
  if (!loading) {
    loading = import('./View').then((m) => (view = m));
    loading.catch(() => (loading = null));
  }
  return loading;
}

/** Shows the open window, fetching it the first time. */
export function MineHost({ a }: { a: Atlas }) {
  const [impl, setImpl] = useState<View | null>(view);
  const open = mineOpen.value !== null;
  useEffect(() => {
    if (!open || impl) return;
    let live = true;
    load().then(
      (m) => live && setImpl(m),
      () => (mineOpen.value = null),
    );
    return () => {
      live = false;
    };
  }, [open, impl]);
  return open && impl ? <impl.Mine a={a} /> : null;
}

export const PENCIL = (
  <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
    <path d="M3 13l.7-3L11 2.7a1.2 1.2 0 0 1 1.7 0l.6.6a1.2 1.2 0 0 1 0 1.7L6 12.3 3 13zM9.8 4l2.2 2.2" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round" />
  </svg>
);

/** In the header, or the "..." menu on a phone, once the reader has kept anything. */
export function MineButton() {
  if (!hasMine.value) return null;
  return (
    <button
      class="iconbtn themebtn mine-open"
      onClick={() => {
        S.viewMenu.value = false;
        removed.value = null;
        mineOpen.value = { page: 'list' };
      }}
      title="The verses you are memorizing, your notes and your highlights"
      aria-label="Your verses and notes"
    >
      {PENCIL}
      <span class="optlabel">Your verses and notes</span>
    </button>
  );
}

const LATER = 'atlas.learningLater';

/** Above the chapter, on a day a verse comes back. */
export function DueLine({ a }: { a: Atlas }) {
  const [later, setLater] = useState(() => {
    try {
      return localStorage.getItem(LATER);
    } catch {
      return null;
    }
  });
  const ps = dueToday.value.map((id) => passageOf(a, id)).filter((p): p is Passage => p !== null);
  if (!ps.length || later === today.value) return null;
  const notToday = () => {
    setLater(today.value);
    try {
      localStorage.setItem(LATER, today.value);
    } catch {
      // Storage blocked: put away for this visit only.
    }
  };
  return (
    <div class="mine-due" role="region" aria-label="Verses to practice today">
      <span>{ps.length === 1 ? `${rangeLabel(a, ps[0].v, ps[0].span)} is ready to practice.` : `${ps.length} ${ps.some((p) => p.span > 1) ? 'passages' : 'verses'} are ready to practice.`}</span>
      <button type="button" class="btn" onClick={() => practice(ps)}>
        Practice
      </button>
      <button type="button" class="mine-x" onClick={notToday} aria-label="Not today" title="Not today">
        ×
      </button>
    </div>
  );
}

/** "Note deleted. Undo", where it was taken out. */
const GONE = { note: 'Note deleted.', learning: 'Taken off your list.', highlight: 'Highlight removed.' };

export function Removed({ kind, id }: { kind: keyof typeof GONE; id?: string }) {
  const r = removed.value;
  if (!r || r.kind !== kind || (id !== undefined && r.id !== id)) return null;
  return (
    <p class="mine-undo" role="status">
      {GONE[kind]}{' '}
      <button type="button" class="mine-link" onClick={putBack}>
        Undo
      </button>
    </p>
  );
}

/** Where what the reader keeps is, or that this browser would not keep it. */
export function WhereKept() {
  return keeps.value ? (
    <>Kept only in this browser, on this device.</>
  ) : (
    <b role="alert">This browser is not letting the app keep anything, so this will be gone when you close the page.</b>
  );
}

function Editor({ id, name, done }: { id: string; name: string; done: () => void }) {
  const box = useRef<HTMLTextAreaElement>(null);
  const [text, setText] = useState(() => notes.peek()[id]?.text ?? '');
  // Before the page is drawn, so that nothing typed at once is lost.
  useLayoutEffect(() => {
    const el = box.current!;
    el.focus();
    el.setSelectionRange(el.value.length, el.value.length);
  }, []);
  return (
    <div class="mine-edit">
      <textarea
        ref={box}
        rows={3}
        value={text}
        placeholder="Write your own note"
        aria-label={`Your note on ${name}`}
        onInput={(e) => {
          const now = e.currentTarget.value;
          setText(now);
          writeNote(id, now);
        }}
        onKeyDown={(e) => {
          // Escape is done writing here, not "close the verse".
          if (e.key !== 'Escape') return;
          e.stopPropagation();
          done();
        }}
        // A finger moving along the words is not a turn of the page (ui/phone/Read.tsx).
        onTouchStart={(e) => e.stopPropagation()}
      />
      <div class="mine-act">
        <button type="button" class="btn mine-done" onClick={done}>
          Done
        </button>
        {text.trim() && (
          <button
            type="button"
            class="mine-link"
            onClick={() => {
              removeNote(id);
              done();
            }}
          >
            Delete
          </button>
        )}
        <span class="mine-where">
          <WhereKept />
        </span>
      </div>
    </div>
  );
}

/** The colors on offer, before any the reader mixes. */
const COLORS: [name: string, color: string][] = [
  ['Yellow', '#ffd34d'],
  ['Orange', '#ff9f45'],
  ['Pink', '#ff7aa8'],
  ['Purple', '#a98bff'],
  ['Blue', '#5fb4ff'],
  ['Green', '#5fcf80'],
];
/** How many of the reader's own colors stay on offer. */
const OWN_COLORS = 3;

/** The colors for one verse. The one it has is marked, and a tap on it takes it away. */
function Colors({ id, name }: { id: string; name: string }) {
  const at = highlights.value[id]?.color;
  // Colors the reader mixed, the latest first, so a second verse can match the first.
  // They keep their places while one is being mixed here.
  const [own] = useState(() => {
    const ready = new Set(COLORS.map(([, c]) => c));
    const mixed = Object.values(highlights.peek())
      .filter((h) => !ready.has(h.color))
      .sort((x, y) => (x.at < y.at ? 1 : -1));
    return [...new Set(mixed.map((h) => h.color))].slice(0, OWN_COLORS);
  });
  const mixing = at !== undefined && !own.includes(at) && !COLORS.some(([, c]) => c === at);
  return (
    <div class="mine-colors" role="group" aria-label={`Highlight ${name}`}>
      {[...COLORS, ...own.map((c): [string, string] => ['Your own color', c])].map(([word, c]) => (
        <button key={c} type="button" class="mine-color" style={{ '--c': c }} aria-pressed={at === c} aria-label={word} title={at === c ? 'Take the highlight away' : word} onClick={() => (at === c ? removeHighlight(id) : ((removed.value = null), highlight(id, c)))} />
      ))}
      <label class="mine-any" data-on={mixing} style={mixing ? { '--c': at } : undefined}>
        <input type="color" value={at ?? COLORS[0][1]} onInput={(e) => ((removed.value = null), highlight(id, e.currentTarget.value))} />
        Any color
      </label>
      {at && (
        <button type="button" class="mine-link" onClick={() => removeHighlight(id)}>
          Remove
        </button>
      )}
    </div>
  );
}

/** Under the open verse: Memorize, the reader's own note, and its highlight. */
export function MineRow({ a, v, omitted }: { a: Atlas; v: number; omitted: boolean }) {
  const [editing, setEditing] = useState(false);
  const [coloring, setColoring] = useState(false);
  const row = useRef<HTMLDivElement>(null);
  const id = idOf(a, v);
  const name = label(a, v);
  const note = notes.value[id];
  const known = learning.value[id];
  // A verse learned as part of a passage is practiced there, unless it is being learned by itself too.
  const inside = known ? coveredBy(id) : partOf(id);
  const passage = inside ? passageOf(a, inside) : null;
  const done = () => {
    setEditing(false);
    // The keyboard goes on from the button that opened the note.
    requestAnimationFrame(() => row.current?.querySelector<HTMLElement>('[data-mine="note"]')?.focus({ preventScroll: true }));
  };
  return (
    <div class="mine-row" ref={row}>
      {editing ? (
        <Editor id={id} name={name} done={done} />
      ) : (
        note && (
          <div class="mine-note">
            <span class="xt-gname">Your note</span>
            <p>{note.text}</p>
          </div>
        )
      )}
      <Removed kind="note" id={id} />
      <div class="xt-chips">
        {!omitted && (
          <button type="button" class="xt-chip" data-mine="memorize" onClick={() => practice([passage ?? { v, span: 1 }])} aria-haspopup="dialog" title={passage ? 'Say these verses by heart again' : known ? 'Say this verse by heart again' : 'Learn this verse by heart, a few words at a time'}>
            {passage ? `Practice ${rangeLabel(a, passage.v, passage.span)}` : known ? 'Practice by heart' : 'Memorize'}
          </button>
        )}
        {!editing && (
          <button
            type="button"
            class="xt-chip"
            data-mine="note"
            onClick={() => {
              removed.value = null;
              setEditing(true);
            }}
          >
            {note ? 'Edit your note' : 'Add a note'}
          </button>
        )}
        {!omitted && (
          <button type="button" class={`xt-chip${coloring ? ' xt-on' : ''}`} data-mine="highlight" aria-expanded={coloring} onClick={() => setColoring(!coloring)}>
            Highlight
          </button>
        )}
      </div>
      {coloring && <Colors id={id} name={name} />}
      <Removed kind="highlight" id={id} />
    </div>
  );
}
