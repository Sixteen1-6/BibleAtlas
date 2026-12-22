// Journeys: under a verse that is a stop on one, at Study and Deep, the line
// "Paul’s first journey, stop 4 of 15". The panel follows the journey on the
// Places map, stop by stop, with the verse for each. The Places panel opens
// the same view from any verse ("Follow a journey").

import type { ComponentType } from 'preact';
import { loadJson } from './data';
import { readerHere } from './first-move';
import { Waiting, lazyCode, useCode } from './lazy';
import { JOURNEYS, type Journey, type JourneysFile, stopsAt } from './real-map/journeys';
import { type PanelProps, defineExtra } from './types';

/** The journeys each verse is a stop on. */
type Data = Map<number, Journey[]>;

const loadPanel = lazyCode((): Promise<ComponentType<PanelProps<Data>>> => import('./real-map/Journeys').then((m) => m.Journeys));

function Panel(props: PanelProps<Data>) {
  const code = useCode(loadPanel);
  const C = code.got;
  return C ? <C {...props} /> : <Waiting code={code} />;
}

export default defineExtra<Data>({
  id: 'journeys',
  order: 29,
  title: 'Journey',
  level: 'study',
  tall: true,
  async load(a) {
    await readerHere('journeys');
    const { journeys } = await loadJson<JourneysFile>(a, JOURNEYS);
    const at: Data = new Map();
    for (const j of journeys) for (const v of new Set(j.stops.map((s) => s[0]))) at.set(v, [...(at.get(v) ?? []), j]);
    return at;
  },
  note(verse, d) {
    const js = d.get(verse);
    if (!js) return null;
    if (js.length > 1) return `On ${js.length} journeys: ${js[0].title} and more`;
    const [first, last] = stopsAt(js[0], verse)!;
    const { title } = js[0];
    return `${/journey/i.test(title) ? '' : 'Journey: '}${title}, ${first === last ? `stop ${first}` : `stops ${first} to ${last}`} of ${js[0].stops.length}`;
  },
  warm: () => [loadPanel],
  Panel,
});
