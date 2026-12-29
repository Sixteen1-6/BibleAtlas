// Whether Insights is open, and which side of it. It is part of the address
// (#...&insights=everyone), so the public counts can be linked to; url.ts calls
// the two functions below, and /insights leads there too (public/404.html).

import { signal } from '@preact/signals';
import { COUNTS } from '../../data/insights';

export type Side = 'yours' | 'everyone';

export const insightsOpen = signal<Side | null>(null);

export function insightsFromHash(h: URLSearchParams): void {
  const x = h.get('insights');
  insightsOpen.value = x === 'everyone' && COUNTS ? x : x === 'yours' || x === 'everyone' ? 'yours' : null;
}

export function insightsToHash(h: URLSearchParams): void {
  if (insightsOpen.value) h.set('insights', insightsOpen.value);
}
