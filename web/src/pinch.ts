// Pinching on a laptop's trackpad. Fingers on a touch screen reach a map as
// pointers, and each map handles those itself; a trackpad reaches it in one of
// two other ways. Chrome, Edge and Firefox send a wheel event with ctrlKey set,
// in steps far smaller than a scroll's. Safari sends gesture events, and zooms
// the whole page unless they are taken.

/** How much closer a trackpad pinch asks to come (above 1) or step back
 * (below 1), or null when the event is an ordinary scroll. */
export function pinchOf(e: WheelEvent): number | null {
  if (!e.ctrlKey || e.deltaMode !== 0) return null;
  // Ctrl with a mouse wheel looks the same, in steps of 100 or more: hold those back.
  return Math.exp(-Math.max(-30, Math.min(30, e.deltaY)) * 0.01);
}

interface GestureEvent extends MouseEvent {
  /** The spread of the fingers since the pinch began, which is 1. */
  scale: number;
}

/** The scale last seen in the pinch under way. A map may listen afresh in the middle of one. */
let last = 1;

/** Safari's trackpad pinch over `el`, as a factor since the last step and where the pointer is. Returns how to stop. */
export function onSafariPinch(el: HTMLElement, zoom: (factor: number, e: MouseEvent) => void): () => void {
  // An iPhone or iPad sends these beside the pointers the map already follows.
  if (!('GestureEvent' in window) || 'ontouchstart' in window) return () => {};
  const start = (e: Event) => {
    e.preventDefault();
    last = 1;
  };
  const change = (e: Event) => {
    e.preventDefault();
    const g = e as GestureEvent;
    if (!(g.scale > 0)) return;
    zoom(g.scale / last, g);
    last = g.scale;
  };
  el.addEventListener('gesturestart', start);
  el.addEventListener('gesturechange', change);
  return () => {
    el.removeEventListener('gesturestart', start);
    el.removeEventListener('gesturechange', change);
  };
}
