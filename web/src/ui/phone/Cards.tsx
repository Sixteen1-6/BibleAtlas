// Pieces of the phone's Christian writers screen: the verse at the top, and
// the writers as cards the thumb swipes through. On a wide screen the cards
// are the plain list they have always been, and the verse is beside the panel.

import type { ComponentChildren } from 'preact';
import { useEffect, useRef, useState } from 'preact/hooks';
import type { Atlas } from '../../data/atlas';
import * as S from '../../state';
import { OMITTED, useVerseRow } from '../common';

/** The verse the panel is about, in the BSB, on a phone (where the text is out of sight). */
export function PhoneVerse({ a, verse }: { a: Atlas; verse: number }) {
  const row = useVerseRow(a, S.phone.value ? verse : null);
  if (!S.phone.value) return null;
  return <p class="ph-verse">{row ? row[0] || OMITTED : '…'}</p>;
}

/** Cards side by side on a phone, with a dot for each above them, in sight however long a card is. */
export function Swipe({ children }: { children: ComponentChildren }) {
  const box = useRef<HTMLDivElement>(null);
  const [at, setAt] = useState(0);
  const [n, setN] = useState(0);
  const phone = S.phone.value;
  useEffect(() => {
    if (phone) setN(box.current?.children.length ?? 0);
  });
  if (!phone) return <>{children}</>;
  const go = (i: number) => {
    const el = box.current?.children[i] as HTMLElement | undefined;
    if (el) box.current?.scrollTo({ left: el.offsetLeft - box.current.offsetLeft - 18, behavior: 'smooth' });
  };
  const onScroll = () => {
    const el = box.current;
    if (!el) return;
    const mid = el.scrollLeft + el.clientWidth / 2;
    const kids = [...el.children] as HTMLElement[];
    const i = kids.findIndex((k) => k.offsetLeft - el.offsetLeft + k.offsetWidth + 6 >= mid);
    setAt(i < 0 ? kids.length - 1 : i);
  };
  return (
    <>
      {n > 1 && (
        <div class="ph-dots">
          <button type="button" onClick={() => go(at - 1)} disabled={at === 0} aria-label="The writer before">
            ‹
          </button>
          <span aria-hidden="true">
            {Array.from({ length: n }, (_, i) => (
              <i key={i} class={i === at ? 'on' : undefined} />
            ))}
          </span>
          <span class="sr-only" aria-live="polite">
            {at + 1} of {n}
          </span>
          <button type="button" onClick={() => go(at + 1)} disabled={at === n - 1} aria-label="The next writer">
            ›
          </button>
        </div>
      )}
      <div class="ph-swipe" ref={box} onScroll={onScroll} data-n={n}>
        {children}
      </div>
    </>
  );
}
