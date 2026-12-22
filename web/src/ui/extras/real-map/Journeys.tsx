// Following a journey on the Places map: its stops numbered and joined in the
// order the Bible tells them, and one stop at a time with its verse. Where
// each place was, and how sure that is, comes from the Places data; a stop
// whose location is uncertain is a dashed ring at the strongest proposed site.

import '../real-map.css';
import '../journeys.css';
import { useMemo, useState } from 'preact/hooks';
import type { Atlas } from '../../../data/atlas';
import { retryFailed, useJson } from '../data';
import { Lead, Passage, SourceNote, Unsure, refName } from '../kit';
import { NotLoaded } from '../lazy';
import type { VerseRef } from '../types';
import { MapCanvas } from './MapCanvas';
import { JOURNEYS, type Journey, type JourneysFile } from './journeys';
import type { BaseFile, PlacesFile } from './model';
import { type PlaceInfo, info, latOf, lonOf, proposals } from './places';
import { type Leg, type Marker, projX, projY } from './view';

interface Spot {
  p: PlaceInfo | null;
  /** Projected, or null when the map cannot mark the place. */
  xy: [number, number] | null;
  unsure: boolean;
}

/** Where to mark a place: its site, else the strongest one proposed for it. */
function spotOf(places: PlacesFile, place: number): Spot {
  const p = info(places, place);
  const sure = !!p?.confident;
  const site = p && (sure ? p.best : proposals(places, p)[0]);
  return { p, xy: site ? [projX(lonOf(site)), projY(latOf(site))] : null, unsure: !sure };
}

export function Journeys({ a, verse, navigate }: { a: Atlas; verse: VerseRef; navigate: (v: VerseRef) => void }) {
  const file = useJson<JourneysFile>(a, JOURNEYS);
  const places = useJson<PlacesFile>(a, 'extras/real-map/places.json');
  const base = useJson<BaseFile>(a, 'extras/real-map/base.json');
  const [picked, setPicked] = useState<{ id: string; at: number } | null>(null);

  if (file === null || places === null || base === null) return <NotLoaded again={retryFailed} what="The map" />;
  if (!file || !places || !base) return <p class="xt-lead xt-wait">…</p>;

  const mine = file.journeys.find((j) => j.stops.some((s) => s[0] === verse));
  const id = picked?.id ?? mine?.id;
  const j = file.journeys.find((x) => x.id === id);
  const others = file.journeys.filter((x) => x !== j);
  const pick = (x: Journey) => setPicked({ id: x.id, at: Math.max(0, x.stops.findIndex((s) => s[0] === verse)) });
  const at = picked?.at ?? Math.max(0, j?.stops.findIndex((s) => s[0] === verse) ?? 0);

  return (
    <>
      {j && <Follow key={j.id} a={a} j={j} at={at} go={(i) => setPicked({ id: j.id, at: i })} places={places} base={base} navigate={navigate} />}
      <h3>{j ? 'Other journeys' : 'Pick a journey'}</h3>
      <ul class="x-journeys-list">
        {others.map((x) => (
          <li key={x.id}>
            <button type="button" class="x-journeys-link" onClick={() => pick(x)}>
              {x.title}
            </button>{' '}
            <span class="x-journeys-ref">{x.stops.length} stops</span>
          </li>
        ))}
      </ul>
      {j && (
        <SourceNote>
          Places and their proposed sites from OpenBible.info’s Bible Geocoding Data, CC BY 4.0. The map is drawn from Natural Earth (public domain); its coastlines, rivers and borders are
          today’s.
        </SourceNote>
      )}
    </>
  );
}

interface FollowProps {
  a: Atlas;
  j: Journey;
  at: number;
  go: (i: number) => void;
  places: PlacesFile;
  base: BaseFile;
  navigate: (v: VerseRef) => void;
}

function Follow({ a, j, at, go, places, base, navigate }: FollowProps) {
  const spots = useMemo(() => j.stops.map((s) => spotOf(places, s[1])), [j, places]);
  const [verse, place, name] = j.stops[at];
  const here = spots[at];

  const markers = useMemo(() => {
    // One mark for each place, however often the journey comes back to it. It
    // carries the chosen stop's number, else the first.
    const out = new Map<number, Marker>();
    j.stops.forEach(([, p, label], i) => {
      const { xy, unsure } = spots[i];
      if (!xy || (out.has(p) && i !== at)) return;
      out.set(p, { place: p, label: unsure ? `${label}?` : label, x: xy[0], y: xy[1], tier: i === at ? 0 : 2, area: false, proposed: unsure, num: String(i + 1) });
    });
    return [...out.values()];
  }, [j, spots, at]);

  const legs = useMemo(() => {
    const out: Leg[] = [];
    let last = -1;
    spots.forEach((s, i) => {
      if (!s.xy) return;
      const from = last >= 0 ? spots[last] : null;
      if (from?.xy) out.push({ from: from.xy, to: s.xy, unsure: from.unsure || s.unsure, now: i === at });
      last = i;
    });
    return out;
  }, [spots, at]);

  const all = useMemo(() => spots.flatMap((s) => (s.xy ? [s.xy] : [])), [spots]);

  // A tap on a place goes to its next stop on the journey after this one, so
  // tapping a place it comes back to steps through each time.
  const tap = (p: number) => {
    const n = j.stops.length;
    for (let k = 1; k <= n; k++) {
      const i = (at + k) % n;
      if (j.stops[i][1] === p) return go(i);
    }
  };

  return (
    <>
      <h3 class="x-journeys-title">{j.title}</h3>
      <Lead>
        {j.stops.length} stops the Bible names, in the order it tells them. The lines only join them; they are not the road taken.
        {spots.some((s) => s.unsure) && ' A dashed ring is a place whose location is uncertain.'}
      </Lead>
      <MapCanvas
        base={base}
        markers={markers}
        shades={NONE}
        legs={legs}
        fitKey={j.id}
        fitPoints={all}
        revealKey={String(at)}
        revealPoints={here.xy ? [here.xy] : []}
        onTap={tap}
        label={`Map of ${j.title}, stop ${at + 1} of ${j.stops.length}: ${name}`}
        home="Show the whole journey"
      />
      <div class="x-journeys-step">
        <button type="button" class="x-journeys-btn" disabled={at === 0} onClick={() => go(at - 1)}>
          ‹ Back
        </button>
        <p class="x-journeys-now" aria-live="polite">
          <span class="x-journeys-ref">
            Stop {at + 1} of {j.stops.length}
          </span>
          <strong>{name}</strong>
        </p>
        <button type="button" class="x-journeys-btn" disabled={at === j.stops.length - 1} onClick={() => go(at + 1)}>
          Next ›
        </button>
      </div>
      {here.p && (
        <p class="x-journeys-where">
          {here.p.line.charAt(0).toUpperCase() + here.p.line.slice(1)}.{here.p.label && <Unsure>{here.p.label}</Unsure>}
          {!here.xy && ' It is not marked on this map.'}
        </p>
      )}
      <Passage key={`${verse}-${place}`} a={a} from={verse} navigate={navigate} />
      <ol class="x-journeys-stops">
        {j.stops.map(([v, , label], i) => (
          <li key={i} aria-current={i === at ? 'step' : undefined}>
            <button type="button" class="x-journeys-link" onClick={() => go(i)}>
              {label}
            </button>{' '}
            <span class="x-journeys-ref">{refName(a, v)}</span>
          </li>
        ))}
      </ol>
    </>
  );
}

const NONE: never[] = [];
