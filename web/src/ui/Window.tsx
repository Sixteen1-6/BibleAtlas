// A window over the page, for the reader's own things: their verses and notes
// (ui/mine) and Insights (ui/insights). Its looks are in ui/mine/mine.css.

import type { ComponentChildren } from 'preact';
import { useLayoutEffect, useRef } from 'preact/hooks';

export function Window({ title, close, class: more = '', children }: { title: string; close: () => void; class?: string; children: ComponentChildren }) {
  const box = useRef<HTMLDialogElement>(null);
  useLayoutEffect(() => {
    const d = box.current!;
    const from = document.activeElement as HTMLElement | null;
    d.showModal();
    return () => {
      d.close();
      if (from?.isConnected) from.focus({ preventScroll: true });
    };
  }, []);
  return (
    <dialog
      ref={box}
      class={`mine-win ${more}`.trim()}
      aria-labelledby="mine-h"
      onCancel={(e) => (e.preventDefault(), close())}
      onClick={(e) => e.target === box.current && close()}
      // The page's own keys (J, K, /) rest while a window is open.
      onKeyDown={(e) => e.stopPropagation()}
    >
      <div class="mine-head">
        <h2 id="mine-h">{title}</h2>
        <button type="button" class="mine-x" onClick={close} aria-label="Close">
          ×
        </button>
      </div>
      {children}
    </dialog>
  );
}
