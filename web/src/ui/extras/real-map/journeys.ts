// The journeys, as crates/atlas-cli/src/extra_journeys.rs writes them.

import type { VerseRef } from '../types';

/** [verse, place number (as in PlacesFile), the name the verse uses] */
export type Stop = [VerseRef, number, string];

export interface Journey {
  id: string;
  title: string;
  /** In the order the Bible tells them. */
  stops: Stop[];
}

/** extras/journeys.json */
export interface JourneysFile {
  format: 1;
  journeys: Journey[];
}

export const JOURNEYS = 'extras/journeys.json';

/** The stops a verse holds, as numbers from 1: [first, last], or null. */
export function stopsAt(j: Journey, verse: VerseRef): [number, number] | null {
  const first = j.stops.findIndex((s) => s[0] === verse);
  if (first < 0) return null;
  let last = first;
  while (j.stops[last + 1]?.[0] === verse) last++;
  return [first + 1, last + 1];
}
