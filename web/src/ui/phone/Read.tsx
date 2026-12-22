// The phone's reading screen: what sits around the text (ui/Reader.tsx is the
// text itself). The chapter's name opens the list of books and chapters, a
// swipe turns the chapter, and the end of a chapter leads on to the next.

import { useEffect, useRef, useState } from 'preact/hooks';
import { type Atlas, chapterName, label } from '../../data/atlas';
import * as S from '../../state';
import { GENRE } from '../colors';
import { CLOSE, DOWN, LOOK, MORE } from './icons';
import { chapterBeside, goBack, openChapter, pickerOpen, screen, trail } from './state';

export function ReadHead({ a }: { a: Atlas }) {
  const { book, chapter } = S.reading.value;
  return (
    <header class="ph-head">
      <button type="button" class="ph-title" onClick={() => (pickerOpen.value = true)} aria-haspopup="dialog" aria-label={`${chapterName(a.books[book])} ${chapter}. Choose a book and chapter`}>
        <span>
          {chapterName(a.books[book])} {chapter}
        </span>
        {DOWN}
      </button>
      <button type="button" class="ph-icon searchbox" onClick={() => (S.paletteOpen.value = true)} aria-label="Search a verse, phrase or Hebrew or Greek word">
        {LOOK}
      </button>
      <button type="button" class="ph-icon optsbtn" onClick={() => (S.viewMenu.value = !S.viewMenu.value)} aria-expanded={S.viewMenu.value} aria-haspopup="dialog" aria-label="Everything else: themes, translation, light and dark">
        {MORE}
      </button>
    </header>
  );
}

/** "John 4 ›" where the chapter ends. */
export function NextChapter({ a }: { a: Atlas }) {
  const to = chapterBeside(a, 1);
  if (!to) return null;
  return (
    <p class="ph-next">
      <button type="button" onClick={() => openChapter(to)}>
        {chapterName(a.books[to.book])} {to.chapter} ›
      </button>
    </p>
  );
}

/** "Back to John 3:16", over the text, after a link was followed. */
export function BackPill({ a }: { a: Atlas }) {
  const t = trail.value;
  if (!t || screen.value !== 'read') return null;
  return (
    <button type="button" class="ph-pill" onClick={goBack}>
      ‹ Back to {t.from === null ? 'the map' : label(a, t.from)}
    </button>
  );
}

/** How far a finger goes across before the chapter turns, and how straight it must be. */
const SWIPE = 72;
/** Clear of the screen's edges, where phones have gestures of their own. */
const EDGE = 26;

/** Turn the chapter with a swipe across the text, except on something that scrolls sideways itself. */
export function useSwipe(a: Atlas) {
  const from = useRef<{ x: number; y: number; t: number } | null>(null);
  return {
    onTouchStart: (e: TouchEvent) => {
      const p = e.touches[0];
      from.current = null;
      if (e.touches.length !== 1 || p.clientX < EDGE || p.clientX > innerWidth - EDGE) return;
      for (let el = e.target as HTMLElement | null; el && !el.classList.contains('reader'); el = el.parentElement) if (el.scrollWidth > el.clientWidth + 1 && /auto|scroll/.test(getComputedStyle(el).overflowX)) return;
      from.current = { x: p.clientX, y: p.clientY, t: e.timeStamp };
    },
    onTouchEnd: (e: TouchEvent) => {
      const f = from.current;
      from.current = null;
      if (!f || e.touches.length || !getSelection()?.isCollapsed) return;
      const p = e.changedTouches[0];
      const dx = p.clientX - f.x;
      if (Math.abs(dx) < SWIPE || Math.abs(p.clientY - f.y) > Math.abs(dx) * 0.45 || e.timeStamp - f.t > 700) return;
      openChapter(chapterBeside(a, dx < 0 ? 1 : -1));
    },
    onTouchCancel: () => (from.current = null),
  };
}

/** The books, then the chosen book's chapters. */
export function Picker({ a }: { a: Atlas }) {
  const at = S.reading.peek();
  const [book, setBook] = useState<number | null>(null);
  const box = useRef<HTMLDialogElement>(null);
  const close = () => (pickerOpen.value = false);
  useEffect(() => {
    const d = box.current!;
    d.showModal();
    d.querySelector('[aria-current]')?.scrollIntoView({ block: 'center' });
    return () => d.close();
  }, []);
  const chosen = book === null ? null : a.books[book];
  // Each list opens at the place the reader is, or at its top, and keeps the focus.
  const first = useRef(true);
  useEffect(() => {
    if (first.current) {
      first.current = false;
      return;
    }
    const d = box.current!;
    d.querySelector('.ph-sheetbody')!.scrollTop = 0;
    d.querySelector('[aria-current]')?.scrollIntoView({ block: 'nearest' });
    d.querySelector<HTMLElement>('.ph-back, [aria-current]')?.focus({ preventScroll: true });
  }, [book]);
  return (
    <dialog
      class="ph-sheet ph-picker"
      ref={box}
      aria-label="Books and chapters"
      onCancel={(e) => (e.preventDefault(), close())}
      onClick={(e) => e.target === box.current && close()}
      onKeyDown={(e) => e.stopPropagation()}
    >
      <div class="ph-sheethead">
        {chosen ? (
          <button type="button" class="ph-back" onClick={() => setBook(null)}>
            ‹ All books
          </button>
        ) : null}
        <h2>{chosen ? chosen.name : 'Choose a book'}</h2>
        <button type="button" class="ph-icon" onClick={close} aria-label="Close">
          {CLOSE}
        </button>
      </div>
      <div class="ph-sheetbody">
        {chosen ? (
          <div class="ph-chapters">
            {chosen.chapters.map((_, i) => (
              <button
                key={i}
                type="button"
                aria-current={book === at.book && i + 1 === at.chapter ? 'true' : undefined}
                aria-label={`${chapterName(chosen)} ${i + 1}`}
                onClick={() => {
                  close();
                  openChapter({ book: book!, chapter: i + 1 });
                }}
              >
                {i + 1}
              </button>
            ))}
          </div>
        ) : (
          (['OT', 'NT'] as const).map((t) => (
            <section key={t}>
              <h3>{t === 'OT' ? 'Old Testament' : 'New Testament'}</h3>
              <div class="ph-books">
                {a.books.map((b, i) =>
                  b.testament !== t ? null : (
                    <button key={b.osis} type="button" style={`--g:${GENRE[b.genre].color}`} aria-current={i === at.book ? 'true' : undefined} onClick={() => (b.chapters.length === 1 ? (close(), openChapter({ book: i, chapter: 1 })) : setBook(i))}>
                      {b.name}
                    </button>
                  ),
                )}
              </div>
            </section>
          ))
        )}
      </div>
    </dialog>
  );
}
