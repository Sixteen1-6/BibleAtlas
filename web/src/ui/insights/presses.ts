// Counts every button pressed, each under a name from buttons.json: what it is
// called, where it is on the page, and, where one kind of button does several
// things, how its words begin. The words on a button are only compared here and
// never counted or sent, since some carry a reader's own. A press that fits no
// line is one of "Buttons without a name yet": give a new button a line.
//
// The first line that fits is the one, so a narrower line comes first.

import { count } from '../../data/insights';

type Rows = [id: string, label: string, selector: string, words?: RegExp][];

const PRESSED = 'button, a, summary, select, input, [role="button"], [role="tab"], [role="option"], .refrow, .xt-tap, .verse .en, .map, .ph-map, .arcs, .x-real-map-canvas, .sk-canvas';
/** Where a press is only the start of typing. */
const TYPING = 'input:not([type]), input[type="text"], input[type="search"]';

let rows: Promise<Rows> | null = null;
function load(): Promise<Rows> {
  if (!rows) {
    rows = import('./buttons.json').then((m) => (m.default as string[][]).map(([id, label, selector, words]) => [id, label, selector, words ? new RegExp(words) : undefined]));
    rows.catch(() => (rows = null));
  }
  return rows;
}

/** The name of the button pressed, or null when it was not on one. */
export function nameOf(el: Element, all: Rows): string {
  const words = `${el.getAttribute('aria-label') ?? ''}\n${(el.textContent ?? '').trim()}`.slice(0, 200).split('\n');
  return all.find(([, , selector, re]) => el.closest(selector) && (!re || words.some((w) => re.test(w))))?.[0] ?? 'other';
}

let watching = false;
export function watchPresses(): void {
  if (watching) return;
  watching = true;
  // Fetched once the page has settled, so that a first visit does not wait for it.
  window.setTimeout(() => void load().catch(() => {}), 2500);
  document.addEventListener(
    'click',
    (e) => {
      const el = (e.target as Element | null)?.closest?.(PRESSED);
      // Only a reader's own press: "Show me around" presses some buttons itself.
      if (!e.isTrusted || !el || el.matches(TYPING)) return;
      load().then(
        (all) => count(`k.${nameOf(el, all)}`),
        () => {},
      );
    },
    { capture: true, passive: true },
  );
}
